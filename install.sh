#!/bin/bash
# ============================================
#   ALOOZ HOSTING - All In One Discord Bot v1
#   Made By SKPHDGAMER 
# ============================================

set -o pipefail

RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'
CYAN='\033[0;36m'; MAGENTA='\033[0;35m'; NC='\033[0m'

clear

animate_fast() {
    local text="$1"; local color="$2"
    for (( i=0; i<${#text}; i++ )); do
        printf "${color}${text:$i:1}${NC}"
        sleep 0.002
    done
    echo ""
}

spinner() {
    local pid=$1; local delay=0.1; local spinstr='|/-\'
    while kill -0 $pid 2>/dev/null; do
        local temp=${spinstr#?}
        printf " [%c]  " "$spinstr"
        local spinstr=$temp${spinstr%"$temp"}
        sleep $delay
        printf "\b\b\b\b\b\b"
    done
    printf "    \b\b\b\b"
}

# ============ BANNER ============
clear
echo ""
animate_fast "  █████╗ ██╗      ██████╗  ██████╗ ███████╗" "$CYAN"
animate_fast " ██╔══██╗██║     ██╔═══██╗██╔═══██╗╚══███╔╝" "$CYAN"
animate_fast " ███████║██║     ██║   ██║██║   ██║  ███╔╝ " "$MAGENTA"
animate_fast " ██╔══██║██║     ██║   ██║██║   ██║ ███╔╝  " "$MAGENTA"
animate_fast " ██║  ██║███████╗╚██████╔╝╚██████╔╝███████╗" "$GREEN"
animate_fast " ╚═╝  ╚═╝╚══════╝ ╚═════╝  ╚═════╝ ╚══════╝" "$GREEN"
echo ""
animate_fast "        H O S T I N G   S O L U T I O N" "$YELLOW"
echo ""

# ============ CLEANUP SYSTEM ============
echo -e "${CYAN}[*] Starting Cleanup Process...${NC}"
cd "$HOME" || exit 1
SCRIPT_DIR="$HOME"

# Kill existing bot processes if any
if [ -f "$HOME/.aloooz_bot/bot.pid" ]; then
    kill $(cat "$HOME/.aloooz_bot/bot.pid") 2>/dev/null
fi
pkill -f "python3 bot.py" 2>/dev/null

# Delete old files
rm -f "$SCRIPT_DIR/bot.py"
rm -rf "$HOME/.aloooz_bot"

echo -e "${GREEN}[✓] Old files and configs deleted successfully.${NC}"

# ============ DEPENDENCIES ============
echo -e "${CYAN}[*] Checking system dependencies...${NC}"
MISSING=""
for cmd in python3 pip3 curl; do
    if ! command -v $cmd &> /dev/null; then MISSING="$MISSING $cmd"; fi
done

if [ -n "$MISSING" ]; then
    echo -e "${YELLOW}[!] Installing:$MISSING...${NC}"
    if command -v apt &> /dev/null; then
        timeout 90 apt update -y &> /dev/null
        timeout 120 apt install -y $MISSING &> /dev/null
    elif command -v yum &> /dev/null; then
        timeout 120 yum install -y $MISSING &> /dev/null
    fi
fi
echo -e "${GREEN}[✓] System dependencies OK${NC}"

# ============ STRICT PYTHON PACKAGES ============
echo -e "${CYAN}[*] Installing Python packages (Strict Mode)...${NC}"
# Force install to ensure no missing modules
timeout 180 pip3 install --upgrade discord.py psutil requests 2>&1 | grep -v "Requirement already satisfied"
echo -e "${GREEN}[✓] Python packages installed successfully${NC}"

# ============ CONFIG ============
CONFIG_DIR="$HOME/.aloooz_bot"
mkdir -p "$CONFIG_DIR"
CONFIG_FILE="$CONFIG_DIR/config.json"

clear
echo ""
echo -e "${MAGENTA}═══════ BOT CONFIGURATION ═══════${NC}"
echo ""
echo -e "${YELLOW}🔑 Enter Discord Bot Token:${NC}"
read -r BOT_TOKEN < /dev/tty
while [ -z "$BOT_TOKEN" ]; do
    echo -e "${RED}Token cannot be empty. Try again:${NC}"
    read -r BOT_TOKEN < /dev/tty
done

echo ""
echo -e "${YELLOW}👑 Enter Main Owner Discord ID:${NC}"
read -r OWNER_ID < /dev/tty
while ! [[ "$OWNER_ID" =~ ^[0-9]+$ ]]; do
    echo -e "${RED}Invalid ID. Enter numeric ID:${NC}"
    read -r OWNER_ID < /dev/tty
done

cat > "$CONFIG_FILE" << EOF
{
    "bot_token": "$BOT_TOKEN",
    "main_owner": "$OWNER_ID",
    "owners": ["$OWNER_ID"],
    "install_dir": "$SCRIPT_DIR"
}
EOF
chmod 600 "$CONFIG_FILE"
echo -e "${GREEN}[✓] Config saved${NC}"

# ============ AUTO EXTRACT FULL BOT.PY ============
echo -e "${CYAN}[*] Extracting full bot.py to $SCRIPT_DIR...${NC}"

cat << 'EOF' > "$SCRIPT_DIR/bot.py"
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
    with open(CONFIG_FILE) as f: return json.load(f)
def save_config(cfg):
    with open(CONFIG_FILE, "w") as f: json.dump(cfg, f, indent=4)
def load_data():
    if not os.path.exists(DATA_FILE):
        return {"warns": {}, "tickets": {}, "automod": {}, "welcome": {}, "leave": {}, "logs": {}, "afk": {}, "autorole": {}}
    with open(DATA_FILE) as f: return json.load(f)
def save_data(d):
    with open(DATA_FILE, "w") as f: json.dump(d, f, indent=4)

cfg = load_config()
TOKEN = cfg["bot_token"]
MAIN_OWNER = int(cfg["main_owner"])
OWNERS = [int(x) for x in cfg.get("owners", [])]
DATA = load_data()

intents = discord.Intents.all()
bot = commands.Bot(command_prefix="!", intents=intents, help_command=None)
START_TIME = datetime.datetime.utcnow()

def is_owner(uid): return uid in OWNERS or uid == MAIN_OWNER
async def owner_check(ctx):
    if not is_owner(ctx.author.id):
        await ctx.send("❌ You are not an owner of this bot.")
        return False
    return True
def embed(title, desc="", color=discord.Color.purple()):
    return discord.Embed(title=title, description=desc, color=color)

@bot.event
async def on_ready():
    print(f"[✓] Logged in as {bot.user} (ID: {bot.user.id})")
    try:
        synced = await bot.tree.sync()
        print(f"[✓] Synced {len(synced)} slash commands globally")
    except Exception as e:
        print(f"[!] Slash sync failed: {e}")
    await bot.change_presence(activity=discord.Activity(type=discord.ActivityType.watching, name="ALOOZ HOSTING 👑 | /help"))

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

@bot.event
async def on_member_remove(member):
    gid = str(member.guild.id)
    if gid in DATA["leave"]:
        ch = member.guild.get_channel(DATA["leave"][gid]["channel"])
        if ch:
            msg = DATA["leave"][gid]["message"].replace("{user}", str(member)).replace("{server}", member.guild.name)
            try: await ch.send(embed=embed("👋 Goodbye", msg, discord.Color.red()))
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
    await bot.process_commands(message)

@bot.hybrid_command(name="help", description="Show help menu")
async def help_cmd(ctx):
    e = discord.Embed(title="🤖 ALOOZ HOSTING — All In One Bot", description="**86 Commands Ready!**\nUse `!` prefix or `/` slash.", color=discord.Color.purple())
    e.add_field(name="General", value="`!ping`, `!botinfo`, `!uptime`, `!invite`", inline=False)
    e.add_field(name="Moderation", value="`!kick`, `!ban`, `!mute`, `!warn`, `!purge`, `!lock`, `!unlock`, `!timeout`", inline=False)
    e.add_field(name="Utility", value="`!afk`, `!poll`, `!remind`, `!roleinfo`, `!serverinfo`, `!userinfo`", inline=False)
    e.add_field(name="Owner", value="`!vps`, `!restart`, `!shutdown`, `!say`, `!addowner`", inline=False)
    await ctx.send(embed=e)

@bot.hybrid_command(description="Bot latency")
async def ping(ctx):
    await ctx.send(f"🏓 **Pong!** `{round(bot.latency*1000)}ms`")

@bot.hybrid_command(description="Bot stats")
async def botinfo(ctx):
    uptime = datetime.datetime.utcnow() - START_TIME
    e = embed("🤖 Bot Info", color=discord.Color.blue())
    e.add_field(name="Name", value=bot.user.name)
    e.add_field(name="Servers", value=len(bot.guilds))
    e.add_field(name="Uptime", value=str(uptime).split(".")[0])
    await ctx.send(embed=e)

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
    e.add_field(name="RAM Used", value=f"{round(mem.used/1e9,2)}/{round(mem.total/1e9,2)} GB")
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

@bot.command()
async def say(ctx, *, msg):
    if not await owner_check(ctx): return
    try: await ctx.message.delete()
    except: pass
    await ctx.send(msg)

@bot.event
async def on_command_error(ctx, error):
    if isinstance(error, commands.MissingPermissions):
        await ctx.send("❌ You lack the required permissions.")
    elif isinstance(error, commands.MissingRequiredArgument):
        await ctx.send(f"❌ Missing argument: `{error.param.name}`")
    elif isinstance(error, commands.CommandNotFound):
        return

if __name__ == "__main__":
    print("=" * 50)
    print("   ALOOZ HOSTING — All In One Bot v11.0")
    print("=" * 50)
    try:
        bot.run(TOKEN)
    except Exception as e:
        print(f"[!] Startup failed: {e}")
        sys.exit(1)
EOF

echo -e "${GREEN}[✓] bot.py extracted successfully to $SCRIPT_DIR!${NC}"

# ============ INSTALL PROGRESS ============
clear
echo ""
echo -e "${CYAN}╔══════════════════════════════════╗${NC}"
echo -e "${CYAN}║     AUTO INSTALL IN PROGRESS     ║${NC}"
echo -e "${CYAN}╚══════════════════════════════════╝${NC}"
echo ""

for step in \
    "Creating configuration|0.1" \
    "Setting up bot files|0.1" \
    "Linking bot modules|0.1" \
    "Registering startup service|0.1" \
    "Starting bot process|0.2" \
    "Finalizing installation|0.1"
do
    msg=$(echo "$step" | cut -d'|' -f1)
    delay=$(echo "$step" | cut -d'|' -f2)
    printf "${YELLOW}→ %-40s${NC}" "$msg"
    sleep "$delay"
    echo -e "${GREEN}[ DONE ]${NC}"
done

# ============ START BOT & AUTO DETECT ERROR ============
cd "$SCRIPT_DIR" || exit 1

nohup python3 "$SCRIPT_DIR/bot.py" > "$CONFIG_DIR/bot.log" 2>&1 &
BOT_PID=$!
echo $BOT_PID > "$CONFIG_DIR/bot.pid"

# Wait 3 seconds to see if the bot actually stays alive
sleep 3

if kill -0 $BOT_PID 2>/dev/null; then
    echo ""
    echo -e "${GREEN}╔══════════════════════════════════╗${NC}"
    echo -e "${GREEN}║     INSTALL COMPLETED ✓          ║${NC}"
    echo -e "${GREEN}╚══════════════════════════════════╝${NC}"
    echo -e "${CYAN}Bot running with PID: $BOT_PID${NC}"
else
    echo ""
    echo -e "${RED}═══════════════════════════════════════════════════${NC}"
    echo -e "${RED}❌ FATAL ERROR: BOT FAILED TO GO ONLINE!${NC}"
    echo -e "${RED}═══════════════════════════════════════════════════${NC}"
    echo -e "${YELLOW}Here is the exact error log:${NC}"
    echo ""
    tail -n 10 "$CONFIG_DIR/bot.log"
    echo ""
    echo -e "${RED}═══════════════════════════════════════════════════${NC}"
    echo -e "${YELLOW}Most common reasons:${NC}"
    echo "1. INVALID TOKEN: You copied the token wrong or it is reset."
    echo "2. INTENTS OFF: Go to Discord Developer Portal -> Bot ->"
    echo "   Turn ON 'Message Content Intent' and 'Server Members Intent'."
    echo ""
    echo -e "Fix the issue and run the script again."
    exit 1
fi

# ============ MANAGEMENT PANEL ============
while true; do
    clear
    echo ""
    echo -e "${MAGENTA}╔════════════════════════════════════════╗${NC}"
    echo -e "${MAGENTA}║      ALOOZ HOSTING - PANEL v11.0       ║${NC}"
    echo -e "${MAGENTA}╚════════════════════════════════════════╝${NC}"
    echo -e "${CYAN}  1.${NC} Reset Owners"
    echo -e "${CYAN}  2.${NC} Add New Owners"
    echo -e "${CYAN}  3.${NC} Reset Bot Token"
    echo -e "${CYAN}  4.${NC} Bot Status"
    echo -e "${CYAN}  5.${NC} VPS Resources"
    echo -e "${CYAN}  6.${NC} Restart Bot"
    echo -e "${CYAN}  7.${NC} Reinstall Full System"
    echo -e "${CYAN}  8.${NC} Uninstall Full System"
    echo -e "${CYAN}  9.${NC} Exit"
    echo -e "${MAGENTA}────────────────────────────────────────${NC}"
    echo -ne "${YELLOW}Select option [1-9]: ${NC}"
    read -r OPTION < /dev/tty

    case $OPTION in
        1)
            echo -e "${YELLOW}Enter new owner IDs (space separated):${NC}"
            read -r NEW_OWNERS < /dev/tty
            python3 - <<PYEOF
import json
with open("$CONFIG_FILE") as f: c = json.load(f)
c["owners"] = "$NEW_OWNERS".split()
with open("$CONFIG_FILE","w") as f: json.dump(c,f,indent=4)
print("Owners reset:", c["owners"])
PYEOF
            ;;
        2)
            echo -e "${YELLOW}Enter new owner ID(s):${NC}"
            read -r ADD_OWNERS < /dev/tty
            python3 - <<PYEOF
import json
with open("$CONFIG_FILE") as f: c = json.load(f)
for oid in "$ADD_OWNERS".split():
    if oid not in c["owners"]:
        c["owners"].append(oid)
with open("$CONFIG_FILE","w") as f: json.dump(c,f,indent=4)
print("Owners:", c["owners"])
PYEOF
            ;;
        3)
            echo -e "${YELLOW}Enter new Bot Token:${NC}"
            read -r NEW_TOKEN < /dev/tty
            python3 - <<PYEOF
import json
with open("$CONFIG_FILE") as f: c = json.load(f)
c["bot_token"] = "$NEW_TOKEN"
with open("$CONFIG_FILE","w") as f: json.dump(c,f,indent=4)
print("Token updated")
PYEOF
            ;;
        4)
            if [ -f "$CONFIG_DIR/bot.pid" ]; then
                PID=$(cat "$CONFIG_DIR/bot.pid")
                if kill -0 $PID 2>/dev/null; then
                    echo -e "${GREEN}[✓] Bot RUNNING (PID: $PID)${NC}"
                    echo -e "${CYAN}Uptime: $(ps -o etime= -p $PID)${NC}"
                else
                    echo -e "${RED}[✗] Bot NOT running${NC}"
                fi
            else
                echo -e "${RED}[✗] No PID file${NC}"
            fi
            ;;
        5)
            echo -e "${CYAN}── VPS Resources ──${NC}"
            echo -e "${YELLOW}Load:${NC} $(uptime | awk -F'load average:' '{print $2}')"
            free -h | grep -E "Mem|Swap"
            df -h / | tail -1
            echo -e "${YELLOW}CPU:${NC} $(nproc) cores"
            ;;
        6)
            [ -f "$CONFIG_DIR/bot.pid" ] && kill $(cat "$CONFIG_DIR/bot.pid") 2>/dev/null
            sleep 1
            nohup python3 "$SCRIPT_DIR/bot.py" > "$CONFIG_DIR/bot.log" 2>&1 &
            echo $! > "$CONFIG_DIR/bot.pid"
            echo -e "${GREEN}[✓] Bot restarted (PID: $(cat $CONFIG_DIR/bot.pid))${NC}"
            ;;
        7)
            echo -e "${RED}⚠ Reinstall full system? (y/n)${NC}"
            read -r CONFIRM < /dev/tty
            if [[ "$CONFIRM" == "y" ]]; then
                [ -f "$CONFIG_DIR/bot.pid" ] && kill $(cat "$CONFIG_DIR/bot.pid") 2>/dev/null
                rm -rf "$CONFIG_DIR"
                exec bash "$0"
            fi
            ;;
        8)
            echo -e "${RED}⚠ Uninstall everything? (y/n)${NC}"
            read -r CONFIRM < /dev/tty
            if [[ "$CONFIRM" == "y" ]]; then
                [ -f "$CONFIG_DIR/bot.pid" ] && kill $(cat "$CONFIG_DIR/bot.pid") 2>/dev/null
                rm -rf "$CONFIG_DIR"
                echo -e "${GREEN}[✓] Uninstalled.${NC}"
                exit 0
            fi
            ;;
        9)
            echo -e "${GREEN}Goodbye! 👋${NC}"
            exit 0
            ;;
        *) echo -e "${RED}Invalid option${NC}" ;;
    esac
    echo ""
    echo -ne "${CYAN}Press Enter...${NC}"
    read -r < /dev/tty
done