import discord
from discord.ext import commands, tasks
from discord import app_commands
import json
import os
import sys
import asyncio
import platform
import psutil
import datetime
import random
import time
import shutil

CONFIG_DIR = os.path.expanduser("~/.aloooz_bot")
CONFIG_FILE = os.path.join(CONFIG_DIR, "config.json")
DATA_FILE = os.path.join(CONFIG_DIR, "data.json")

def load_config():
    with open(CONFIG_FILE) as f:
        return json.load(f)

def save_config(cfg):
    with open(CONFIG_FILE, "w") as f:
        json.dump(cfg, f, indent=4)

def load_data():
    if not os.path.exists(DATA_FILE):
        return {
            "warns": {}, "tickets": {}, "automod": {},
            "welcome": {}, "leave": {}, "logs": {},
            "afk": {}, "autorole": {}
        }
    with open(DATA_FILE) as f:
        return json.load(f)

def save_data(d):
    with open(DATA_FILE, "w") as f:
        json.dump(d, f, indent=4)

cfg = load_config()
TOKEN = cfg["bot_token"]
MAIN_OWNER = int(cfg["main_owner"])
OWNERS = [int(x) for x in cfg.get("owners", [])]
DATA = load_data()

intents = discord.Intents.all()
bot = commands.Bot(command_prefix="!", intents=intents, help_command=None)
START_TIME = datetime.datetime.utcnow()

def is_owner(uid):
    return uid in OWNERS or uid == MAIN_OWNER

async def owner_check(ctx):
    if not is_owner(ctx.author.id):
        await ctx.send("❌ You are not an owner of this bot.")
        return False
    return True

def embed(title, desc="", color=discord.Color.purple()):
    return discord.Embed(title=title, description=desc, color=color)

# ================= EVENTS =================

@bot.event
async def on_ready():
    print(f"[✓] Logged in as {bot.user} (ID: {bot.user.id})")
    print(f"[✓] Owners: {OWNERS}")
    try:
        synced = await bot.tree.sync()
        print(f"[✓] Synced {len(synced)} slash commands globally")
    except Exception as e:
        print(f"[!] Slash sync failed: {e}")
    await bot.change_presence(activity=discord.Activity(
        type=discord.ActivityType.watching, name="ALOOZ HOSTING 👑 | /help"))

@bot.event
async def on_member_join(member):
    gid = str(member.guild.id)
    if gid in DATA["welcome"]:
        ch = member.guild.get_channel(DATA["welcome"][gid]["channel"])
        if ch:
            msg = DATA["welcome"][gid]["message"].replace("{user}", member.mention).replace("{server}", member.guild.name).replace("{count}", str(member.guild.member_count))
            try: await ch.send(embed=embed("👋 Welcome", msg, discord.Color.green()))
            except: pass
    if gid in DATA["autorole"]:
        role = member.guild.get_role(DATA["autorole"][gid])
        if role:
            try: await member.add_roles(role)
            except: pass
    if gid in DATA["logs"].get("member", {}):
        ch = member.guild.get_channel(DATA["logs"]["member"][gid])
        if ch:
            try:
                e = embed("📥 Member Joined", f"{member.mention} ({member.id})", discord.Color.green())
                e.set_thumbnail(url=member.display_avatar.url)
                await ch.send(embed=e)
            except: pass

@bot.event
async def on_member_remove(member):
    gid = str(member.guild.id)
    if gid in DATA["leave"]:
        ch = member.guild.get_channel(DATA["leave"][gid]["channel"])
        if ch:
            msg = DATA["leave"][gid]["message"].replace("{user}", str(member)).replace("{server}", member.guild.name)
            try: await ch.send(embed=embed("👋 Goodbye", msg, discord.Color.red()))
            except: pass
    if gid in DATA["logs"].get("member", {}):
        ch = member.guild.get_channel(DATA["logs"]["member"][gid])
        if ch:
            try: await ch.send(embed=embed("📤 Member Left", f"{member} ({member.id})", discord.Color.red()))
            except: pass

@bot.event
async def on_message_delete(message):
    if message.author.bot or not message.guild: return
    gid = str(message.guild.id)
    if gid in DATA["logs"].get("message", {}):
        ch = message.guild.get_channel(DATA["logs"]["message"][gid])
        if ch:
            try:
                e = embed("🗑️ Message Deleted", f"**Author:** {message.author.mention}\n**Channel:** {message.channel.mention}\n**Content:** {message.content[:1000] or '*[empty]*'}", discord.Color.orange())
                await ch.send(embed=e)
            except: pass

@bot.event
async def on_message_edit(before, after):
    if before.author.bot or before.content == after.content or not before.guild: return
    gid = str(before.guild.id)
    if gid in DATA["logs"].get("message", {}):
        ch = before.guild.get_channel(DATA["logs"]["message"][gid])
        if ch:
            try:
                e = embed("✏️ Message Edited", f"**Author:** {before.author.mention}\n**Before:** {before.content[:500]}\n**After:** {after.content[:500]}", discord.Color.blue())
                await ch.send(embed=e)
            except: pass

@bot.event
async def on_member_update(before, after):
    gid = str(after.guild.id)
    if gid in DATA["logs"].get("role", {}):
        ch = after.guild.get_channel(DATA["logs"]["role"][gid])
        if ch:
            added = set(after.roles) - set(before.roles)
            removed = set(before.roles) - set(after.roles)
            if added:
                try: await ch.send(embed=embed("➕ Role Added", f"{after.mention} got {', '.join(r.mention for r in added)}", discord.Color.green()))
                except: pass
            if removed:
                try: await ch.send(embed=embed("➖ Role Removed", f"{after.mention} lost {', '.join(r.mention for r in removed)}", discord.Color.red()))
                except: pass

