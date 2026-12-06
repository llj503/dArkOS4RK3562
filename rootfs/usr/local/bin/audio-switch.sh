#!/bin/bash
# udev DRM event: keep ~/.asoundrc in sync with the ACTIVE DISPLAY MODE.
# Active mode = content of /boot/rk3562-<dev>.dtb vs /boot/rk3562-<dev>-hdmi.dtb
# (extlinux FDT always points at the slot). <dev> comes from /boot/.console.
# The HDMI template is used only when the rk628 HDMI sound card actually
# exists (rg52mini has no rk628 codec card -> keep the rk817 template).
DEV=$(tr -d '\r\n' < /boot/.console 2>/dev/null)
SLOT="/boot/rk3562-$DEV.dtb"
HDMI_DTB="/boot/rk3562-$DEV-hdmi.dtb"

for i in $(seq 1 10); do
    [ -n "$DEV" ] && [ -r "$SLOT" ] && break
    sleep 1
done

T=/home/ark/.asoundrcbak
if [ -n "$DEV" ] && [ -r "$SLOT" ] && [ -r "$HDMI_DTB" ] \
   && cmp -s "$SLOT" "$HDMI_DTB" \
   && grep -q "rockchiphdmirk" /proc/asound/cards 2>/dev/null; then
    T=/home/ark/.asoundrchdmi
fi
cp "$T" /home/ark/.asoundrc 2>/dev/null
chown ark:ark /home/ark/.asoundrc 2>/dev/null || true
