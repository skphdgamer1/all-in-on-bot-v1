#!/usr/bin/env bash
# ============================================================================
#  ALOOZ HOSTING — All-in-One Discord Bot : one-click installer + management panel
#  Works on any VPS (KVM / LXC / OpenVZ / Docker / proot) — no Docker or KVM needed.
#  Usage:  bash <(curl -fsSL https://raw.githubusercontent.com/OWNER/REPO/main/install.sh)
#          alooz            (opens the management panel after install)
# ============================================================================

ALOOZ_REPO="${ALOOZ_REPO:-skphdplayz/alooz-all-in-one-bot}"
ALOOZ_BRANCH="${ALOOZ_BRANCH:-main}"
RAW="https://raw.githubusercontent.com/${ALOOZ_REPO}/${ALOOZ_BRANCH}"
APP="alooz-bot"

ART=(
' █████╗ ██╗      ██████╗  ██████╗ ███████╗'
'██╔══██╗██║     ██╔═══██╗██╔═══██╗╚══███╔╝'
'███████║██║     ██║   ██║██║   ██║  ███╔╝ '
'██╔══██║██║     ██║   ██║██║   ██║ ███╔╝  '
'██║  ██║███████╗╚██████╔╝╚██████╔╝███████╗'
'╚═╝  ╚═╝╚══════╝ ╚═════╝  ╚═════╝ ╚══════╝'
''
'██╗  ██╗ ██████╗ ███████╗████████╗██╗███╗   ██╗ ██████╗ '
'██║  ██║██╔═══██╗██╔════╝╚══██╔══╝██║████╗  ██║██╔════╝ '
'███████║██║   ██║███████╗   ██║   ██║██╔██╗ ██║██║  ███╗'
'██╔══██║██║   ██║╚════██║   ██║   ██║██║╚██╗██║██║   ██║'
'██║  ██║╚██████╔╝███████║   ██║   ██║██║ ╚████║╚██████╔╝'
'╚═╝  ╚═╝ ╚═════╝ ╚══════╝   ╚═╝   ╚═╝╚═╝  ╚═══╝ ╚═════╝ '
)
PAL=(196 202 208 214 220 226 190 154 118 82 46 48 49 51 45 39 33 27 21 57 93 129 165 201 199 197)

# ---------------------------------------------------------------- colors
if [ -t 1 ]; then
  C0=$'\033[0m'; B=$'\033[1m'; DIM=$'\033[2m'; RED=$'\033[31m'; GRN=$'\033[32m'; YLW=$'\033[33m'; CYN=$'\033[36m'; MAG=$'\033[35m'
else
  C0=; B=; DIM=; RED=; GRN=; YLW=; CYN=; MAG=
fi
ok()   { printf '  %s✔%s %s\n' "$GRN" "$C0" "$*"; }
bad()  { printf '  %s✘%s %s\n' "$RED" "$C0" "$*"; }
warn() { printf '  %s!%s %s\n' "$YLW" "$C0" "$*"; }
info() { printf '  %s➜%s %s\n' "$CYN" "$C0" "$*"; }
restore_cursor() { printf '\033[?25h'; }

# ---------------------------------------------------------------- locate things
SELF_FILE=""; SELF_DIR=""
if [ -n "${BASH_SOURCE[0]:-}" ] && [ -f "${BASH_SOURCE[0]}" ]; then
  SELF_FILE="$(readlink -f "${BASH_SOURCE[0]}" 2>/dev/null || echo "${BASH_SOURCE[0]}")"
  SELF_DIR="$(dirname "$SELF_FILE")"
fi
if [ -n "${ALOOZ_DIR:-}" ]; then BASE="$ALOOZ_DIR"
elif [ -n "$SELF_DIR" ] && [ -f "$SELF_DIR/.env" ] && [ -f "$SELF_DIR/index.js" ] && [ -f "$SELF_DIR/ecosystem.config.js" ]; then BASE="$SELF_DIR"
elif [ "$(id -u)" -eq 0 ]; then BASE="/opt/alooz-bot"
else BASE="${HOME:-/tmp}/alooz-bot"; fi
LOG="$BASE/install.log"
PM2="$BASE/node_modules/.bin/pm2"

TTY=/dev/tty
if ! (exec </dev/tty) 2>/dev/null; then TTY=/dev/null; HAVE_TTY=0; else HAVE_TTY=1; fi

# ---------------------------------------------------------------- small utils
dl() { # dl URL OUT
  if command -v curl >/dev/null 2>&1; then curl -fsSL --retry 3 --retry-delay 2 --connect-timeout 15 -o "$2" "$1" </dev/null
  elif command -v wget >/dev/null 2>&1; then wget -q -T 20 -t 3 -O "$2" "$1" </dev/null
  else return 1; fi
}
ask() { # ask "prompt" [secret]  -> prints answer
  local v=""
  if [ "$HAVE_TTY" -eq 0 ]; then printf ''; return 1; fi
  if [ -n "${2:-}" ]; then read -rs -p "$1" v <"$TTY"; echo >&2; else read -r -p "$1" v <"$TTY"; fi
  printf '%s' "$v"
}
pause() { [ "$HAVE_TTY" -eq 1 ] || return 0; printf '\n  %sPress Enter to return to the menu...%s ' "$DIM" "$C0"; read -r _ <"$TTY"; }
clr() { printf '\033[2J\033[H'; }
env_get() { grep -m1 "^$1=" "$BASE/.env" 2>/dev/null | cut -d= -f2-; }
is_musl() { (ldd --version 2>&1 || true) | grep -qi musl || [ -f /etc/alpine-release ]; }