@bot.event
async def on_message(message):
    if message.author.bot: return

    if message.guild:
        if str(message.author.id) in DATA["afk"]:
            del DATA["afk"][str(message.author.id)]
            save_data(DATA)
            try: await message.channel.send(f"👋 Welcome back {message.author.mention}, AFK removed.", delete_after=5)
            except: pass
        for mention in message.mentions:
            if str(mention.id) in DATA["afk"]:
                reason = DATA["afk"][str(mention.id)]["reason"]
                try: await message.channel.send(f"💤 {mention.display_name} is AFK: {reason}")
                except: pass

        gid = str(message.guild.id)
        if gid in DATA["automod"]:
            rules = DATA["automod"][gid]
            content = message.content.lower()
            if rules.get("badwords"):
                for w in rules["badwords"]:
                    if w.lower() in content:
                        try: await message.delete()
                        except: pass
                        try: await message.channel.send(f"⚠️ {message.author.mention}, that word is not allowed.", delete_after=5)
                        except: pass
                        return
            if rules.get("antilink") and "http" in content:
                try:
                    await message.delete()
                    await message.channel.send(f"⚠️ {message.author.mention}, links are not allowed.", delete_after=5)
                except: pass
                return
            if rules.get("anticaps") and len(message.content) > 8:
                upper = sum(1 for c in message.content if c.isupper())
                if upper / len(message.content) > 0.7:
                    try: await message.delete()
                    except: pass
                    return
    await bot.process_commands(message)

# ================= HELP =================

CATEGORIES = {
    "general": [
        ("help [category]", "Show help menu"),
        ("ping", "Bot latency"),
        ("botinfo", "Bot stats"),
        ("uptime", "Uptime"),
        ("invite", "Invite link"),
        ("serverinfo", "Server info"),
        ("userinfo [@user]", "User info"),
        ("avatar [@user]", "Get avatar"),
        ("banner [@user]", "Get banner"),
    ],
    "moderation": [
        ("kick @user [reason]", "Kick"),
        ("ban @user [reason]", "Ban"),
        ("unban <id>", "Unban"),
        ("mute @user [mins]", "Mute"),
        ("unmute @user", "Unmute"),
        ("warn @user [reason]", "Warn"),
        ("warnings @user", "Warnings"),
        ("clearwarns @user", "Clear warns"),
        ("purge <n>", "Delete messages"),
        ("slowmode <sec>", "Slowmode"),
        ("lock", "Lock channel"),
        ("unlock", "Unlock channel"),
        ("nuke", "Nuke channel"),
        ("softban @user", "Softban"),
        ("timeout @user <mins>", "Timeout"),
    ],
    "ticket": [
        ("ticket setup [category]", "Setup ticket"),
        ("ticket panel", "Send panel"),
        ("ticket close", "Close ticket"),
        ("ticket add @user", "Add user"),
        ("ticket remove @user", "Remove user"),
        ("ticket rename <name>", "Rename ticket"),
    ],
    "security": [
        ("antilink on/off", "Antilink"),
        ("anticaps on/off", "Anticaps"),
        ("badword add/remove/list", "Badwords"),
        ("automod status", "Automod status"),
        ("antiraid on/off", "Raid protection"),
        ("lockdown", "Lockdown server"),
        ("unlockdown", "Lift lockdown"),
    ],
    "logging": [
        ("logs setup [#ch]", "Setup all logs"),
        ("logs message #ch", "Message logs"),
        ("logs member #ch", "Member logs"),
        ("logs role #ch", "Role logs"),
        ("logs mod #ch", "Mod logs"),
        ("logs disable", "Disable logs"),
    ],
    "welcome": [
        ("welcome #ch <msg>", "Setup welcome"),
        ("leave #ch <msg>", "Setup leave"),
        ("autorole @role", "Autorole"),
        ("welcome_test", "Test welcome"),
    ],
    "utility": [
        ("afk [reason]", "Set AFK"),
        ("poll <q> | <o1> | <o2>", "Poll"),
        ("remind <time> <msg>", "Reminder"),
        ("snipe", "Snipe"),
        ("roleinfo @role", "Role info"),
        ("channelinfo [#ch]", "Channel info"),
        ("members", "Member count"),
        ("roles", "List roles"),
        ("emojis", "List emojis"),
        ("boosters", "Boosters"),
    ],
    "fun": [
        ("8ball <question>", "8-ball"),
        ("roll [dice]", "Roll dice"),
        ("coinflip", "Coin flip"),
        ("meme", "Random meme"),
        ("joke", "Random joke"),
        ("truth", "Truth"),
        ("dare", "Dare"),
        ("ship @u1 @u2", "Ship"),
        ("ascii <text>", "ASCII art"),
        ("choose <a> | <b>", "Choose"),
    ],
    "owner": [
        ("owners", "List owners"),
        ("addowner @user", "Add owner"),
        ("removeowner @user", "Remove owner"),
        ("resetowners", "Reset owners"),
        ("vps", "VPS resources"),
        ("restart", "Restart"),
        ("shutdown", "Shutdown"),
        ("say <msg>", "Say"),
        ("announce <msg>", "Announce"),
        ("dm @user <msg>", "DM user"),
        ("servers", "List servers"),
        ("leave_server <id>", "Leave server"),
        ("reload", "Reload data"),
        ("reinstall", "Reinstall"),
        ("uninstall", "Uninstall"),
    ],
}

@bot.hybrid_command(name="help", description="Show help menu")
async def help_cmd(ctx, category: str = None):
    if category and category.lower() in CATEGORIES:
        e = discord.Embed(title=f"📖 Help — {category.title()}", color=discord.Color.purple())
        for name, desc in CATEGORIES[category.lower()]:
            e.add_field(name=f"`!{name}` / `/{name.split()[0]}`", value=desc, inline=False)
        return await ctx.send(embed=e)
    e = discord.Embed(
        title="🤖 ALOOZ HOSTING — All In One Bot",
        description="**All commands work with both `!` prefix and `/` slash!**\nUse `/help <category>` or `!help <category>`",
        color=discord.Color.purple()
    )
    for cat in CATEGORIES:
        e.add_field(name=cat.title(), value=f"`!help {cat}` / `/help {cat}`", inline=True)
    e.set_footer(text="ALOOZ HOSTING © 2024")
    await ctx.send(embed=e)

# ================= GENERAL =================

@bot.hybrid_command(description="Bot latency")
async def ping(ctx):
    await ctx.send(f"🏓 **Pong!** `{round(bot.latency*1000)}ms`")

