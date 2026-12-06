#!/bin/bash
# 切换显示输出到内屏（掌机），重启生效。与 /roms2/ports/内屏显示.sh 相同逻辑。
# 若当前已是内屏模式则不做任何事。
CUR=/boot/rk3562-ngp45ht.dtb
HDMI=/boot/rk3562-ngp45ht-hdmi.dtb
if ! cmp -s "$CUR" "$HDMI"; then
    echo "当前已是内屏模式，无需切换。"
    echo "如需重载界面请返回，按 确定 退出。"
    read -r -t 3 _ || true
    exit 0
fi
sudo /usr/local/bin/display-mode panel
sync
sudo reboot