step() { # step "label" cmd args...   (runs in background with a spinner, output → install.log)
  local label="$1"; shift
  local fr='|/-\' i=0 pid rc
  mkdir -p "$BASE" 2>/dev/null
  printf '\n=== %s ===\n' "$label" >>"$LOG" 2>/dev/null
  ( "$@" ) >>"$LOG" 2>&1 </dev/null &
  pid=$!
  if [ -t 1 ]; then
    while kill -0 "$pid" 2>/dev/null; do
      printf '\r  %s%s%s %s ' "$CYN" "${fr:$((i % 4)):1}" "$C0" "$label"; i=$((i + 1)); sleep 0.12
    done
  fi
  wait "$pid"; rc=$?
  if [ $rc -eq 0 ]; then printf '\r  %s✔%s %s\033[K\n' "$GRN" "$C0" "$label"
  else printf '\r  %s✘%s %s\033[K\n' "$RED" "$C0" "$label"; fi
  return $rc
}
fail() {
  echo; bad "$*"
  echo "  ${DIM}── last lines of $LOG ──${C0}"; tail -n 15 "$LOG" 2>/dev/null | sed 's/^/    /'
  echo; echo "  Fix the problem above and run the installer again — it is safe to re-run."
  restore_cursor; exit 1
}

# ---------------------------------------------------------------- banner / animation
banner_static() {
  local i n=${#ART[@]} np=${#PAL[@]}
  for ((i = 0; i < n; i++)); do printf '  \033[1;38;5;%sm%s\033[0m\n' "${PAL[i % np]}" "${ART[i]}"; done
}
banner() {
  clr
  if [ ! -t 1 ]; then banner_static; return; fi
  local i f n=${#ART[@]} np=${#PAL[@]}
  printf '\033[?25l\n'
  for ((i = 0; i < n; i++)); do printf '  \033[1;38;5;%sm%s\033[0m\n' "${PAL[i % np]}" "${ART[i]}"; sleep 0.06; done
  for ((f = 0; f < 36; f++)); do
    printf '\033[%sA' "$n"
    for ((i = 0; i < n; i++)); do printf '\r  \033[1;38;5;%sm%s\033[0m\n' "${PAL[(i + f) % np]}" "${ART[i]}"; done
    sleep 0.05
  done
  printf '\033[?25h'
  local t="⚡ All-in-One Discord Bot  •  Moderation  •  Tickets  •  Economy  •  Security  •  Games  •  Music"
  printf '\n  %s' "$B$CYN"
  for ((i = 0; i < ${#t}; i++)); do printf '%s' "${t:i:1}"; sleep 0.012; done
  printf '%s\n\n' "$C0"
}

# ---------------------------------------------------------------- package manager helpers
SUDO=""; PM=""
detect_pm() {
  if [ "$(id -u)" -ne 0 ]; then
    if command -v sudo >/dev/null 2>&1 && sudo -n true 2>/dev/null; then SUDO="sudo"; else return 1; fi
  fi
  local p; for p in apt-get dnf yum apk pacman zypper; do command -v "$p" >/dev/null 2>&1 && { PM="$p"; return 0; }; done
  return 1
}
pm_update() { [ "$PM" = "apt-get" ] && $SUDO apt-get update -y; return 0; }
pm_install() {
  [ -n "$PM" ] || return 1
  case "$PM" in
    apt-get) $SUDO env DEBIAN_FRONTEND=noninteractive apt-get install -y "$@" ;;
    dnf | yum) $SUDO "$PM" install -y "$@" ;;
    apk) $SUDO apk add --no-cache "$@" ;;
    pacman) $SUDO pacman -Sy --noconfirm "$@" ;;
    zypper) $SUDO zypper -n install "$@" ;;
  esac
}