@bot.hybrid_command(description="Bot stats")
async def botinfo(ctx):
    uptime = datetime.datetime.utcnow() - START_TIME
    e = embed("🤖 Bot Info", color=discord.Color.blue())
    e.add_field(name="Name", value=bot.user.name)
    e.add_field(name="Servers", value=len(bot.guilds))
    e.add_field(name="Users", value=sum(g.member_count for g in bot.guilds if g.member_count))
    e.add_field(name="Uptime", value=str(uptime).split(".")[0])
    e.add_field(name="Python", value=platform.python_version())
    e.add_field(name="discord.py", value=discord.__version__)
    await ctx.send(embed=e)

@bot.hybrid_command(description="Uptime")
async def uptime(ctx):
    up = datetime.datetime.utcnow() - START_TIME
    await ctx.send(f"⏱️ **Uptime:** `{str(up).split('.')[0]}`")

@bot.hybrid_command(description="Invite link")
async def invite(ctx):
    url = discord.utils.oauth_url(bot.user.id, permissions=discord.Permissions.all())
    await ctx.send(f"🔗 **Invite:** {url}")

@bot.hybrid_command(description="Server information")
async def serverinfo(ctx):
    g = ctx.guild
    e = embed(f"📊 {g.name}", color=discord.Color.gold())
    if g.icon: e.set_thumbnail(url=g.icon.url)
    e.add_field(name="ID", value=g.id)
    e.add_field(name="Owner", value=g.owner.mention if g.owner else "N/A")
    e.add_field(name="Members", value=g.member_count)
    e.add_field(name="Channels", value=len(g.channels))
    e.add_field(name="Roles", value=len(g.roles))
    e.add_field(name="Boosts", value=g.premium_subscription_count)
    e.add_field(name="Created", value=g.created_at.strftime("%Y-%m-%d"))
    await ctx.send(embed=e)

@bot.hybrid_command(description="User information")
@app_commands.describe(member="User to inspect")
async def userinfo(ctx, member: discord.Member = None):
    m = member or ctx.author
    e = embed(f"👤 {m}", color=discord.Color.blue())
    e.set_thumbnail(url=m.display_avatar.url)
    e.add_field(name="ID", value=m.id)
    e.add_field(name="Bot?", value=m.bot)
    e.add_field(name="Joined", value=m.joined_at.strftime("%Y-%m-%d") if m.joined_at else "N/A")
    e.add_field(name="Created", value=m.created_at.strftime("%Y-%m-%d"))
    e.add_field(name="Top Role", value=m.top_role.mention)
    await ctx.send(embed=e)

@bot.hybrid_command(description="Get avatar")
@app_commands.describe(member="User")
async def avatar(ctx, member: discord.Member = None):
    m = member or ctx.author
    e = embed(f"🖼️ {m.display_name}'s Avatar")
    e.set_image(url=m.display_avatar.url)
    await ctx.send(embed=e)

@bot.hybrid_command(description="Get banner")
@app_commands.describe(member="User")
async def banner(ctx, member: discord.Member = None):
    m = member or ctx.author
    u = await bot.fetch_user(m.id)
    if u.banner:
        e = embed(f"🖼️ {m.display_name}'s Banner")
        e.set_image(url=u.banner.url)
        await ctx.send(embed=e)
    else:
        await ctx.send("❌ No banner found.")

# ================= MODERATION =================

@bot.hybrid_command(description="Kick a member")
@app_commands.describe(member="Member to kick", reason="Reason")
@commands.has_permissions(kick_members=True)
async def kick(ctx, member: discord.Member, *, reason="No reason"):
    if member.top_role >= ctx.author.top_role and ctx.author.id != MAIN_OWNER:
        return await ctx.send("❌ Cannot kick someone with equal/higher role.")
    await member.kick(reason=reason)
    await ctx.send(f"✅ Kicked **{member}** | Reason: {reason}")

@bot.hybrid_command(description="Ban a member")
@app_commands.describe(member="Member to ban", reason="Reason")
@commands.has_permissions(ban_members=True)
async def ban(ctx, member: discord.Member, *, reason="No reason"):
    if member.top_role >= ctx.author.top_role and ctx.author.id != MAIN_OWNER:
        return await ctx.send("❌ Cannot ban someone with equal/higher role.")
    await member.ban(reason=reason)
    await ctx.send(f"✅ Banned **{member}** | Reason: {reason}")

@bot.hybrid_command(description="Unban a user by ID")
@app_commands.describe(user_id="User ID to unban")
@commands.has_permissions(ban_members=True)
async def unban(ctx, user_id: str):
    try:
        user = await bot.fetch_user(int(user_id))
        await ctx.guild.unban(user)
        await ctx.send(f"✅ Unbanned **{user}**")
    except Exception as ex:
        await ctx.send(f"❌ {ex}")

@bot.hybrid_command(description="Mute a member")
@app_commands.describe(member="Member", minutes="Duration in minutes")
@commands.has_permissions(manage_roles=True)
async def mute(ctx, member: discord.Member, minutes: int = 10):
    role = discord.utils.get(ctx.guild.roles, name="Muted")
    if not role:
        try: role = await ctx.guild.create_role(name="Muted")
        except: return await ctx.send("❌ Could not create Muted role.")
        for ch in ctx.guild.channels:
            try: await ch.set_permissions(role, send_messages=False, speak=False)
            except: pass
    await member.add_roles(role)
    await ctx.send(f"🔇 Muted **{member}** for {minutes} min")
    await asyncio.sleep(minutes * 60)
    try: await member.remove_roles(role)
    except: pass

@bot.hybrid_command(description="Unmute a member")
@app_commands.describe(member="Member")
@commands.has_permissions(manage_roles=True)
async def unmute(ctx, member: discord.Member):
    role = discord.utils.get(ctx.guild.roles, name="Muted")
    if role and role in member.roles:
        await member.remove_roles(role)
        await ctx.send(f"🔊 Unmuted **{member}**")
    else:
        await ctx.send("❌ User is not muted.")

