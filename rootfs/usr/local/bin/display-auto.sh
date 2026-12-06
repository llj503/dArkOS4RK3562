#!/bin/bash
# Auto display mode: unplug HDMI in hdmi mode -> switch to panel (reboot).
# Paused while an emulator/game holds the DRM device (avoids false triggers
# from Vulkan VK_KHR_display games). Plug-back is MANUAL (menu entries).
# Disable with: touch /boot/display-auto.off
DEV=$(tr -d '\r\n' < /boot/.console 2>/dev/null)
CUR="/boot/rk3562-$DEV.dtb"
HDMI="/boot/rk3562-$DEV-hdmi.dtb"
LOG=/boot/display-auto.log

log(){ echo "$(date '+%F %T') $*" >> "$LOG"; sync "$LOG" 2>/dev/null || true; }

edid_ok(){
  timeout 2 /usr/sbin/i2cdump -y -f -r 0-7 6 0x50 2>/dev/null | grep -q "00 ff ff ff"
}

# A DRM client other than EmulationStation means a game/emulator is running.
game_active(){
  local c
  c=$(cat /sys/kernel/debug/dri/0/clients 2>/dev/null) || return 1
  echo "$c" | awk 'NR>1 { if ($1 != "emulationstatio" && $1 != "command" && NF>2) f=1 } END { exit f?0:1 }'
}

sleep 25
no=0
while true; do
  if [ -e /boot/display-auto.off ]; then sleep 10; continue; fi
  if [ ! -e /dev/i2c-6 ]; then sleep 10; continue; fi
  if game_active; then no=0; sleep 5; continue; fi
  if edid_ok; then no=0; else no=$((no+1)); fi
  st=$(cat /sys/class/drm/card0-HDMI-A-1/status 2>/dev/null)
  if [ -n "$DEV" ] && [ -f "$HDMI" ] && [ "$st" = "connected" ] \
     && cmp -s "$CUR" "$HDMI" && [ "$no" -ge 4 ]; then
    log "HDMI unplugged in hdmi mode -> switch to panel + reboot"
    /usr/local/bin/display-mode panel >/dev/null
    sync && reboot && exit 0
  fi
  sleep 5
done
