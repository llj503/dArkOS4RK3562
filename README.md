# dArkOS 3562

[中文](#中文) | [English](#english)

---

## 中文

### 项目说明

dArkOS 3562 是面向 RK3562 掌机的**差异层**（diff layer）仓库：可刷写镜像由基线镜像
`dArkOS_rg52mini_trixie_06242026.img`（Debian trixie / aarch64、内核 5.10.226、
Btrfs rootfs、exFAT ROM 分区）叠加本仓库的 `boot/` 与 `rootfs/` 得到。基线镜像只读、
不进仓库；`scripts/sync_image.sh` 负责生成工作副本与发布镜像。

本文描述**相对基线的改动与新增**。

### 致谢

- [christianhaitian/dArkOS](https://github.com/christianhaitian/dArkOS/)
- [bmdhacks/dArkOS_rg52mini](https://github.com/bmdhacks/dArkOS_rg52mini)

---

## 版本预览

### 1. 设备支持

镜像刷入后使用 **dtb 选择器**可切换设备：

| 品牌 | 机型 | 菜单热键 |
|---|---|---|
| AISLPC | RG52 Mini | Home |
| AISLPC | RG43V | Select |
| AISLPC | RG43H | Select |
| AISLPC | Pocket AIS | Home |
| XiFan | NGP45HT | M |
| XiFan | XF55H | M |

- 大部分设备用 **hotkey + X（Y）** 打开快捷菜单，hotkey 为上表括号/列中的按键
- 大部分模拟器退出快捷键为 **Start + Select**；RetroArch 请先打开快捷菜单再退出

### 2. 模拟器新增

- **2.1 PS2 / ARMSX2（新增）**：默认 Vulkan，BIOS 放 `/roms/bios`；**hotkey + Y 打开菜单**
- **2.2 Wii / NGC / Dolphin（新增）**：默认 Vulkan，游戏放 `/roms/wii`、`/roms/gc`；**Start + Select 退出**
- **2.3 NDS / DSperate（新增）**：**Select + Y 打开菜单**；优化中文字体显示，支持 Vulkan 渲染
- **2.4 Fake08（更新）**
- **2.5 Flycast 2.7（更新）**：支持 Vulkan；**Select 打开菜单**
- **2.6 Flycast 2022（新增）**：支持 Vulkan；**Select 打开菜单**
- **2.7 KRKR2（新增）**：游戏放 `/roms/krkr2`；左摇杆移动光标，**A 为鼠标点击**
- **2.8 mupen64plus（更新）**：所有组件更新
- **2.9 onscripter（新增）**：独立模拟器 + 核心
- **2.10 PPSSPP / PPSSPP 2021（更新）**：均支持 Vulkan；**L3 / Mode 打开菜单**
- **2.11 YabaSanshiro（更新）**：共 4 个版本；**Select 打开菜单**
- **2.12 PS Vita / Vita3K（新增）**
- **2.13 Flash / Ruffle（新增）**
- **2.14 retrorun（更新）**：支持 Flycast 2022 / Flycast 2021 核心；**按住 Select + Start 退出**
- **2.15 DuckStation（更新）**：因协议限制只内置官方版本，BIOS 放 `/roms/bios`
  - hotkey + X（手柄标 Y）打开菜单
  - hotkey + L2 即时读档；hotkey + R2 即时存档；hotkey + L1 快进
- **2.16 Kodi（更新）**：支持硬件解码视频（Rockchip MPP）
- **2.17 FreeJ2ME（新增）**：独立模拟器；**Select + X 打开菜单**
- **2.18 OpenBOR LNS（新增）**：AveyondFly 的新构建，与 OpenBOR 在同一系统内切换
- **2.19 RetroArch（更新）**：更新到 2026 年 11 月版本，支持 Vulkan，并修复 Vulkan 旋转下快捷菜单错乱
  - hotkey + X 打开菜单；hotkey + Y 显示帧率
  - hotkey + L 回溯（默认关闭）；hotkey + R 快进
  - hotkey + L2 读取存档；hotkey + R2 保存存档

### 3. 核心新增

- **3.1 ArmN64（新增）**：核心选项全汉化
- **3.2 Parallel N64（更新）**：核心选项全汉化
- **3.3 3DS / Azahar（新增）**：支持 Vulkan，核心选项全汉化；游戏内可用 **hotkey + A** 切换布局，快捷键（ABXY）可在核心选项中修改
- **3.4 GPSP（新增）**：支持 EZODE 震动与 mGBA 金手指，核心选项全汉化
- **3.5 mame2015 / mame2016 / native32（新增）**
- **3.6 YabaSanshiro 土星核心（新增）**：核心选项全汉化
- **3.7 Parallel N64 Vulkan（新增）**：核心选项全汉化
- **3.8 Parallel DC（新增）**：核心选项全汉化
- **3.9 pcsx_rearmed（更新）**：带金手指版本，BIOS 自动加载（读取游戏同名 `.BIOS`），效率最高，核心选项全汉化
- **3.10 ArmGBA（新增）**：效率高于 GPSP，移植 EZODE 震动，核心选项全汉化
- **3.11 全部 PCE 核心（更新）**：BIOS 自动加载（读取游戏同名 `.BIOS`），核心选项全汉化
- **3.12 NES / SNES / MD 等核心（更新）**：全部回到上游最新源码重编，核心选项补全汉化，64 位 + 32 位
- **3.13 XBOX / hakuX（新增）**：支持 Vulkan，核心选项全汉化（读取 `.iso` / `.chd`，需 64 位 RetroArch + Vulkan）
- **3.14 Mesen CE（新增）**：NES / FDS / SNES / GB / GBC / GBA / PCE / SMS / GG / WonderSwan，核心选项中文，64 位 + 32 位

### 4. EmulationStation 功能添加

- **4.1** 新增 3562 入口
- **4.2** 集成 Wi-Fi 界面入口以及 SSH 服务管理
- **4.3** 新增显示界面：亮度、伽马、色温
- **4.4** 新增摇杆设定入口：死区、用户态摇杆漂移校准、XBOX/NS 布局切换、关闭线性扳机上报
- **4.5** 新增摇杆灯与电源灯管理
- **4.6** 新增 batteryplus 服务，可自行选择开关
- **4.7** 新增风扇控制入口（仅带风扇设备），任意界面可用 **hotkey + Start** 切换开关
- **4.8** 新增性能设置入口：CPU / GPU / DMC 频率。默认 TF 卡系统 DMC 为 920M；AISLPC 的 DMC 限制 800，XiFan 限制 1056。芯片默认安全上限为 920，AISLPC 需先把 Loader 写入 eMMC 才能使用 920M；同时提供 Loader 更新入口
- **4.9** 新增 ZRAM 管理：多种算法、多种大小缓解内存压力，推荐 LZ4
- **4.10** 模拟器切换移到对应模拟器界面按 **SELECT** 打开；选择核心前请先选择模拟器，否则核心为空
- **4.11** 外接 USB Wi-Fi：Wi-Fi 列表内可在多个无线网口（内置 wlan0 / USB 网卡）之间切换，切换后按所选网口扫描与连接

### 5. 系统调整

- **5.1** 关闭状态下充电不会直接开机
- **5.2** 关闭状态下充电亮红色 LED；由于没有充电动画，用震动提示进入充电，充满后熄灭
- **5.3** 调整电池驱动，电量更准确（不要开 batteryplus 服务时走驱动数据）
- **5.4** 允许长按音量键快速加减电量
- **5.5** 更新 ogage 全局快捷键：
  - hotkey + 左：减少音量
  - hotkey + 右：增加音量
  - hotkey + 上：增加亮度
  - hotkey + 下：减少亮度
  - hotkey + Start：切换风扇 开/关
- **5.6** 增强 351Files：支持更多局域网无线传输协议，支持从百度云上传/下载，支持双列显示，支持 root 用户进入

---

### 构建

```bash
# 依赖：sudo、losetup、rsync、btrfs-progs、exfatprogs、parted、dosfstools、gdisk、7z、xz
# 基线镜像放仓库根目录，文件名固定：
#   dArkOS_rg52mini_trixie_06242026.img

sudo ./scripts/sync_image.sh --release
```

流程：刷 U-Boot → 构建期分区定尺（boot 256MiB / rootfs 11264MiB / ROM 占位）→ 挂载 →
同步 boot/rootfs → 打包 roms.tar → depmod → 清理首启状态 → 输出
`dArkOS3562_YYYYMMDD.img` 与 `.sha256`。`DARKOS_BUILD_DATE=YYYYMMDD` 可复现日期；
`--ci` 原地构建，不复制 12GB 镜像。

**F2FS 版本**（可选）：rootfs 由 btrfs 转成带压缩的 F2FS（`scripts/f2fs.conf`），工作副本与
发布镜像名带 `_f2fs` 后缀，源码树保持 btrfs 默认不变：

```bash
sudo ./scripts/sync_image.sh --f2fs       # btrfs + F2FS 两个版本
sudo ./scripts/sync_image.sh --f2fs-only  # 只构建 F2FS 版本
```

- 构建机要能产出压缩 f2fs：装 `f2fs-tools`，且内核启用 `CONFIG_F2FS_FS_COMPRESSION`
  （Ubuntu 的 azure/generic 内核有，WSL2 自带内核没有）。本地环境不支持时静默跳过，
  默认 btrfs 版本照常构建；`--ci` 下直接报错
- `boot/Image` 必须内建 F2FS（`CONFIG_F2FS_FS=y`、`F2FS_FS_COMPRESSION=y`、
  `F2FS_FS_ZSTD=y`）：uInitrd 里没有模块可加载
- `/etc/fstab`、`/boot/fstab.exfat` 与 `extlinux/conf.d/*.conf` 的 rootfs 类型在构建时
  改写，不改源码树
- **压缩的空间靠"释放"才省得出来**：这系内核写压缩文件时按原大小预留逻辑块。
  构建时对 `/usr`、`/opt` 下的 ELF 文件（跳过 `/usr/local`、`/opt/system`，范围见
  `f2fs.conf` 的 `F2FS_RELEASE_DIRS`）调用 `f2fs_io release_cblocks` 释放预留，
  **这些文件从此只读**（原地改写会报 EPERM，整体替换不受影响）。其余文件保持
  可写，压缩对它们不省空间
- 设备上的 fstab 不带压缩参数（`F2FS_FSTAB_OPTS`）：运行时新写的文件压缩也不省空间，
  只多出压缩开销；构建时压缩好的文件照常读取
- CI：默认只构建 btrfs；勾选 `f2fs` 输入后并行再构建一份 F2FS 版本

### 烧录与首次开机

- 用 dd / balenaEtcher 写入 SD 卡；**首启会重建 ROM 分区，刷机前备份 ROM/BIOS/存档**
- 首启：hook 应用机型 quirks → ROM 分区重建为 exFAT 并解包 roms.tar → 自动重启，
  第二次启动进入 ES；在 ES 中选择机型、连接 Wi-Fi（镜像不保存 Wi-Fi 密码）

### 目录结构

```
boot/      启动分区差异层（Image、hook.sh、DTB、extlinux）
rootfs/    rootfs 差异层（/usr/local/bin、/opt、ES 配置等）
uboot/     U-Boot 16MB blob 与刷写脚本
scripts/   sync_image.sh / repart_image.sh / mount_arkos.sh / convert_f2fs.sh / CI 辅助
dtbtools/  PC 端 DTB 选择工具
roms/      ROM 目录占位（实际 ROM 在设备 SD 卡）
.github/   CI 工作流
```

---

## English

### About

dArkOS 3562 is a **diff-layer** repository for RK3562 handhelds: the flashable image is
the baseline `dArkOS_rg52mini_trixie_06242026.img` (Debian trixie / aarch64, kernel
5.10.226, Btrfs rootfs, exFAT ROM partition) with this repository's `boot/` and
`rootfs/` overlaid. The baseline stays read-only and is never stored here;
`scripts/sync_image.sh` builds the work copy and the release image.

This document describes the **changes and additions on top of the baseline**.

### Credits

- [christianhaitian/dArkOS](https://github.com/christianhaitian/dArkOS/)
- [bmdhacks/dArkOS_rg52mini](https://github.com/bmdhacks/dArkOS_rg52mini)

---

## Release highlights

### 1. Device support

After flashing, use the **DTB selector** to switch models:

| Brand | Model | Menu hotkey |
|---|---|---|
| AISLPC | RG52 Mini | Home |
| AISLPC | RG43V | Select |
| AISLPC | RG43H | Select |
| AISLPC | Pocket AIS | Home |
| XiFan | NGP45HT | M |
| XiFan | XF55H | M |

- On most devices **hotkey + X (Y)** opens the quick menu; hotkey is the key listed above
- Most emulators exit with **Start + Select**; in RetroArch open the quick menu and quit

### 2. Emulators added

- **2.1 PS2 / ARMSX2 (new)**: Vulkan by default, BIOS in `/roms/bios`; **hotkey + Y opens the menu**
- **2.2 Wii / GameCube / Dolphin (new)**: Vulkan by default, games in `/roms/wii`, `/roms/gc`; **Start + Select exits**
- **2.3 NDS / DSperate (new)**: **Select + Y opens the menu**; improved Chinese font rendering, Vulkan rendering
- **2.4 Fake08 (updated)**
- **2.5 Flycast 2.7 (updated)**: Vulkan support; **Select opens the menu**
- **2.6 Flycast 2022 (new)**: Vulkan support; **Select opens the menu**
- **2.7 KRKR2 (new)**: games in `/roms/krkr2`; left stick moves the cursor, **A clicks**
- **2.8 mupen64plus (updated)**: all components updated
- **2.9 onscripter (new)**: standalone emulator plus a libretro core
- **2.10 PPSSPP / PPSSPP 2021 (updated)**: both support Vulkan; **L3 / Mode opens the menu**
- **2.11 YabaSanshiro (updated)**: four builds; **Select opens the menu**
- **2.12 PS Vita / Vita3K (new)**
- **2.13 Flash / Ruffle (new)**
- **2.14 retrorun (updated)**: supports the Flycast 2022 / Flycast 2021 cores; **hold Select + Start to exit**
- **2.15 DuckStation (updated)**: official build only for licensing reasons, BIOS in `/roms/bios`
  - hotkey + X (labelled Y on the pad) opens the menu
  - hotkey + L2 load state; hotkey + R2 save state; hotkey + L1 fast forward
- **2.16 Kodi (updated)**: hardware video decoding (Rockchip MPP)
- **2.17 FreeJ2ME (new)**: standalone emulator; **Select + X opens the menu**
- **2.18 OpenBOR LNS (new)**: new AveyondFly build, switchable with OpenBOR inside one system
- **2.19 RetroArch (updated)**: updated to the November 2026 build with Vulkan support, and the quick menu no longer corrupts under rotated Vulkan
  - hotkey + X opens the menu; hotkey + Y toggles the FPS display
  - hotkey + L rewind (off by default); hotkey + R fast forward
  - hotkey + L2 load state; hotkey + R2 save state

### 3. Cores added

- **3.1 ArmN64 (new)**: fully localized core options
- **3.2 Parallel N64 (updated)**: fully localized core options
- **3.3 3DS / Azahar (new)**: Vulkan support, fully localized core options; **hotkey + A** switches the layout in game, and the shortcut (ABXY) is configurable in the core options
- **3.4 GPSP (new)**: EZODE rumble and mGBA cheats, fully localized core options
- **3.5 mame2015 / mame2016 / native32 (new)**
- **3.6 YabaSanshiro Saturn core (new)**: fully localized core options
- **3.7 Parallel N64 Vulkan (new)**: fully localized core options
- **3.8 Parallel DC (new)**: fully localized core options
- **3.9 pcsx_rearmed (updated)**: cheat-enabled build, automatic BIOS loading (reads a `.BIOS` file with the same name as the game), the most efficient option, fully localized core options
- **3.10 ArmGBA (new)**: faster than GPSP, EZODE rumble ported, fully localized core options
- **3.11 All PCE cores (updated)**: automatic BIOS loading (same-name `.BIOS`), fully localized core options
- **3.12 NES / SNES / MD and related cores (updated)**: rebuilt from the latest upstream sources, complete Chinese core options, 64-bit and 32-bit
- **3.13 XBOX / hakuX (new)**: Vulkan support, fully localized core options (`.iso` / `.chd`, needs 64-bit RetroArch with Vulkan)
- **3.14 Mesen CE (new)**: NES / FDS / SNES / GB / GBC / GBA / PCE / SMS / GG / WonderSwan, Chinese core options, 64-bit and 32-bit

### 4. EmulationStation additions

- **4.1** New 3562 entry
- **4.2** Wi-Fi UI entry and SSH service management
- **4.3** Display settings: brightness, gamma, color temperature
- **4.4** Stick settings: deadzone, user-space drift calibration, XBOX/NS layout switch, disable linear trigger reporting
- **4.5** Stick LED and power LED management
- **4.6** batteryplus service toggle
- **4.7** Fan control entry (fan-equipped models only); **hotkey + Start** toggles it from any screen
- **4.8** Performance settings: CPU / GPU / DMC clocks. The default TF-card system runs DMC at 920M; AISLPC caps it at 800 and XiFan at 1056. The chip's stock safe limit is 920, and AISLPC needs the loader written to eMMC before 920M can be used; a loader update entry is provided as well
- **4.9** ZRAM management: several algorithms and sizes to relieve memory pressure (LZ4 recommended)
- **4.10** Emulator switching moved into each system's **SELECT** menu; choose the emulator before the core, otherwise the core list is empty
- **4.11** External USB Wi-Fi: the Wi-Fi list can switch between wireless interfaces (built-in wlan0 / USB adapter), and scans and connects on the selected one

### 5. System changes

- **5.1** Charging while powered off does not boot the device
- **5.2** A red LED lights up while charging with the device off; there is no charging animation, so the device vibrates when charging starts and the LED turns off when full
- **5.3** Battery driver tuned for more accurate readings (driver data is used when batteryplus is off)
- **5.4** Long-press the volume keys to change the battery level quickly
- **5.5** Updated ogage global hotkeys:
  - hotkey + Left: volume down
  - hotkey + Right: volume up
  - hotkey + Up: brightness up
  - hotkey + Down: brightness down
  - hotkey + Start: toggle the fan on/off
- **5.6** Enhanced 351Files: more LAN/wireless transfer protocols, Baidu Cloud upload/download, dual-pane view, and root access

---

### Build

```bash
# deps: sudo, losetup, rsync, btrfs-progs, exfatprogs, parted, dosfstools, gdisk, 7z, xz
# the baseline must be at the repository root:
#   dArkOS_rg52mini_trixie_06242026.img

sudo ./scripts/sync_image.sh --release
```

Pipeline: flash U-Boot → build-time partitioning (boot 256 MiB / rootfs 11264 MiB / ROM
placeholder) → mount → sync boot/rootfs → pack roms.tar → depmod → clear first-boot
state → write `dArkOS3562_YYYYMMDD.img` and `.sha256`. Use
`DARKOS_BUILD_DATE=YYYYMMDD` to reproduce a date; `--ci` builds in place without copying
the 12 GB image.

**F2FS variant** (optional): the rootfs is converted from btrfs to compressed F2FS
(`scripts/f2fs.conf`). The work copy and release image get a `_f2fs` suffix; the source
tree stays on the btrfs default:

```bash
sudo ./scripts/sync_image.sh --f2fs       # btrfs + F2FS, both versions
sudo ./scripts/sync_image.sh --f2fs-only  # F2FS only
```

- The build machine must be able to produce compressed f2fs: install `f2fs-tools` and
  run a kernel with `CONFIG_F2FS_FS_COMPRESSION` (Ubuntu azure/generic kernels have it,
  the stock WSL2 kernel does not). If the local machine cannot, the F2FS variant is
  skipped silently and the default btrfs build carries on; under `--ci` it is an error
- `boot/Image` must have F2FS built in (`CONFIG_F2FS_FS=y`, `F2FS_FS_COMPRESSION=y`,
  `F2FS_FS_ZSTD=y`): there are no modules in uInitrd
- The rootfs type in `/etc/fstab`, `/boot/fstab.exfat` and `extlinux/conf.d/*.conf` is
  rewritten at build time; the source tree is not touched
- **Compression only saves space after "releasing"**: this kernel family reserves the
  original number of logical blocks for every compressed file it writes. At the end of
  the build, ELF files under `/usr` and `/opt` (minus `/usr/local` and `/opt/system`,
  see `F2FS_RELEASE_DIRS` in `f2fs.conf`) get `f2fs_io release_cblocks`, and **those
  files become read-only** (writing them in place fails with EPERM; replacing them as
  a whole is fine). Everything else stays writable and gains no space from compression
- The on-device fstab carries no compression options (`F2FS_FSTAB_OPTS`): files written
  at runtime would not save space either and only pay the compression cost; files
  compressed at build time are read regardless of mount options
- CI: builds btrfs only by default; tick the `f2fs` input to build an F2FS version in
  parallel

### Flashing and first boot

- Write the image with dd or balenaEtcher; **the first boot rebuilds the ROM partition, so back up ROMs/BIOS/saves first**
- First boot: hook applies model quirks → ROM partition rebuilt as exFAT and roms.tar unpacked → automatic reboot; the second boot starts ES. Select the model and join Wi-Fi there (the image stores no Wi-Fi passwords)

### Directory layout

```
boot/      boot-partition diff layer (Image, hook.sh, DTB, extlinux)
rootfs/    rootfs diff layer (/usr/local/bin, /opt, ES config, ...)
uboot/     U-Boot 16 MB blob and flashing script
scripts/   sync_image.sh / repart_image.sh / mount_arkos.sh / convert_f2fs.sh / CI helpers
dtbtools/  PC-side DTB selection tool
roms/      ROM directory placeholders (real ROMs live on the SD card)
.github/   CI workflows
```

## HDMI 显示输出（2026-12-06，单 DTB）

- **内核**：rk628 的 HDMI 模式改由 cmdline `rk628_hdmi=1` 控制，不再需要
  `-hdmi.dtb`；基础 DTS 统一改为 I2S1 M1。HDMI Image 从
  `kernel_rk3562`（5.10.226，Linaro 6.3.1）重编。
- **切换方式**：`display-mode {hdmi|panel}` 仍使用原机型 DTB，只改
  `/boot/extlinux/extlinux.conf` 的 APPEND：
  - HDMI：`rk628_hdmi=1 video=HDMI-A-1:<分辨率>e video=DSI-1:d fbcon=rotate:0`
    可选 1080p / 720p / 720x480 / 640x480 / 1280x960 / 1600x1200
  - 内屏：恢复 `conf.d/<dev>.conf` 原始参数
  不复制 DTB、不覆盖槽文件、不写模式状态文件。
- **HDMI 分辨率**：rk628 force 模式暴露 6 个 mode，ES 的 dArkOS3562 设置页
  新增 `HDMI RESOLUTION` 子菜单；选择后由 `display-mode hdmi <mode>` 写入 extlinux 并重启。
- **console_detect**：设备配置表新增 `hdmi_support` 字段（每个机型显式写 0/1），
  `-H` 和 `-s` 的 `HDMI_SUPPORT` 直接取该字段；源码仍按启动配置里的
  `rk628_hdmi=1` 在 HDMI 时把旋转置 0，并从 `video=HDMI-A-1:` 解析当前
  HDMI 输出分辨率（`-r`/`-j`/`-s` 都返回该值；缺失时回退 1920x1080）。
  只有一个二进制，没有包装或 `.real`。
- **PPSSPP**：启动器用 `console_detect -o` 设置 `InternalScreenRotation`，不强制改图形后端。
- **Dolphin**：仅修正 Wiimote 配置落盘文件名（`WiimoteNew.ini`）。
- **手动切换**：命令为 `/usr/local/bin/display-switch`；ES 的 dArkOS3562 设置页
  根据 `console_detect -H` 显示 `DISPLAY MODE` 入口（AIS 不显示）。真正切到 HDMI 前，
  脚本再检查 `/sys/class/drm/card*-HDMI*`，不存在就提示无法切换。
  切换时同步 `~/.asoundrc`（首次切 HDMI 前备份到 `~/.asoundrc.panel`，
  HDMI 指向 rk628 dmix，内屏恢复该备份），不新增 systemd 服务或 udev 规则。
