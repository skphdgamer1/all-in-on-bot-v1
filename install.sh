#!/usr/bin/env bash
set -e

# ==========================================
# ALOOZ HOSTING - Full Auto Installer
# ==========================================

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

# Interactive input
read -p "Discord Bot Token: " -s TOKEN; echo
read -p "Owner ID: " OWNER_ID

# Detect package manager
if command -v apt >/dev/null; then PKG="apt"
elif command -v dnf >/dev/null; then PKG="dnf"
elif command -v yum >/dev/null; then PKG="yum"
elif command -v pacman >/dev/null; then PKG="pacman"
else echo "Unsupported package manager"; exit 1; fi

# Install dependencies
$PKG update -y 2>/dev/null || true
$PKG install -y git curl ffmpeg unzip 2>/dev/null || true

# Install Bun
if ! command -v bun >/dev/null 2>&1; then
  curl -fsSL https://bun.sh/install | bash
fi
export PATH="$HOME/.bun/bin:$PATH"
source ~/.bashrc 2>/dev/null || true

# Ensure node symlink for pm2
if [ ! -e /usr/local/bin/node ]; then
  ln -s "$(which bun)" /usr/local/bin/node 2>/dev/null || true
fi

# Clone iHorizon
if [ -d /opt/ihrz ]; then
  echo "Existing /opt/ihrz found, skipping clone."
else
  git clone https://gitlab.com/ihrz/ihrz.git /opt/ihrz
fi
cd /opt/ihrz
bun install || true

# Write config
cat > /opt/ihrz/config.ts <<EOF
export default {
  discord: {
    token: "$TOKEN",
    phonePresence: true
  },
  owners: {
    users: ["$OWNER_ID"]
  },
  core: {
    devMode: false
  },
  database: {
    method: "sqlite"
  }
}
EOF
chmod 600 /opt/ihrz/config.ts

# Start bot
if command -v systemctl >/dev/null 2>&1; then
  echo "systemd detected, using systemd..."
  cat > /etc/systemd/system/ihrz.service <<EOF
[Unit]
Description=iHorizon Discord Bot
After=network.target

[Service]
Type=simple
WorkingDirectory=/opt/ihrz
ExecStart=$(which bun) start
Restart=always
RestartSec=10

[Install]
WantedBy=multi-user.target
EOF
  systemctl daemon-reload
  systemctl enable --now ihrz
else
  echo "systemd not found, using pm2..."
  if ! command -v pm2 >/dev/null 2>&1; then
    bun add -g pm2 2>/dev/null || true
  fi

  # Try pm2 first
  if command -v pm2 >/dev/null 2>&1; then
    cd /opt/ihrz
    pm2 delete ihrz 2>/dev/null || true
    pm2 start "$(which bun)" --name ihrz -- start || true
    pm2 save || true
  else
    # Fallback: nohup background
    echo "pm2 unavailable, using nohup..."
    cd /opt/ihrz
    nohup "$(which bun)" start > /opt/ihrz/bot.log 2>&1 &
    echo $! > /opt/ihrz/bot.pid
  fi
fi

echo "Bot is starting..."

# Launch manager
bash <(curl -sL https://raw.githubusercontent.com/skphdgamer1/all-in-on-bot-v1/main/manager.sh)