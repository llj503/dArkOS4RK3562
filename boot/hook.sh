#!/bin/bash
# ============================================================
# dArkOS 开机钩子 (arkos4clone clone.sh 结构的 rk3562 实现)
#
# 原版机制 (对齐 ~/arkos4clone/boot/dArkOS/clone.sh):
#   * 首启: firstboot.sh 先跑本脚本 → 写 .console/hostname → 全量 quirks
#     应用 → expandtoexfat.sh 扩容并解包 /roms.tar → 本脚本被提升为
#     /boot/firstboot.sh, firstboot.service **不关闭** → 每次开机都执行
#   * 每次开机: console_detect -b (读 extlinux 里的 FDT → 设备名) 与
#     /boot/.console 比较 —— **DTB 变化检测**; dtbselector 换 FDT 后
#     新设备名 != .console 旧值 → 触发全量 quirks 应用
#   * runtime device-tree model 与 .console 不一致同样触发
#
# 分工 (两条执行路径, 不要混):
#   A. 仅首启/换机型 (main 的 if/elif 分支 → apply_all_quirks):
#      hostname、RA/ES/PPSSPP 输入配置、SDL 旋转库、语言+gamelist、
#      ogage 热键、RetroArch 摇杆轴号、私编中文 DuckStation 安装。
#      换语言 = dtbselector 改 FDT/写 .cn → 换机型 → 这里重新应用。
#   B. 每次开机 (main 末尾): 只做"状态被内核/devicefs 重置"的项 —
#      /dev/uinput 权限、Vita3K 热键缺失兜底、WiFi 驱动、rk817 关机/音频、
#      fontconfig 缓存、ldconfig、RA duckstation 核心 BIOS 路径。
#   扩容/ROM 解包只由 expandtoexfat.sh 负责 (它自带的 fast-path 会在
#   p5 已是 exfat 且上次扩容完整时把自己提升 hook 并退出), 本脚本不碰.
#   背光/色温由 brightness-watch.service 开机恢复并常驻保存.
#   DuckStation / ARMSX2 热键由各自启动器在每次启动时写 (模拟器会重写 ini).
#
# 机型专属文件放在 /home/ark/.quirks, 由 sync_image.sh 同步进镜像.
# 日志: /boot/hook_log.txt
# ============================================================

QUIRKS_DIR="/home/ark/.quirks"
CONSOLE_FILE="/boot/.console"
CONSOLE_DETECT="/usr/local/bin/console_detect"
LOG_FILE="/boot/hook_log.txt"

if [[ $EUID -ne 0 ]]; then
  echo "[hook.sh] 需要 root: sudo $0"
  exit 1
fi

: > "$LOG_FILE" 2>/dev/null || true
msg()  { echo "[hook.sh] $*" | tee -a "$LOG_FILE" >/dev/null; echo "[hook.sh] $*"; sync "$LOG_FILE" 2>/dev/null || sync; }
warn() { echo "[hook.sh][WARN] $*" | tee -a "$LOG_FILE" >&2; sync "$LOG_FILE" 2>/dev/null || sync; }

# ==================== 设备检测 ====================
DEVICE_NAME=""
SCREEN_WIDTH=640
SCREEN_HEIGHT=480
JOYSTICK_COUNT=2
HOTKEY_TYPE="happy5"
SCREEN_ROTATION=0
LED_TYPE="unsupported"

SDL2_VERSION="libSDL2-2.0.so.0.3200.10"
SDL3_VERSION="libSDL3.so.0.4.20"

detect_device() {
  if [[ -x "$CONSOLE_DETECT" ]]; then
    eval "$("$CONSOLE_DETECT" -s)"
    msg "Device: $DEVICE_NAME, ${SCREEN_WIDTH}x${SCREEN_HEIGHT}, joy=$JOYSTICK_COUNT, hotkey=$HOTKEY_TYPE, rot=$SCREEN_ROTATION, led=$LED_TYPE"
    # HDMI 显示模式：dtb 槽内容 == {dev}-hdmi.dtb 时横屏不受面板旋转影响。
    # 旋转基准仍取自 console_detect（按机型），仅 HDMI 模式覆盖为 0。
    local slot="/boot/rk3562-${DEVICE_NAME}.dtb"
    local hdmi_dtb="/boot/rk3562-${DEVICE_NAME}-hdmi.dtb"
    if [[ -f "$slot" && -f "$hdmi_dtb" ]] && cmp -s "$slot" "$hdmi_dtb"; then
        SCREEN_ROTATION=0
        msg "Display mode: HDMI (rotation forced to 0)"
    fi
  else
    warn "console_detect not found, using defaults"
    DEVICE_NAME="r36s"
  fi
}

