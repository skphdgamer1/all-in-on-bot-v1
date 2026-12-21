#!/usr/bin/env bash
export PATH="$HOME/.bun/bin:/usr/local/bin:$PATH"

restart_bot() {
  pm2 restart ihrz 2>/dev/null || pm2 start /opt/ihrz --name ihrz --interpreter ~/.bun/bin/bun
}

status_bot() {
  pm2 status ihrz
}

while true; do
  echo ""
  echo "=============================="
  echo "   ALOOZ HOSTING - Management"
  echo "=============================="
  echo "1. Reset Bot Token & Owner ID"
  echo "2. Bot Status"
  echo "3. VPS Resources"
  echo "4. Restart Bot"
  echo "5. Reinstall Full System"
  echo "6. Uninstall Full System"
  echo "7. Exit"
  echo "=============================="
  read -p "Select [1-7]: " choice

  case $choice in
    1)
      read -p "New Token: " -s T; echo
      read -p "New Owner ID: " O
      if [ -f /opt/ihrz/.env ]; then
        sed -i "s/^BOT_TOKEN=.*/BOT_TOKEN=$T/" /opt/ihrz/.env
        sed -i "s/^OWNERS=.*/OWNERS=$O/" /opt/ihrz/.env
        restart_bot
        echo "Updated and restarted."
      else
        echo ".env not found!"
      fi
      ;;
    2) status_bot ;;
    3)
      echo "--- Memory ---"; free -h
      echo "--- Disk ---"; df -h /
      echo "--- Uptime ---"; uptime
      ;;
    4) restart_bot; echo "Restarted." ;;
    5)
      read -p "Confirm reinstall? (y/n): " C
      if [[ "$C" == "y" ]]; then
        pm2 delete ihrz 2>/dev/null || true
        rm -rf /opt/ihrz
        bash <(curl -sL https://raw.githubusercontent.com/skphdgamer1/all-in-on-bot-v1/main/install.sh)
        exit 0
      fi
      ;;
    6)
      read -p "Confirm uninstall? (y/n): " C
      if [[ "$C" == "y" ]]; then
        pm2 delete ihrz 2>/dev/null || true
        rm -rf /opt/ihrz
        echo "Uninstalled."
        exit 0
      fi
      ;;
    7) exit 0 ;;
    *) echo "Invalid option." ;;
  esac
done