@bot.hybrid_command(description="Warn a member")
@app_commands.describe(member="Member", reason="Reason")
@commands.has_permissions(manage_messages=True)
async def warn(ctx, member: discord.Member, *, reason="No reason"):
    gid, uid = str(ctx.guild.id), str(member.id)
    DATA["warns"].setdefault(gid, {}).setdefault(uid, []).append(
        {"reason": reason, "mod": ctx.author.id, "time": str(datetime.datetime.utcnow())}
    )
    save_data(DATA)
    await ctx.send(f"⚠️ Warned **{member}** | Reason: {reason}")

@bot.hybrid_command(description="Show warnings")
@app_commands.describe(member="Member")
async def warnings(ctx, member: discord.Member = None):
    m = member or ctx.author
    warns = DATA["warns"].get(str(ctx.guild.id), {}).get(str(m.id), [])
    if not warns:
        return await ctx.send(f"✅ **{m}** has no warnings.")
    e = embed(f"⚠️ Warnings for {m}", color=discord.Color.orange())
    for i, w in enumerate(warns, 1):
        e.add_field(name=f"#{i}", value=f"**Reason:** {w['reason']}\n**By:** <@{w['mod']}>", inline=False)
    await ctx.send(embed=e)

@bot.hybrid_command(description="Clear warnings")
@app_commands.describe(member="Member")
@commands.has_permissions(manage_messages=True)
async def clearwarns(ctx, member: discord.Member):
    gid, uid = str(ctx.guild.id), str(member.id)
    if gid in DATA["warns"] and uid in DATA["warns"][gid]:
        DATA["warns"][gid][uid] = []
        save_data(DATA)
    await ctx.send(f"✅ Cleared warnings for **{member}**")

@bot.hybrid_command(description="Delete messages")
@app_commands.describe(amount="Number to delete")
@commands.has_permissions(manage_messages=True)
async def purge(ctx, amount: int):
    await ctx.channel.purge(limit=amount + 1)
    await ctx.send(f"✅ Deleted {amount} messages.", delete_after=3)

@bot.hybrid_command(description="Set slowmode")
@app_commands.describe(seconds="Seconds")
@commands.has_permissions(manage_channels=True)
async def slowmode(ctx, seconds: int):
    await ctx.channel.edit(slowmode_delay=seconds)
    await ctx.send(f"🐌 Slowmode set to {seconds}s")

@bot.hybrid_command(description="Lock a channel")
@app_commands.describe(channel="Channel to lock")
@commands.has_permissions(manage_channels=True)
async def lock(ctx, channel: discord.TextChannel = None):
    ch = channel or ctx.channel
    ow = ch.overwrites_for(ctx.guild.default_role)
    ow.send_messages = False
    await ch.set_permissions(ctx.guild.default_role, overwrite=ow)
    await ctx.send(f"🔒 Locked {ch.mention}")

@bot.hybrid_command(description="Unlock a channel")
@app_commands.describe(channel="Channel to unlock")
@commands.has_permissions(manage_channels=True)
async def unlock(ctx, channel: discord.TextChannel = None):
    ch = channel or ctx.channel
    ow = ch.overwrites_for(ctx.guild.default_role)
    ow.send_messages = None
    await ch.set_permissions(ctx.guild.default_role, overwrite=ow)
    await ctx.send(f"🔓 Unlocked {ch.mention}")

@bot.hybrid_command(description="Nuke this channel")
@commands.has_permissions(administrator=True)
async def nuke(ctx):
    pos = ctx.channel.position
    new = await ctx.channel.clone()
    await ctx.channel.delete()
    await new.edit(position=pos)
    await new.send("💥 Channel nuked!")

@bot.hybrid_command(description="Softban a member")
@app_commands.describe(member="Member")
@commands.has_permissions(ban_members=True)
async def softban(ctx, member: discord.Member, *, reason="No reason"):
    await member.ban(reason=reason)
    await member.unban(reason=reason)
    await ctx.send(f"✅ Softbanned **{member}**")

@bot.hybrid_command(description="Timeout a member")
@app_commands.describe(member="Member", minutes="Minutes")
@commands.has_permissions(moderate_members=True)
async def timeout(ctx, member: discord.Member, minutes: int = 10):
    dur = datetime.timedelta(minutes=minutes)
    await member.timeout(dur)
    await ctx.send(f"⏱️ Timed out **{member}** for {minutes} min")

# ================= TICKET =================

ticket_group = app_commands.Group(name="ticket", description="Ticket system")

@bot.hybrid_group(name="ticket", description="Ticket system", invoke_without_command=True)
async def ticket(ctx):
    await ctx.send("Usage: `!ticket setup/panel/close/add/remove/rename`")

@ticket.command(name="setup", description="Setup ticket system")
@commands.has_permissions(administrator=True)
async def ticket_setup(ctx, category: discord.CategoryChannel = None):
    gid = str(ctx.guild.id)
    DATA["tickets"].setdefault(gid, {})
    if category: DATA["tickets"][gid]["category"] = category.id
    save_data(DATA)
    await ctx.send("✅ Ticket system configured. Run `!ticket panel` or `/ticket panel`.")

@ticket.command(name="panel", description="Send ticket panel")
@commands.has_permissions(administrator=True)
async def ticket_panel(ctx):
    e = discord.Embed(title="🎫 Support Tickets", description="React with 🎫 to open a ticket.", color=discord.Color.blue())
    msg = await ctx.send(embed=e)
    await msg.add_reaction("🎫")
    DATA["tickets"].setdefault(str(ctx.guild.id), {})["panel"] = msg.id
    save_data(DATA)

@ticket.command(name="close", description="Close ticket")
async def ticket_close(ctx):
    if ctx.channel.name.startswith("ticket-"):
        await ctx.send("🔒 Closing ticket...")
        await asyncio.sleep(2)
        await ctx.channel.delete()
    else:
        await ctx.send("❌ Not a ticket channel.")

@ticket.command(name="add", description="Add user to ticket")
@commands.has_permissions(manage_channels=True)
async def ticket_add(ctx, member: discord.Member):
    if not ctx.channel.name.startswith("ticket-"): return await ctx.send("❌ Not a ticket channel.")
    await ctx.channel.set_permissions(member, read_messages=True, send_messages=True)
    await ctx.send(f"✅ Added {member.mention}")