get_console_label() {
  tr -d '\r\n' < "$CONSOLE_FILE" 2>/dev/null || true
}

# ==================== 工具函数 ====================
cp_if_exists() {
  local src="$1" dst="$2" isfile="${3:-no}"
  [[ -e "$src" ]] || { warn "Source not found: $src"; return 1; }
  if [[ "$isfile" == "yes" ]]; then
    mkdir -p "$(dirname "$dst")"
    rm -f "$dst" 2>/dev/null || true
    cp -L "$src" "$dst" 2>/dev/null || install -m 0755 -D "$src" "$dst"
    chmod 0755 "$dst" 2>/dev/null || true
  else
    mkdir -p "$dst"
    cp -a "$src" "$dst/"
    chmod -R 0755 "$dst" 2>/dev/null || true
  fi
  chown -R 1000:1000 "$dst" 2>/dev/null || true
  msg "Copied: $src -> $dst"
}

set_hostname() {
  local dev="$1" changed="no"
  [ -n "$dev" ] || return 0

  if [ "$(cat /etc/hostname 2>/dev/null)" != "$dev" ]; then
    echo "$dev" > /etc/hostname 2>/dev/null && changed="yes"
  fi

  if ! grep -qxE "127\.0\.1\.1[[:space:]]+$dev([[:space:]]|$)" /etc/hosts 2>/dev/null; then
    sed -i -E '/^[[:space:]]*127\.0\.1\.1[[:space:]]/d' /etc/hosts 2>/dev/null || true
    echo "127.0.1.1    $dev" >> /etc/hosts 2>/dev/null || true
    changed="yes"
  fi

  # sudo/PAM resolves the *running* hostname, so update the kernel name too.
  if [ "$(hostname 2>/dev/null)" != "$dev" ]; then
    echo "$dev" > /proc/sys/kernel/hostname 2>/dev/null || true
    changed="yes"
  fi

  [ "$changed" = "yes" ] && msg "Hostname -> $dev"
}

# ==================== 配置应用 ====================
# 热键按钮: MODE(Guide) = 10, SELECT(Back) = 8; 其它机型保持 cfg 原值
apply_ra_hotkey() {
  local btn=""
  case "${HOTKEY_TYPE:-}" in
    mode)   btn="10" ;;
    select) btn="8"  ;;
    *)      return 0 ;;
  esac

  local f
  for f in "/home/ark/.config/retroarch/retroarch.cfg" \
           "/home/ark/.config/retroarch32/retroarch.cfg"; do
    [[ -f "$f" ]] || continue
    if grep -qE '^input_enable_hotkey_btn[[:space:]]*=' "$f"; then
      sed -i -E "s|^input_enable_hotkey_btn[[:space:]]*=.*|input_enable_hotkey_btn = \"$btn\"|" "$f"
    else
      printf '\ninput_enable_hotkey_btn = "%s"\n' "$btn" >> "$f"
    fi
    chown 1000:1000 "$f" 2>/dev/null || true
  done
  msg "RetroArch hotkey: $HOTKEY_TYPE -> btn $btn"
}

# ogage 全局热键: 与 arkos4clone 一致, 按机型只写一个 HOTKEY,
# 不再同时挂 HAPPY1/SELECT/MODE 三个候选 (会误触)
apply_ogage_hotkey() {
  local btn f=/home/ark/ogage.conf changed="no"
  case "${HOTKEY_TYPE:-}" in
    mode)   btn="BTN_MODE" ;;
    select) btn="BTN_SELECT" ;;
    happy5) btn="BTN_TRIGGER_HAPPY5" ;;
    *)      return 0 ;;
  esac
  [ -f "$f" ] || return 0

  if ! grep -q "^HOTKEY=$btn$" "$f"; then
    sed -i -E '/^HOTKEY[0-9]?=/d' "$f" 2>/dev/null || true
    sed -i "1i HOTKEY=$btn" "$f" 2>/dev/null || true
    changed="yes"
  fi

  # 风扇切换 (热键+START): console_detect 报告有 pwm-fan 的机型才启用
  local fan="no"
  [[ "${FAN:-no}" == "yes" ]] && fan="yes"
  if [ "$fan" = "yes" ]; then
    grep -q '^FAN_TOGGLE=yes$' "$f" || {
      sed -i '/^FAN_TOGGLE=/d' "$f" 2>/dev/null || true
      sed -i "1i FAN_TOGGLE=yes" "$f" 2>/dev/null || true
      changed="yes"
    }
  elif grep -q '^FAN_TOGGLE=' "$f"; then
    sed -i '/^FAN_TOGGLE=/d' "$f" 2>/dev/null || true
    changed="yes"
  fi

  chown 1000:1000 "$f" 2>/dev/null || true
  [ "$changed" = "yes" ] && systemctl is-active --quiet ogage && systemctl restart ogage
  msg "ogage hotkey: $btn, fan-toggle: $fan"
}