# ---------------------------------------------------------------- Discord credential checks
BOT_ID=""; BOT_NAME=""; FLAGS=""; TOKEN=""; OWNER=""
discord_check() { # 0 valid, 1 invalid, 2 network problem
  local out code body app
  out="$(curl -sS -m 15 -w '\n%{http_code}' -H "Authorization: Bot $1" https://discord.com/api/v10/users/@me 2>/dev/null </dev/null)" || return 2
  code="${out##*$'\n'}"; body="${out%$'\n'*}"
  case "$code" in 200) ;; 401) return 1 ;; *) return 2 ;; esac
  BOT_ID="$(printf '%s' "$body" | grep -o '"id": *"[0-9]*"' | head -1 | grep -o '[0-9]\{5,\}')"
  BOT_NAME="$(printf '%s' "$body" | grep -o '"username": *"[^"]*"' | head -1 | sed 's/^[^:]*: *"//; s/"$//')"
  app="$(curl -sS -m 15 -H "Authorization: Bot $1" https://discord.com/api/v10/applications/@me 2>/dev/null </dev/null)"
  FLAGS="$(printf '%s' "$app" | grep -o '"flags": *[0-9]*' | head -1 | grep -o '[0-9]*$')"
  return 0
}
intents_warn() {
  [ -n "$FLAGS" ] || return 0
  local w=""
  (( FLAGS & 49152 )) || w="SERVER MEMBERS INTENT"
  (( FLAGS & 786432 )) || w="${w:+$w + }MESSAGE CONTENT INTENT"
  if [ -n "$w" ]; then
    echo; warn "${YLW}$w${C0} is OFF in the Discord Developer Portal."
    echo "    Open: https://discord.com/developers/applications → your bot → Bot → Privileged Gateway Intents"
    echo "    Turn ON: SERVER MEMBERS INTENT and MESSAGE CONTENT INTENT, then restart the bot (panel → 4)."
    echo "    Until then the bot runs in LITE mode (slash commands only)."
  fi
}
ask_credentials() {
  local t o rc
  if [ "$HAVE_TTY" -eq 0 ]; then
    TOKEN="${BOT_TOKEN:-}"; OWNER="${OWNER_ID:-}"
    [ -n "$TOKEN" ] && [ -n "$OWNER" ] || fail "No terminal available. Run: BOT_TOKEN=xxx OWNER_ID=123 bash install.sh"
    discord_check "$TOKEN"; rc=$?; [ $rc -eq 1 ] && fail "BOT_TOKEN is invalid."
    printf '%s' "$OWNER" | grep -qE '^[0-9]{15,22}$' || fail "OWNER_ID must be a Discord user ID (numbers only)."
    return 0
  fi
  echo "  ${B}Step 1/2${C0}  Create a bot at ${CYN}https://discord.com/developers/applications${C0} → Bot → Reset Token"
  while true; do
    t="$(ask "  ${B}Bot Token${C0} (hidden)  : " secret)"; t="$(printf '%s' "$t" | tr -d '[:space:]')"
    [ -n "$t" ] || { warn "Token cannot be empty."; continue; }
    printf '%s' "$t" | grep -qE '^[A-Za-z0-9_-]{20,}\.[A-Za-z0-9_-]{4,}\.[A-Za-z0-9_-]{20,}$' || { warn "That does not look like a bot token. Try again."; continue; }
    discord_check "$t"; rc=$?
    if [ $rc -eq 1 ]; then bad "Discord rejected this token. Try again."; continue; fi
    if [ $rc -eq 2 ]; then warn "Could not reach Discord to verify the token — continuing anyway."; else ok "Token valid — bot: ${B}${BOT_NAME}${C0}"; fi
    TOKEN="$t"; break
  done
  echo "  ${B}Step 2/2${C0}  Your Discord user ID (Settings → Advanced → Developer Mode, then right-click yourself → Copy User ID)"
  while true; do
    o="$(ask "  ${B}Owner ID${C0}            : ")"; o="$(printf '%s' "$o" | tr -d '[:space:]')"
    printf '%s' "$o" | grep -qE '^[0-9]{15,22}$' && { OWNER="$o"; break; }
    warn "Owner ID must be 15–22 digits."
  done
  intents_warn
}
write_env() {
  local pfx; pfx="$(env_get PREFIX)"; [ -n "$pfx" ] || pfx="!"
  ( umask 077; printf 'BOT_TOKEN=%s\nOWNER_ID=%s\nPREFIX=%s\n' "$TOKEN" "$OWNER" "$pfx" >"$BASE/.env.tmp" ) && mv -f "$BASE/.env.tmp" "$BASE/.env" && chmod 600 "$BASE/.env"
}

