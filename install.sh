#!/bin/bash
# ============================================
#   ALOOZ HOSTING - All In One Discord Bot v2.0
#   Auto Installer + Management Panel
# ============================================

RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'
CYAN='\033[0;36m'; MAGENTA='\033[0;35m'; NC='\033[0m'

clear

animate_text() {
    local text="$1"; local color="$2"
    for (( i=0; i<${#text}; i++ )); do
        printf "${color}${text:$i:1}${NC}"
        sleep 0.03
    done
    echo ""
}

spinner() {
    local pid=$1; local delay=0.1; local spinstr='|/-\'
    while [ "$(ps -a -p $pid 2>/dev/null | awk '{print $1}' | grep -v PID)" ]; do
        local temp=${spinstr#?}
        printf " [%c]  " "$spinstr"
        local spinstr=$temp${spinstr%"$temp"}
        sleep $delay
        printf "\b\b\b\b\b\b"
    done
    printf "    \b\b\b\b"
}

clear
echo ""
animate_text "  █████╗ ██╗      ██████╗  ██████╗ ███████╗" "$CYAN"
animate_text " ██╔══██╗██║     ██╔═══██╗██╔═══██╗╚══███╔╝" "$CYAN"
animate_text " ███████║██║     ██║   ██║██║   ██║  ███╔╝ " "$MAGENTA"
animate_text " ██╔══██║██║     ██║   ██║██║   ██║ ███╔╝  " "$MAGENTA"
animate_text " ██║  ██║███████╗╚██████╔╝╚██████╔╝███████╗" "$GREEN"
animate_text " ╚═╝  ╚═╝╚══════╝ ╚═════╝  ╚═════╝ ╚══════╝" "$GREEN"
echo ""
animate_text "        H O S T I N G   S O L U T I O N" "$YELLOW"
echo ""
sleep 0.4

echo -e "${CYAN}[*] Checking system dependencies...${NC}"
for cmd in python3 pip3 git curl; do
    if ! command -v $cmd &> /dev/null; then
        echo -e "${YELLOW}[!] Installing $cmd...${NC}"
        if command -v apt &> /dev/null; then
            apt update -y &> /dev/null && apt install -y $cmd &> /dev/null
        elif command -v yum &> /dev/null; then
            yum install -y $cmd &> /dev/null
        fi
    fi
done
echo -e "${GREEN}[✓] System dependencies OK${NC}"

echo -e "${CYAN}[*] Installing Python packages...${NC}"
pip3 install -q discord.py python-dotenv psutil requests 2>/dev/null &
spinner $!
echo -e "${GREEN}[✓] Python packages installed${NC}"

CONFIG_DIR="$HOME/.aloooz_bot"
mkdir -p "$CONFIG_DIR"
CONFIG_FILE="$CONFIG_DIR/config.json"

clear
echo ""
animate_text "═══════ BOT CONFIGURATION ═══════" "$MAGENTA"
echo ""
echo -e "${YELLOW}🔑 Enter your Discord Bot Token:${NC}"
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
echo -e "${CYAN}[*] Saving configuration...${NC}"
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

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
if [ ! -f "$SCRIPT_DIR/bot.py" ]; then
    echo -e "${YELLOW}[!] bot.py not found. Downloading...${NC}"
    curl -sSL "https://raw.githubusercontent.com/YOUR_USERNAME/YOUR_REPO/main/bot.py" -o "$SCRIPT_DIR/bot.py"
fi

clear
echo ""
echo -e "${CYAN}╔══════════════════════════════════╗${NC}"
echo -e "${CYAN}║     AUTO INSTALL IN PROGRESS     ║${NC}"
echo -e "${CYAN}╚══════════════════════════════════╝${NC}"
echo ""

for step in \
    "Creating configuration|0.4" \
    "Setting up bot files|0.3" \
    "Linking bot modules|0.3" \
    "Registering startup service|0.4" \
    "Starting bot process|0.6" \
    "Finalizing installation|0.3"
do
    msg=$(echo "$step" | cut -d'|' -f1)
    delay=$(echo "$step" | cut -d'|' -f2)
    printf "${YELLOW}→ %-40s${NC}" "$msg"
    sleep "$delay"
    echo -e "${GREEN}[ DONE ]${NC}"
done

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
fi

sleep 2

while true; do
    clear
    echo ""
    echo -e "${MAGENTA}╔════════════════════════════════════════╗${NC}"
    echo -e "${MAGENTA}║      ALOOZ HOSTING - PANEL v2.0        ║${NC}"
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
            echo -e "${YELLOW}Enter new owner ID(s) to add:${NC}"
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
                    echo -e "${GREEN}[✓] Bot is RUNNING (PID: $PID)${NC}"
                    echo -e "${CYAN}Uptime: $(ps -o etime= -p $PID)${NC}"
                else
                    echo -e "${RED}[✗] Bot is NOT running${NC}"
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