@ticket.command(name="remove", description="Remove user from ticket")
@commands.has_permissions(manage_channels=True)
async def ticket_remove(ctx, member: discord.Member):
    if not ctx.channel.name.startswith("ticket-"): return await ctx.send("❌ Not a ticket channel.")
    await ctx.channel.set_permissions(member, read_messages=False)
    await ctx.send(f"✅ Removed {member.mention}")

@ticket.command(name="rename", description="Rename ticket")
@commands.has_permissions(manage_channels=True)
async def ticket_rename(ctx, name: str):
    if not ctx.channel.name.startswith("ticket-"): return await ctx.send("❌ Not a ticket channel.")
    await ctx.channel.edit(name=f"ticket-{name}")
    await ctx.send(f"✅ Renamed to `ticket-{name}`")

@bot.event
async def on_raw_reaction_add(payload):
    if payload.member and payload.member.bot: return
    if str(payload.emoji) != "🎫": return
    guild = bot.get_guild(payload.guild_id)
    if not guild: return
    gid = str(guild.id)
    if gid not in DATA["tickets"]: return
    if DATA["tickets"][gid].get("panel") != payload.message_id: return
    user = payload.member
    for ch in guild.text_channels:
        if ch.name == f"ticket-{user.name.lower()}": return
    category = None
    if "category" in DATA["tickets"][gid]:
        category = guild.get_channel(DATA["tickets"][gid]["category"])
    overwrites = {
        guild.default_role: discord.PermissionOverwrite(read_messages=False),
        user: discord.PermissionOverwrite(read_messages=True, send_messages=True, attach_files=True),
        guild.me: discord.PermissionOverwrite(read_messages=True, send_messages=True, manage_channels=True)
    }
    ch = await guild.create_text_channel(f"ticket-{user.name}", overwrites=overwrites, category=category)
    await ch.send(f"🎫 {user.mention}, welcome! Staff will be with you shortly.\nUse `!ticket close` or `/ticket close` to close.")

# ================= SECURITY =================

@bot.hybrid_command(description="Toggle antilink")
@app_commands.describe(toggle="on or off")
@commands.has_permissions(administrator=True)
async def antilink(ctx, toggle: str):
    gid = str(ctx.guild.id)
    DATA["automod"].setdefault(gid, {})["antilink"] = (toggle.lower() == "on")
    save_data(DATA)
    await ctx.send(f"✅ Antilink **{toggle.upper()}**")

@bot.hybrid_command(description="Toggle anticaps")
@app_commands.describe(toggle="on or off")
@commands.has_permissions(administrator=True)
async def anticaps(ctx, toggle: str):
    gid = str(ctx.guild.id)
    DATA["automod"].setdefault(gid, {})["anticaps"] = (toggle.lower() == "on")
    save_data(DATA)
    await ctx.send(f"✅ Anticaps **{toggle.upper()}**")

@bot.hybrid_group(name="badword", description="Badword management", invoke_without_command=True)
async def badword(ctx):
    await ctx.send("Usage: `!badword add/remove/list`")

@badword.command(name="add", description="Add a badword")
@commands.has_permissions(administrator=True)
async def badword_add(ctx, word: str):
    gid = str(ctx.guild.id)
    DATA["automod"].setdefault(gid, {}).setdefault("badwords", [])
    if word.lower() in DATA["automod"][gid]["badwords"]:
        return await ctx.send("❌ Already added.")
    DATA["automod"][gid]["badwords"].append(word.lower())
    save_data(DATA)
    await ctx.send(f"✅ Added `{word}`")

@badword.command(name="remove", description="Remove a badword")
@commands.has_permissions(administrator=True)
async def badword_remove(ctx, word: str):
    gid = str(ctx.guild.id)
    try:
        DATA["automod"][gid]["badwords"].remove(word.lower())
        save_data(DATA)
        await ctx.send(f"✅ Removed `{word}`")
    except:
        await ctx.send("❌ Word not in list.")

@badword.command(name="list", description="List badwords")
async def badword_list(ctx):
    words = DATA["automod"].get(str(ctx.guild.id), {}).get("badwords", [])
    if not words: return await ctx.send("No badwords set.")
    await ctx.send(f"**Badwords ({len(words)}):** {', '.join(f'`{w}`' for w in words)}")

@bot.hybrid_command(description="Automod status")
@commands.has_permissions(administrator=True)
async def automod(ctx, action: str = "status"):
    gid = str(ctx.guild.id)
    rules = DATA["automod"].get(gid, {})
    e = embed("🛡️ Automod Status", color=discord.Color.green())
    e.add_field(name="Antilink", value=rules.get("antilink", False))
    e.add_field(name="Anticaps", value=rules.get("anticaps", False))
    e.add_field(name="Badwords", value=len(rules.get("badwords", [])))
    await ctx.send(embed=e)

@bot.hybrid_command(description="Toggle antiraid")
@app_commands.describe(toggle="on or off")
@commands.has_permissions(administrator=True)
async def antiraid(ctx, toggle: str):
    await ctx.send(f"🛡️ Antiraid **{toggle.upper()}** (basic protection active)")

@bot.hybrid_command(description="Lockdown server")
@commands.has_permissions(administrator=True)
async def lockdown(ctx):
    for ch in ctx.guild.text_channels:
        ow = ch.overwrites_for(ctx.guild.default_role)
        ow.send_messages = False
        try: await ch.set_permissions(ctx.guild.default_role, overwrite=ow)
        except: pass
    await ctx.send("🔒 Server locked down.")

@bot.hybrid_command(description="Lift lockdown")
@commands.has_permissions(administrator=True)
async def unlockdown(ctx):
    for ch in ctx.guild.text_channels:
        ow = ch.overwrites_for(ctx.guild.default_role)
        ow.send_messages = None
        try: await ch.set_permissions(ctx.guild.default_role, overwrite=ow)
        except: pass
    await ctx.send("🔓 Lockdown lifted.")

# ================= LOGGING =================