# ---------------------------------------------------------------- install steps
ensure_tools() {
  local miss="" c
  for c in curl tar gzip; do command -v "$c" >/dev/null 2>&1 || miss="$miss $c"; done
  [ -z "${miss// /}" ] && return 0
  [ -n "$PM" ] || { echo "Missing tools:$miss — and I have no root access to install them."; return 1; }
  pm_update; pm_install ca-certificates $miss
}
have_node() {
  command -v node >/dev/null 2>&1 && command -v npm >/dev/null 2>&1 && [ "$(node -p 'parseInt(process.versions.node)' 2>/dev/null || echo 0)" -ge 18 ]
}
setup_node() {
  have_node && { echo "system node: $(node -v)"; return 0; }
  local arch v file
  case "$(uname -m)" in x86_64 | amd64) arch=x64 ;; aarch64 | arm64) arch=arm64 ;; armv7l | armv8l) arch=armv7l ;; *) echo "unsupported CPU: $(uname -m)"; return 1 ;; esac
  if is_musl; then
    pm_update; pm_install nodejs npm && have_node && return 0
    echo "Alpine/musl: could not install nodejs (need root)."; return 1
  fi
  for v in latest-v22.x latest-v20.x; do
    file="$(curl -fsSL --retry 3 "https://nodejs.org/dist/$v/SHASUMS256.txt" </dev/null | grep "linux-$arch.tar.gz" | awk '{print $2}' | head -1)"
    [ -n "$file" ] || continue
    rm -rf "$BASE/node"; mkdir -p "$BASE/node"
    dl "https://nodejs.org/dist/$v/$file" "$BASE/node.tgz" && tar -xzf "$BASE/node.tgz" -C "$BASE/node" --strip-components=1 && rm -f "$BASE/node.tgz"
    if "$BASE/node/bin/node" -v >/dev/null 2>&1; then echo "private node: $("$BASE/node/bin/node" -v)"; return 0; fi
    echo "node $v did not run on this system, trying older…"
  done
  # last resort: distro package
  pm_update; pm_install nodejs npm && have_node
}
use_private_node() { [ -x "$BASE/node/bin/node" ] && export PATH="$BASE/node/bin:$PATH"; return 0; }
fetch_bot() {
  local i
  if [ -n "$SELF_DIR" ] && [ "$SELF_DIR" != "$BASE" ] && [ -f "$SELF_DIR/index.js" ]; then cp -f "$SELF_DIR/index.js" "$BASE/index.js" && return 0; fi
  for i in 1 2 3 4; do
    if dl "$RAW/index.js?t=$(date +%s)" "$BASE/index.js.tmp" && [ "$(wc -c <"$BASE/index.js.tmp")" -gt 5000 ] && grep -q 'ALOOZ HOSTING' "$BASE/index.js.tmp"; then
      mv -f "$BASE/index.js.tmp" "$BASE/index.js"; return 0
    fi
    echo "download attempt $i failed — retrying"; sleep 3
  done
  echo "Could not download $RAW/index.js — check ALOOZ_REPO and that the file is in the repo root."; return 1
}
write_pkg() {
  cat >"$BASE/package.json" <<'EOF'
{"name":"alooz-bot","version":"1.0.0","private":true,"main":"index.js","dependencies":{"discord.js":"^14"}}
EOF
}
write_ecosystem() {
  cat >"$BASE/ecosystem.config.js" <<'EOF'
const path = require('path');
const B = __dirname;
module.exports = {
  apps: [{
    name: 'alooz-bot',
    script: path.join(B, 'index.js'),
    cwd: B,
    interpreter: process.execPath,
    autorestart: true,
    max_restarts: 100000,
    min_uptime: '10s',
    exp_backoff_restart_delay: 1000,
    max_memory_restart: '600M',
    kill_timeout: 5000,
    out_file: path.join(B, 'logs', 'out.log'),
    error_file: path.join(B, 'logs', 'err.log'),
    merge_logs: true,
    env: {
      NODE_ENV: 'production',
      TMPDIR: path.join(B, 'tmp'),
      PATH: [path.join(B, 'bin'), path.join(B, 'node_modules', 'ffmpeg-static'), path.dirname(process.execPath), process.env.PATH].join(path.delimiter),
    },
  }],
};
EOF
}
npm_run() { # npm_run <npm args...>   (3 tries, auto-repair between tries)
  local t
  for t in 1 2 3; do
    (cd "$BASE" && npm "$@" --no-audit --no-fund --loglevel=error) && return 0
    echo "npm attempt $t failed — repairing (clean cache)"
    npm cache clean --force >/dev/null 2>&1
    [ "$t" -eq 2 ] && export NPM_CONFIG_LEGACY_PEER_DEPS=true
    sleep 3
  done
  return 1
}
install_core() { npm_run install; }
install_pm2() {
  npm_run install pm2 && [ -x "$PM2" ] && return 0
  echo "local pm2 failed → trying global pm2"; npm install -g pm2 --no-audit --no-fund && PM2="$(command -v pm2)" && [ -x "$PM2" ]
}
install_music() {
  npm_run install @discordjs/voice libsodium-wrappers opusscript || return 1
  npm_run install @snazzah/davey || echo "optional: @snazzah/davey not installed"
  npm_run install ffmpeg-static || echo "optional: ffmpeg-static not installed"
  if [ ! -x "$BASE/node_modules/ffmpeg-static/ffmpeg" ] && ! command -v ffmpeg >/dev/null 2>&1; then
    echo "no ffmpeg yet → trying system package"; pm_update; pm_install ffmpeg || return 1
  fi
  return 0
}
setup_ytdlp() {
  mkdir -p "$BASE/bin" "$BASE/tmp"; export TMPDIR="$BASE/tmp"
  local n base="https://github.com/yt-dlp/yt-dlp/releases/latest/download"
  case "$(uname -m)" in x86_64 | amd64) n=yt-dlp_linux ;; aarch64 | arm64) n=yt-dlp_linux_aarch64 ;; armv7l | armv8l) n=yt-dlp_linux_armv7l ;; *) n=yt-dlp ;; esac
  if dl "$base/$n" "$BASE/bin/yt-dlp.tmp" && chmod +x "$BASE/bin/yt-dlp.tmp" && "$BASE/bin/yt-dlp.tmp" --version >/dev/null 2>&1; then mv -f "$BASE/bin/yt-dlp.tmp" "$BASE/bin/yt-dlp"; return 0; fi
  if command -v python3 >/dev/null 2>&1 && dl "$base/yt-dlp" "$BASE/bin/yt-dlp.tmp" && chmod +x "$BASE/bin/yt-dlp.tmp" && "$BASE/bin/yt-dlp.tmp" --version >/dev/null 2>&1; then mv -f "$BASE/bin/yt-dlp.tmp" "$BASE/bin/yt-dlp"; return 0; fi
  rm -f "$BASE/bin/yt-dlp.tmp"; return 1
}

