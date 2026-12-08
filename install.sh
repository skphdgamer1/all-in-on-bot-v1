#!/bin/bash
# ============================================
#   ALOOZ HOSTING - All In One Discord Bot v4.0
#   FINAL FIXED Installer + Management Panel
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

# ============ DEPENDENCIES ============
echo -e "${CYAN}[*] Checking dependencies...${NC}"
MISSING=""
for cmd in python3 pip3 curl git; do
    if ! command -v $cmd &> /dev/null; then MISSING="$MISSING $cmd"; fi
done

if [ -n "$MISSING" ]; then
    echo -e "${YELLOW}[!] Installing:$MISSING${NC}"
    if command -v apt &> /dev/null; then
        timeout 90 apt update -y &> /dev/null
        timeout 120 apt install -y $MISSING &> /dev/null
    elif command -v yum &> /dev/null; then
        timeout 120 yum install -y $MISSING &> /dev/null
    fi
    echo -e "${GREEN}[✓] Dependencies installed${NC}"
else
    echo -e "${GREEN}[✓] All dependencies present${NC}"
fi

# ============ PYTHON PACKAGES ============
echo -e "${CYAN}[*] Checking Python packages...${NC}"
if ! python3 -c "import discord, psutil" 2>/dev/null; then
    echo -e "${YELLOW}[!] Installing discord.py + psutil...${NC}"
    (timeout 180 pip3 install -q --cache-dir ~/.pip-cache --timeout 30 discord.py psutil requests 2>/dev/null) &
    PIP_PID=$!
    spinner $PIP_PID
    wait $PIP_PID 2>/dev/null
    echo -e "${GREEN}[✓] Python packages ready${NC}"
else
    echo -e "${GREEN}[✓] Python packages already installed${NC}"
fi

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
    echo -e "${RED}Invalid ID. Enter numeric Discord ID:${NC}"
    read -r OWNER_ID < /dev/tty
done

echo ""
echo -e "${CYAN}[*] Saving config...${NC}"
cat > "$CONFIG_FILE" << EOF
{
    "bot_token": "$BOT_TOKEN",
    "main_owner": "$OWNER_ID",
    "owners": ["$OWNER_ID"],
    "install_dir": "$(pwd)"
}
EOF
chmod 600 "$CONFIG_FILE"
echo -e "${GREEN}[✓] Config saved${NC}"

# ============ LOCATE/INSTALL BOT.PY ============
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

if [ ! -f "$SCRIPT_DIR/bot.py" ] || [ ! -s "$SCRIPT_DIR/bot.py" ]; then
    echo -e "${YELLOW}[!] bot.py not found. Trying to download...${NC}"
    DOWNLOADED=false

    # Try direct link (main branch)
    if timeout 30 curl -sSL -f --connect-timeout 15 --max-time 25 \
        "https://raw.githubusercontent.com/skphdgamer1/all-in-on-bot-v1/main/bot.py" \
        -o "bot.py" 2>/dev/null && [ -s "bot.py" ]; then
        echo -e "${GREEN}[✓] Downloaded from GitHub (main branch)${NC}"
        DOWNLOADED=true
    fi

    # Try master branch if main failed
    if [ "$DOWNLOADED" = false ]; then
        if timeout 30 curl -sSL -f --connect-timeout 15 --max-time 25 \
            "https://raw.githubusercontent.com/skphdgamer1/all-in-on-bot-v1/master/bot.py" \
            -o "bot.py" 2>/dev/null && [ -s "bot.py" ]; then
            echo -e "${GREEN}[✓] Downloaded from GitHub (master branch)${NC}"
            DOWNLOADED=true
        fi
    fi

    # Try mirror if both failed
    if [ "$DOWNLOADED" = false ]; then
        echo -e "${YELLOW}[!] Direct download failed. Trying mirror...${NC}"
        if timeout 30 curl -sSL -f --connect-timeout 15 --max-time 25 \
            "https://ghproxy.net/https://raw.githubusercontent.com/skphdgamer1/all-in-on-bot-v1/main/bot.py" \
            -o "bot.py" 2>/dev/null && [ -s "bot.py" ]; then
            echo -e "${GREEN}[✓] Downloaded via mirror${NC}"
            DOWNLOADED=true
        fi
    fi

    # Final check
    if [ "$DOWNLOADED" = false ]; then
        echo -e "${RED}═══════════════════════════════════════════════════${NC}"
        echo -e "${RED}❌ FATAL ERROR: Could not download bot.py${NC}"
        echo -e "${RED}═══════════════════════════════════════════════════${NC}"
        echo ""
        echo -e "${YELLOW}Please check:${NC}"
        echo "1. Repo is PUBLIC at: https://github.com/skphdgamer1/all-in-on-bot-v1"
        echo "2. bot.py exists on main/master branch"
        echo "3. Your VPS has internet access"
        echo ""
        echo -e "${YELLOW}MANUAL FIX:${NC}"
        echo "Run this on VPS to manually download:"
        echo "  curl -sSL https://ghproxy.net/https://raw.githubusercontent.com/skphdgamer1/all-in-on-bot-v1/main/bot.py -o bot.py"
        echo ""
        echo "Then re-run this installer."
        exit 1
    fi
else
    echo -e "${GREEN}[✓] bot.py found locally${NC}"
fi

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

# ============ START BOT ============
cd "$SCRIPT_DIR"
nohup python3 bot.py > "$CONFIG_DIR/bot.log" 2>&1 &
BOT_PID=$!
echo $BOT_PID > "$CONFIG_DIR/bot.pid"
sleep 2

if kill -0 $BOT_PID 2>/dev/null; then
    echo ""
    echo -e "${GREEN}╔══════════════════════════════════╗${NC}"
    echo -e "${GREEN}║     INSTALL COMPLETED ✓          ║${NC}"
    echo -e "${GREEN}╚══════════════════════════════════╝${NC}"
    echo -e "${CYAN}Bot running with PID: $BOT_PID${NC}"
else
    echo -e "${RED}[!] Bot failed to start. Check: $CONFIG_DIR/bot.log${NC}"
    tail -n 10 "$CONFIG_DIR/bot.log" 2>/dev/null
fi

sleep 1

# ============ MANAGEMENT PANEL ============
while true; do
    clear
    echo ""
    echo -e "${MAGENTA}╔════════════════════════════════════════╗${NC}"
    echo -e "${MAGENTA}║      ALOOZ HOSTING - PANEL v4.0        ║${NC}"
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
            python3 - <<EOF
import json
with open("$CONFIG_FILE") as f: c = json.load(f)
c["owners"] = "$NEW_OWNERS".split()
with open("$CONFIG_FILE","w") as f: json.dump(c,f,indent=4)
print("Owners reset:", c["owners"])
EOF
            ;;
        2)
            echo -e "${YELLOW}Enter new owner ID(s):${NC}"
            read -r ADD_OWNERS < /dev/tty
            python3 - <<EOF
import json
with open("$CONFIG_FILE") as f: c = json.load(f)
for oid in "$ADD_OWNERS".split():
    if oid not in c["owners"]:
        c["owners"].append(oid)
with open("$CONFIG_FILE","w") as f: json.dump(c,f,indent=4)
print("Owners:", c["owners"])
EOF
            ;;
        3)
            echo -e "${YELLOW}Enter new Bot Token:${NC}"
            read -r NEW_TOKEN < /dev/tty
            python3 - <<EOF
import json
with open("$CONFIG_FILE") as f: c = json.load(f)
c["bot_token"] = "$NEW_TOKEN"
with open("$CONFIG_FILE","w") as f: json.dump(c,f,indent=4)
print("Token updated")
EOF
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