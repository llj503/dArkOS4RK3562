#!/bin/bash
# ============================================================
# sync_image.sh — dArkOS 源树 → 镜像 一键同步
#
# 源树是差异层: boot/ 与 rootfs/ 只放我们构建/修改过的文件 (Image/dtb/脚本/模拟器/库),
# 原厂文件不进源树; rsync 无 --delete, 镜像里的原厂内容不受影响。
# 所有改动只动源树, 然后跑本脚本; 严禁再直接 cp 进镜像 (否则源树与镜像漂移)。
#
# 基准镜像 dArkOS_rg52mini_trixie_06242026.img 永不修改 (对齐 arkos4clone
# build_image.sh 的"源镜像不会被修改"原则): 默认同步到工作副本
# dArkOS3562_work.img, 不存在时自动从基准 cp 创建。
#
# 用法:
#   sudo ./scripts/sync_image.sh                 # 同步到工作副本 (自动创建)
#   sudo ./scripts/sync_image.sh /path/xx.img    # 同步到指定镜像 (基准除外)
#   sudo ./scripts/sync_image.sh --release [img] # 同步后清理首启状态, 另存发布镜像
#   sudo ./scripts/sync_image.sh --f2fs [img]    # 默认 btrfs 版本之外再构建一份 F2FS 版本
#   sudo ./scripts/sync_image.sh --f2fs-only [img] # 只构建 F2FS 版本 (CI 并行 job 用)
#
# F2FS 版本: rootfs (p4) 由 btrfs 转成带压缩的 F2FS, 工作副本/发布镜像名加 _f2fs
# 后缀, 源码树保持 btrfs 默认不变。构建机要能产出压缩 f2fs (f2fs-tools + 内核启用
# CONFIG_F2FS_FS_COMPRESSION); 本地环境不支持时静默跳过, 默认 btrfs 版本照常,
# --ci 下直接报错。
#
# 首启转正: 工作副本一旦被测试启动过 (.console/.quirks_applied 存在), 同步
# 结束会自动把 boot/hook.sh 转正成 firstboot.sh 并删掉 hook.sh/expandtoexfat.sh,
# 与设备上扩容成功后的终态一致; 发布/CI 镜像不受影响 (新卡首启要用 wrapper)。
# ============================================================
set -euo pipefail
D=$(cd "$(dirname "$0")/.." && pwd)
BASE="$D/dArkOS_rg52mini_trixie_06242026.img"
WORK="$D/dArkOS3562_work.img"
# 版本号: 镜像名与 plymouth 标题共用同一日期, 可用 DARKOS_BUILD_DATE 固定复现
BUILD_DATE="${DARKOS_BUILD_DATE:-$(date +%Y%m%d)}"
. "$D/scripts/f2fs.conf"

RELEASE=no
CI=no
IMG=""
F2FS=no          # --f2fs: 默认 btrfs 版本之外再构建一份 F2FS 版本
F2FS_ONLY=no     # --f2fs-only: 只构建 F2FS 版本
for a in "$@"; do
  case "$a" in
    --release|-r) RELEASE=yes ;;
    --ci|-c) CI=yes ;;
    --f2fs) F2FS=yes ;;
    --f2fs-only) F2FS_ONLY=yes ;;
    *) IMG="$a" ;;
  esac
done