# ---------------------------------------------------------------- pm2 control
PM2JS='let s="";process.stdin.on("data",d=>s+=d).on("end",()=>{let a=[];const i=s.search(/^\[\s*[\]{]/m);try{if(i>=0)a=JSON.parse(s.slice(i))}catch(e){}if(process.argv[1]==="count"){console.log(a.length);return}const p=a.find(x=>x.name==="alooz-bot");if(!p){console.log("none|0|0|0|0|0");return}const e=p.pm2_env||{};console.log([e.status,Date.now()-(e.pm_uptime||Date.now()),e.restart_time||0,(p.monit||{}).memory||0,(p.monit||{}).cpu||0,p.pid||0].join("|"))})'
pm2_query() { "$PM2" jlist 2>/dev/null </dev/null | node -e "$PM2JS" "$1" 2>/dev/null; }
clear_logs() { mkdir -p "$BASE/logs" "$BASE/tmp"; : >"$BASE/logs/out.log"; : >"$BASE/logs/err.log"; }
start_bot() {
  clear_logs
  "$PM2" delete "$APP" >/dev/null 2>&1 </dev/null
  (cd "$BASE" && "$PM2" start ecosystem.config.js </dev/null) || return 1
  "$PM2" save --force >/dev/null 2>&1 </dev/null
  return 0
}
restart_bot() {
  clear_logs
  if "$PM2" describe "$APP" >/dev/null 2>&1 </dev/null; then (cd "$BASE" && "$PM2" restart "$APP" --update-env >/dev/null 2>&1 </dev/null) || start_bot
  else start_bot; fi
}
wait_online() { # 0 online, 1 timeout, 2 bad credentials, 3 missing module
  local i
  for ((i = 0; i < 50; i++)); do
    grep -q '\[ALOOZ\] ONLINE' "$BASE/logs/out.log" 2>/dev/null && return 0
    grep -qE 'TOKEN_INVALID|OWNER_ID_INVALID|TOKEN_MISSING' "$BASE/logs/err.log" 2>/dev/null && return 2
    grep -q 'MODULE_MISSING' "$BASE/logs/err.log" 2>/dev/null && return 3
    sleep 1
  done
  return 1
}
verify_and_fix() {
  local attempt rc
  for attempt in 1 2 3; do
    step "Waiting for the bot to come online" wait_online; rc=$?
    case $rc in
      0) return 0 ;;
      2) warn "Discord rejected the token / owner ID → please enter them again"; ask_credentials; write_env; restart_bot ;;
      3) warn "A module is missing → repairing dependencies"; step "Repairing dependencies" install_core; restart_bot ;;
      *) warn "No response yet — auto-restarting (attempt $attempt/3)"; tail -n 6 "$BASE/logs/err.log" 2>/dev/null | sed 's/^/    /'; restart_bot ;;
    esac
  done
  return 1
}
setup_persist() {
  "$PM2" save --force </dev/null
  if [ "$(id -u)" -eq 0 ] && command -v systemctl >/dev/null 2>&1 && [ -d /run/systemd/system ]; then
    "$PM2" startup systemd -u root --hp "${HOME:-/root}" </dev/null && "$PM2" save --force </dev/null && return 0
  fi
  if command -v crontab >/dev/null 2>&1; then
    ( crontab -l 2>/dev/null | grep -v 'alooz-resurrect'; echo "@reboot export PATH=\"$(dirname "$(command -v node)"):\$PATH\"; \"$PM2\" resurrect # alooz-resurrect" ) | crontab - && return 0
  fi
  echo "No systemd/cron here — pm2 keeps the bot alive, but it will not auto-start after a reboot."; return 1
}
CMD_PATH=""
install_cmd() {
  local tmp="$BASE/panel.sh.tmp" dir
  if [ -n "$SELF_FILE" ] && [ "$SELF_FILE" != "$BASE/panel.sh" ] && cp -f "$SELF_FILE" "$tmp" 2>/dev/null; then mv -f "$tmp" "$BASE/panel.sh"
  elif dl "$RAW/install.sh?t=$(date +%s)" "$tmp" && head -c 300 "$tmp" | grep -q 'bash'; then mv -f "$tmp" "$BASE/panel.sh"
  fi
  rm -f "$tmp"; chmod +x "$BASE/panel.sh" 2>/dev/null
  if [ "$(id -u)" -eq 0 ]; then dir=/usr/local/bin; else dir="${HOME:-/tmp}/.local/bin"; fi
  mkdir -p "$dir" && printf '#!/bin/sh\nexec bash "%s/panel.sh" panel "$@"\n' "$BASE" >"$dir/alooz" && chmod +x "$dir/alooz" && CMD_PATH="$dir/alooz"
}

