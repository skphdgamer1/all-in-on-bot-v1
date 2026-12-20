#!/usr/bin/env bash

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
      sed -i "s/token: \".*\"/token: \"$T\"/" /opt/ihrz/config.ts
      sed -i "s/users: \[.*\]/users: [\"$O\"]/" /opt/ihrz/config.ts
      systemctl restart ihrz
      echo "Updated and restarted."
      ;;
    2)
      systemctl status ihrz --no-pager
      ;;
    3)
      echo "--- Memory ---"; free -h
      echo "--- Disk ---"; df -h /
      echo "--- Uptime ---"; uptime
      ;;
    4)
      systemctl restart ihrz
      echo "Restarted."
      ;;
    5)
      read -p "Confirm reinstall? (y/n): " C
      if [[ "$C" == "y" ]]; then
        systemctl stop ihrz
        rm -rf /opt/ihrz /etc/systemd/system/ihrz.service
        bash <(curl -sL https://raw.githubusercontent.com/skphdgamer1/all-in-on-bot-v1/main/install.sh)
      fi
      ;;
    6)
      read -p "Confirm uninstall? (y/n): " C
      if [[ "$C" == "y" ]]; then
        systemctl stop ihrz
        systemctl disable ihrz
        rm -rf /opt/ihrz /etc/systemd/system/ihrz.service
        systemctl daemon-reload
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