# --f2fs = 两个版本: 先按默认流程把 btrfs 工作副本构建完, 再回来构建 F2FS 版本。
# 同步流程本身不按版本分叉, 这里去掉 --f2fs 重新调用自己一次跑 btrfs, 然后本进程
# 按 --f2fs-only 继续。btrfs 构建失败会直接退出, 不会去建 F2FS。
F2FS_IMG=""
if [[ "$F2FS" == yes && "$F2FS_ONLY" == no ]]; then
  F2FS_IMG="${IMG:-$WORK}"
  F2FS_IMG="${F2FS_IMG%.img}_f2fs.img"
  [[ "$F2FS_IMG" = /* ]] || F2FS_IMG="$D/$F2FS_IMG"
  args=()
  for a in "$@"; do [[ "$a" == --f2fs ]] || args+=("$a"); done
  "$D/scripts/sync_image.sh" "${args[@]}"
  F2FS_ONLY=yes
fi

F2FS_SUFFIX=""
if [[ "$F2FS_ONLY" == yes ]]; then
  F2FS_SUFFIX="_f2fs"
  IMG="${F2FS_IMG:-${IMG:-$D/dArkOS3562_work_f2fs.img}}"
  # 构建机不支持压缩 f2fs 时: 本地静默跳过 (不产出镜像, 不算失败); --ci 必须报错,
  # 发布 Release 不能悄悄少一份。
  if ! sudo "$D/scripts/convert_f2fs.sh" --supported; then
    if [[ "$CI" == yes ]]; then
      echo "✗ 构建机不支持压缩 F2FS: 需要 f2fs-tools (mkfs.f2fs/fsck.f2fs) 且内核启用 CONFIG_F2FS_FS_COMPRESSION"
      exit 1
    fi
    echo "== 构建机不支持压缩 F2FS (缺 f2fs-tools 或内核没编 F2FS 压缩), 跳过 F2FS 版本: $IMG"
    exit 0
  fi
  # 内核必须内建 F2FS 的 zstd 压缩 (uInitrd 里没有模块可加载)。这条报错字符串
  # 只在 CONFIG_F2FS_FS_ZSTD 下编进 fs/f2fs/compress.c, 用它判断 Image。
  if ! grep -q -a 'ZSTD_initCStream failed' "$D/boot/Image"; then
    echo "✗ boot/Image 没有内建 F2FS zstd 压缩: 内核需打开 CONFIG_F2FS_FS=y、CONFIG_F2FS_FS_COMPRESSION=y、CONFIG_F2FS_FS_ZSTD=y 后重编"
    exit 1
  fi
fi

if [[ -z "$IMG" ]]; then
  IMG="$WORK"
fi
if [[ ! -f "$IMG" ]]; then
  [[ -f "$BASE" ]] || { echo "基准镜像不存在: $BASE"; exit 1; }
  echo "== 从基准创建工作副本 (基准不修改): $IMG"
  cp --reflink=auto --sparse=always "$BASE" "$IMG"
fi
[[ "$IMG" = /* ]] || IMG="$D/$IMG"
[[ -f "$IMG" ]] || { echo "镜像不存在: $IMG"; exit 1; }
if [[ "$(readlink -f "$IMG")" == "$(readlink -f "$BASE")" ]]; then
  echo "✗ 拒绝同步进基准镜像 ($BASE) — 它是只读基准。用工作副本或指定其他镜像。"
  exit 1
fi

# boot 分区必须有关键文件 — 防止半成品源树打包
for f in Image hook.sh firstboot.sh expandtoexfat.sh; do
  [[ -f "$D/boot/$f" ]] || { echo "✗ 源树 boot/ 缺 $f, 中止"; exit 1; }
done

echo "== 源树检查: boot $(find "$D/boot" -type f | wc -l) 文件, rootfs $(find "$D/rootfs" -type f | wc -l) 文件"

echo "== 刷写开源 uboot (原厂 uboot 无法引导我们的内核)"
sudo "$D/uboot/flash_uboot.sh" "$IMG"

# 构建期定尺 (对齐 arkos4clone repart_image.sh): boot(p3)->256M,
# rootfs(p4)->11G; ROM(p5) 占位到镜像尾部, 设备首启只扩 p5, 不再动 rootfs。
sudo "$D/scripts/repart_image.sh" "$IMG"

# F2FS 版本: repart 定尺之后把 btrfs 的 p4 转成 F2FS (已是 f2fs 则跳过)
if [[ "$F2FS_ONLY" == yes ]]; then
  sudo "$D/scripts/convert_f2fs.sh" "$IMG"
fi

sudo "$D/scripts/mount_arkos.sh" mount "$IMG" >/dev/null
trap 'sudo "$D/scripts/mount_arkos.sh" unmount >/dev/null 2>&1' EXIT

# 挂上来的 rootfs 要和构建的版本一致: F2FS 工作副本走默认流程会被写回 btrfs 的 fstab
root_fstype="$(findmnt -no FSTYPE "$D/mnt/root" 2>/dev/null || true)"
if [[ "$F2FS_ONLY" == yes ]]; then
  [[ "$root_fstype" == f2fs ]] || { echo "✗ $IMG 的 rootfs 是 ${root_fstype:-未知}, 不是 F2FS"; exit 1; }
elif [[ "$root_fstype" == f2fs ]]; then
  echo "✗ $IMG 的 rootfs 是 F2FS, 请加 --f2fs-only"
  exit 1
fi

# 基础镜像自带 mametiger_libretro.so (269MB), es_systems 里没有任何引用, 删掉腾空间
sudo rm -f "$D/mnt/root/home/ark/.config/retroarch/cores/mametiger_libretro.so" \
           "$D/mnt/root/home/ark/.config/retroarch/cores/mametiger_libretro.info"

# Flycast 的配置不允许随镜像带旋转/旧键: 基线镜像里的 emu.cfg 会覆盖模板。
# 同步阶段直接删掉它, 让 launcher 使用 /opt/flycastsa/emu.cfg.template 的默认值。
sudo rm -rf "$D/mnt/root/home/ark/.config/flycast"

# freej2me 独立版迁到 /opt/freej2mesa, 清掉早期放在 freej2me_files 的重复文件
sudo rm -f "$D/mnt/root/usr/local/bin/freej2me_files/freej2me-sdl.jar" \
           "$D/mnt/root/usr/local/bin/freej2me_files/sdl_interface" \
           "$D/mnt/root/usr/local/bin/freej2me_files/libaudio.so" \
           "$D/mnt/root/usr/local/bin/freej2me_files/libm3g.so" \
           "$D/mnt/root/usr/local/bin/freej2me_files/libmicro3d.so" \
           "$D/mnt/root/usr/local/bin/freej2me_files/keymap.cfg" \
           "$D/mnt/root/usr/local/bin/freej2me_files/font.ttf" \
           "$D/mnt/root/usr/local/bin/freej2me-sa.sh"

# 精简 /opt/system 工具菜单: 去掉不再提供的脚本
sudo rm -f \
  "$D/mnt/root/opt/system/Advanced/Swap Start+Select with FN+Back.sh" \
  "$D/mnt/root/opt/system/Advanced/Switch to SD2 for Roms.sh" \
  "$D/mnt/root/opt/system/Advanced/Disable Fan.sh" \
  "$D/mnt/root/opt/system/Advanced/Fix Global Hotkeys.sh" \
  "$D/mnt/root/opt/system/Advanced/Fix Audio.sh" \
  "$D/mnt/root/opt/system/LED Settings.sh" \
  "$D/mnt/root/opt/system/Wifi.sh" \
  "$D/mnt/root/opt/system/Enable Remote Services.sh" \
  "$D/mnt/root/opt/system/Disable Remote Services.sh" \
  "$D/mnt/root/opt/system/Update.sh"

# PSV (Vita3K-Plus) 早期把整套 donor Weston/Xwayland/GStreamer 栈铺进 /usr。
# 现在运行时只在 /opt/vita3k/weston, /usr 仅保留两个模块目录软链 (下面 rsync
# 重新创建), 其余 X11 位图字体、gst 插件、iso-codes、weston demo 客户端全部清掉。
R="$D/mnt/root"

sudo rm -rf "$R/usr/lib/aarch64-linux-gnu/libweston-14" \
            "$R/usr/lib/aarch64-linux-gnu/weston" \
            "$R/usr/lib/aarch64-linux-gnu/gstreamer-1.0" \
            "$R/usr/lib/aarch64-linux-gnu/gstreamer1.0" \
            "$R/usr/share/weston" "$R/usr/share/fonts/X11" \
            "$R/usr/share/iso-codes" "$R/usr/share/xml/iso-codes" \
            "$R/usr/share/wayland-sessions" "$R/usr/share/gst-plugins-base" \
            "$R/var/lib/xkb" "$R/opt/vita3k/weston-deps"
sudo rm -f "$R/usr/bin/weston" "$R/usr/bin/weston-"* "$R/usr/bin/Xwayland" \
           "$R/usr/bin/xkb"* "$R/usr/bin/bdftopcf" "$R/usr/bin/bdftruncate" \
           "$R/usr/bin/fonttosfnt" "$R/usr/bin/mkfontdir" "$R/usr/bin/mkfontscale" \
           "$R/usr/bin/png-fix-itxt" "$R/usr/bin/pngfix" "$R/usr/bin/ucs2any" \
           "$R/usr/bin/wcap-decode" \
           "$R/usr/sbin/update-fonts-alias" "$R/usr/sbin/update-fonts-dir" \
           "$R/usr/sbin/update-fonts-scale" \
           "$R/usr/libexec/weston-"* "$R/usr/share/aclocal/fontutil.m4" \
           "$R/usr/lib/aarch64-linux-gnu/libweston-14.so.0"* \
           "$R/usr/lib/aarch64-linux-gnu/libseat.so.1"
for pat in libXfont2 libfontenc libfreerdp libwinpr3 libneatvnc liburiparser \
           libxcvt libxcb-composite libgst liborc libvisual libjson-c libturbojpeg \
           libaml libcdda; do
  sudo rm -f "$R/usr/lib/aarch64-linux-gnu/$pat"*
done

# PSV 辅助程序随 bundle 走 /opt/vita3k/bin
sudo rm -f "$R/usr/local/bin/psvita-lang.py" "$R/usr/local/bin/psvita-option.py" \
           "$R/usr/local/bin/vita3k-pad.py" "$R/usr/local/bin/vita3k-frontend" \
           "$R/usr/local/bin/vita3k-osd"

echo "== 同步 boot 分区"
# 不加 --delete: 保留 .console 等运行时状态 (工作副本测试启动会留下, 发布时清理)
sudo rsync -a --no-owner --no-group --no-perms --exclude '.console' --exclude '.quirks_applied' --exclude 'extlinux/extlinux.conf' --exclude '*Zone.Identifier*' "$D/boot/" "$D/mnt/boot/"
sudo chmod -R 777 "$D/mnt/boot" 2>/dev/null || true

# 关机充电已改为复用 extlinux 的内核 DTB (U-Boot 运行时注入属性),
# 早期单独生成的 rk3562-charge*.dtb 不再需要, 从镜像里清掉
sudo rm -f "$D/mnt/boot"/rk3562-charge*.dtb

# 原厂关机充电用的 battery_*.bmp (battery_0..5 / battery_fail) 构建后不再需要,
# 目前的关机充电与开机 logo 都不引用它们, 从镜像 boot 分区清掉
sudo rm -f "$D/mnt/boot"/battery_*.bmp

echo "== 同步 rootfs"
# /etc 是系统配置: 属主 root, 权限按源树 (es_systems.cfg 644 等静态件 root:root);
# es_input.cfg 是 ES 运行时可写文件, 原厂归 ark, 排除避免覆盖
if [ -d "$D/rootfs/etc" ]; then
  sudo rsync -a --chown=0:0 --exclude 'emulationstation/es_input.cfg' --exclude '*Zone.Identifier*' \
    "$D/rootfs/etc/" "$D/mnt/root/etc/"
fi

# 基线里 /etc/emulationstation/themes 是 symlink -> /roms/themes/。
# Vita3K-Plus 的 psvita 主题补丁放在 rootfs/etc/emulationstation/themes/ 下,
# rsync 不带 -K 会把该软链替换成真实目录, ES 便只剩 1 个主题。
# 这里把差异层补丁转存到首启主题源 /tempthemes, 再恢复原厂软链。
THEME_LINK="$D/mnt/root/etc/emulationstation/themes"
if [[ -d "$THEME_LINK" && ! -L "$THEME_LINK" ]]; then
  for sub in "$THEME_LINK"/*/; do
    [[ -d "$sub" ]] || continue
    name=$(basename "$sub")
    sudo mkdir -p "$D/mnt/root/tempthemes/$name"
    sudo cp -a "$sub." "$D/mnt/root/tempthemes/$name/"
  done
  sudo rm -rf "$THEME_LINK"
  sudo ln -s /roms/themes/ "$THEME_LINK"
  echo "✓ 恢复 /etc/emulationstation/themes 软链 (差异层视图转存 /tempthemes)"
fi
# 其余 (usr/local/bin /opt /home/ark 等) 沿用 ArkOS 惯例: ark:1000 + 777
sudo rsync -a --chown=1000:1000 --chmod=D0777,F0777 \
  --exclude '/etc' --exclude '*.so.xz' --exclude '*Zone.Identifier*' "$D/rootfs/" "$D/mnt/root/"

# Kodi 22: drop Kodi 21 binary add-ons carried by the base image.
KODI_ADDONS="$D/mnt/root/opt/kodi/share/kodi/addons"
sudo rm -rf "$KODI_ADDONS"/audiodecoder.* \
            "$KODI_ADDONS"/audioencoder.flac "$KODI_ADDONS"/audioencoder.lame \
            "$KODI_ADDONS"/audioencoder.vorbis "$KODI_ADDONS"/audioencoder.wav \
            "$KODI_ADDONS"/inputstream.* "$KODI_ADDONS"/peripheral.* \
            "$KODI_ADDONS"/pvr.* "$KODI_ADDONS"/vfs.* "$KODI_ADDONS"/visualization.* \
            "$KODI_ADDONS"/service.xbmc.versioncheck

# ScummVM 全引擎二进制 113MB, 超过 GitHub 单文件 100MB 限制: 仓库存 .xz, 同步时解压
SCUMM_XZ="$D/mnt/root/opt/scummvm/scummvm.xz"
if [ -f "$SCUMM_XZ" ]; then
  sudo xz -dc "$SCUMM_XZ" | sudo tee "$D/mnt/root/opt/scummvm/scummvm" >/dev/null
  sudo chmod 755 "$D/mnt/root/opt/scummvm/scummvm"
  sudo rm -f "$SCUMM_XZ"
  echo "✓ 解压 /opt/scummvm/scummvm"
fi

# 品牌: 与 arkos4clone 相同, 构建时改写基础镜像里的 plymouth 标题。
# 镜像名和标题共用 BUILD_DATE, 避免两者日期不一致。
PLYMOUTH_THEME="$D/mnt/root/usr/share/plymouth/themes/text.plymouth"
if [[ -f "$PLYMOUTH_THEME" ]]; then
  sudo sed -i "s|^title=.*|title=dArkOS 3562 ($BUILD_DATE)|" "$PLYMOUTH_THEME"
  echo "✓ plymouth 标题: dArkOS 3562 ($BUILD_DATE)"
fi

# 基准镜像里 klibc-utils 安装时残留的临时文件 (132KB 静态 ELF,
# 不在 dpkg md5sums、也不被 ld.so.cache 引用), 顺手清掉
sudo find "$D/mnt/root/usr/lib" -maxdepth 1 -name 'klibc-*.so' -delete 2>/dev/null || true

# GL/EGL 软链修复: 源树早期误拷入 Debian Mesa 的 libEGL/libGLESv2/libgbm,
# 覆盖了 ArkOS 的 libMali 软链, SDL 会报 "Can't load EGL/GL library"
# 并导致 ES 起不来。这里恢复原厂布局 (全部指向 libMali.so)。
GLDIR="$D/mnt/root/usr/lib/aarch64-linux-gnu"
if [ -d "$GLDIR" ]; then
  sudo rm -f "$GLDIR"/libEGL.so "$GLDIR"/libEGL.so.1 "$GLDIR"/libEGL.so.1.1.0 \
             "$GLDIR"/libEGL_mesa.so.0 "$GLDIR"/libEGL_mesa.so.0.0.0 \
             "$GLDIR"/libGLES_CM.so "$GLDIR"/libGLES_CM.so.1 \
             "$GLDIR"/libGLESv1_CM.so "$GLDIR"/libGLESv1_CM.so.1 "$GLDIR"/libGLESv1_CM.so.1.1.0 \
             "$GLDIR"/libGLESv2.so "$GLDIR"/libGLESv2.so.2 "$GLDIR"/libGLESv2.so.2.0.0 "$GLDIR"/libGLESv2.so.2.1.0 \
             "$GLDIR"/libGLESv3.so "$GLDIR"/libGLESv3.so.3 \
             "$GLDIR"/libgbm.so "$GLDIR"/libgbm.so.1 "$GLDIR"/libgbm.so.1.0.0
  for n in libEGL.so libEGL.so.1 libEGL.so.1.1.0 \
           libGLES_CM.so libGLES_CM.so.1 \
           libGLESv1_CM.so libGLESv1_CM.so.1 libGLESv1_CM.so.1.1.0 \
           libGLESv2.so libGLESv2.so.2 libGLESv2.so.2.0.0 libGLESv2.so.2.1.0 \
           libGLESv3.so libGLESv3.so.3 \
           libgbm.so libgbm.so.1 libgbm.so.1.0.0 \
           libOpenCL.so libMaliOpenCL.so; do
    sudo ln -sfn libMali.so "$GLDIR/$n"
  done
fi

# 已废弃的 RG43V 运行时反转机制 (极性现在由各机型 dtb 的 invert-abs* 决定)
sudo rm -f "$D/mnt/root/etc/udev/rules.d/99-joystick-invert.rules"
sudo rm -f "$D/mnt/root/opt/system/Tools/Left Stick Invert Toggle.sh"

# DuckStation 只保留官方 mini AppImage; 自编 GPL 版及相关切换文件已废弃
sudo rm -rf "$D/mnt/root/opt/duckstation/duckstationsa" \
            "$D/mnt/root/opt/duckstation/lib" \
            "$D/mnt/root/opt/duckstation/resources" \
            "$D/mnt/root/opt/duckstation/translations"
sudo rm -f "$D/mnt/root/usr/local/bin/standalone-duckstation-gpl" \
           "$D/mnt/root/usr/local/bin/standalone-duckstation-official" \
           "$D/mnt/root/usr/local/bin/duckstation-backend" \
           "$D/mnt/root/home/ark/.config/duckstation.backend"

# LED/风扇持久化改为 ES 启动时执行 darkos-hw-apply.sh, 删除 systemd 单元
sudo rm -f "$D/mnt/root/etc/systemd/system/fanctl.service" \
           "$D/mnt/root/etc/systemd/system/fan-state.service" \
           "$D/mnt/root/etc/systemd/system/led-state.service" \
           "$D/mnt/root/etc/systemd/system/multi-user.target.wants/fanctl.service" \
           "$D/mnt/root/etc/systemd/system/basic.target.wants/fan-state.service" \
           "$D/mnt/root/etc/systemd/system/basic.target.wants/led-state.service"

# 风扇切换 (热键+L1+R1) 已并入 ogage, 不再单独起守护单元
sudo rm -f "$D/mnt/root/etc/systemd/system/fan-hotkey.service" \
           "$D/mnt/root/etc/systemd/system/multi-user.target.wants/fan-hotkey.service" \
           "$D/mnt/root/usr/local/bin/fan-hotkey" \
           "$D/mnt/root/home/ark/.config/fan-hotkey.log"

# wifi-driver-load.service 已被 hook.sh 的 load_wifi_modules 取代:
# 源树不再带 override.conf, 这里直接 mask 掉镜像里的原厂单元, 防止它抢跑
sudo ln -sfn /dev/null "$D/mnt/root/etc/systemd/system/wifi-driver-load.service"

# batteryplus 默认关闭 (旧工作副本可能残留 enable 链接; 用户可在 ES 里自行开启)
sudo rm -f "$D/mnt/root/etc/systemd/system/multi-user.target.wants/batteryplus.service"

# roms.tar: 项目 roms/ (增量) + 原厂骨架 -> 镜像 /roms.tar, 首启由
# expandtoexfat.sh 解包到扩容后的 ROM 分区 (对齐 arkos4clone 的 pack_roms_tar)。
# 成员路径带 roms/ 前缀 (解包命令是 tar -x -C /)。
# 原厂骨架不落回项目目录: 镜像里 /roms 已有内容就用它, 否则从原 /roms.tar 解出。
pack_roms_tar() {
  [[ -d "$D/roms" ]] || { echo "== 跳过 roms 打包 (源树无 roms/)"; return 0; }
  echo "== 打包 roms/ -> 镜像 /roms.tar"
  local stage
  stage="$(mktemp -d -t roms_stage.XXXXXX)"
  mkdir -p "$stage/roms"
  if [ -d "$D/mnt/root/roms" ] && [ -n "$(sudo ls -A "$D/mnt/root/roms" 2>/dev/null)" ]; then
    echo "   合并镜像 /roms 骨架"
    sudo rsync -a --exclude 'System Volume Information' --exclude 'EUMONBMP.SYS' \
      --exclude '*.CBM' "$D/mnt/root/roms/" "$stage/roms"/
  elif [ -f "$D/mnt/root/roms.tar" ]; then
    echo "   合并原厂 roms.tar 骨架"
    sudo tar -xf "$D/mnt/root/roms.tar" -C "$stage"
  fi
  # --checksum: 同尺寸同 mtime 也必须用项目版本覆盖原厂
  sudo rsync -a --checksum "$D/roms/" "$stage/roms"/
  # BIOS 统一放 /roms/bios, 原厂骨架里的 ps2/bios 会误导用户, 不随包提供
  sudo rm -rf "$stage/roms/ps2/bios"
  # exFAT 不支持符号链接/属主: -h 解引用, 属主归一 root
  sudo tar -h --hard-dereference --owner=0 --group=0 -cf "$D/mnt/root/roms.tar" -C "$stage" roms
  sudo chmod 777 "$D/mnt/root/roms.tar"
  sudo rm -rf "$stage"
  echo "✓ roms.tar: $(sudo tar -tf "$D/mnt/root/roms.tar" | wc -l) 成员"
}
pack_roms_tar

# 模块目录是完整集 (原厂 kernel/ + 我们的 extra/), rsync 后重建依赖索引,
# extra/ 优先级高于 kernel/, 我们重编的 rk915/aic USB 栈覆盖原厂同名模块
echo "== depmod 重建模块依赖"
for vdir in "$D"/rootfs/usr/lib/modules/*/; do
  ver=$(basename "$vdir")
  sudo depmod -b "$D/mnt/root" "$ver"
done

sync
echo "== 校验关键文件"
for f in boot/Image boot/hook.sh root/usr/local/bin/console_detect root/opt/retrorun/retrorun32 root/usr/lib/arm-linux-gnueabihf/libsasl2.so.2; do
  [[ -e "$D/mnt/$f" ]] && echo "✓ $f" || { echo "✗ $f 缺失!"; exit 1; }
done

# F2FS 分支: rootfs 的文件系统类型写在三处, 源码树保持 btrfs 默认, 这里按需改写。
#   - /etc/fstab: 开机后 systemd-remount-fs 按它重挂 /。挂载参数取 F2FS_FSTAB_OPTS
#     (f2fs.conf): 运行时新写的文件压缩也不省空间, 所以设备上默认不开压缩
#   - /boot/fstab.exfat: 首启收尾时 expandtoexfat.sh 用它覆盖 /etc/fstab
#   - extlinux/conf.d/*.conf: rootfstype= 由 initramfs 的 init 读取; dtbselector 把
#     conf.d/<机型>.conf 原样复制成 extlinux.conf, 所以要改 conf.d 而不只是
#     extlinux.conf。fsck.repair=yes 是 btrfs 的参数 (initramfs 里没有 fsck), 一并去掉。
apply_f2fs_config() {
  echo "== F2FS: 改写 fstab / extlinux 的 rootfs 类型"
  local f
  local fstab_re='s@^([^[:space:]]+[[:space:]]+/[[:space:]]+)btrfs[[:space:]]+[^[:space:]]+@\1f2fs '"${F2FS_FSTAB_OPTS}"'@'
  for f in "$D/mnt/root/etc/fstab" "$D/mnt/boot/fstab.exfat"; do
    [[ -f "$f" ]] || { echo "✗ 缺少 $f, 无法改写 rootfs 类型"; exit 1; }
    sudo sed -i -E "$fstab_re" "$f"
    sudo grep -qE "^[^[:space:]]+[[:space:]]+/[[:space:]]+f2fs[[:space:]]" "$f" \
      || { echo "✗ $f 里没有找到 btrfs 根条目"; exit 1; }
  done
  for f in "$D"/mnt/boot/extlinux/conf.d/*.conf; do
    [[ -f "$f" ]] || { echo "✗ boot 分区没有 extlinux/conf.d/*.conf"; exit 1; }
    sudo sed -i -E 's/rootfstype=btrfs/rootfstype=f2fs/; s/[[:space:]]+fsck\.repair=yes//' "$f"
    sudo grep -q 'rootfstype=f2fs' "$f" && ! sudo grep -qi 'btrfs' "$f" \
      || { echo "✗ $f 改写失败"; exit 1; }
  done
}
if [[ "$F2FS_ONLY" == yes ]]; then
  # 内容都写完了: 释放 ELF 文件预留的压缩块 (空间到这里才真正省出来, 见 f2fs.conf),
  # 并打印最终镜像的空间布局。之后不要再往 rootfs 里写 ELF 文件: 释放过的文件只读。
  sudo "$D/scripts/convert_f2fs.sh" --release "$D/mnt/root"
  apply_f2fs_config
fi

# 首启转正: 已扩容的工作副本 (.console/.quirks_applied = hook 跑过的痕迹)
# 不需要再走 wrapper + expandtoexfat, 直接把 hook.sh 转正为 firstboot.sh,
# 与设备上扩容成功后的终态一致 (expandtoexfat.sh 成功/失败分支都是
# cp hook.sh firstboot.sh; rm hook.sh; rm -- expandtoexfat.sh)。
# 否则同步会重新加回 hook.sh, firstboot.service 每次开机先跑 wrapper 再跑
# hook, 镜像里永远残留一份 hook.sh。
# 发布/CI 镜像保持 wrapper + expandtoexfat: 新卡首启靠它扩容+选语言。
if [[ "$RELEASE" == "no" && "$CI" == "no" ]] \
   && { [[ -f "$D/mnt/boot/.console" ]] || [[ -f "$D/mnt/boot/.quirks_applied" ]]; }; then
  echo "== 首启转正: hook.sh -> firstboot.sh (已扩容工作副本)"
  sudo cp -f "$D/mnt/boot/hook.sh" "$D/mnt/boot/firstboot.sh"
  sudo rm -f "$D/mnt/boot/hook.sh" "$D/mnt/boot/expandtoexfat.sh"
  sudo chmod 777 "$D/mnt/boot/firstboot.sh" 2>/dev/null || true
fi

if [[ "$RELEASE" == "yes" || "$CI" == "yes" ]]; then
  echo "== 发布清理: 恢复首启状态 (.console/.quirks_applied 删除, extlinux 回默认 rg52mini)"
  # 工作副本可能被测试启动过: .console 已写、quirks 标记已落盘、p5 已 exfat、
  # hook 已提升。发布镜像必须让用户设备走完整首启 (hook 全量 quirks + SDL 复制)。
  sudo rm -f "$D/mnt/boot/.console" "$D/mnt/boot/.quirks_applied"
  # 默认语言英文: 清掉中文标记 (存在时 hook 会把 ES/RA/PPSSPP 切成中文)
  sudo rm -f "$D/mnt/boot/.cn"
  # F2FS 版本的 conf.d 已在 apply_f2fs_config 里改写, 从镜像里取而不是源码树
  conf_src="$D/boot/extlinux/conf.d/rg52mini.conf"
  [[ "$F2FS_ONLY" == yes ]] && conf_src="$D/mnt/boot/extlinux/conf.d/rg52mini.conf"
  sudo cp "$conf_src" "$D/mnt/boot/extlinux/extlinux.conf"
  sync
fi

sudo "$D/scripts/mount_arkos.sh" unmount >/dev/null
trap - EXIT

if [[ "$RELEASE" == "yes" && "$CI" == "no" ]]; then
  out="$D/dArkOS3562_${BUILD_DATE}${F2FS_SUFFIX}.img"
  echo "== 复制发布镜像: $out"
  cp --reflink=auto --sparse=always "$IMG" "$out"
  sha256sum "$out" > "$out.sha256"
  echo "sha256: $(cut -d' ' -f1 "$out.sha256")"
elif [[ "$CI" == "yes" ]]; then
  echo "== CI 模式: 原地清理, 不做发布副本"
  sha256sum "$IMG" | tee "$IMG.sha256"
fi
echo "== 完成"