install_flow() {
  step "Checking system tools" ensure_tools || fail "Required tools are missing (curl, tar, gzip)."
  step "Preparing Node.js runtime" setup_node || fail "Could not set up Node.js."
  use_private_node
  step "Downloading bot files" fetch_bot || fail "Could not download the bot."
  write_pkg; write_ecosystem
  step "Installing discord.js" install_core || fail "npm could not install discord.js (network or disk problem)."
  step "Installing pm2 process manager" install_pm2 || fail "Could not install pm2."
  [ -x "$PM2" ] || PM2="$(command -v pm2)"
  step "Installing music engine" install_music || warn "Music engine not fully installed — music commands may not work (other features are fine)."
  step "Installing yt-dlp (music source)" setup_ytdlp || warn "yt-dlp could not be installed — music commands will be unavailable."
  step "Starting the bot with pm2" start_bot || fail "pm2 could not start the bot."
  verify_and_fix || { warn "The bot did not report ONLINE. Check: panel → 2 (status). Last errors:"; tail -n 10 "$BASE/logs/err.log" 2>/dev/null | sed 's/^/    /'; }
  step "Enabling auto-start after reboot" setup_persist || warn "Auto-start after reboot is not available on this VPS."
  install_cmd
}

# ---------------------------------------------------------------- panel
bar() {
  local p=${1:-0} w=24 f i s="" col="$GRN"
  [ "$p" -gt 100 ] && p=100; f=$((p * w / 100))
  [ "$p" -ge 70 ] && col="$YLW"; [ "$p" -ge 90 ] && col="$RED"
  for ((i = 0; i < w; i++)); do if [ $i -lt $f ]; then s+="█"; else s+="░"; fi; done
  printf '%s%s%s %3s%%' "$col" "$s" "$C0" "$p"
}
human_ms() { local t=$(($1 / 1000)); printf '%dd %dh %dm %ds' $((t / 86400)) $((t % 86400 / 3600)) $((t % 3600 / 60)) $((t % 60)); }
bot_line() {
  local q st; q="$(pm2_query status)"; st="${q%%|*}"
  case "$st" in
    online) printf '%s● ONLINE%s' "$GRN" "$C0" ;;
    none | "") printf '%s● NOT RUNNING%s' "$RED" "$C0" ;;
    *) printf '%s● %s%s' "$YLW" "$st" "$C0" ;;
  esac
}
panel_header() {
  clr; banner_static
  local who=""; [ -f "$BASE/data/status.json" ] && who="$(grep -o '"tag":"[^"]*"' "$BASE/data/status.json" | cut -d'"' -f4)"
  echo; printf '  %s── MANAGEMENT PANEL ──%s   Bot: %s %s%s%s\n' "$B$CYN" "$C0" "$(bot_line)" "$DIM" "${who:+($who)}" "$C0"
  echo "  ${DIM}────────────────────────────────────────────────────${C0}"
}
opt_reset() {
  echo; echo "  ${B}Reset Bot Token & Owner ID${C0}"; echo
  ask_credentials; write_env && ok "Saved to $BASE/.env"
  restart_bot; step "Restarting & waiting for the bot" wait_online && ok "Bot is online with the new settings." || warn "Bot is not online yet — check option 2."
}
opt_status() {
  local q st up rs mem cpu pid
  q="$(pm2_query status)"; IFS='|' read -r st up rs mem cpu pid <<<"$q"
  echo; echo "  ${B}Bot status${C0}"; echo
  printf '  %-14s %s\n' "State:" "$(bot_line)"
  if [ "$st" != "none" ] && [ -n "$st" ]; then
    printf '  %-14s %s\n' "Uptime:" "$(human_ms "${up:-0}")"
    printf '  %-14s %s\n' "Restarts:" "$rs"
    printf '  %-14s %s MB\n' "Memory:" "$((${mem:-0} / 1048576))"
    printf '  %-14s %s%%\n' "CPU:" "$cpu"
    printf '  %-14s %s\n' "PID:" "$pid"
  fi
  if [ -f "$BASE/data/status.json" ]; then
    printf '  %-14s %s\n' "Bot account:" "$(grep -o '"tag":"[^"]*"' "$BASE/data/status.json" | cut -d'"' -f4)"
    printf '  %-14s %s\n' "Mode:" "$(grep -o '"mode":"[^"]*"' "$BASE/data/status.json" | cut -d'"' -f4)"
    printf '  %-14s %s\n' "Commands:" "$(grep -o '"commands":[0-9]*' "$BASE/data/status.json" | cut -d: -f2)"
  fi
  printf '  %-14s %s\n' "Install dir:" "$BASE"
  echo; echo "  ${DIM}── last log lines ──${C0}"
  { tail -n 6 "$BASE/logs/out.log" 2>/dev/null; tail -n 4 "$BASE/logs/err.log" 2>/dev/null; } | sed 's/^/    /' | cut -c1-150
}
cpu_usage() {
  [ -r /proc/stat ] || { echo 0; return; }
  local u1 n1 s1 i1 w1 q1 z1 u2 n2 s2 i2 w2 q2 z2
  read -r _ u1 n1 s1 i1 w1 q1 z1 _ </proc/stat; sleep 1; read -r _ u2 n2 s2 i2 w2 q2 z2 _ </proc/stat
  local t1=$((u1 + n1 + s1 + i1 + w1 + q1 + z1)) t2=$((u2 + n2 + s2 + i2 + w2 + q2 + z2))
  local dt=$((t2 - t1)) di=$(((i2 + w2) - (i1 + w1)))
  [ "$dt" -gt 0 ] && echo $((100 * (dt - di) / dt)) || echo 0
}
opt_resources() {
  echo; echo "  ${B}VPS resources${C0}"; echo
  local os cores model cpu mt ma mu mp st sf dtot dused dpct load virt ip
  os="$( . /etc/os-release 2>/dev/null && echo "$PRETTY_NAME" || uname -sr)"
  cores="$(nproc 2>/dev/null || grep -c '^processor' /proc/cpuinfo 2>/dev/null || echo '?')"
  model="$(grep -m1 'model name' /proc/cpuinfo 2>/dev/null | cut -d: -f2- | sed 's/^ *//')"
  cpu="$(cpu_usage)"
  mt="$(awk '/MemTotal/{print int($2/1024)}' /proc/meminfo 2>/dev/null)"; ma="$(awk '/MemAvailable/{print int($2/1024)}' /proc/meminfo 2>/dev/null)"
  mt=${mt:-0}; ma=${ma:-0}; mu=$((mt - ma)); mp=0; [ "$mt" -gt 0 ] && mp=$((100 * mu / mt))
  st="$(awk '/SwapTotal/{print int($2/1024)}' /proc/meminfo 2>/dev/null)"; sf="$(awk '/SwapFree/{print int($2/1024)}' /proc/meminfo 2>/dev/null)"
  dpct="$(df -P / 2>/dev/null | awk 'NR==2{gsub("%","",$5);print $5}')"; dtot="$(df -hP / 2>/dev/null | awk 'NR==2{print $2}')"; dused="$(df -hP / 2>/dev/null | awk 'NR==2{print $3}')"
  load="$(cut -d' ' -f1-3 /proc/loadavg 2>/dev/null)"
  virt="$(command -v systemd-detect-virt >/dev/null 2>&1 && systemd-detect-virt 2>/dev/null || echo unknown)"
  ip="$(curl -s -m 4 https://api.ipify.org 2>/dev/null </dev/null || true)"
  printf '  %-12s %s\n' "OS:" "$os"
  printf '  %-12s %s (%s)\n' "Virt:" "$virt" "$(uname -m)"
  printf '  %-12s %s\n' "Public IP:" "${ip:-unknown}"
  printf '  %-12s %s cores — %s\n' "CPU:" "$cores" "${model:-unknown}"
  printf '  %-12s ' "CPU usage:"; bar "${cpu:-0}"; echo
  printf '  %-12s ' "RAM:"; bar "$mp"; printf '  %s / %s MB\n' "$mu" "$mt"
  [ "${st:-0}" -gt 0 ] && printf '  %-12s %s / %s MB used\n' "Swap:" "$((st - sf))" "$st"
  printf '  %-12s ' "Disk (/):"; bar "${dpct:-0}"; printf '  %s / %s\n' "${dused:-?}" "${dtot:-?}"
  printf '  %-12s %s\n' "Load avg:" "${load:-?}"
  printf '  %-12s %s\n' "Uptime:" "$(uptime -p 2>/dev/null || uptime)"
  local q; q="$(pm2_query status)"; IFS='|' read -r st2 up rs mem c2 pid <<<"$q"
  [ "$st2" = "online" ] && printf '  %-12s %s MB RAM, %s%% CPU\n' "Bot uses:" "$((${mem:-0} / 1048576))" "$c2"
}
opt_restart() {
  echo; restart_bot; step "Restarting the bot" wait_online && ok "Bot is online again." || warn "Bot is not online yet — check option 2 for details."
}
opt_reinstall() {
  echo; echo "  ${B}${YLW}Reinstall full system${C0} — re-downloads the bot, Node modules, pm2 and yt-dlp."
  echo "  Your token, owner ID and all bot data (economy, warnings, settings) are ${GRN}kept${C0}."
  local a; a="$(ask "  Continue? [y/N]: ")"; [[ "$a" =~ ^[Yy] ]] || { warn "Cancelled."; return; }
  : >"$LOG"
  "$PM2" delete "$APP" >/dev/null 2>&1 </dev/null
  rm -rf "$BASE/node_modules" "$BASE/package-lock.json" "$BASE/bin" "$BASE/index.js"
  TOKEN="$(env_get BOT_TOKEN)"; OWNER="$(env_get OWNER_ID)"
  install_flow
  echo; ok "Reinstall finished."
}
opt_uninstall() {
  echo; echo "  ${B}${RED}Uninstall full system${C0} — stops the bot and deletes EVERYTHING in $BASE"
  echo "  (bot files, settings, economy data, private Node.js, logs)."
  local a; a="$(ask "  Type ${B}YES${C0} to confirm: ")"; [ "$a" = "YES" ] || { warn "Cancelled."; return; }
  "$PM2" delete "$APP" >/dev/null 2>&1 </dev/null; "$PM2" save --force >/dev/null 2>&1 </dev/null
  if [ "$(pm2_query count)" = "0" ]; then "$PM2" unstartup systemd >/dev/null 2>&1 </dev/null; "$PM2" kill >/dev/null 2>&1 </dev/null; fi
  command -v crontab >/dev/null 2>&1 && ( crontab -l 2>/dev/null | grep -v 'alooz-resurrect' | crontab - ) 2>/dev/null
  rm -f /usr/local/bin/alooz "${HOME:-/tmp}/.local/bin/alooz" 2>/dev/null
  case "$BASE" in "" | "/" | "$HOME" | "/root" | "/opt") bad "Refusing to delete unsafe path: $BASE"; return ;; esac
  [ -f "$BASE/index.js" ] || [ -f "$BASE/ecosystem.config.js" ] || { bad "$BASE does not look like an ALOOZ install — not deleting."; return; }
  cd / && rm -rf "$BASE"
  echo; ok "ALOOZ HOSTING bot has been completely removed."; restore_cursor; exit 0
}
need_installed() {
  use_private_node
  if [ ! -f "$BASE/.env" ] || [ ! -f "$BASE/index.js" ]; then
    bad "No ALOOZ bot installation found in $BASE."; echo "  Install it with the one-click command first."; exit 1
  fi
  command -v node >/dev/null 2>&1 || { bad "node not found."; exit 1; }
}
panel() {
  need_installed
  [ "$HAVE_TTY" -eq 1 ] || { bad "The panel needs an interactive terminal."; exit 1; }
  local c
  while true; do
    panel_header
    echo
    echo "   ${B}1${C0}.  Reset bot token & owner id"
    echo "   ${B}2${C0}.  Bot status"
    echo "   ${B}3${C0}.  Vps resources"
    echo "   ${B}4${C0}.  Restart bot"
    echo "   ${B}5${C0}.  Reinstall full system"
    echo "   ${B}6${C0}.  Uninstall full system"
    echo "   ${B}7${C0}.  Exit"
    echo
    c="$(ask "  ${B}${CYN}Select an option [1-7]:${C0} ")"
    case "$c" in
      1) opt_reset; pause ;;
      2) opt_status; pause ;;
      3) opt_resources; pause ;;
      4) opt_restart; pause ;;
      5) opt_reinstall; pause ;;
      6) opt_uninstall; pause ;;
      7 | q | Q | exit) echo; echo "  Bye! Type ${B}alooz${C0} anytime to open this panel again."; restore_cursor; exit 0 ;;
      *) warn "Choose a number from 1 to 7."; sleep 1 ;;
    esac
  done
}

