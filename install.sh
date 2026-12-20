#!/usr/bin/env bash
set -e

# ==========================================
# ALOOZ HOSTING - All-in-One Auto Installer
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

# Interactive Input
read -p "Discord Bot Token: " -s TOKEN; echo
read -p "Owner ID: " OWNER_ID

# Ensure PATH includes bun
export PATH="$HOME/.bun/bin:/usr/local/bin:$PATH"

# Detect package manager
if command -v apt >/dev/null; then PKG="apt"
elif command -v dnf >/dev/null; then PKG="dnf"
elif command -v yum >/dev/null; then PKG="yum"
elif command -v pacman >/dev/null; then PKG="pacman"
else echo "Unsupported package manager"; exit 1; fi

# Install dependencies (Node.js & npm added for pm2 compatibility)
echo "Installing system dependencies..."
$PKG update -y 2>/dev/null || true
$PKG install -y git curl ffmpeg unzip nodejs npm 2>/dev/null || true

# Install Bun
if ! command -v bun >/dev/null 2>&1; then
  curl -fsSL https://bun.sh/install | bash
  export PATH="$HOME/.bun/bin:$PATH"
fi

# Force symlink node -> bun (and backup real node if needed, or use real node)
if [ -x "$(command -v node)" ]; then
  echo "Node.js is available: $(node -v)"
else
  echo "Creating symlink node -> bun..."
  mkdir -p /usr/local/bin
  ln -sf "$(which bun)" /usr/local/bin/node
fi

# Ensure npm/pm2 works
if command -v npm >/dev/null 2>&1; then
  if ! command -v pm2 >/dev/null 2>&1; then
    npm install -g pm2 2>/dev/null || bun add -g pm2 2>/dev/null || true
  fi
fi

# Clone iHorizon
if [ -d /opt/ihrz ]; then
  echo "Existing /opt/ihrz found, pulling latest or skipping clone..."
  cd /opt/ihrz
  git pull 2>/dev/null || true
else
  git clone https://gitlab.com/ihrz/ihrz.git /opt/ihrz
  cd /opt/ihrz
fi

# Install packages with Bun
echo "Installing bot dependencies..."
bun install

# Write Configuration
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

# Start Bot
if command -v systemctl >/dev/null 2>&1 && systemctl status >/dev/null 2>&1; then
  echo "systemd detected, configuring service..."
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
  echo "systemd not available, using pm2 / nohup..."
  if command -v pm2 >/dev/null 2>&1; then
    cd /opt/ihrz
    pm2 delete ihrz 2>/dev/null || true
    pm2 start "$(which bun)" --name ihrz -- start
    pm2 save || true
  else
    echo "pm2 unavailable, using nohup fallback..."
    cd /opt/ihrz
    if [ -f bot.pid ]; then kill $(cat bot.pid) 2>/dev/null || true; fi
    nohup "$(which bun)" start > /opt/ihrz/bot.log 2>&1 &
    echo $! > /opt/ihrz/bot.pid
    echo "Bot started with PID $(cat /opt/ihrz/bot.pid). Logs: /opt/ihrz/bot.log"
  fi
fi

echo "Bot installation and startup complete."

# Launch Management Panel
bash <(curl -sL https://raw.githubusercontent.com/skphdgamer1/all-in-on-bot-v1/main/manager.sh)