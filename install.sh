#!/usr/bin/env bash
set -e

# ALOOZ HOSTING large ASCII animation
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

# Detect package manager (universal)
if command -v apt >/dev/null; then PKG="apt"
elif command -v dnf >/dev/null; then PKG="dnf"
elif command -v yum >/dev/null; then PKG="yum"
elif command -v pacman >/dev/null; then PKG="pacman"
else echo "Unsupported package manager"; exit 1; fi

# Install dependencies
$PKG update -y 2>/dev/null || true
$PKG install -y git curl ffmpeg 2>/dev/null || true

# Install Bun (iHorizon runtime)
curl -fsSL https://bun.sh/install | bash
source ~/.bashrc

# Clone iHorizon
git clone https://gitlab.com/ihrz/ihrz.git /opt/ihrz
cd /opt/ihrz
bun install

# Write configuration (correct iHorizon format)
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

# systemd hosting (universal, no Docker dependency)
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

echo "Bot is starting..."

# Launch management panel (correct repo path)
bash <(curl -sL https://raw.githubusercontent.com/skphdgamer1/all-in-on-bot-v1/main/manager.sh)