# ---------------------------------------------------------------- main install
main() {
  trap restore_cursor EXIT
  trap 'restore_cursor; echo; exit 130' INT TERM
  case "${1:-install}" in
    panel) panel; return ;;
  esac
  mkdir -p "$BASE" 2>/dev/null || { echo "Cannot create $BASE — run as root or set ALOOZ_DIR."; exit 1; }
  : >"$LOG"
  detect_pm >/dev/null 2>&1
  use_private_node
  banner
  echo "  ${DIM}Install directory: $BASE${C0}"; echo
  local keep="n" a
  if [ -f "$BASE/.env" ] && [ -n "$(env_get BOT_TOKEN)" ] && [ -n "$(env_get OWNER_ID)" ]; then
    if [ "$HAVE_TTY" -eq 1 ]; then a="$(ask "  An existing installation was found. Keep its token & owner ID? [Y/n]: ")"; [[ "$a" =~ ^[Nn] ]] || keep="y"; else keep="y"; fi
  fi
  if [ "$keep" = "y" ]; then
    TOKEN="$(env_get BOT_TOKEN)"; OWNER="$(env_get OWNER_ID)"; ok "Using saved token & owner ID."
    "$PM2" delete "$APP" >/dev/null 2>&1 </dev/null
  else
    command -v curl >/dev/null 2>&1 || { step "Installing curl" pm_install curl || fail "curl is required."; }
    ask_credentials; write_env || fail "Could not write $BASE/.env"
  fi
  echo; echo "  ${B}Installing ALOOZ HOSTING bot — sit back, everything is automatic…${C0}"; echo
  install_flow
  discord_check "$(env_get BOT_TOKEN)" >/dev/null 2>&1
  echo
  echo "  ${GRN}${B}╔════════════════════════════════════════════════════════════╗${C0}"
  echo "  ${GRN}${B}║   ✔  ALOOZ HOSTING bot installed — it is running 24/7      ║${C0}"
  echo "  ${GRN}${B}╚════════════════════════════════════════════════════════════╝${C0}"
  [ -n "$BOT_ID" ] && { echo; echo "  ${B}Invite the bot:${C0}"; echo "  ${CYN}https://discord.com/oauth2/authorize?client_id=${BOT_ID}&permissions=8&scope=bot%20applications.commands${C0}"; }
  intents_warn
  if [ -n "$CMD_PATH" ]; then
    echo; echo "  Open this panel anytime with: ${B}${GRN}alooz${C0}"
    case ":$PATH:" in *":$(dirname "$CMD_PATH"):"*) ;; *) warn "Add $(dirname "$CMD_PATH") to your PATH to use the 'alooz' command (or run: bash $BASE/panel.sh panel)";; esac
  fi
  [ "$HAVE_TTY" -eq 1 ] || return 0
  echo; printf '  %sPress Enter to open the management panel...%s ' "$DIM" "$C0"; read -r _ <"$TTY"
  panel
}

main "$@"
exit $?
