'use strict';
/*
 * ALOOZ HOSTING — All-in-One Discord Bot
 * Moderation • Tickets • Welcome/Leave • Economy • Security • Games • Music
 * Every command works both as a slash command (/cmd) and as a prefix command (!cmd).
 */
const fs = require('fs');
const path = require('path');
const os = require('os');
const { spawn, execFile } = require('child_process');

const BASE = __dirname;

// ---------------------------------------------------------------- env (.env wins)
try {
  for (const line of fs.readFileSync(path.join(BASE, '.env'), 'utf8').split(/\r?\n/)) {
    const m = line.match(/^\s*([A-Za-z_][A-Za-z0-9_]*)\s*=\s*(.*?)\s*$/);
    if (m) process.env[m[1]] = m[2].replace(/^(['"])(.*)\1$/, '$2');
  }
} catch (_) { /* no .env */ }

const TOKEN = (process.env.BOT_TOKEN || '').trim();
const OWNER_ID = (process.env.OWNER_ID || '').trim();
const DEFAULT_PREFIX = process.env.PREFIX || '!';
const BRAND = 'ALOOZ HOSTING';
const COLOR = 0x00d4ff, GREEN = 0x2ecc71, RED = 0xe74c3c, YELLOW = 0xf1c40f;
const STARTED = Date.now();

const log = (...a) => console.log(new Date().toISOString(), ...a);
const elog = (...a) => console.error(new Date().toISOString(), ...a);
process.on('uncaughtException', e => elog('[ALOOZ][uncaught]', (e && e.stack) || e));
process.on('unhandledRejection', e => elog('[ALOOZ][unhandled]', (e && e.stack) || e));
const forever = () => setInterval(() => {}, 1 << 30);

let D;
try { D = require('discord.js'); } catch (e) { elog('[FATAL] MODULE_MISSING discord.js —', e.message); process.exit(1); }
const {
  Client, GatewayIntentBits: GI, Partials, PermissionFlagsBits: P, EmbedBuilder, ActionRowBuilder,
  ButtonBuilder, ButtonStyle, ChannelType, SlashCommandBuilder, REST, Routes, AttachmentBuilder,
  ActivityType, AuditLogEvent,
} = D;

let voice = null;
try { voice = require('@discordjs/voice'); } catch (e) { log('[ALOOZ] music engine not installed:', e.message); }

// ---------------------------------------------------------------- database (JSON, atomic)
const DATA_DIR = path.join(BASE, 'data');
fs.mkdirSync(DATA_DIR, { recursive: true });
const DB_FILE = path.join(DATA_DIR, 'db.json');
let db = { guilds: {}, users: {} };
try {
  db = Object.assign(db, JSON.parse(fs.readFileSync(DB_FILE, 'utf8')));
} catch (e) {
  if (fs.existsSync(DB_FILE)) {
    try { fs.copyFileSync(DB_FILE, DB_FILE + '.corrupt-' + Date.now()); } catch (_) {}
    elog('[ALOOZ][FIX] database was corrupt — backed up and started fresh');
  }
}
let dirty = false;
const save = () => { dirty = true; };
function flush() {
  if (!dirty) return;
  dirty = false;
  try { const t = DB_FILE + '.tmp'; fs.writeFileSync(t, JSON.stringify(db)); fs.renameSync(t, DB_FILE); }
  catch (e) { elog('[db]', e.message); }
}
setInterval(flush, 5000);
for (const sig of ['SIGINT', 'SIGTERM']) process.on(sig, () => { flush(); process.exit(0); });
process.on('exit', flush);

const GDEF = () => ({
  prefix: DEFAULT_PREFIX, modlog: null, warns: {},
  welcome: { on: false, channel: null, message: 'Welcome {user} to **{server}**! You are member #{count}.' },
  leave: { on: false, channel: null, message: '**{username}** left **{server}**. We are now {count} members.' },
  autorole: null,
  tickets: { category: null, role: null, logs: null, n: 0 },
  sec: { antilink: false, antiinvite: false, antispam: false, antimention: false, antibadword: false, antiraid: false, antinuke: false, minage: 0, raidmode: false, badwords: [], whitelist: [], log: null },
  shop: [],
});
function fill(t, d) {
  for (const k of Object.keys(d)) {
    if (t[k] === undefined) t[k] = d[k];
    else if (d[k] && typeof d[k] === 'object' && !Array.isArray(d[k]) && t[k] && typeof t[k] === 'object') fill(t[k], d[k]);
  }
  return t;
}
const G = id => fill(db.guilds[id] || (db.guilds[id] = {}), GDEF());
const U = (gid, uid) => db.users[gid + ':' + uid] || (db.users[gid + ':' + uid] = { w: 0, b: 0, daily: 0, work: 0, rob: 0, inv: {} });

// ---------------------------------------------------------------- helpers
class UserErr extends Error {}
const sleep = ms => new Promise(r => setTimeout(r, ms));
const rnd = (a, b) => Math.floor(Math.random() * (b - a + 1)) + a;
const pick = a => a[Math.floor(Math.random() * a.length)];
const fmt = n => Number(n).toLocaleString('en-US');
const CUR = '🪙';
const clip = (s, n) => (String(s).length > n ? String(s).slice(0, n - 1) + '…' : String(s));
const ts = (ms, f = 'R') => `<t:${Math.floor(ms / 1000)}:${f}>`;
function parseDur(s) {
  const m = /^(\d+)\s*(s|m|h|d|w)?$/i.exec(String(s || '').trim());
  if (!m) return null;
  return +m[1] * { s: 1e3, m: 6e4, h: 36e5, d: 864e5, w: 6048e5 }[(m[2] || 'm').toLowerCase()];
}
function fmtDur(ms) {
  const t = Math.floor(ms / 1000), d = Math.floor(t / 86400), h = Math.floor((t % 86400) / 3600), m = Math.floor((t % 3600) / 60), s = t % 60;
  return [d && d + 'd', h && h + 'h', m && m + 'm', (s || !(d || h || m)) && s + 's'].filter(Boolean).join(' ');
}
function fmtSecs(sec) {
  if (!sec) return 'LIVE';
  const h = Math.floor(sec / 3600), m = Math.floor((sec % 3600) / 60), s = Math.floor(sec % 60);
  return (h ? h + ':' + String(m).padStart(2, '0') : m) + ':' + String(s).padStart(2, '0');
}
function emb(title, desc, color = COLOR) {
  const e = new EmbedBuilder().setColor(color).setFooter({ text: BRAND }).setTimestamp();
  if (title) e.setTitle(clip(title, 256));
  if (desc) e.setDescription(clip(desc, 4000));
  return e;
}
const okE = d => emb('✅ Done', d, GREEN);
const errE = d => emb('❌ Error', d, RED);
const dmSafe = (user, e) => user.send({ embeds: [e] }).catch(() => {});

// ---------------------------------------------------------------- command framework
const cmds = new Map();
const CATS = { General: '📘', Moderation: '🛡️', Tickets: '🎫', Welcome: '👋', Economy: '💰', Security: '🔒', Games: '🎮', Music: '🎵' };
const o = (type, name, desc, req = false, extra = {}) => ({ type, name, desc, req, ...extra });
function def(cat, name, desc, opts, run, extra = {}) { cmds.set(name, { cat, name, desc, opts: opts || [], run, ...extra }); }
const usage = (d, p) => p + d.name + ' ' + d.opts.map(x => (x.req ? `<${x.name}>` : `[${x.name}]`)).join(' ');

async function sendReply(ctx, o, want) {
  if (typeof o === 'string') o = { content: o };
  else if (o instanceof EmbedBuilder) o = { embeds: [o] };
  if (ctx.isSlash) {
    const i = ctx.src;
    o.allowedMentions = o.allowedMentions || { parse: [] };
    if (i.deferred && !i.replied) return i.editReply(o);
    if (i.replied || i.deferred) return i.followUp(o);
    await i.reply(o);
    return want ? i.fetchReply() : null;
  }
  const m = ctx.src;
  o.allowedMentions = o.allowedMentions || { parse: [], repliedUser: false };
  return m.reply(o).catch(() => m.channel.send(o));
}
function mkCtx(src, isSlash, args) {
  const ctx = {
    src, isSlash, args, client, guild: src.guild, channel: src.channel,
    member: src.member, user: isSlash ? src.user : src.author,
    get g() { return G(this.guild.id); },
    reply: (o, want) => sendReply(ctx, o, want),
    defer: async () => { if (isSlash) { if (!src.deferred && !src.replied) await src.deferReply(); } else await src.channel.sendTyping().catch(() => {}); },
  };
  return ctx;
}
function friendly(e) {
  if (e instanceof UserErr) return e.message;
  const c = e && e.code;
  if (c === 50013) return 'I am missing permissions. Make sure my role is **above** the target and has the needed permission.';
  if (c === 50001) return 'I cannot access that channel/resource (Missing Access).';
  if (c === 10007 || c === 10013) return 'That user was not found.';
  if (c === 50007) return 'I cannot DM that user.';
  if (c === 30013 || c === 30005) return 'Discord limit reached (too many channels/roles).';
  return 'Something went wrong. It was logged and I will keep running.';
}
async function exec(d, ctx) {
  try {
    if (!ctx.guild) throw new UserErr('This command only works in servers.');
    if (d.owner && ctx.user.id !== OWNER_ID) throw new UserErr('Only the bot owner can use this.');
    if (!ctx.member || !ctx.member.roles || !ctx.member.roles.highest) ctx.member = await ctx.guild.members.fetch(ctx.user.id);
    if (d.perm && ctx.user.id !== OWNER_ID && !ctx.member.permissions.has(d.perm)) throw new UserErr('You do not have permission to use this command.');
    await d.run(ctx, ctx.args || {});
  } catch (e) {
    if (!(e instanceof UserErr)) elog(`[cmd:${d.name}]`, (e && e.stack) || e);
    ctx.reply({ embeds: [errE(friendly(e))] }).catch(() => {});
  }
}

// prefix arg parsing
async function conv(op, t, msg) {
  switch (op.type) {
    case 'string': { if (op.choices) { const l = t.toLowerCase(); return op.choices.includes(l) ? l : undefined; } return t; }
    case 'int': { const n = parseInt(t, 10); return Number.isNaN(n) || !/^-?\d+$/.test(t) ? undefined : n; }
    case 'num': { const n = parseFloat(t); return Number.isNaN(n) ? undefined : n; }
    case 'bool': { const l = t.toLowerCase(); if (['on', 'true', 'yes', 'enable', 'enabled', '1'].includes(l)) return true; if (['off', 'false', 'no', 'disable', 'disabled', '0'].includes(l)) return false; return undefined; }
    case 'user': { const id = (t.match(/^<@!?(\d+)>$/) || t.match(/^(\d{15,22})$/) || [])[1]; return id ? msg.client.users.fetch(id).catch(() => undefined) : undefined; }
    case 'role': { const id = (t.match(/^<@&(\d+)>$/) || t.match(/^(\d{15,22})$/) || [])[1]; return id ? msg.guild.roles.cache.get(id) : undefined; }
    case 'channel': { const id = (t.match(/^<#(\d+)>$/) || t.match(/^(\d{15,22})$/) || [])[1]; return id ? msg.guild.channels.cache.get(id) : undefined; }
    default: return t;
  }
}
async function parsePrefixArgs(d, rest, msg) {
  const args = {};
  const toks = [...rest.matchAll(/\S+/g)].map(m => ({ t: m[0], i: m.index }));
  let k = 0;
  for (const op of d.opts) {
    if (k >= toks.length) { if (op.req) return { err: `Missing **${op.name}**` }; continue; }
    if (op.rest) { args[op.name] = rest.slice(toks[k].i).trim(); k = toks.length; continue; }
    const v = await conv(op, toks[k].t, msg);
    if (v === undefined || v === null) { if (op.req) return { err: `Invalid **${op.name}**` }; continue; }
    args[op.name] = v; k++;
  }
  return { args };
}

// slash building / args
function buildSlash(d) {
  const b = new SlashCommandBuilder().setName(d.name).setDescription(clip(d.desc, 100));
  for (const op of d.opts) {
    const base = x => x.setName(op.name).setDescription(clip(op.desc, 100)).setRequired(!!op.req);
    switch (op.type) {
      case 'string': b.addStringOption(x => { base(x); if (op.choices) x.addChoices(...op.choices.map(c => ({ name: c, value: c }))); return x; }); break;
      case 'int': b.addIntegerOption(x => { base(x); if (op.min != null) x.setMinValue(op.min); if (op.max != null) x.setMaxValue(op.max); return x; }); break;
      case 'num': b.addNumberOption(base); break;
      case 'bool': b.addBooleanOption(base); break;
      case 'user': b.addUserOption(base); break;
      case 'role': b.addRoleOption(base); break;
      case 'channel': b.addChannelOption(base); break;
    }
  }
  if (d.perm) b.setDefaultMemberPermissions(d.perm);
  if (D.InteractionContextType && b.setContexts) b.setContexts(D.InteractionContextType.Guild);
  else if (b.setDMPermission) b.setDMPermission(false);
  return b.toJSON();
}
function slashArgs(i, d) {
  const a = {};
  for (const op of d.opts) {
    const x = i.options.get(op.name);
    if (!x) continue;
    if (op.type === 'user') a[op.name] = x.user;
    else if (op.type === 'role') a[op.name] = (i.guild && i.guild.roles.cache.get(x.role.id)) || x.role;
    else if (op.type === 'channel') a[op.name] = (i.guild && i.guild.channels.cache.get(x.channel.id)) || x.channel;
    else a[op.name] = x.value;
  }
  return a;
}

// ================================================================ GENERAL
def('General', 'help', 'Show all commands', [o('string', 'command', 'Command name')], async (ctx, a) => {
  const p = ctx.g.prefix;
  if (a.command) {
    const d = cmds.get(a.command.toLowerCase().replace(/^[!/]/, ''));
    if (!d) throw new UserErr('Unknown command.');
    return ctx.reply(emb(`${p}${d.name}`, `${d.desc}\n\n**Usage:** \`${usage(d, p)}\`\n**Category:** ${d.cat}`));
  }
  const e = emb(`${BRAND} — Help`, `Prefix: \`${p}\` • Slash: \`/\` • **${cmds.size}** commands\nUse \`${p}help <command>\` for details.`);
  for (const c of Object.keys(CATS)) {
    const l = [...cmds.values()].filter(d => d.cat === c).map(d => `\`${d.name}\``);
    if (l.length) e.addFields({ name: `${CATS[c]} ${c} (${l.length})`, value: clip(l.join(' '), 1024) });
  }
  return ctx.reply(e);
});
def('General', 'ping', 'Check bot latency', [], ctx => ctx.reply(emb('🏓 Pong!', `WebSocket: **${Math.round(client.ws.ping)}ms**`)));
def('General', 'botinfo', 'Information about the bot', [], async ctx => {
  const mem = process.memoryUsage().rss / 1048576;
  return ctx.reply(emb(`${BRAND} — Bot Info`).addFields(
    { name: 'Servers', value: fmt(client.guilds.cache.size), inline: true },
    { name: 'Users', value: fmt(client.guilds.cache.reduce((s, g) => s + g.memberCount, 0)), inline: true },
    { name: 'Commands', value: String(cmds.size), inline: true },
    { name: 'Uptime', value: fmtDur(Date.now() - STARTED), inline: true },
    { name: 'Memory', value: mem.toFixed(1) + ' MB', inline: true },
    { name: 'Node', value: process.version, inline: true },
  ));
});
def('General', 'uptime', 'How long the bot has been online', [], ctx => ctx.reply(emb('⏱️ Uptime', fmtDur(Date.now() - STARTED))));
def('General', 'serverinfo', 'Information about this server', [], async ctx => {
  const g = ctx.guild, owner = await g.fetchOwner().catch(() => null);
  return ctx.reply(emb(g.name).setThumbnail(g.iconURL()).addFields(
    { name: 'Owner', value: owner ? `${owner}` : 'Unknown', inline: true },
    { name: 'Members', value: fmt(g.memberCount), inline: true },
    { name: 'Channels', value: String(g.channels.cache.size), inline: true },
    { name: 'Roles', value: String(g.roles.cache.size), inline: true },
    { name: 'Boosts', value: String(g.premiumSubscriptionCount || 0), inline: true },
    { name: 'Created', value: ts(g.createdTimestamp), inline: true },
  ));
});
def('General', 'userinfo', 'Information about a user', [o('user', 'user', 'User')], async (ctx, a) => {
  const u = a.user || ctx.user, m = await ctx.guild.members.fetch(u.id).catch(() => null);
  const e = emb(u.username).setThumbnail(u.displayAvatarURL({ size: 256 })).addFields(
    { name: 'ID', value: u.id, inline: true },
    { name: 'Created', value: ts(u.createdTimestamp), inline: true },
  );
  if (m) e.addFields({ name: 'Joined', value: ts(m.joinedTimestamp), inline: true }, { name: 'Roles', value: clip([...m.roles.cache.values()].filter(r => r.id !== ctx.guild.id).map(r => `${r}`).join(' ') || 'None', 1024) });
  return ctx.reply(e);
});
def('General', 'avatar', 'Show a user avatar', [o('user', 'user', 'User')], (ctx, a) => {
  const u = a.user || ctx.user;
  return ctx.reply(emb(`${u.username}'s avatar`).setImage(u.displayAvatarURL({ size: 1024 })));
});
def('General', 'prefix', 'View or change the prefix', [o('string', 'new', 'New prefix (max 5 chars)')], async (ctx, a) => {
  if (!a.new) return ctx.reply(emb('Prefix', `Current prefix: \`${ctx.g.prefix}\``));
  if (!ctx.member.permissions.has(P.ManageGuild) && ctx.user.id !== OWNER_ID) throw new UserErr('You need **Manage Server**.');
  if (a.new.length > 5) throw new UserErr('Max 5 characters.');
  ctx.g.prefix = a.new; save();
  return ctx.reply(okE(`Prefix is now \`${a.new}\``));
});

// ================================================================ MODERATION
const reasonOf = a => a.reason || 'No reason provided';
const aud = (ctx, r) => clip(`${ctx.user.username}: ${r}`, 480);
function modLog(guild, e) {
  const id = G(guild.id).modlog, ch = id && guild.channels.cache.get(id);
  if (ch) ch.send({ embeds: [e] }).catch(() => {});
}
function caseEmbed(action, ctx, user, reason, extra) {
  const e = emb(`🔨 ${action}`, null, YELLOW).addFields(
    { name: 'User', value: `${user} (${user.id})`, inline: true },
    { name: 'Moderator', value: `${ctx.user}`, inline: true },
    { name: 'Reason', value: clip(reason, 1000) });
  if (extra) e.addFields(extra);
  return e;
}
function hier(ctx, m, kind) {
  if (!m) throw new UserErr('That user is not in this server.');
  if (m.id === ctx.user.id) throw new UserErr("You can't do that to yourself.");
  if (m.id === client.user.id) throw new UserErr("I won't do that to myself.");
  if (m.id === ctx.guild.ownerId) throw new UserErr("You can't target the server owner.");
  if (ctx.user.id !== OWNER_ID && ctx.user.id !== ctx.guild.ownerId && ctx.member.roles.highest.comparePositionTo(m.roles.highest) <= 0) throw new UserErr('That member has an equal or higher role than you.');
  if (kind === 'kick' && !m.kickable) throw new UserErr('I cannot kick that member (their role is higher than mine).');
  if (kind === 'ban' && !m.bannable) throw new UserErr('I cannot ban that member (their role is higher than mine).');
  if (kind === 'mod' && !m.moderatable) throw new UserErr('I cannot moderate that member (their role is higher than mine).');
}
const getM = (ctx, u) => ctx.guild.members.fetch(u.id).catch(() => null);

def('Moderation', 'kick', 'Kick a member', [o('user', 'user', 'Member to kick', true), o('string', 'reason', 'Reason', false, { rest: true })], async (ctx, a) => {
  const m = await getM(ctx, a.user); hier(ctx, m, 'kick'); const r = reasonOf(a);
  await dmSafe(a.user, emb(`You were kicked from ${ctx.guild.name}`, `Reason: ${r}`, RED));
  await m.kick(aud(ctx, r));
  const e = caseEmbed('Kick', ctx, a.user, r); modLog(ctx.guild, e); return ctx.reply(e);
}, { perm: P.KickMembers });
def('Moderation', 'ban', 'Ban a user', [o('user', 'user', 'User to ban', true), o('string', 'reason', 'Reason', false, { rest: true })], async (ctx, a) => {
  const m = await getM(ctx, a.user); if (m) hier(ctx, m, 'ban'); const r = reasonOf(a);
  await dmSafe(a.user, emb(`You were banned from ${ctx.guild.name}`, `Reason: ${r}`, RED));
  await ctx.guild.members.ban(a.user.id, { reason: aud(ctx, r), deleteMessageSeconds: 0 });
  const e = caseEmbed('Ban', ctx, a.user, r); modLog(ctx.guild, e); return ctx.reply(e);
}, { perm: P.BanMembers });
def('Moderation', 'softban', 'Ban then unban to delete recent messages', [o('user', 'user', 'User', true), o('string', 'reason', 'Reason', false, { rest: true })], async (ctx, a) => {
  const m = await getM(ctx, a.user); hier(ctx, m, 'ban'); const r = reasonOf(a);
  await ctx.guild.members.ban(a.user.id, { reason: aud(ctx, 'Softban — ' + r), deleteMessageSeconds: 604800 });
  await ctx.guild.members.unban(a.user.id, 'Softban').catch(() => {});
  const e = caseEmbed('Softban', ctx, a.user, r); modLog(ctx.guild, e); return ctx.reply(e);
}, { perm: P.BanMembers });
def('Moderation', 'unban', 'Unban a user by ID', [o('user', 'user', 'User (ID) to unban', true), o('string', 'reason', 'Reason', false, { rest: true })], async (ctx, a) => {
  const r = reasonOf(a);
  await ctx.guild.members.unban(a.user.id, aud(ctx, r)).catch(() => { throw new UserErr('That user is not banned.'); });
  const e = caseEmbed('Unban', ctx, a.user, r); modLog(ctx.guild, e); return ctx.reply(e);
}, { perm: P.BanMembers });
def('Moderation', 'timeout', 'Timeout (mute) a member, e.g. 10m, 2h, 1d', [o('user', 'user', 'Member', true), o('string', 'duration', 'Duration (10m, 2h, 1d)', true), o('string', 'reason', 'Reason', false, { rest: true })], async (ctx, a) => {
  const ms = parseDur(a.duration);
  if (!ms || ms > 28 * 864e5) throw new UserErr('Duration must be between 1s and 28d (e.g. `10m`, `2h`, `1d`).');
  const m = await getM(ctx, a.user); hier(ctx, m, 'mod'); const r = reasonOf(a);
  await m.timeout(ms, aud(ctx, r));
  await dmSafe(a.user, emb(`You were timed out in ${ctx.guild.name}`, `Duration: ${fmtDur(ms)}\nReason: ${r}`, RED));
  const e = caseEmbed('Timeout', ctx, a.user, r, { name: 'Duration', value: fmtDur(ms), inline: true }); modLog(ctx.guild, e); return ctx.reply(e);
}, { perm: P.ModerateMembers });
def('Moderation', 'untimeout', 'Remove a timeout', [o('user', 'user', 'Member', true)], async (ctx, a) => {
  const m = await getM(ctx, a.user); hier(ctx, m, 'mod');
  await m.timeout(null, aud(ctx, 'Timeout removed'));
  const e = caseEmbed('Untimeout', ctx, a.user, 'Timeout removed'); modLog(ctx.guild, e); return ctx.reply(e);
}, { perm: P.ModerateMembers });
def('Moderation', 'warn', 'Warn a member', [o('user', 'user', 'Member', true), o('string', 'reason', 'Reason', false, { rest: true })], async (ctx, a) => {
  const m = await getM(ctx, a.user); hier(ctx, m, null); const r = reasonOf(a);
  const w = ctx.g.warns[a.user.id] || (ctx.g.warns[a.user.id] = []);
  w.push({ reason: r, mod: ctx.user.id, at: Date.now() }); save();
  await dmSafe(a.user, emb(`You were warned in ${ctx.guild.name}`, `Reason: ${r}`, YELLOW));
  const e = caseEmbed('Warn', ctx, a.user, r, { name: 'Total warnings', value: String(w.length), inline: true }); modLog(ctx.guild, e); return ctx.reply(e);
}, { perm: P.ModerateMembers });
def('Moderation', 'warnings', 'Show warnings of a member', [o('user', 'user', 'Member', true)], (ctx, a) => {
  const w = ctx.g.warns[a.user.id] || [];
  if (!w.length) return ctx.reply(emb('Warnings', `${a.user} has no warnings.`));
  return ctx.reply(emb(`Warnings — ${a.user.username} (${w.length})`, w.slice(-15).map((x, i) => `**${i + 1}.** ${clip(x.reason, 150)} — <@${x.mod}> ${ts(x.at)}`).join('\n')));
}, { perm: P.ModerateMembers });
def('Moderation', 'clearwarns', 'Clear all warnings of a member', [o('user', 'user', 'Member', true)], (ctx, a) => {
  delete ctx.g.warns[a.user.id]; save();
  return ctx.reply(okE(`Cleared warnings of ${a.user}.`));
}, { perm: P.ModerateMembers });
def('Moderation', 'purge', 'Bulk delete messages', [o('int', 'amount', 'How many (1-100)', true, { min: 1, max: 100 }), o('user', 'user', 'Only messages of this user')], async (ctx, a) => {
  await ctx.defer();
  if (!ctx.isSlash) await ctx.src.delete().catch(() => {});
  let msgs = [...(await ctx.channel.messages.fetch({ limit: 100 })).values()];
  if (a.user) msgs = msgs.filter(m => m.author.id === a.user.id);
  const del = await ctx.channel.bulkDelete(msgs.slice(0, Math.min(100, a.amount)), true);
  const r = await ctx.reply(emb('🧹 Purged', `Deleted **${del.size}** messages (messages older than 14 days cannot be bulk deleted).`, GREEN), true);
  if (!ctx.isSlash && r && r.delete) setTimeout(() => r.delete().catch(() => {}), 4000);
}, { perm: P.ManageMessages });
def('Moderation', 'slowmode', 'Set channel slowmode (seconds, 0 = off)', [o('int', 'seconds', '0-21600', true, { min: 0, max: 21600 }), o('channel', 'channel', 'Channel')], async (ctx, a) => {
  const ch = a.channel || ctx.channel;
  if (!ch.setRateLimitPerUser) throw new UserErr('Pick a text channel.');
  await ch.setRateLimitPerUser(Math.max(0, Math.min(21600, a.seconds)));
  return ctx.reply(okE(`Slowmode in ${ch} is now **${a.seconds}s**.`));
}, { perm: P.ManageChannels });
const lockSet = async (ctx, a, val) => {
  const ch = a.channel || ctx.channel;
  if (!ch.permissionOverwrites) throw new UserErr('Pick a text channel.');
  await ch.permissionOverwrites.edit(ctx.guild.roles.everyone, { SendMessages: val });
  return ctx.reply(okE(`${val === false ? '🔒 Locked' : '🔓 Unlocked'} ${ch}.`));
};
def('Moderation', 'lock', 'Lock a channel for @everyone', [o('channel', 'channel', 'Channel')], (ctx, a) => lockSet(ctx, a, false), { perm: P.ManageChannels });
def('Moderation', 'unlock', 'Unlock a channel', [o('channel', 'channel', 'Channel')], (ctx, a) => lockSet(ctx, a, null), { perm: P.ManageChannels });
function roleCheck(ctx, role) {
  if (role.managed || role.id === ctx.guild.id) throw new UserErr('That role cannot be assigned manually.');
  if (!role.editable) throw new UserErr('That role is higher than (or equal to) my highest role.');
  if (ctx.user.id !== OWNER_ID && ctx.user.id !== ctx.guild.ownerId && role.comparePositionTo(ctx.member.roles.highest) >= 0) throw new UserErr('That role is higher than (or equal to) yours.');
}
def('Moderation', 'addrole', 'Give a role to a member', [o('user', 'user', 'Member', true), o('role', 'role', 'Role', true)], async (ctx, a) => {
  const m = await getM(ctx, a.user); if (!m) throw new UserErr('Member not found.'); roleCheck(ctx, a.role);
  await m.roles.add(a.role, aud(ctx, 'addrole')); return ctx.reply(okE(`Added ${a.role} to ${a.user}.`));
}, { perm: P.ManageRoles });
def('Moderation', 'removerole', 'Remove a role from a member', [o('user', 'user', 'Member', true), o('role', 'role', 'Role', true)], async (ctx, a) => {
  const m = await getM(ctx, a.user); if (!m) throw new UserErr('Member not found.'); roleCheck(ctx, a.role);
  await m.roles.remove(a.role, aud(ctx, 'removerole')); return ctx.reply(okE(`Removed ${a.role} from ${a.user}.`));
}, { perm: P.ManageRoles });
def('Moderation', 'nick', 'Change (or reset) a nickname', [o('user', 'user', 'Member', true), o('string', 'nickname', 'New nickname (empty = reset)', false, { rest: true })], async (ctx, a) => {
  const m = await getM(ctx, a.user); hier(ctx, m, 'mod');
  await m.setNickname(a.nickname ? clip(a.nickname, 32) : null, aud(ctx, 'nick'));
  return ctx.reply(okE(`Nickname of ${a.user} ${a.nickname ? 'set to **' + clip(a.nickname, 32) + '**' : 'reset'}.`));
}, { perm: P.ManageNicknames });
def('Moderation', 'setmodlog', 'Set the moderation log channel', [o('channel', 'channel', 'Log channel', true)], (ctx, a) => {
  ctx.g.modlog = a.channel.id; save(); return ctx.reply(okE(`Mod logs → ${a.channel}`));
}, { perm: P.ManageGuild });
def('Moderation', 'say', 'Make the bot say something', [o('string', 'text', 'Message', true, { rest: true })], async (ctx, a) => {
  if (ctx.isSlash) { await ctx.reply({ content: '✅ Sent.', flags: 64 }); } else await ctx.src.delete().catch(() => {});
  await ctx.channel.send({ content: clip(a.text, 2000), allowedMentions: { parse: [] } });
}, { perm: P.ManageMessages });

// ================================================================ TICKETS
const TKP = [P.ViewChannel, P.SendMessages, P.ReadMessageHistory, P.AttachFiles, P.EmbedLinks];
async function transcript(channel) {
  const out = []; let before;
  for (let i = 0; i < 3; i++) {
    const ms = await channel.messages.fetch({ limit: 100, before }).catch(() => null);
    if (!ms || !ms.size) break;
    out.push(...ms.values()); before = ms.last().id; if (ms.size < 100) break;
  }
  out.reverse();
  return out.map(m => `[${new Date(m.createdTimestamp).toISOString()}] ${m.author.username}: ${m.content}${m.attachments.size ? ' ' + [...m.attachments.values()].map(x => x.url).join(' ') : ''}`).join('\n') || '(empty)';
}
const isTicket = ch => ch && typeof ch.topic === 'string' && ch.topic.startsWith('ticket:');
function canTicket(member, ch) {
  const g = G(ch.guild.id);
  return member.id === ch.topic.slice(7) || member.permissions.has(P.ManageChannels) || (g.tickets.role && member.roles.cache.has(g.tickets.role)) || member.id === OWNER_ID;
}
async function closeTicket(ch, closer) {
  const g = G(ch.guild.id), txt = await transcript(ch);
  const logs = g.tickets.logs && ch.guild.channels.cache.get(g.tickets.logs);
  if (logs) await logs.send({ embeds: [emb('🎫 Ticket closed', `**Channel:** ${ch.name}\n**Opened by:** <@${ch.topic.slice(7)}>\n**Closed by:** ${closer}`)], files: [new AttachmentBuilder(Buffer.from(txt, 'utf8'), { name: `${ch.name}.txt` })] }).catch(() => {});
  setTimeout(() => ch.delete('Ticket closed').catch(() => {}), 5000);
}
async function ticketOpen(i) {
  const g = G(i.guild.id), t = g.tickets;
  if (!t.category || !i.guild.channels.cache.get(t.category)) return i.reply({ content: '❌ Ticket system is not configured. Ask an admin to run `ticketsetup`.', flags: 64 });
  const ex = i.guild.channels.cache.find(c => c.topic === `ticket:${i.user.id}`);
  if (ex) return i.reply({ content: `❌ You already have an open ticket: ${ex}`, flags: 64 });
  await i.deferReply({ flags: 64 });
  t.n++; save();
  const ow = [
    { id: i.guild.id, deny: [P.ViewChannel] },
    { id: i.user.id, allow: TKP },
    { id: client.user.id, allow: [...TKP, P.ManageChannels] },
  ];
  if (t.role && i.guild.roles.cache.get(t.role)) ow.push({ id: t.role, allow: TKP });
  const ch = await i.guild.channels.create({ name: `ticket-${String(t.n).padStart(4, '0')}`, type: ChannelType.GuildText, parent: t.category, topic: `ticket:${i.user.id}`, permissionOverwrites: ow }).catch(e => { elog('[ticket]', e.message); return null; });
  if (!ch) return i.editReply('❌ I could not create the ticket channel (check my **Manage Channels** permission and the category limit).');
  const row = new ActionRowBuilder().addComponents(new ButtonBuilder().setCustomId('tk_close').setLabel('Close Ticket').setEmoji('🔒').setStyle(ButtonStyle.Danger));
  await ch.send({ content: `${i.user}${t.role ? ` <@&${t.role}>` : ''}`, embeds: [emb('🎫 Support Ticket', `Hello ${i.user}! Describe your problem and our team will help you soon.\nPress the button below to close this ticket.`)], components: [row], allowedMentions: { parse: ['users', 'roles'] } });
  return i.editReply(`✅ Ticket created: ${ch}`);
}
async function ticketCloseBtn(i) {
  if (!isTicket(i.channel)) return i.reply({ content: '❌ This is not a ticket channel.', flags: 64 });
  const m = i.member && i.member.permissions ? i.member : await i.guild.members.fetch(i.user.id);
  if (!canTicket(m, i.channel)) return i.reply({ content: '❌ You cannot close this ticket.', flags: 64 });
  await i.reply('🔒 Closing this ticket in **5 seconds**…');
  return closeTicket(i.channel, i.user);
}
async function verifyBtn(i) {
  const roleId = G(i.guild.id).sec.verifyRole, role = roleId && i.guild.roles.cache.get(roleId);
  if (!role) return i.reply({ content: '❌ Verification is not configured.', flags: 64 });
  const m = await i.guild.members.fetch(i.user.id);
  if (m.roles.cache.has(role.id)) return i.reply({ content: '✅ You are already verified.', flags: 64 });
  await m.roles.add(role, 'Verified').catch(() => { throw new UserErr('I cannot give that role (my role must be above it).'); });
  return i.reply({ content: '✅ You are verified. Welcome!', flags: 64 });
}
def('Tickets', 'ticketsetup', 'Create the ticket panel', [o('channel', 'channel', 'Channel for the panel', true), o('channel', 'category', 'Category for tickets', true), o('role', 'role', 'Support role'), o('channel', 'logs', 'Transcript/log channel')], async (ctx, a) => {
  if (a.category.type !== ChannelType.GuildCategory) throw new UserErr('**category** must be a channel *category*.');
  if (!a.channel.send) throw new UserErr('**channel** must be a text channel.');
  const t = ctx.g.tickets; t.category = a.category.id; t.role = a.role ? a.role.id : null; t.logs = a.logs ? a.logs.id : null; save();
  const row = new ActionRowBuilder().addComponents(new ButtonBuilder().setCustomId('tk_open').setLabel('Create Ticket').setEmoji('🎫').setStyle(ButtonStyle.Primary));
  await a.channel.send({ embeds: [emb('🎫 Support', 'Need help? Press the button below to open a private ticket with our staff.')], components: [row] });
  return ctx.reply(okE(`Ticket panel sent to ${a.channel}.`));
}, { perm: P.ManageGuild });
def('Tickets', 'ticketclose', 'Close the current ticket', [], async ctx => {
  if (!isTicket(ctx.channel)) throw new UserErr('This is not a ticket channel.');
  if (!canTicket(ctx.member, ctx.channel)) throw new UserErr('You cannot close this ticket.');
  await ctx.reply('🔒 Closing this ticket in **5 seconds**…');
  return closeTicket(ctx.channel, ctx.user);
});
def('Tickets', 'ticketadd', 'Add a user to this ticket', [o('user', 'user', 'User', true)], async (ctx, a) => {
  if (!isTicket(ctx.channel)) throw new UserErr('This is not a ticket channel.');
  if (!canTicket(ctx.member, ctx.channel)) throw new UserErr('You cannot manage this ticket.');
  await ctx.channel.permissionOverwrites.edit(a.user.id, { ViewChannel: true, SendMessages: true, ReadMessageHistory: true });
  return ctx.reply(okE(`Added ${a.user} to the ticket.`));
});
def('Tickets', 'ticketremove', 'Remove a user from this ticket', [o('user', 'user', 'User', true)], async (ctx, a) => {
  if (!isTicket(ctx.channel)) throw new UserErr('This is not a ticket channel.');
  if (!canTicket(ctx.member, ctx.channel)) throw new UserErr('You cannot manage this ticket.');
  if (a.user.id === ctx.channel.topic.slice(7)) throw new UserErr('You cannot remove the ticket owner.');
  await ctx.channel.permissionOverwrites.delete(a.user.id);
  return ctx.reply(okE(`Removed ${a.user} from the ticket.`));
});

// ================================================================ WELCOME / LEAVE
const tpl = (t, m) => t.replace(/\{user\}/gi, `<@${m.id}>`).replace(/\{username\}/gi, m.user.username).replace(/\{server\}/gi, m.guild.name).replace(/\{count\}/gi, m.guild.memberCount);
async function sendWelcome(member, kind) {
  const g = G(member.guild.id), c = g[kind];
  if (!c.on || !c.channel) return;
  const ch = member.guild.channels.cache.get(c.channel);
  if (!ch || !ch.send) return;
  const e = emb(kind === 'welcome' ? '👋 Welcome!' : '😢 Goodbye', tpl(c.message, member), kind === 'welcome' ? GREEN : RED).setThumbnail(member.user.displayAvatarURL({ size: 256 }));
  ch.send({ content: kind === 'welcome' ? `<@${member.id}>` : undefined, embeds: [e], allowedMentions: { users: [member.id] } }).catch(() => {});
}
const wcmd = (kind, label) => {
  def('Welcome', 'set' + kind, `Set the ${label} channel (and optional message)`, [o('channel', 'channel', 'Channel', true), o('string', 'message', 'Message: {user} {username} {server} {count}', false, { rest: true })], (ctx, a) => {
    const c = ctx.g[kind]; c.channel = a.channel.id; c.on = true; if (a.message) c.message = clip(a.message, 1500); save();
    return ctx.reply(okE(`${label} messages → ${a.channel}\n\`${c.message}\``));
  }, { perm: P.ManageGuild });
  def('Welcome', kind + 'message', `Change the ${label} message`, [o('string', 'message', 'Placeholders: {user} {username} {server} {count}', true, { rest: true })], (ctx, a) => {
    ctx.g[kind].message = clip(a.message, 1500); save(); return ctx.reply(okE(`New ${label} message:\n${ctx.g[kind].message}`));
  }, { perm: P.ManageGuild });
  def('Welcome', 'disable' + kind, `Turn ${label} messages off`, [], ctx => { ctx.g[kind].on = false; save(); return ctx.reply(okE(`${label} messages disabled.`)); }, { perm: P.ManageGuild });
};
wcmd('welcome', 'welcome'); wcmd('leave', 'leave');
def('Welcome', 'autorole', 'Set (or clear) the role given to new members', [o('role', 'role', 'Role (omit to clear)')], (ctx, a) => {
  if (!a.role) { ctx.g.autorole = null; save(); return ctx.reply(okE('Autorole cleared.')); }
  roleCheck(ctx, a.role); ctx.g.autorole = a.role.id; save(); return ctx.reply(okE(`New members will get ${a.role}.`));
}, { perm: P.ManageRoles });
def('Welcome', 'welcometest', 'Preview the welcome & leave messages', [], async ctx => {
  const c = ctx.g;
  if (!c.welcome.channel) throw new UserErr('Set it up first with `setwelcome`.');
  const was = [c.welcome.on, c.leave.on]; c.welcome.on = true; c.leave.on = !!c.leave.channel;
  await sendWelcome(ctx.member, 'welcome'); await sendWelcome(ctx.member, 'leave');
  [c.welcome.on, c.leave.on] = was;
  return ctx.reply(okE('Test messages sent.'));
}, { perm: P.ManageGuild });

// ================================================================ ECONOMY
const amt = (s, max) => { s = String(s).toLowerCase().replace(/,/g, ''); if (s === 'all' || s === 'max') return max; if (s === 'half') return Math.floor(max / 2); return /^\d+$/.test(s) ? parseInt(s, 10) : NaN; };
function needAmt(s, max) {
  const n = amt(s, max);
  if (!Number.isFinite(n) || n <= 0) throw new UserErr('Enter a valid amount (a number, `half` or `all`).');
  if (n > max) throw new UserErr(`You only have **${fmt(max)}** ${CUR}.`);
  return n;
}
const cooldown = (last, ms) => { if (Date.now() - last < ms) throw new UserErr(`Try again ${ts(last + ms)}.`); };
def('Economy', 'balance', 'Check your balance', [o('user', 'user', 'User')], (ctx, a) => {
  const u = a.user || ctx.user, d = U(ctx.guild.id, u.id);
  return ctx.reply(emb(`${u.username}'s balance`).addFields({ name: 'Wallet', value: `${fmt(d.w)} ${CUR}`, inline: true }, { name: 'Bank', value: `${fmt(d.b)} ${CUR}`, inline: true }, { name: 'Net worth', value: `${fmt(d.w + d.b)} ${CUR}`, inline: true }));
});
def('Economy', 'daily', 'Claim your daily reward', [], ctx => {
  const d = U(ctx.guild.id, ctx.user.id); cooldown(d.daily, 864e5);
  const r = rnd(500, 1000); d.w += r; d.daily = Date.now(); save();
  return ctx.reply(emb('🎁 Daily reward', `You received **${fmt(r)}** ${CUR}!`, GREEN));
});
def('Economy', 'work', 'Work to earn coins (1h cooldown)', [], ctx => {
  const d = U(ctx.guild.id, ctx.user.id); cooldown(d.work, 36e5);
  const r = rnd(100, 400); d.w += r; d.work = Date.now(); save();
  return ctx.reply(emb('💼 Work', `You worked as a **${pick(['developer', 'chef', 'driver', 'builder', 'streamer', 'sysadmin', 'designer'])}** and earned **${fmt(r)}** ${CUR}.`, GREEN));
});
def('Economy', 'deposit', 'Deposit coins to your bank', [o('string', 'amount', 'Amount, half or all', true)], (ctx, a) => {
  const d = U(ctx.guild.id, ctx.user.id), n = needAmt(a.amount, d.w); d.w -= n; d.b += n; save();
  return ctx.reply(okE(`Deposited **${fmt(n)}** ${CUR}.`));
});
def('Economy', 'withdraw', 'Withdraw coins from your bank', [o('string', 'amount', 'Amount, half or all', true)], (ctx, a) => {
  const d = U(ctx.guild.id, ctx.user.id), n = needAmt(a.amount, d.b); d.b -= n; d.w += n; save();
  return ctx.reply(okE(`Withdrew **${fmt(n)}** ${CUR}.`));
});
def('Economy', 'pay', 'Send coins to someone', [o('user', 'user', 'Receiver', true), o('string', 'amount', 'Amount, half or all', true)], (ctx, a) => {
  if (a.user.bot || a.user.id === ctx.user.id) throw new UserErr('Pick another (real) user.');
  const d = U(ctx.guild.id, ctx.user.id), n = needAmt(a.amount, d.w);
  d.w -= n; U(ctx.guild.id, a.user.id).w += n; save();
  return ctx.reply(okE(`Sent **${fmt(n)}** ${CUR} to ${a.user}.`));
});
def('Economy', 'rob', 'Try to rob someone (1h cooldown)', [o('user', 'user', 'Victim', true)], ctx => {
  const a = ctx.args;
  if (a.user.bot || a.user.id === ctx.user.id) throw new UserErr('Pick another (real) user.');
  const me = U(ctx.guild.id, ctx.user.id), v = U(ctx.guild.id, a.user.id); cooldown(me.rob, 36e5);
  if (v.w < 100) throw new UserErr('That user has less than 100 coins in their wallet.');
  me.rob = Date.now();
  if (Math.random() < 0.45) { const s = Math.max(1, Math.floor(v.w * rnd(10, 35) / 100)); v.w -= s; me.w += s; save(); return ctx.reply(emb('🦹 Robbery succeeded', `You stole **${fmt(s)}** ${CUR} from ${a.user}!`, GREEN)); }
  const f = Math.min(me.w, rnd(50, 200)); me.w -= f; v.w += f; save();
  return ctx.reply(emb('🚔 Robbery failed', `You were caught and paid **${fmt(f)}** ${CUR} to ${a.user}.`, RED));
});
def('Economy', 'leaderboard', 'Richest members', [], async ctx => {
  const pre = ctx.guild.id + ':';
  const top = Object.entries(db.users).filter(([k]) => k.startsWith(pre)).map(([k, v]) => [k.slice(pre.length), v.w + v.b]).filter(x => x[1] > 0).sort((x, y) => y[1] - x[1]).slice(0, 10);
  if (!top.length) return ctx.reply(emb('🏆 Leaderboard', 'Nobody has any coins yet. Try `daily`!'));
  const medals = ['🥇', '🥈', '🥉'];
  return ctx.reply(emb('🏆 Leaderboard', top.map(([id, n], i) => `${medals[i] || `**${i + 1}.**`} <@${id}> — ${fmt(n)} ${CUR}`).join('\n')));
});
def('Economy', 'shop', 'View the server shop', [], ctx => {
  const s = ctx.g.shop;
  if (!s.length) return ctx.reply(emb('🛒 Shop', 'The shop is empty. Admins can add items with `additem`.'));
  return ctx.reply(emb('🛒 Shop', s.map((x, i) => `**${i + 1}. ${x.name}** — ${fmt(x.price)} ${CUR}${x.role ? ` (gives <@&${x.role}>)` : ''}\n${x.desc || ''}`).join('\n\n')));
});
const findItem = (shop, q) => shop[parseInt(q, 10) - 1] || shop.find(x => x.name.toLowerCase() === String(q).toLowerCase());
def('Economy', 'buy', 'Buy an item from the shop', [o('string', 'item', 'Item name or number', true)], async (ctx, a) => {
  const it = findItem(ctx.g.shop, a.item); if (!it) throw new UserErr('Item not found. See `shop`.');
  const d = U(ctx.guild.id, ctx.user.id); if (d.w < it.price) throw new UserErr(`You need **${fmt(it.price)}** ${CUR} in your wallet.`);
  if (it.role) { const r = ctx.guild.roles.cache.get(it.role); if (r) { if (!r.editable) throw new UserErr('I cannot give that role (it is above mine).'); await ctx.member.roles.add(r); } }
  d.w -= it.price; d.inv[it.name] = (d.inv[it.name] || 0) + 1; save();
  return ctx.reply(okE(`You bought **${it.name}** for **${fmt(it.price)}** ${CUR}.`));
});
def('Economy', 'inventory', 'See your items', [o('user', 'user', 'User')], (ctx, a) => {
  const u = a.user || ctx.user, inv = Object.entries(U(ctx.guild.id, u.id).inv);
  return ctx.reply(emb(`${u.username}'s inventory`, inv.length ? inv.map(([k, v]) => `**${k}** ×${v}`).join('\n') : 'Empty.'));
});
def('Economy', 'additem', 'Add a shop item', [o('string', 'name', 'Item name (one word)', true), o('int', 'price', 'Price', true, { min: 1 }), o('role', 'role', 'Role given on purchase'), o('string', 'description', 'Description', false, { rest: true })], (ctx, a) => {
  if (ctx.g.shop.length >= 25) throw new UserErr('Shop is full (25 items).');
  if (a.role) roleCheck(ctx, a.role);
  ctx.g.shop = ctx.g.shop.filter(x => x.name.toLowerCase() !== a.name.toLowerCase());
  ctx.g.shop.push({ name: clip(a.name, 40), price: Math.max(1, a.price), role: a.role ? a.role.id : null, desc: clip(a.description || '', 200) }); save();
  return ctx.reply(okE(`Added **${a.name}** for ${fmt(a.price)} ${CUR}.`));
}, { perm: P.ManageGuild });
def('Economy', 'removeitem', 'Remove a shop item', [o('string', 'item', 'Item name or number', true)], (ctx, a) => {
  const it = findItem(ctx.g.shop, a.item); if (!it) throw new UserErr('Item not found.');
  ctx.g.shop = ctx.g.shop.filter(x => x !== it); save(); return ctx.reply(okE(`Removed **${it.name}**.`));
}, { perm: P.ManageGuild });
def('Economy', 'addmoney', 'Give coins to a user (admin)', [o('user', 'user', 'User', true), o('int', 'amount', 'Amount', true, { min: 1 })], (ctx, a) => {
  U(ctx.guild.id, a.user.id).w += a.amount; save(); return ctx.reply(okE(`Gave **${fmt(a.amount)}** ${CUR} to ${a.user}.`));
}, { perm: P.ManageGuild });
def('Economy', 'removemoney', 'Take coins from a user (admin)', [o('user', 'user', 'User', true), o('int', 'amount', 'Amount', true, { min: 1 })], (ctx, a) => {
  const d = U(ctx.guild.id, a.user.id); d.w = Math.max(0, d.w - a.amount); save(); return ctx.reply(okE(`Took **${fmt(a.amount)}** ${CUR} from ${a.user}.`));
}, { perm: P.ManageGuild });

// ================================================================ SECURITY
function slog(guild, text) {
  const g = G(guild.id), id = g.sec.log || g.modlog, ch = id && guild.channels.cache.get(id);
  if (ch && ch.send) ch.send({ embeds: [emb('🔒 Security', text, RED)] }).catch(() => {});
}
const secPerm = P.ManageGuild;
const FEATURES = { antilink: 'Delete links', antiinvite: 'Delete Discord invites', antispam: 'Stop message spam (timeout)', antimention: 'Stop mass mentions (5+)', antibadword: 'Delete bad words', antiraid: 'Detect join raids & enable raid mode', antinuke: 'Ban people who mass delete channels/roles/members' };
for (const k of Object.keys(FEATURES)) {
  def('Security', k, FEATURES[k] + ' (on/off)', [o('bool', 'state', 'on or off', true)], (ctx, a) => {
    ctx.g.sec[k] = !!a.state; save(); return ctx.reply(okE(`**${k}** is now **${a.state ? 'ON' : 'OFF'}**.`));
  }, { perm: k === 'antinuke' ? P.Administrator : secPerm });
}
def('Security', 'security', 'Show security settings', [], ctx => {
  const s = ctx.g.sec;
  return ctx.reply(emb('🔒 Security status', [...Object.keys(FEATURES).map(k => `${s[k] ? '🟢' : '🔴'} **${k}** — ${FEATURES[k]}`), `${s.raidmode ? '🟢' : '🔴'} **raidmode** — kick every new member`, `🕒 **minage** — ${s.minage ? s.minage + ' days' : 'off'}`, `🚫 **badwords** — ${s.badwords.length}`, `✅ **whitelist** — ${s.whitelist.length}`].join('\n')));
}, { perm: secPerm });
def('Security', 'badword', 'Manage the bad-word list', [o('string', 'action', 'add / remove / list', true, { choices: ['add', 'remove', 'list'] }), o('string', 'word', 'Word', false, { rest: true })], (ctx, a) => {
  const s = ctx.g.sec;
  if (a.action === 'list') return ctx.reply({ content: s.badwords.length ? `🚫 ${s.badwords.map(w => `||${w}||`).join(', ')}` : 'No bad words set.', flags: ctx.isSlash ? 64 : undefined });
  if (!a.word) throw new UserErr('Give a word.');
  const w = a.word.toLowerCase().trim();
  if (a.action === 'add') { if (!s.badwords.includes(w)) s.badwords.push(w); } else s.badwords = s.badwords.filter(x => x !== w);
  save(); return ctx.reply(okE(`Bad word **${a.action === 'add' ? 'added' : 'removed'}**. (${s.badwords.length} total)`));
}, { perm: secPerm });
def('Security', 'minage', 'Kick accounts younger than N days (0 = off)', [o('int', 'days', 'Days', true, { min: 0, max: 365 })], (ctx, a) => {
  ctx.g.sec.minage = a.days; save(); return ctx.reply(okE(a.days ? `Accounts younger than **${a.days} days** will be kicked.` : 'Minimum account age disabled.'));
}, { perm: secPerm });
def('Security', 'raidmode', 'Kick every new member while on', [o('bool', 'state', 'on or off', true)], (ctx, a) => {
  ctx.g.sec.raidmode = !!a.state; save(); return ctx.reply(okE(`Raid mode is **${a.state ? 'ON' : 'OFF'}**.`));
}, { perm: secPerm });
def('Security', 'serverlock', 'Lock or unlock ALL text channels', [o('bool', 'state', 'on = lock, off = unlock', true)], async (ctx, a) => {
  await ctx.defer(); let n = 0;
  for (const ch of ctx.guild.channels.cache.values()) {
    if (ch.type !== ChannelType.GuildText) continue;
    if (await ch.permissionOverwrites.edit(ctx.guild.roles.everyone, { SendMessages: a.state ? false : null }).then(() => true).catch(() => false)) n++;
  }
  slog(ctx.guild, `${ctx.user} ${a.state ? 'locked' : 'unlocked'} the whole server.`);
  return ctx.reply(okE(`${a.state ? '🔒 Locked' : '🔓 Unlocked'} **${n}** channels.`));
}, { perm: P.Administrator });
def('Security', 'securitylog', 'Set the security log channel', [o('channel', 'channel', 'Channel', true)], (ctx, a) => {
  ctx.g.sec.log = a.channel.id; save(); return ctx.reply(okE(`Security logs → ${a.channel}`));
}, { perm: secPerm });
def('Security', 'whitelist', 'Whitelist users from security (add/remove/list)', [o('string', 'action', 'add / remove / list', true, { choices: ['add', 'remove', 'list'] }), o('user', 'user', 'User')], (ctx, a) => {
  const s = ctx.g.sec;
  if (a.action === 'list') return ctx.reply(emb('✅ Whitelist', s.whitelist.map(i => `<@${i}>`).join('\n') || 'Empty.'));
  if (!a.user) throw new UserErr('Pick a user.');
  s.whitelist = s.whitelist.filter(i => i !== a.user.id); if (a.action === 'add') s.whitelist.push(a.user.id);
  save(); return ctx.reply(okE(`${a.user} ${a.action === 'add' ? 'added to' : 'removed from'} the whitelist.`));
}, { perm: P.Administrator });
def('Security', 'verifysetup', 'Create a verification panel (button gives a role)', [o('channel', 'channel', 'Channel', true), o('role', 'role', 'Role given after verify', true)], async (ctx, a) => {
  roleCheck(ctx, a.role);
  ctx.g.sec.verifyRole = a.role.id; save();
  const row = new ActionRowBuilder().addComponents(new ButtonBuilder().setCustomId('vf').setLabel('Verify').setEmoji('✅').setStyle(ButtonStyle.Success));
  await a.channel.send({ embeds: [emb('✅ Verification', 'Press the button below to verify yourself and unlock the server.')], components: [row] });
  return ctx.reply(okE(`Verification panel sent to ${a.channel}.`));
}, { perm: secPerm });

const spam = new Map();
async function automod(m) {
  const s = G(m.guild.id).sec;
  if (!(s.antilink || s.antiinvite || s.antispam || s.antimention || s.antibadword)) return false;
  if (m.author.id === OWNER_ID || m.author.id === m.guild.ownerId || s.whitelist.includes(m.author.id)) return false;
  if (m.member && m.member.permissions.has(P.ManageMessages)) return false;
  const c = m.content || ''; let why = null, tmo = 0;
  if (s.antiinvite && /(discord\.gg|discord(app)?\.com\/invite)\/\S+/i.test(c)) why = 'Invite links are not allowed';
  else if (s.antilink && /(https?:\/\/|www\.)\S+/i.test(c)) why = 'Links are not allowed';
  else if (s.antibadword && s.badwords.length) {
    const low = c.toLowerCase(), toks = low.split(/[^\p{L}\p{N}]+/u);
    if (s.badwords.some(w => (w.includes(' ') ? low.includes(w) : toks.includes(w)))) why = 'Watch your language';
  }
  if (!why && s.antimention && m.mentions.users.size + m.mentions.roles.size >= 5) { why = 'Mass mentions are not allowed'; tmo = 600000; }
  if (!why && s.antispam) {
    const k = m.guild.id + ':' + m.author.id, now = Date.now(), arr = (spam.get(k) || []).filter(t => now - t < 5000); arr.push(now); spam.set(k, arr);
    if (arr.length >= 6) { why = 'Stop spamming'; tmo = 300000; spam.delete(k); }
  }
  if (!why) return false;
  m.delete().catch(() => {});
  m.channel.send(`${m.author}, ${why}.`).then(w => setTimeout(() => w.delete().catch(() => {}), 5000)).catch(() => {});
  if (tmo && m.member && m.member.moderatable) m.member.timeout(tmo, 'AutoMod: ' + why).catch(() => {});
  slog(m.guild, `AutoMod: **${why}** — ${m.author} in ${m.channel}${tmo ? ` (timeout ${fmtDur(tmo)})` : ''}\n\`${clip(c.replace(/`/g, "'"), 200)}\``);
  return true;
}
const joins = new Map();
async function onJoin(member) {
  const g = G(member.guild.id), s = g.sec;
  if (!member.user.bot && !s.whitelist.includes(member.id)) {
    if (s.minage > 0 && Date.now() - member.user.createdTimestamp < s.minage * 864e5) {
      await dmSafe(member.user, emb(`Kicked from ${member.guild.name}`, `Your account is too new (minimum ${s.minage} days).`, RED));
      await member.kick('Account too new').catch(() => {}); slog(member.guild, `Kicked ${member} — account younger than ${s.minage} days.`); return;
    }
    if (s.raidmode) {
      await dmSafe(member.user, emb(`Kicked from ${member.guild.name}`, 'The server is in raid protection mode. Try again later.', RED));
      await member.kick('Raid mode').catch(() => {}); slog(member.guild, `Raid mode: kicked ${member}.`); return;
    }
    if (s.antiraid) {
      const now = Date.now(), arr = (joins.get(member.guild.id) || []).filter(t => now - t < 10000); arr.push(now); joins.set(member.guild.id, arr);
      if (arr.length >= 7) {
        s.raidmode = true; save(); joins.delete(member.guild.id);
        slog(member.guild, '🚨 **Raid detected** — raid mode is now ON for 10 minutes.');
        setTimeout(() => { s.raidmode = false; save(); slog(member.guild, 'Raid mode turned OFF automatically.'); }, 600000);
      }
    }
  }
  if (g.autorole) { const r = member.guild.roles.cache.get(g.autorole); if (r) member.roles.add(r, 'Autorole').catch(() => {}); }
  sendWelcome(member, 'welcome');
}
const nuke = new Map();
async function nukeGuard(guild, type, targetId) {
  if (!G(guild.id).sec.antinuke) return;
  await sleep(1200);
  const logs = await guild.fetchAuditLogs({ type, limit: 5 }).catch(() => null);
  if (!logs) return;
  const en = logs.entries.find(e => (!targetId || e.targetId === targetId) && Date.now() - e.createdTimestamp < 10000);
  if (!en || !en.executor) return;
  const ex = en.executor, s = G(guild.id).sec;
  if (ex.id === client.user.id || ex.id === guild.ownerId || ex.id === OWNER_ID || s.whitelist.includes(ex.id)) return;
  const k = guild.id + ':' + ex.id, now = Date.now(), arr = (nuke.get(k) || []).filter(t => now - t < 15000); arr.push(now); nuke.set(k, arr);
  if (arr.length < 3) return;
  nuke.delete(k);
  const mem = await guild.members.fetch(ex.id).catch(() => null); let act = 'no action possible (my role is too low)';
  if (mem && mem.bannable) await mem.ban({ reason: 'AntiNuke: mass destructive actions' }).then(() => { act = 'banned'; }).catch(() => {});
  else if (mem && mem.manageable) await mem.roles.set([], 'AntiNuke').then(() => { act = 'all roles removed'; }).catch(() => {});
  slog(guild, `🚨 **AntiNuke** — ${ex} did ${arr.length} destructive actions in 15s → **${act}**.`);
}

// ================================================================ GAMES
const bet = (ctx, s) => { const d = U(ctx.guild.id, ctx.user.id); return { d, n: needAmt(s, d.w) }; };
def('Games', '8ball', 'Ask the magic 8-ball', [o('string', 'question', 'Your question', true, { rest: true })], (ctx, a) =>
  ctx.reply(emb('🎱 8-Ball', `**Q:** ${clip(a.question, 300)}\n**A:** ${pick(['Yes!', 'No.', 'Definitely.', 'Absolutely not.', 'Maybe…', 'Ask again later.', 'Very likely.', 'Don\'t count on it.', 'Without a doubt.', 'Signs point to yes.', 'My sources say no.', 'Cannot predict now.'])}`)));
def('Games', 'coinflip', 'Flip a coin (optionally bet coins)', [o('string', 'side', 'heads or tails', false, { choices: ['heads', 'tails'] }), o('string', 'bet', 'Bet amount, half or all')], (ctx, a) => {
  const res = pick(['heads', 'tails']);
  if (a.bet) {
    if (!a.side) throw new UserErr('Choose `heads` or `tails` to bet.');
    const { d, n } = bet(ctx, a.bet), won = res === a.side;
    d.w += won ? n : -n; save();
    return ctx.reply(emb('🪙 Coin flip', `It's **${res}**! You ${won ? `won **${fmt(n)}**` : `lost **${fmt(n)}**`} ${CUR}.`, won ? GREEN : RED));
  }
  return ctx.reply(emb('🪙 Coin flip', `It's **${res}**!`));
});
def('Games', 'dice', 'Roll a dice', [o('int', 'sides', 'Sides (default 6)', false, { min: 2, max: 1000 })], (ctx, a) => {
  const s = Math.max(2, Math.min(1000, a.sides || 6)); return ctx.reply(emb('🎲 Dice', `You rolled **${rnd(1, s)}** (d${s}).`));
});
def('Games', 'rps', 'Rock paper scissors', [o('string', 'choice', 'rock / paper / scissors', true, { choices: ['rock', 'paper', 'scissors'] })], (ctx, a) => {
  const b = pick(['rock', 'paper', 'scissors']), w = { rock: 'scissors', paper: 'rock', scissors: 'paper' };
  const r = a.choice === b ? 'It\'s a **tie**!' : w[a.choice] === b ? 'You **win**! 🎉' : 'I **win**! 😎';
  return ctx.reply(emb('✊✋✌️ RPS', `You: **${a.choice}**\nMe: **${b}**\n\n${r}`));
});
def('Games', 'slots', 'Play the slot machine', [o('string', 'bet', 'Bet amount, half or all', true)], (ctx, a) => {
  const { d, n } = bet(ctx, a.bet), sy = ['🍒', '🍋', '🍇', '🔔', '💎', '7️⃣'], r = [pick(sy), pick(sy), pick(sy)];
  const same = new Set(r).size; let delta = -n, msg = 'You lost';
  if (same === 1) { delta = n * 5; msg = 'JACKPOT! You won'; } else if (same === 2) { delta = n; msg = 'Two of a kind! You won'; }
  d.w += delta; save();
  return ctx.reply(emb('🎰 Slots', `**[ ${r.join(' | ')} ]**\n\n${msg} **${fmt(Math.abs(delta))}** ${CUR}`, delta > 0 ? GREEN : RED));
});
def('Games', 'trivia', 'Answer a trivia question (win 100 coins)', [], async ctx => {
  await ctx.defer();
  const j = await fetch('https://opentdb.com/api.php?amount=1&type=multiple&encode=url3986').then(r => r.json()).catch(() => null);
  const q = j && j.results && j.results[0]; if (!q) throw new UserErr('Trivia service is unavailable right now. Try again later.');
  const dec = decodeURIComponent, correct = dec(q.correct_answer), ans = [correct, ...q.incorrect_answers.map(dec)].sort(() => Math.random() - 0.5);
  const row = new ActionRowBuilder().addComponents(ans.map((t, i) => new ButtonBuilder().setCustomId('tv' + i).setLabel(clip(t, 80)).setStyle(ButtonStyle.Secondary)));
  const msg = await ctx.reply({ embeds: [emb('🧠 Trivia', `**${dec(q.question)}**\n\nCategory: ${dec(q.category)} • Difficulty: ${dec(q.difficulty)}\nYou have 20 seconds!`)], components: [row] }, true);
  const col = msg.createMessageComponentCollector({ time: 20000, max: 1, filter: i => i.user.id === ctx.user.id });
  col.on('collect', async i => {
    const win = ans[+i.customId.slice(2)] === correct; if (win) { U(ctx.guild.id, ctx.user.id).w += 100; save(); }
    await i.update({ embeds: [emb(win ? '✅ Correct!' : '❌ Wrong!', `The answer was **${correct}**.${win ? `\nYou earned **100** ${CUR}!` : ''}`, win ? GREEN : RED)], components: [] }).catch(() => {});
  });
  col.on('end', (c, r) => { if (r === 'time') msg.edit({ embeds: [emb('⏰ Time is up', `The answer was **${correct}**.`, RED)], components: [] }).catch(() => {}); });
});
def('Games', 'tictactoe', 'Play Tic-Tac-Toe with someone', [o('user', 'opponent', 'Opponent', true)], async (ctx, a) => {
  const p1 = ctx.user, p2 = a.opponent;
  if (p2.bot || p2.id === p1.id) throw new UserErr('Pick another (real) user.');
  const b = Array(9).fill(null); let turn = p1;
  const lines = [[0, 1, 2], [3, 4, 5], [6, 7, 8], [0, 3, 6], [1, 4, 7], [2, 5, 8], [0, 4, 8], [2, 4, 6]];
  const render = dis => [0, 1, 2].map(r => new ActionRowBuilder().addComponents([0, 1, 2].map(c => {
    const i = r * 3 + c;
    return new ButtonBuilder().setCustomId('ttt' + i).setLabel(b[i] || '\u200b').setStyle(b[i] === 'X' ? ButtonStyle.Danger : b[i] === 'O' ? ButtonStyle.Primary : ButtonStyle.Secondary).setDisabled(dis || !!b[i]);
  })));
  const head = t => `❌ ${p1} vs ⭕ ${p2}\n${t}`;
  const msg = await ctx.reply({ content: head(`**${turn}**'s turn`), components: render(false), allowedMentions: { users: [p1.id, p2.id] } }, true);
  const col = msg.createMessageComponentCollector({ time: 300000, filter: i => i.user.id === p1.id || i.user.id === p2.id });
  col.on('collect', async i => {
    if (i.user.id !== turn.id) return i.reply({ content: 'It is not your turn.', flags: 64 });
    b[+i.customId.slice(3)] = turn.id === p1.id ? 'X' : 'O';
    const win = lines.some(l => l.every(x => b[x] === b[l[0]] && b[l[0]]));
    if (win || b.every(Boolean)) { col.stop('done'); return i.update({ content: head(win ? `🏆 **${turn}** wins!` : '🤝 It\'s a draw!'), components: render(true), allowedMentions: { parse: [] } }); }
    turn = turn.id === p1.id ? p2 : p1;
    return i.update({ content: head(`**${turn}**'s turn`), components: render(false), allowedMentions: { users: [turn.id] } });
  });
  col.on('end', (c, r) => { if (r === 'time') msg.edit({ content: head('⏰ Game expired.'), components: render(true), allowedMentions: { parse: [] } }).catch(() => {}); });
});
def('Games', 'guess', 'Guess the number from 1 to 100', [], async ctx => {
  const n = rnd(1, 100); let tries = 7;
  await ctx.reply(emb('🔢 Guess the number', `I'm thinking of a number between **1 and 100**.\nType your guesses in chat — you have **${tries}** tries and 60 seconds.`));
  const col = ctx.channel.createMessageCollector({ filter: m => m.author.id === ctx.user.id && /^\d+$/.test(m.content.trim()), time: 60000 });
  col.on('collect', m => {
    const g = +m.content; tries--;
    if (g === n) { col.stop('won'); return m.reply(`🎉 Correct! It was **${n}**.`).catch(() => {}); }
    if (tries <= 0) { col.stop('lost'); return m.reply(`💀 Out of tries! It was **${n}**.`).catch(() => {}); }
    return m.reply(`${g < n ? '⬆️ Higher' : '⬇️ Lower'} — **${tries}** tries left.`).catch(() => {});
  });
  col.on('end', (c, r) => { if (r === 'time') ctx.channel.send(`⏰ Time's up! It was **${n}**.`).catch(() => {}); });
});
const hash = s => [...String(s)].reduce((h, c) => (h * 31 + c.charCodeAt(0)) >>> 0, 7);
def('Games', 'ship', 'Calculate the love between two users', [o('user', 'one', 'First user', true), o('user', 'two', 'Second user')], (ctx, a) => {
  const b = a.two || ctx.user, p = hash([a.one.id, b.id].sort().join('')) % 101;
  return ctx.reply(emb('💘 Ship', `${a.one} ❤️ ${b}\n\n**${p}%** ${'█'.repeat(Math.round(p / 10))}${'░'.repeat(10 - Math.round(p / 10))}`));
});
def('Games', 'rate', 'Rate anything out of 10', [o('string', 'thing', 'What to rate', true, { rest: true })], (ctx, a) =>
  ctx.reply(emb('⭐ Rating', `I rate **${clip(a.thing, 200)}** a **${hash(a.thing.toLowerCase()) % 11}/10**.`)));
def('Games', 'choose', 'Choose between options separated by |', [o('string', 'options', 'a | b | c', true, { rest: true })], (ctx, a) => {
  const l = a.options.split('|').map(x => x.trim()).filter(Boolean); if (l.length < 2) throw new UserErr('Give at least 2 options separated by `|`.');
  return ctx.reply(emb('🤔 I choose…', `**${clip(pick(l), 500)}**`));
});
def('Games', 'joke', 'Get a random joke', [], async ctx => {
  const j = await fetch('https://official-joke-api.appspot.com/random_joke').then(r => r.json()).catch(() => null);
  const own = [['Why do programmers prefer dark mode?', 'Because light attracts bugs.'], ['Why did the server go to therapy?', 'It had too many unresolved issues.'], ['What is a VPS\'s favorite music?', 'Heavy root.']];
  const [s, p] = j && j.setup ? [j.setup, j.punchline] : pick(own);
  return ctx.reply(emb('😂 Joke', `${s}\n\n||${p}||`));
});

// ================================================================ MUSIC
const queues = new Map();
let YTDLP_JSR = null;
const ytBin = () => { const p = path.join(BASE, 'bin', 'yt-dlp'); return fs.existsSync(p) ? p : 'yt-dlp'; };
function initYtdlp() {
  execFile(ytBin(), ['--help'], { maxBuffer: 20e6, timeout: 20000 }, (err, out) => {
    if (!err && /--js-runtimes/.test(out)) YTDLP_JSR = ['--js-runtimes', 'node:' + process.execPath];
    if (!err) execFile(ytBin(), ['-U'], { timeout: 60000 }, () => {}); // best-effort self-update
  });
}
function ytMeta(query) {
  return new Promise((res, rej) => {
    const url = /^https?:\/\//i.test(query);
    const args = [...(YTDLP_JSR || []), '--no-playlist', '--dump-single-json', '--flat-playlist', '--no-warnings', url ? query : 'ytsearch1:' + query];
    execFile(ytBin(), args, { maxBuffer: 64e6, timeout: 45000 }, (err, out) => {
      if (err) return rej(err);
      try {
        let j = JSON.parse(out); if (j.entries) j = j.entries[0]; if (!j) return rej(new Error('No results'));
        let u = j.webpage_url || j.url || ''; if (!/^https?:/.test(u)) u = 'https://www.youtube.com/watch?v=' + j.id;
        res({ title: j.title || 'Unknown', url: u, dur: j.duration || 0, by: j.uploader || j.channel || '' });
      } catch (e) { rej(e); }
    });
  });
}
const ytErr = e => (e && e.code === 'ENOENT' ? 'yt-dlp is not installed. Run **Reinstall** from the `alooz` panel.' : 'I could not load that track (YouTube may block this VPS IP, or nothing was found). Try another name/link.');
const needVoice = () => { if (!voice) throw new UserErr('Music engine is not installed. Run **Reinstall** from the `alooz` panel.'); };
const qOf = ctx => { const q = queues.get(ctx.guild.id); if (!q) throw new UserErr('Nothing is playing.'); return q; };
const inVc = (ctx, q) => { if (!ctx.member.voice || ctx.member.voice.channelId !== q.vc.id) throw new UserErr('Join my voice channel first.'); };
function destroyQ(q) {
  clearTimeout(q.idleT); clearTimeout(q.aloneT);
  if (q.proc) { try { q.proc.kill('SIGKILL'); } catch (_) {} }
  try { q.player.stop(true); } catch (_) {}
  try { q.conn.destroy(); } catch (_) {}
  queues.delete(q.guild.id);
}
async function createQ(ctx, vc) {
  const q = { guild: ctx.guild, text: ctx.channel, vc, songs: [], cur: null, loop: 'off', vol: 60, skipFlag: false, proc: null, res: null };
  q.player = voice.createAudioPlayer({ behaviors: { noSubscriber: voice.NoSubscriberBehavior.Pause } });
  q.conn = voice.joinVoiceChannel({ channelId: vc.id, guildId: ctx.guild.id, adapterCreator: ctx.guild.voiceAdapterCreator, selfDeaf: true });
  try { await voice.entersState(q.conn, voice.VoiceConnectionStatus.Ready, 25000); }
  catch (e) { try { q.conn.destroy(); } catch (_) {} throw new UserErr('I could not connect to the voice channel. Check my **Connect** and **Speak** permissions.'); }
  q.conn.subscribe(q.player);
  q.conn.on(voice.VoiceConnectionStatus.Disconnected, async () => {
    try { await Promise.race([voice.entersState(q.conn, voice.VoiceConnectionStatus.Signalling, 5000), voice.entersState(q.conn, voice.VoiceConnectionStatus.Connecting, 5000)]); }
    catch (_) { destroyQ(q); }
  });
  q.player.on(voice.AudioPlayerStatus.Idle, () => onIdle(q));
  q.player.on('error', e => { elog('[music] player error:', e.message); q.text.send({ embeds: [errE('Playback error — skipping.')] }).catch(() => {}); });
  queues.set(ctx.guild.id, q);
  return q;
}
function onIdle(q) {
  if (q.proc) { try { q.proc.kill('SIGKILL'); } catch (_) {} q.proc = null; }
  const prev = q.cur; q.cur = null;
  if (prev) { if (q.loop === 'song' && !q.skipFlag) q.songs.unshift(prev); else if (q.loop === 'queue') q.songs.push(prev); }
  q.skipFlag = false;
  playNext(q, true);
}
async function playNext(q, announce) {
  clearTimeout(q.idleT);
  if (!q.songs.length) {
    q.idleT = setTimeout(() => { q.text.send({ embeds: [emb('👋 Leaving', 'Queue finished — leaving the voice channel.')] }).catch(() => {}); destroyQ(q); }, 120000);
    return;
  }
  const s = q.songs.shift(); q.cur = s;
  const args = [...(YTDLP_JSR || []), '-f', 'bestaudio/best', '-o', '-', '-q', '--no-playlist', '--no-warnings', '--no-part', '--retries', '5', s.url];
  const p = spawn(ytBin(), args, { stdio: ['ignore', 'pipe', 'pipe'] });
  q.proc = p;
  p.stderr.on('data', d => { const t = String(d).trim(); if (t) elog('[yt-dlp]', clip(t, 300)); });
  p.on('error', e => { elog('[yt-dlp] spawn error', e.message); q.text.send({ embeds: [errE(ytErr(e))] }).catch(() => {}); try { q.player.stop(true); } catch (_) {} });
  const res = voice.createAudioResource(p.stdout, { inputType: voice.StreamType.Arbitrary, inlineVolume: true });
  res.volume.setVolume(q.vol / 100); q.res = res;
  q.player.play(res);
  if (announce) q.text.send({ embeds: [songEmbed('🎶 Now playing', s)] }).catch(() => {});
}
const songEmbed = (t, s) => emb(t, `**[${clip(s.title, 200)}](${s.url})**\n${s.by ? s.by + ' • ' : ''}${fmtSecs(s.dur)}${s.req ? `\nRequested by <@${s.req}>` : ''}`);

def('Music', 'play', 'Play a song (name or URL)', [o('string', 'query', 'Song name or URL', true, { rest: true })], async (ctx, a) => {
  needVoice(); await ctx.defer();
  const vc = ctx.member.voice && ctx.member.voice.channel; if (!vc) throw new UserErr('Join a voice channel first.');
  let q = queues.get(ctx.guild.id);
  if (q && q.vc.id !== vc.id) throw new UserErr('I am already playing in another voice channel.');
  let song; try { song = await ytMeta(a.query); } catch (e) { elog('[music] meta:', e.message); throw new UserErr(ytErr(e)); }
  song.req = ctx.user.id;
  if (!q) q = await createQ(ctx, vc);
  q.text = ctx.channel; q.songs.push(song);
  if (!q.cur) { await playNext(q, false); return ctx.reply(songEmbed('🎶 Now playing', song)); }
  return ctx.reply(songEmbed(`➕ Added to queue (#${q.songs.length})`, song));
});
def('Music', 'join', 'Make the bot join your voice channel', [], async ctx => {
  needVoice(); const vc = ctx.member.voice && ctx.member.voice.channel; if (!vc) throw new UserErr('Join a voice channel first.');
  if (queues.get(ctx.guild.id)) throw new UserErr('I am already in a voice channel.');
  await createQ(ctx, vc); return ctx.reply(okE(`Joined **${vc.name}**.`));
});
def('Music', 'pause', 'Pause the music', [], ctx => { const q = qOf(ctx); inVc(ctx, q); q.player.pause(); return ctx.reply(okE('⏸️ Paused.')); });
def('Music', 'resume', 'Resume the music', [], ctx => { const q = qOf(ctx); inVc(ctx, q); q.player.unpause(); return ctx.reply(okE('▶️ Resumed.')); });
def('Music', 'skip', 'Skip the current song', [], ctx => {
  const q = qOf(ctx); inVc(ctx, q); if (!q.cur) throw new UserErr('Nothing is playing.');
  q.skipFlag = true; q.player.stop(true); return ctx.reply(okE('⏭️ Skipped.'));
});
def('Music', 'stop', 'Stop the music and clear the queue', [], ctx => { const q = qOf(ctx); inVc(ctx, q); q.songs = []; q.loop = 'off'; q.skipFlag = true; q.player.stop(true); return ctx.reply(okE('⏹️ Stopped and cleared the queue.')); });
def('Music', 'leave', 'Leave the voice channel', [], ctx => { const q = qOf(ctx); inVc(ctx, q); destroyQ(q); return ctx.reply(okE('👋 Left the voice channel.')); });
def('Music', 'queue', 'Show the queue', [], ctx => {
  const q = qOf(ctx);
  return ctx.reply(emb('📜 Queue', `**Now:** ${q.cur ? `[${clip(q.cur.title, 80)}](${q.cur.url})` : 'nothing'}\n\n` + (q.songs.slice(0, 10).map((s, i) => `**${i + 1}.** ${clip(s.title, 80)} (${fmtSecs(s.dur)})`).join('\n') || 'Queue is empty.') + (q.songs.length > 10 ? `\n…and ${q.songs.length - 10} more` : '') + `\n\nLoop: **${q.loop}** • Volume: **${q.vol}%**`));
});
def('Music', 'nowplaying', 'Show the current song', [], ctx => {
  const q = qOf(ctx); if (!q.cur) throw new UserErr('Nothing is playing.');
  const el = q.res ? Math.floor(q.res.playbackDuration / 1000) : 0, tot = q.cur.dur || 0, pos = tot ? Math.min(14, Math.round((el / tot) * 14)) : 0;
  return ctx.reply(songEmbed('🎶 Now playing', q.cur).addFields({ name: 'Progress', value: `${'▬'.repeat(pos)}🔘${'▬'.repeat(14 - pos)}\n${fmtSecs(el)} / ${fmtSecs(tot)}` }));
});
def('Music', 'volume', 'Set the volume (1-100)', [o('int', 'level', '1-100', true, { min: 1, max: 100 })], ctx => {
  const q = qOf(ctx); inVc(ctx, q); q.vol = Math.max(1, Math.min(100, ctx.args.level)); if (q.res && q.res.volume) q.res.volume.setVolume(q.vol / 100);
  return ctx.reply(okE(`🔊 Volume: **${q.vol}%**`));
});
def('Music', 'loop', 'Set loop mode: off / song / queue', [o('string', 'mode', 'off / song / queue', true, { choices: ['off', 'song', 'queue'] })], (ctx, a) => {
  const q = qOf(ctx); inVc(ctx, q); q.loop = a.mode; return ctx.reply(okE(`🔁 Loop: **${a.mode}**`));
});
def('Music', 'shuffle', 'Shuffle the queue', [], ctx => {
  const q = qOf(ctx); inVc(ctx, q); q.songs.sort(() => Math.random() - 0.5); return ctx.reply(okE('🔀 Queue shuffled.'));
});
def('Music', 'remove', 'Remove a song from the queue', [o('int', 'position', 'Queue position', true, { min: 1 })], (ctx, a) => {
  const q = qOf(ctx); inVc(ctx, q); const s = q.songs[a.position - 1]; if (!s) throw new UserErr('No song at that position.');
  q.songs.splice(a.position - 1, 1); return ctx.reply(okE(`Removed **${clip(s.title, 80)}**.`));
});
def('Music', 'clearqueue', 'Clear the queue (keeps the current song)', [], ctx => { const q = qOf(ctx); inVc(ctx, q); q.songs = []; return ctx.reply(okE('🗑️ Queue cleared.')); });

// ================================================================ CLIENT
let client = null, full = true, started = false;
const intents = f => [GI.Guilds, GI.GuildVoiceStates, GI.GuildModeration || GI.GuildBans, ...(f ? [GI.GuildMembers, GI.GuildMessages, GI.MessageContent] : [])];

function wire(c) {
  c.on('error', e => elog('[client error]', e && e.message));
  c.on('shardError', e => elog('[shard error]', e && e.message));
  c.on('warn', w => log('[warn]', w));

  const onReady = async () => {
    if (started) return; started = true;
    log(`[ALOOZ] ONLINE as ${c.user.tag} (${c.user.id}) — ${c.guilds.cache.size} servers — ${full ? 'FULL' : 'LITE'} mode`);
    c.user.setPresence({ activities: [{ name: `${BRAND} | ${DEFAULT_PREFIX}help`, type: ActivityType.Playing }], status: 'online' });
    try { fs.writeFileSync(path.join(DATA_DIR, 'status.json'), JSON.stringify({ tag: c.user.tag, id: c.user.id, since: Date.now(), mode: full ? 'full' : 'lite', commands: cmds.size })); } catch (_) {}
    try {
      const body = [...cmds.values()].map(buildSlash);
      await new REST({ version: '10' }).setToken(TOKEN).put(Routes.applicationCommands(c.user.id), { body });
      log(`[ALOOZ] registered ${body.length} slash commands`);
    } catch (e) { elog('[ALOOZ] slash registration failed:', e.message); }
    initYtdlp();
  };
  c.once('clientReady', onReady); c.once('ready', onReady);

  c.on('messageCreate', async m => {
    try {
      if (m.author.bot || !m.guild) return;
      if (await automod(m)) return;
      const g = G(m.guild.id), pfx = g.prefix;
      const me = `<@${c.user.id}>`;
      if (m.content === me || m.content === `<@!${c.user.id}>`) return void m.reply({ embeds: [emb(BRAND, `My prefix is \`${pfx}\` — try \`${pfx}help\` or \`/help\`.`)], allowedMentions: { repliedUser: false } }).catch(() => {});
      if (!m.content.startsWith(pfx)) return;
      const mt = m.content.slice(pfx.length).match(/^(\S+)\s*([\s\S]*)$/); if (!mt) return;
      const d = cmds.get(mt[1].toLowerCase()); if (!d) return;
      if (!m.member) m.member = await m.guild.members.fetch(m.author.id).catch(() => null);
      const { args, err } = await parsePrefixArgs(d, mt[2], m);
      if (err) return void m.reply({ embeds: [errE(`${err}\nUsage: \`${usage(d, pfx)}\``)], allowedMentions: { repliedUser: false } }).catch(() => {});
      await exec(d, mkCtx(m, false, args));
    } catch (e) { elog('[messageCreate]', (e && e.stack) || e); }
  });

  c.on('interactionCreate', async i => {
    try {
      if (i.isChatInputCommand()) {
        const d = cmds.get(i.commandName); if (!d) return;
        if (!i.guild) return void i.reply({ content: 'Use me in a server.', flags: 64 });
        return await exec(d, mkCtx(i, true, slashArgs(i, d)));
      }
      if (i.isButton() && i.guild) {
        if (i.customId === 'tk_open') return await ticketOpen(i);
        if (i.customId === 'tk_close') return await ticketCloseBtn(i);
        if (i.customId === 'vf') return await verifyBtn(i);
      }
    } catch (e) {
      elog('[interaction]', (e && e.stack) || e);
      const r = { content: '❌ ' + friendly(e), flags: 64 };
      if (i.deferred || i.replied) i.followUp(r).catch(() => {}); else if (i.reply) i.reply(r).catch(() => {});
    }
  });

  c.on('guildMemberAdd', m => onJoin(m).catch(e => elog('[join]', e.message)));
  c.on('guildMemberRemove', m => { if (m.user && !m.user.bot) sendWelcome(m, 'leave'); });
  c.on('channelDelete', ch => { if (ch.guild) nukeGuard(ch.guild, AuditLogEvent.ChannelDelete, ch.id).catch(() => {}); });
  c.on('roleDelete', r => nukeGuard(r.guild, AuditLogEvent.RoleDelete, r.id).catch(() => {}));
  c.on('guildBanAdd', b => nukeGuard(b.guild, AuditLogEvent.MemberBanAdd, b.user.id).catch(() => {}));
  c.on('voiceStateUpdate', (o, n) => {
    const q = queues.get((n.guild || o.guild).id); if (!q) return;
    if (n.id === c.user.id && !n.channelId) return destroyQ(q);
    const humans = q.vc.members ? q.vc.members.filter(m => !m.user.bot).size : 1;
    clearTimeout(q.aloneT);
    if (humans === 0) q.aloneT = setTimeout(() => { q.text.send({ embeds: [emb('👋 Leaving', 'Everyone left the voice channel.')] }).catch(() => {}); destroyQ(q); }, 60000);
  });
}

async function boot() {
  client = new Client({ intents: intents(full), partials: [Partials.GuildMember, Partials.Channel, Partials.Message], allowedMentions: { parse: [] } });
  wire(client);
  try {
    await client.login(TOKEN);
  } catch (e) {
    const msg = String((e && e.message) || e);
    try { client.destroy(); } catch (_) {}
    if (full && /disallowed intents/i.test(msg)) {
      elog('[ALOOZ][FIX] Privileged intents are OFF in the Developer Portal → starting in LITE mode (slash commands only; welcome, automod and prefix commands are disabled). Enable SERVER MEMBERS INTENT + MESSAGE CONTENT INTENT, then restart the bot.');
      full = false; started = false; return boot();
    }
    if (/invalid token|TokenInvalid|An invalid token/i.test(msg)) {
      elog('[FATAL] TOKEN_INVALID — use the panel (option 1) to set a valid token.'); return forever();
    }
    elog('[ALOOZ] login failed, retrying in 15s:', msg); await sleep(15000); return boot();
  }
}

if (process.env.ALOOZ_SELFTEST) module.exports = { cmds, buildSlash, parsePrefixArgs, conv };
else if (!OWNER_ID || !/^\d{15,22}$/.test(OWNER_ID)) { elog('[FATAL] OWNER_ID_INVALID — use the panel (option 1) to set your Discord user ID.'); forever(); }
else if (!TOKEN) { elog('[FATAL] TOKEN_MISSING — use the panel (option 1) to set the bot token.'); forever(); }
else boot();
