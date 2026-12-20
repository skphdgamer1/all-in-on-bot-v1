#!/usr/bin/env bash

export PATH="$HOME/.bun/bin:/usr/local/bin:$PATH"

# Detect backend
if command -v systemctl >/dev/null 2>&1 && systemctl status >/dev/null 2>&1 && [ -f /etc/systemd/system/ihrz.service ]; then
  BACKEND="systemd"
elif command -v pm2 >/dev/null 2>&1; then
  BACKEND="pm2"
else
  BACKEND="nohup"
fi

restart_bot() {
  case $BACKEND in
    systemd)
      systemctl restart ihrz
      ;;
    pm2)
      pm2 restart ihrz 2>/dev/null || pm2 start "$(which bun)" --name ihrz -- start
      ;;
    nohup)
      if [ -f /opt/ihrz/bot.pid ]; then
        kill $(cat /opt/ihrz/bot.pid) 2>/dev/null || true
      fi
      cd /opt/ihrz
      nohup "$(which bun)" start > /opt/ihrz/bot.log 2>&1 &
      echo $! > /opt/ihrz/bot.pid
      ;;
  esac
}

status_bot() {
  case $BACKEND in
    systemd)
      systemctl status ihrz --no-pager
      ;;
    pm2)
      pm2 status ihrz
      ;;
    nohup)
      if [ -f /opt/ihrz/bot.pid ] && kill -0 $(cat /opt/ihrz/bot.pid) 2>/dev/null; then
        echo "Bot is running (PID $(cat /opt/ihrz/bot.pid))"
        echo "--- Last 10 log lines ---"
        tail -n 10 /opt/ihrz/bot.log 2>/dev/null
      else
        echo "Bot is NOT running."
      fi
      ;;
  esac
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
      if [ -f /opt/ihrz/config.ts ]; then
        sed -i "s/token: \".*\"/token: \"$T\"/" /opt/ihrz/config.ts
        sed -i "s/users: \[.*\]/users: [\"$O\"]/" /opt/ihrz/config.ts
        restart_bot
        echo "Updated and restarted."
      else
        echo "config.ts not found!"
      fi
      ;;
    2)
      status_bot
      ;;
    3)
      echo "--- Memory ---"; free -h
      echo "--- Disk ---"; df -h /
      echo "--- Uptime ---"; uptime
      ;;
    4)
      restart_bot
      echo "Restarted."
      ;;
    5)
      read -p "Confirm reinstall? (y/n): " C
      if [[ "$C" == "y" ]]; then
        case $BACKEND in
          systemd) systemctl stop ihrz ;;
          pm2) pm2 delete ihrz 2>/dev/null || true ;;
          nohup) [ -f /opt/ihrz/bot.pid ] && kill $(cat /opt/ihrz/bot.pid) 2>/dev/null || true ;;
        esac
        rm -rf /opt/ihrz /etc/systemd/system/ihrz.service
        bash <(curl -sL https://raw.githubusercontent.com/skphdgamer1/all-in-on-bot-v1/main/install.sh)
        exit 0
      fi
      ;;
    6)
      read -p "Confirm uninstall? (y/n): " C
      if [[ "$C" == "y" ]]; then
        case $BACKEND in
          systemd)
            systemctl stop ihrz
            systemctl disable ihrz
            systemctl daemon-reload
            ;;
          pm2) pm2 delete ihrz 2>/dev/null || true ;;
          nohup) [ -f /opt/ihrz/bot.pid ] && kill $(cat /opt/ihrz/bot.pid) 2>/dev/null || true ;;
        esac
        rm -rf /opt/ihrz /etc/systemd/system/ihrz.service
        echo "Uninstalled."
        exit 0
      fi
      ;;
    7)
      exit 0
      ;;
    *)
      echo "Invalid option."
      ;;
  esac
done