apply_input() {
  msg "apply_input"
  cp_if_exists "$QUIRKS_DIR/retroarch64.cfg" "/home/ark/.config/retroarch/retroarch.cfg" "yes" || true
  cp_if_exists "$QUIRKS_DIR/retroarch32.cfg" "/home/ark/.config/retroarch32/retroarch.cfg" "yes" || true
  apply_ra_hotkey
  cp_if_exists "$QUIRKS_DIR/es_input.cfg" "/etc/emulationstation/es_input.cfg" "yes" || true
}


# ==================== 国际化 ====================
# PC 端 dtb 选择器选择中文时写 /boot/.cn; 只在首启/切换设备应用 (不每启重放)
apply_localization() {
  local lang="$1" es_lang ra_lang ppsspp_lang ppsspp_from
  case "$lang" in
    cn) es_lang="zh-CN"; ra_lang="12"; ppsspp_lang="zh_CN"; ppsspp_from="en_US" ;;
    en) es_lang="en";    ra_lang="0";  ppsspp_lang="en_US"; ppsspp_from="zh_CN" ;;
    *)  return 0 ;;
  esac
  msg "Applying $lang localization"

  # EmulationStation
  local es_cfg="/home/ark/.emulationstation/es_settings.cfg"
  if [ ! -f "$es_cfg" ]; then
    mkdir -p "$(dirname "$es_cfg")"
    printf '<?xml version="1.0"?>\n' > "$es_cfg"
  fi
  if [ -f "$es_cfg" ]; then
    if grep -q '<string name="Language"' "$es_cfg"; then
      sed -i "s|<string name=\"Language\" value=\"[^\"]*\"|<string name=\"Language\" value=\"$es_lang\"|" "$es_cfg" 2>/dev/null || true
    else
      printf '<string name="Language" value="%s" />\n' "$es_lang" >> "$es_cfg"
    fi
    chown 1000:1000 "$es_cfg" 2>/dev/null || true
    if grep -q "<string name=\"Language\" value=\"$es_lang\"" "$es_cfg"; then
      msg "ES language: $es_lang"
    else
      warn "ES language write failed: $es_cfg"
    fi
  fi

  # 其它脚本/启动器用这个标记判断中文
  mkdir -p /home/ark/.config
  if [ "$lang" = "cn" ]; then
    touch /home/ark/.config/.cn
    chown 1000:1000 /home/ark/.config/.cn 2>/dev/null || true
  else
    rm -f /home/ark/.config/.cn
  fi

  # RetroArch / RetroArch32 (user_language: 12 = 简体中文)
  local cfg
  for cfg in /home/ark/.config/retroarch/retroarch.cfg \
             /home/ark/.config/retroarch32/retroarch.cfg; do
    [ -f "$cfg" ] || continue
    if grep -q '^user_language[[:space:]]*=' "$cfg"; then
      sed -i -E "s|^user_language[[:space:]]*=.*|user_language = \"$ra_lang\"|" "$cfg" 2>/dev/null || true
    else
      printf '\nuser_language = "%s"\n' "$ra_lang" >> "$cfg"
    fi
    chown 1000:1000 "$cfg" 2>/dev/null || true
  done

  # PPSSPP (与 arkos4clone 一致: 只替换语言那一行)
  local dir ini
  for dir in /opt/ppsspp/backupforromsfolder/ppsspp/PSP/SYSTEM \
             /roms/psp/ppsspp/PSP/SYSTEM \
             /roms2/psp/ppsspp/PSP/SYSTEM; do
    [ -d "$dir" ] || continue
    for ini in ppsspp.ini ppsspp.ini.go ppsspp.ini.sdl; do
      [ -f "$dir/$ini" ] || continue
      sed -i "s/Language = $ppsspp_from/Language = $ppsspp_lang/g" "$dir/$ini" 2>/dev/null || true
    done
  done
  msg "Localization: ES=$es_lang RA=$ra_lang PPSSPP=$ppsspp_lang"
}