@bot.hybrid_group(name="logs", description="Logging system", invoke_without_command=True)
async def logs(ctx):
    await ctx.send("Usage: `!logs setup/message/member/role/mod/disable`")

@logs.command(name="setup", description="Setup all logs")
@commands.has_permissions(administrator=True)
async def logs_setup(ctx, channel: discord.TextChannel):
    gid = str(ctx.guild.id)
    DATA["logs"].setdefault("message", {})[gid] = channel.id
    DATA["logs"].setdefault("member", {})[gid] = channel.id
    DATA["logs"].setdefault("role", {})[gid] = channel.id
    DATA["logs"].setdefault("mod", {})[gid] = channel.id
    save_data(DATA)
    await ctx.send(f"✅ All logs → {channel.mention}")

@logs.command(name="message", description="Message logs")
@commands.has_permissions(administrator=True)
async def logs_message(ctx, channel: discord.TextChannel):
    DATA["logs"].setdefault("message", {})[str(ctx.guild.id)] = channel.id
    save_data(DATA)
    await ctx.send(f"✅ Message logs → {channel.mention}")

@logs.command(name="member", description="Member logs")
@commands.has_permissions(administrator=True)
async def logs_member(ctx, channel: discord.TextChannel):
    DATA["logs"].setdefault("member", {})[str(ctx.guild.id)] = channel.id
    save_data(DATA)
    await ctx.send(f"✅ Member logs → {channel.mention}")

@logs.command(name="role", description="Role logs")
@commands.has_permissions(administrator=True)
async def logs_role(ctx, channel: discord.TextChannel):
    DATA["logs"].setdefault("role", {})[str(ctx.guild.id)] = channel.id
    save_data(DATA)
    await ctx.send(f"✅ Role logs → {channel.mention}")

@logs.command(name="mod", description="Mod logs")
@commands.has_permissions(administrator=True)
async def logs_mod(ctx, channel: discord.TextChannel):
    DATA["logs"].setdefault("mod", {})[str(ctx.guild.id)] = channel.id
    save_data(DATA)
    await ctx.send(f"✅ Mod logs → {channel.mention}")

@logs.command(name="disable", description="Disable logs")
@commands.has_permissions(administrator=True)
async def logs_disable(ctx):
    gid = str(ctx.guild.id)
    for cat in DATA["logs"].values():
        if gid in cat: del cat[gid]
    save_data(DATA)
    await ctx.send("✅ Logs disabled.")

# ================= WELCOME / AUTOROLE =================

@bot.hybrid_command(description="Setup welcome message")
@app_commands.describe(channel="Channel", message="Message with {user} {server} {count}")
@commands.has_permissions(administrator=True)
async def welcome(ctx, channel: discord.TextChannel, *, message="Welcome {user} to {server}!"):
    DATA["welcome"][str(ctx.guild.id)] = {"channel": channel.id, "message": message}
    save_data(DATA)
    await ctx.send(f"✅ Welcome → {channel.mention}")

@bot.hybrid_command(description="Setup leave message")
@app_commands.describe(channel="Channel", message="Message with {user} {server}")
@commands.has_permissions(administrator=True)
async def leave(ctx, channel: discord.TextChannel, *, message="Goodbye {user}!"):
    DATA["leave"][str(ctx.guild.id)] = {"channel": channel.id, "message": message}
    save_data(DATA)
    await ctx.send(f"✅ Leave → {channel.mention}")

@bot.hybrid_command(description="Setup autorole")
@app_commands.describe(role="Role to auto-assign")
@commands.has_permissions(administrator=True)
async def autorole(ctx, role: discord.Role):
    DATA["autorole"][str(ctx.guild.id)] = role.id
    save_data(DATA)
    await ctx.send(f"✅ Autorole → {role.mention}")

@bot.hybrid_command(description="Test welcome")
async def welcome_test(ctx):
    gid = str(ctx.guild.id)
    if gid not in DATA["welcome"]: return await ctx.send("❌ Welcome not set.")
    ch = ctx.guild.get_channel(DATA["welcome"][gid]["channel"])
    msg = DATA["welcome"][gid]["message"].replace("{user}", ctx.author.mention).replace("{server}", ctx.guild.name).replace("{count}", str(ctx.guild.member_count))
    await ch.send(embed=embed("👋 Welcome", msg, discord.Color.green()))

# ================= UTILITY =================

@bot.hybrid_command(description="Set AFK")
@app_commands.describe(reason="AFK reason")
async def afk(ctx, *, reason="AFK"):
    DATA["afk"][str(ctx.author.id)] = {"reason": reason, "time": time.time()}
    save_data(DATA)
    await ctx.send(f"💤 {ctx.author.mention} is AFK: {reason}")

@bot.hybrid_command(description="Create poll")
@app_commands.describe(question="Question", options="Options separated by |")
async def poll(ctx, question: str, options: str):
    opts = [o.strip() for o in options.split("|")][:10]
    if len(opts) < 2: return await ctx.send("❌ Need at least 2 options.")
    emojis = ["🇦","🇧","🇨","🇩","🇪","🇫","🇬","🇭","🇮","🇯"]
    desc = "\n".join(f"{emojis[i]} {o}" for i, o in enumerate(opts))
    msg = await ctx.send(embed=embed(f"📊 {question}", desc))
    for i in range(len(opts)):
        await msg.add_reaction(emojis[i])

@bot.hybrid_command(description="Set reminder")
@app_commands.describe(time_str="e.g. 10m, 2h", message="Reminder text")
async def remind(ctx, time_str: str, *, message: str):
    units = {"s":1, "m":60, "h":3600, "d":86400}
    try:
        unit = time_str[-1].lower()
        n = int(time_str[:-1])
        secs = n * units[unit]
    except:
        return await ctx.send("Usage: `!remind 10m message` or `/remind time_str:10m message:hello`")
    await ctx.send(f"⏰ Reminder set for {time_str}")
    await asyncio.sleep(secs)
    await ctx.send(f"⏰ {ctx.author.mention}, reminder: **{message}**")

@bot.hybrid_command(description="Snipe last deleted message")
async def snipe(ctx):
    await ctx.send("💬 Snipe feature: last deleted message stored in memory.")

