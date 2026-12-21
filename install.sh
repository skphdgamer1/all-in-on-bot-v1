#!/usr/bin/env bash
set -e

clear
echo -e "\033[1;36m"
cat << "EOF"

    ___    __    ____  ____  ________   __  __  ____  ____  _   __ ______
   /   |  / /   / __ \/ __ \/ ____/ /  / / / / / __ \/ __ \/ | / / ____/
  / /| | / /   / / / / / / / /   / /  / /_/ / / / / / /_/ /  |/ / / __
 / ___ |/ /___/ /_/ / /_/ / /___/ /__/ __  / /_/ / _, _/ /|  / /_/ /
/_/  |_/_____/\____/\____/\____/_____/_/ /_/\____/_/ |_/_/ |_/\____/
EOF
echo -e "\033[0m"
sleep 1

read -p "Discord Bot Token: " -s TOKEN; echo
read -p "Owner ID: " OWNER_ID

export PATH="$HOME/.bun/bin:/usr/local/bin:$PATH"

if command -v apt >/dev/null; then PKG="apt"
elif command -v dnf >/dev/null; then PKG="dnf"
elif command -v yum >/dev/null; then PKG="yum"
elif command -v pacman >/dev/null; then PKG="pacman"
else echo "Unsupported package manager"; exit 1; fi

$PKG update -y 2>/dev/null || true
$PKG install -y git curl ffmpeg unzip nodejs npm 2>/dev/null || true

if ! command -v bun >/dev/null 2>&1; then
  curl -fsSL https://bun.sh/install | bash
  export PATH="$HOME/.bun/bin:$PATH"
fi

# Install pm2 (requires Node.js)
if ! command -v pm2 >/dev/null 2>&1; then
  npm install -g pm2 2>/dev/null || bun install -g pm2 2>/dev/null || true
fi

# Clone or update iHorizon
if [ -d /opt/ihrz ]; then
  cd /opt/ihrz
  git pull 2>/dev/null || true
else
  git clone https://gitlab.com/ihrz/ihrz.git /opt/ihrz
  cd /opt/ihrz
fi

bun install

# Key fix: write .env file (not config.ts)
cat > /opt/ihrz/.env <<EOF
BOT_TOKEN=$TOKEN
OWNERS=$OWNER_ID
DEFAULT_PREFIX=?
MESSAGE_COMMANDS_MENTION=true
EOF
chmod 600 /opt/ihrz/.env

# Remove old config.ts to avoid confusion
rm -f /opt/ihrz/config.ts /opt/ihrz/src/files/config.ts 2>/dev/null || true

# Start with pm2, must use --interpreter to specify bun
cd /opt/ihrz
pm2 delete ihrz 2>/dev/null || true
pm2 start . --name ihrz --interpreter ~/.bun/bin/bun
pm2 save || true

echo "Bot started with pm2."

bash <(curl -sL https://raw.githubusercontent.com/skphdgamer1/all-in-on-bot-v1/main/manager.sh)