# 私编中文包 (不随镜像发布): /boot/.cn 存在且 boot 分区放了
# chinese-private.tar.xz 时, 安装 duckstation-mini-zh-private -> /opt,
# 3dsdec -> /usr/local/bin (3DS 解密/字体/DLC 依赖它; 没有时启动器只跑已解密镜像).
# 删掉压缩包或选 English 下次开机即恢复公开镜像状态.
DS_PRIV_DIR=/opt/duckstation-mini-zh-private
TOOL_DST=/usr/local/bin/3dsdec
TOOL_STAMP=/usr/local/bin/.3dsdec.private
PRIV_STAMP=/opt/.chinese-private
install_private_roms() {
  local src=/opt/.chinese-private-roms
  [ -d "$src" ] || return 0
  [ -d /roms ] || return 0
  cp -rn "$src"/. /roms/ 2>/dev/null || true
  chown -R ark:ark /roms/pico-8 2>/dev/null || true
}

install_private_bios() {
  local src=/opt/.chinese-private-bios d
  [ -d "$src" ] || return 0
  for d in /roms/bios /roms2/bios; do
    [ -d "$(dirname "$d")" ] || continue
    mkdir -p "$d" 2>/dev/null || continue
    cp -n "$src"/* "$d"/ 2>/dev/null || true
    chown ark:ark "$d"/* 2>/dev/null || true
  done
}

apply_private_chinese() {
  local t="" stamp td
  if [ ! -f /boot/.cn ]; then
    if [ -f "$DS_PRIV_DIR/.archive" ]; then
      rm -rf "$DS_PRIV_DIR"
      msg "Private duckstation-mini-zh removed (language not zh-CN)"
    fi
    if [ -f "$TOOL_STAMP" ]; then
      rm -f "$TOOL_DST" "$TOOL_STAMP"
      msg "Private 3dsdec removed (language not zh-CN)"
    fi
    rm -f "$PRIV_STAMP"
    return 0
  fi
  t=/boot/chinese-private.tar.xz
  [ -f "$t" ] || return 0
  stamp="$(basename "$t")-$(stat -c %s "$t" 2>/dev/null)"
  [ "$(cat "$PRIV_STAMP" 2>/dev/null)" = "$stamp" ] && return 0

  msg "Installing private Chinese package from $t"
  td=/opt/.chinese-private.tmp
  rm -rf "$td"
  mkdir -p "$td" || return 1
  if ! tar -xf "$t" -C "$td"; then
    warn "extract failed: $t (需要 /opt 有足够空间)"
    rm -rf "$td"
    return 1
  fi

  if [ -d "$td/duckstation-mini-zh-private" ]; then
    rm -rf "$DS_PRIV_DIR"
    mv "$td/duckstation-mini-zh-private" "$DS_PRIV_DIR"
    chmod -R 777 "$DS_PRIV_DIR" 2>/dev/null || true
    printf '%s\n' "$stamp" > "$DS_PRIV_DIR/.archive"
  fi
  if [ -f "$td/3dsdec" ]; then
    cp -f "$td/3dsdec" "$TOOL_DST"
    chmod 755 "$TOOL_DST"
    printf '%s\n' "$stamp" > "$TOOL_STAMP"
    msg "Installed private 3dsdec"
  fi
  if [ -d "$td/bios" ]; then
    rm -rf /opt/.chinese-private-bios
    mkdir -p /opt/.chinese-private-bios
    cp -f "$td/bios"/* /opt/.chinese-private-bios/ 2>/dev/null || true
    if [ "$(stat -f -c %T /roms 2>/dev/null)" = "exfat" ]; then
      install_private_bios
      msg "Installed 3DS BIOS/keys into /roms/bios"
    else
      warn "3DS BIOS staged; /roms not expanded yet, will install next boot"
    fi
  fi
  if [ -d "$td/roms" ]; then
    rm -rf /opt/.chinese-private-roms
    mkdir -p /opt/.chinese-private-roms
    cp -a "$td/roms/." /opt/.chinese-private-roms/ 2>/dev/null || true
    if [ "$(stat -f -c %T /roms 2>/dev/null)" = "exfat" ]; then
      install_private_roms
      msg "Installed private ROM payload into /roms (pico-8)"
    else
      warn "private ROM payload staged; /roms not expanded yet, will install next boot"
    fi
  fi
  rm -rf "$td"
  printf '%s\n' "$stamp" > "$PRIV_STAMP"
  # 一次性输入: 装好后删掉 boot 分区上的压缩包, 不再长期占用
  rm -f "$t" 2>/dev/null && msg "Removed $t after install"
  sync
  msg "Private Chinese package installed: $stamp"
}

apply_es_setting() {
  msg "apply_es_setting"
  local target="/home/ark/.emulationstation/es_settings.cfg"
  local per_device="$QUIRKS_DIR/${DEVICE_NAME}/es_settings.cfg"
  local src="$QUIRKS_DIR/es_settings.cfg"

  # 机型专属配置优先
  [[ -f "$per_device" ]] && src="$per_device"

  # 覆盖前保留一份原始配置 (只存一次)
  [[ -f "$target" && ! -f "$target.orig" ]] && cp -f "$target" "$target.orig" 2>/dev/null || true

  if [[ -f "$src" ]]; then
    cp_if_exists "$src" "$target" "yes" || true

    # 语言跟随 /home/ark/.config/.cn 标记: 中文 -> zh-CN, 否则 en
    if [[ -f "$target" ]]; then
      if [[ -f /home/ark/.config/.cn ]]; then
        sed -i 's|name="Language" value="[^"]*"|name="Language" value="zh-CN"|' "$target" 2>/dev/null || true
        sudo rm -f /etc/localtime || true
        ln -sf "/usr/share/zoneinfo/Asia/Shanghai" /etc/localtime || true
      else
        sed -i 's|name="Language" value="[^"]*"|name="Language" value="en"|' "$target" 2>/dev/null || true
      fi

      # 音量走 codec 的 DAC (Master 是只读占位控件, ES 写不进去)
      if ! grep -q 'name="AudioDevice"' "$target"; then
        sed -i '1a <string name="AudioDevice" value="DAC" />' "$target" 2>/dev/null || true
      fi
    fi
  fi
}

apply_sdl_rotation() {
  local angle="$1"
  local suffix="norotate"
  [[ "$angle" != "0" ]] && suffix="rotate${angle}"
  msg "SDL rotation: $suffix"

  local -a dirs=(
    "/usr/lib/aarch64-linux-gnu:$QUIRKS_DIR/rotate/sdl2/64"
    "/usr/lib/arm-linux-gnueabihf:$QUIRKS_DIR/rotate/sdl2/32"
    "/usr/lib/aarch64-linux-gnu:$QUIRKS_DIR/rotate/sdl3/64"
    "/usr/lib/arm-linux-gnueabihf:$QUIRKS_DIR/rotate/sdl3/32"
  )
  local entry dir srcdir src target base f
  for entry in "${dirs[@]}"; do
    IFS=: read -r dir srcdir <<< "$entry"   # 只读两段
    [[ -d "$dir" ]] || continue
    src=""
    for f in "$srcdir"/*."$suffix"; do
      [[ -f "$f" ]] && { src="$f"; break; }
    done
    if [[ -z "$src" ]]; then
      warn "variant missing: $srcdir/*.$suffix ($dir keeps current)"
      continue
    fi
    base="$(basename "$src")"
    base="${base%.$suffix}"                 # 去掉 .norotate / .rotate90
    target="$dir/$base"
    rm -f "$target"
    if cp "$src" "$target"; then
      msg "installed $suffix -> $target"
    else
      warn "copy failed: $src"
    fi
  done

  msg "rebuilding SDL soname links"
  local d
  for d in /usr/lib/aarch64-linux-gnu /usr/lib/arm-linux-gnueabihf; do
    [[ -d "$d" ]] || continue
    ln -sfn "$SDL2_VERSION" "$d/libSDL2-2.0.so.0"
    ln -sfn "libSDL2-2.0.so.0" "$d/libSDL2-2.0.so"
    ln -sfn "libSDL2-2.0.so" "$d/libSDL2.so"
    ln -sfn "$SDL3_VERSION" "$d/libSDL3.so.0"
    ln -sfn "libSDL3.so.0" "$d/libSDL3.so"
  done
}

apply_tools_gamelist() {
  # /opt/system 工具菜单的显示名: 中文/英文两份 gamelist 放在 quirks 里,
  # 只在首启和切换设备时按 /boot/.cn 选一份复制成 /opt/system/gamelist.xml
  local lang="$1" src="$QUIRKS_DIR/option-gamelist-$1.xml"
  [[ -f "$src" ]] || { warn "gamelist missing: $src"; return 0; }
  cp_if_exists "$src" "/opt/system/gamelist.xml" "yes" || true
  chown 0:0 /opt/system/gamelist.xml 2>/dev/null || true
  msg "Tools gamelist: $lang"
}

apply_armsx2_hotkeys() {
  local hk line f
  case "${HOTKEY_TYPE:-}" in
    select) hk="SDL-0/Back"  ;;
    mode)   hk="SDL-0/Guide" ;;
    happy5) hk="SDL-0/Misc1" ;;
    *)      return 0 ;;
  esac
  line="OpenPauseMenu = $hk & SDL-0/FaceNorth"
  for f in /roms/ps2/armsx2/.config/ARMSX2/inis/PCSX2.ini \
           /roms2/ps2/armsx2/.config/ARMSX2/inis/PCSX2.ini; do
    [ -f "$f" ] || continue
    sed -i -E '/^OpenPauseMenu[[:space:]]*=/d' "$f" 2>/dev/null || true
    if grep -q '^\[Hotkeys\]' "$f" 2>/dev/null; then
      awk -v l="$line" '{ print } /^\[Hotkeys\]/{ print l }' "$f" > "$f.tmp" && mv "$f.tmp" "$f"
    else
      printf '\n[Hotkeys]\n%s\n' "$line" >> "$f"
    fi
    chown 1000:1000 "$f" 2>/dev/null || true
  done
  msg "ARMSX2 hotkey: $hk + Y"
}

apply_all_quirks() {
  msg "Applying quirks for: $DEVICE_NAME"
  [[ -d "$QUIRKS_DIR" ]] || { warn "QUIRKS_DIR missing: $QUIRKS_DIR"; return 0; }
  apply_input
  apply_es_setting
  apply_sdl_rotation "$SCREEN_ROTATION"
  if [[ -f /boot/.cn ]]; then
    apply_localization cn
    apply_tools_gamelist cn
  else
    apply_localization en
    apply_tools_gamelist en
  fi
  # 以下三项都只跟"机型/语言"有关, 只在首启/换机型时写 (语言变化同样走
  # dtbselector -> 换机型 -> 这里重新应用):
  #   ogage 全局热键、RetroArch 摇杆/扳机轴号、私编中文 DuckStation 安装
  apply_ogage_hotkey
  apply_retroarch_axes
  apply_armsx2_hotkeys
  apply_private_chinese
}

# ==================== 附加处理 ====================
# WiFi 驱动加载, 交给 wifi-load.sh 在后台完成 (不阻塞 firstboot/ES)。
#
# 为什么不能靠 udev 自动加载:
#   1) SDIO 芯片的上电脚由驱动 probe 时拉高, 没驱动就不会枚举, 也就没有
#      sdio: modalias (自举死锁);
#   2) aic8800_bsp 必须在 fdrv 之前, USB loader 也必须在 fdrv_usb 之前,
#      modalias 推导不出这种顺序;
#   3) 一个镜像多机型, 静态 modules-load.d 无法按 DTB 选栈。
#
# 用 systemd-run 而不是 nohup &: firstboot.service 是 oneshot, 默认
# KillMode=control-group, hook 退出时同 cgroup 的后台进程会被清理;
# --no-block 让 systemd 立即返回, 由 PID1 托管这个瞬时 unit.
load_wifi_modules() {
  if command -v systemd-run >/dev/null 2>&1; then
    if systemd-run --unit=wifi-load --collect --no-block \
        /usr/local/bin/wifi-load.sh >/dev/null 2>&1; then
      msg "WiFi: loading in background (wifi-load)"
      return 0
    fi
  fi
  # 没有 systemd-run 时退回同步加载, 保证 WiFi 可用
  /usr/local/bin/wifi-load.sh || true
  msg "WiFi: loaded synchronously"
}

apply_fc_cache() {
  if [ ! -d /var/cache/fontconfig ] || ! ls /var/cache/fontconfig/* >/dev/null 2>&1; then
    fc-cache -f >/dev/null 2>&1 && msg "fontconfig cache rebuilt"
  fi
}


apply_retroarch_axes() {
  local analog_triggers="yes"
  if [ -r /proc/device-tree/play_joystick/io-channel-names ]; then
    tr -d '\0' < /proc/device-tree/play_joystick/io-channel-names \
      | grep -q 'l2-abs' || analog_triggers="no"
  fi

  local rx_minus="-3" rx_plus="+3" ry_minus="-4" ry_plus="+4"
  local l2_axis="+2" r2_axis="+5" l2_btn="nul" r2_btn="nul"
  if [ "$analog_triggers" = "no" ]; then
    rx_minus="-2"; rx_plus="+2"; ry_minus="-3"; ry_plus="+3"
    l2_axis="nul"; r2_axis="nul"; l2_btn="6"; r2_btn="7"
  fi

  local cfg key val entry
  for cfg in \
      /home/ark/.config/retroarch/retroarch.cfg \
      /home/ark/.config/retroarch32/retroarch.cfg \
      /home/ark/.config/retroarch/autoconfig/udev/rk3562-joystick.cfg \
      /home/ark/.config/retroarch32/autoconfig/udev/rk3562-joystick.cfg; do
    [ -f "$cfg" ] || continue
    for entry in \
        "input_player1_r_x_minus_axis:$rx_minus" \
        "input_player1_r_x_plus_axis:$rx_plus" \
        "input_player1_r_y_minus_axis:$ry_minus" \
        "input_player1_r_y_plus_axis:$ry_plus" \
        "input_player1_l2_axis:$l2_axis" \
        "input_player1_r2_axis:$r2_axis" \
        "input_player1_l2_btn:$l2_btn" \
        "input_player1_r2_btn:$r2_btn"; do
      key="${entry%%:*}"
      val="${entry#*:}"
      if grep -q "^$key *=" "$cfg" 2>/dev/null; then
        sed -i -E "s|^$key *=.*|$key = \"$val\"|" "$cfg"
      else
        printf '%s = "%s"\n' "$key" "$val" >> "$cfg"
      fi
    done
    chown 1000:1000 "$cfg" 2>/dev/null || true
  done

  msg "RetroArch sticks: analog_triggers=$analog_triggers r_x=$rx_minus/$rx_plus r_y=$ry_minus/$ry_plus"
}

# ==================== 主流程 ====================
QUIRKS_STAMP="/boot/.quirks_applied"

write_quirks_stamp() {
  echo "$DEVICE_NAME:rot$SCREEN_ROTATION" > "$QUIRKS_STAMP" 2>/dev/null || true
}

first_es_conf() {
  local es_file="/home/ark/.emulationstation/es_settings.cfg"

  for entry in \
    'ClockScreensaverStyle|analog' \
    'ScreenSaverBehavior|clock'
  do
    local name="${entry%%|*}"
    local value="${entry#*|}"

    if grep -q "name=\"$name\"" "$es_file"; then
        sed -i "/name=\"$name\"/s|value=\"[^\"]*\"|value=\"$value\"|" "$es_file"
    else
        sed -i "/<\/resources>/i\\    <string name=\"$name\" value=\"$value\" />" "$es_file"
    fi
  done
}

main() {
  local first_boot="no"
  [[ ! -f "$CONSOLE_FILE" ]] && first_boot="yes"

  # boot.ini/extlinux.conf 里的 DTB → 设备名 (DTB 变化检测的"新值")
  local bootini_device=""
  if [[ -x "$CONSOLE_DETECT" ]]; then
    bootini_device="$("$CONSOLE_DETECT" -b 2>/dev/null || true)"
  fi

  detect_device

  local cur_val; cur_val="$(get_console_label)"

  # .console 不能作为"已应用 quirks"依据: dtbselector 在 PC 侧选机时就预写
  # .console (main.go:117), 首启时它已存在且与机型一致 → 旧逻辑跳过全部
  # quirks, SDL 永不替换。独立标记记录"已为哪个机型+旋转角应用过"。
  local quirks_pending="yes"
  if [[ -f "$QUIRKS_STAMP" && "$(cat "$QUIRKS_STAMP" 2>/dev/null)" == "$DEVICE_NAME:rot$SCREEN_ROTATION" ]]; then
    quirks_pending="no"
  fi

  local dtb_changed="no"
  if [[ -n "$bootini_device" && "$cur_val" != "$bootini_device" ]]; then
    dtb_changed="yes"
    msg "DTB changed: .console=$cur_val, extlinux=$bootini_device"
  fi

  if [[ "$first_boot" == "yes" || "$quirks_pending" == "yes" ]]; then
    printf '\033c'
    echo "==================================="
    echo "   dArkOS3562 first boot setup"
    echo "==================================="
    echo "$DEVICE_NAME" | tee "$CONSOLE_FILE" >/dev/null
    set_hostname "$DEVICE_NAME"
    msg "First boot (or quirks pending), device=$DEVICE_NAME"
    apply_all_quirks
    apply_fc_cache
    first_es_conf
    write_quirks_stamp
    msg "Running depmod -a"
    depmod -a 2>/dev/null || true
  elif [[ "$dtb_changed" == "yes" || "$cur_val" != "$DEVICE_NAME" ]]; then
    # 切换设备
    local old_device="$cur_val" new_device
    if [[ "$dtb_changed" == "yes" ]]; then
      new_device="$bootini_device"
      msg "DTB changed: $old_device -> $new_device"
    else
      new_device="$DEVICE_NAME"
      msg "Console changed: $old_device -> $new_device"
    fi
    echo "$new_device" | tee "$CONSOLE_FILE" >/dev/null
    set_hostname "$new_device"
    # 设备变了: 重新检测参数 (旋转角度等) 后全量应用
    detect_device
    (
      printf '\033c'
      echo "==================================="
      echo "   dArkOS3562 device changed"
      echo "==================================="
      echo; echo "old: $old_device"; echo "new: $new_device"
      apply_all_quirks
    ) > /dev/tty1 2>&1
    write_quirks_stamp
    msg "Running depmod -a"
    depmod -a 2>/dev/null || true
  else
    msg "Console unchanged: $cur_val"
    # .console/extlinux 已对，但 /etc/hostname 或 /etc/hosts 可能仍是
    # 旧机型 (PC 端 dtbselector 切换后首次开机). 这里保持三者一致.
    set_hostname "$DEVICE_NAME"
  fi

  # 语言、ogage 热键、RetroArch 轴号、私编 DuckStation 只在首启/换机型时应用
  # (见 apply_all_quirks); DuckStation / ARMSX2 的热键由各自启动器在启动时写,
  # 因为这两个模拟器会把自己的 ini 重写回默认值.

  # RetroArch 的 DuckStation 核心需要 BIOS 搜索路径, 否则核心无法启动.
  # 该行属于 duckstation 核心选项, 跑别的核心时 RA 保存选项可能把它丢掉,
  # 所以每次开机补一次 (已有则跳过).
  ROPT=/home/ark/.config/retroarch/retroarch-core-options.cfg
  if [ -d /home/ark/.config/retroarch ] && ! grep -q '^duckstation_BIOS.SearchDirectory' "$ROPT" 2>/dev/null; then
    echo 'duckstation_BIOS.SearchDirectory = "/roms/bios"' >> "$ROPT"
  fi

  # ==================== 每次开机 (状态会被重置的项) ====================
  # SDL 旋转库跟随显示模式（panel/hdmi 切换重启后在此生效；console_detect 提供
  # 机型基准旋转，HDMI 模式已在 detect_device 中覆盖为 0）
  apply_sdl_rotation "$SCREEN_ROTATION"
  # 背光/色温的恢复放在 brightness-watch.service 启动时执行 (sysfs/kernel
  # module 参数每次开机都回到默认, 该服务本来就在开机时启动并常驻).
  # gptokeyb (onscripter 的菜单导航) 需要写 uinput
  chmod 666 /dev/uinput 2>/dev/null || true
  install_private_bios
  install_private_roms
  load_wifi_modules
  # 清 RK817 POWER_EN_SAVE0/1，避免关机时 reboot-notifier 把 POWER_EN
  # 恢复回去导致关机后自启；与 ROCKNIX 的 not-save-power-en 等价.
  /usr/local/bin/rk817-fix-shutdown.sh >/dev/null 2>&1 || true
  /usr/local/bin/rk817-audio-path.sh 2>/dev/null || true
  apply_fc_cache
  ldconfig 2>/dev/null && msg "ldconfig refreshed"
  msg "done"
}

main "$@"