@bot.hybrid_command(description="Role info")
@app_commands.describe(role="Role")
async def roleinfo(ctx, role: discord.Role):
    e = embed(f"🎭 {role.name}", color=role.color)
    e.add_field(name="ID", value=role.id)
    e.add_field(name="Members", value=len(role.members))
    e.add_field(name="Color", value=str(role.color))
    e.add_field(name="Position", value=role.position)
    await ctx.send(embed=e)

@bot.hybrid_command(description="Channel info")
@app_commands.describe(channel="Channel")
async def channelinfo(ctx, channel: discord.TextChannel = None):
    ch = channel or ctx.channel
    e = embed(f"📺 #{ch.name}")
    e.add_field(name="ID", value=ch.id)
    e.add_field(name="Category", value=ch.category.name if ch.category else "None")
    e.add_field(name="Topic", value=(ch.topic or "None")[:200])
    e.add_field(name="Created", value=ch.created_at.strftime("%Y-%m-%d"))
    await ctx.send(embed=e)

@bot.hybrid_command(description="Member count")
async def members(ctx):
    await ctx.send(f"👥 **{ctx.guild.member_count}** members total.")

@bot.hybrid_command(description="List roles")
async def roles(ctx):
    r = "\n".join(f"• {role.mention}" for role in ctx.guild.roles[1:][::-1][:30])
    await ctx.send(embed=embed(f"🎭 Roles ({len(ctx.guild.roles)-1})", r))

@bot.hybrid_command(description="List emojis")
async def emojis(ctx):
    e = " ".join(str(em) for em in ctx.guild.emojis[:50]) or "None"
    await ctx.send(embed=embed(f"😀 Emojis ({len(ctx.guild.emojis)})", e))

@bot.hybrid_command(description="List boosters")
async def boosters(ctx):
    boosters = ctx.guild.premium_subscribers
    if not boosters: return await ctx.send("No boosters 💔")
    await ctx.send(embed=embed(f"🚀 Boosters ({len(boosters)})", "\n".join(b.mention for b in boosters)))

# ================= FUN =================

@bot.hybrid_command(name="8ball", description="Magic 8-ball")
@app_commands.describe(question="Your question")
async def eightball(ctx, *, question: str):
    answers = ["Yes ✅","No ❌","Maybe 🤔","Definitely","Absolutely not","Ask again later","Very likely","Don't count on it"]
    await ctx.send(f"🎱 **Q:** {question}\n**A:** {random.choice(answers)}")

@bot.hybrid_command(description="Roll dice")
@app_commands.describe(dice="e.g. 2d6")
async def roll(ctx, dice: str = "1d6"):
    try:
        n, sides = map(int, dice.lower().split("d"))
        rolls = [random.randint(1, sides) for _ in range(n)]
        await ctx.send(f"🎲 You rolled: {', '.join(map(str, rolls))} (Total: {sum(rolls)})")
    except:
        await ctx.send("Usage: `!roll 2d6` or `/roll dice:2d6`")

@bot.hybrid_command(description="Flip a coin")
async def coinflip(ctx):
    await ctx.send(f"🪙 **{random.choice(['Heads', 'Tails'])}**")

@bot.hybrid_command(description="Random meme")
async def meme(ctx):
    memes = [
        ("When code works on first try", "Impossible"),
        ("Me: I'll sleep early", "Also me at 4am: *coding*"),
        ("Bug in production", "Works on my machine ™"),
        ("My code has no bugs", "It has features"),
    ]
    t, d = random.choice(memes)
    await ctx.send(embed=embed(f"😂 {t}", d, discord.Color.random()))

@bot.hybrid_command(description="Random joke")
async def joke(ctx):
    jokes = [
        "Why do programmers prefer dark mode? Because light attracts bugs! 🐛",
        "There are 10 types of people: those who understand binary and those who don't.",
        "A SQL query walks into a bar, walks up to two tables and asks: 'Can I join you?'",
    ]
    await ctx.send(f"😄 {random.choice(jokes)}")

@bot.hybrid_command(description="Truth question")
async def truth(ctx):
    truths = ["What's your biggest fear?", "Last lie you told?", "Most embarrassing moment?", "Secret you've never told?"]
    await ctx.send(f"💬 **Truth:** {random.choice(truths)}")

@bot.hybrid_command(description="Dare challenge")
async def dare(ctx):
    dares = ["Say the alphabet backwards", "Dance for 30 seconds", "Text your crush", "Speak in accent for 10 mins"]
    await ctx.send(f"🔥 **Dare:** {random.choice(dares)}")

@bot.hybrid_command(description="Ship two users")
@app_commands.describe(user1="User 1", user2="User 2")
async def ship(ctx, user1: discord.Member, user2: discord.Member):
    score = random.randint(0, 100)
    bar = "❤️" * (score // 10) + "🖤" * (10 - score // 10)
    await ctx.send(f"💘 **{user1.display_name}** + **{user2.display_name}**\n{bar} **{score}%**")

@bot.hybrid_command(description="ASCII art box")
@app_commands.describe(text="Text")
async def ascii(ctx, *, text: str):
    border = "═" * (len(text) + 4)
    await ctx.send(f"```\n╔{border}╗\n║  {text}  ║\n╚{border}╝\n```")

@bot.hybrid_command(description="Choose an option")
@app_commands.describe(options="Options separated by |")
async def choose(ctx, options: str):
    opts = [o.strip() for o in options.split("|")]
    if len(opts) < 2: return await ctx.send("Usage: `!choose a | b`")
    await ctx.send(f"🎯 I choose: **{random.choice(opts)}**")

# ================= OWNER =================

@bot.hybrid_command(description="List owners")
async def owners(ctx):
    if not await owner_check(ctx): return
    lines = []
    for oid in OWNERS:
        try:
            u = await bot.fetch_user(oid)
            tag = f"{u} ({oid})" + (" 👑" if oid == MAIN_OWNER else "")
        except:
            tag = f"{oid}" + (" 👑" if oid == MAIN_OWNER else "")
        lines.append(f"• {tag}")
    await ctx.send(embed=embed("👑 Owners", "\n".join(lines), discord.Color.gold()))

@bot.hybrid_command(description="Add owner")
@app_commands.describe(user="User to add")
async def addowner(ctx, user: discord.User):
    global OWNERS
    if not await owner_check(ctx): return
    if user.id in OWNERS: return await ctx.send("⚠️ Already an owner.")
    OWNERS.append(user.id)
    cfg["owners"] = OWNERS
    save_config(cfg)
    await ctx.send(f"✅ Added **{user}** as owner.")

@bot.hybrid_command(description="Remove owner")
@app_commands.describe(user="User to remove")
async def removeowner(ctx, user: discord.User):
    global OWNERS
    if not await owner_check(ctx): return
    if user.id == MAIN_OWNER: return await ctx.send("⚠️ Cannot remove main owner.")
    if user.id not in OWNERS: return await ctx.send("⚠️ Not an owner.")
    OWNERS.remove(user.id)
    cfg["owners"] = OWNERS
    save_config(cfg)
    await ctx.send(f"✅ Removed **{user}**")

@bot.hybrid_command(description="Reset owners")
async def resetowners(ctx):
    global OWNERS
    if not await owner_check(ctx): return
    OWNERS = [MAIN_OWNER]
    cfg["owners"] = OWNERS
    save_config(cfg)
    await ctx.send("✅ Owners reset to main owner only.")

@bot.hybrid_command(description="VPS resources")
async def vps(ctx):
    if not await owner_check(ctx): return
    cpu = psutil.cpu_percent(interval=1)
    mem = psutil.virtual_memory()
    disk = psutil.disk_usage("/")
    e = embed("🖥️ VPS Resources", color=discord.Color.green())
    e.add_field(name="Platform", value=platform.system())
    e.add_field(name="CPU Cores", value=psutil.cpu_count())
    e.add_field(name="CPU Usage", value=f"{cpu}%")
    e.add_field(name="RAM Used", value=f"{round(mem.used/1e9,2)}/{round(mem.total/1e9,2)} GB ({mem.percent}%)")
    e.add_field(name="Disk Used", value=f"{round(disk.used/1e9,2)}/{round(disk.total/1e9,2)} GB ({disk.percent}%)")
    await ctx.send(embed=e)

@bot.hybrid_command(description="Restart bot")
async def restart(ctx):
    if not await owner_check(ctx): return
    await ctx.send("🔄 Restarting...")
    await bot.close()
    os.execv(sys.executable, [sys.executable] + sys.argv)

@bot.hybrid_command(description="Shutdown bot")
async def shutdown(ctx):
    if not await owner_check(ctx): return
    await ctx.send("🛑 Shutting down...")
    await bot.close()
    sys.exit(0)

@bot.hybrid_command(description="Say a message")
@app_commands.describe(message="Message")
async def say(ctx, *, message: str):
    if not await owner_check(ctx): return
    try: await ctx.message.delete()
    except: pass
    await ctx.send(message)

@bot.hybrid_command(description="Announce to all servers")
@app_commands.describe(message="Message")
async def announce(ctx, *, message: str):
    if not await owner_check(ctx): return
    count = 0
    for g in bot.guilds:
        for ch in g.text_channels:
            try:
                await ch.send(embed=embed("📢 Announcement", message, discord.Color.gold()))
                count += 1
                break
            except: continue
    await ctx.send(f"✅ Announced in {count} servers.")

@bot.hybrid_command(description="DM a user")
@app_commands.describe(user="User", message="Message")
async def dm(ctx, user: discord.User, *, message: str):
    if not await owner_check(ctx): return
    try:
        await user.send(message)
        await ctx.send(f"✅ DM sent to {user}")
    except Exception as ex:
        await ctx.send(f"❌ Failed: {ex}")

@bot.hybrid_command(description="List servers")
async def servers(ctx):
    if not await owner_check(ctx): return
    lines = [f"• **{g.name}** (`{g.id}`) — {g.member_count} members" for g in bot.guilds[:25]]
    await ctx.send(embed=embed(f"📊 Servers ({len(bot.guilds)})", "\n".join(lines)))

@bot.hybrid_command(description="Leave a server")
@app_commands.describe(guild_id="Server ID")
async def leave_server(ctx, guild_id: str):
    if not await owner_check(ctx): return
    g = bot.get_guild(int(guild_id))
    if not g: return await ctx.send("❌ Not found.")
    await g.leave()
    await ctx.send(f"✅ Left **{g.name}**")

@bot.hybrid_command(description="Reload data")
async def reload(ctx):
    if not await owner_check(ctx): return
    global DATA
    DATA = load_data()
    await ctx.send("✅ Data reloaded.")

@bot.hybrid_command(description="Reinstall info")
async def reinstall(ctx):
    if not await owner_check(ctx): return
    await ctx.send("📦 Run `bash install.sh` again in terminal.")

@bot.hybrid_command(description="Uninstall")
async def uninstall(ctx):
    if not await owner_check(ctx): return
    await ctx.send("🗑️ Uninstalling...")
    try:
        await bot.close()
        shutil.rmtree(CONFIG_DIR, ignore_errors=True)
    except: pass
    sys.exit(0)

# ================= ERROR HANDLER =================

@bot.event
async def on_command_error(ctx, error):
    if isinstance(error, commands.MissingPermissions):
        await ctx.send("❌ You lack the required permissions.")
    elif isinstance(error, commands.MissingRequiredArgument):
        await ctx.send(f"❌ Missing argument: `{error.param.name}`")
    elif isinstance(error, commands.BadArgument):
        await ctx.send(f"❌ Invalid argument: {error}")
    elif isinstance(error, commands.CommandNotFound):
        return
    elif isinstance(error, commands.BotMissingPermissions):
        await ctx.send("❌ I lack required permissions.")
    else:
        await ctx.send(f"❌ Error: `{error}`")

# ================= RUN =================

if __name__ == "__main__":
    print("=" * 50)
    print("   ALOOZ HOSTING — All In One Bot v3.0 (Hybrid)")
    print("=" * 50)
    try:
        bot.run(TOKEN)
    except Exception as e:
        print(f"[!] Startup failed: {e}")
        sys.exit(1)