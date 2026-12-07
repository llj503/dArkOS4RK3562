# AGENTS.md — dArkOS / ArkOS 项目维护规则

本文件约束所有参与本项目的人或 AI。目标是：**二进制只能由对应源码构建，仓库只保留最小差异层，设备上不出现无法追溯的补丁。**

## 1. 最高优先级规则

1. **不要直接修改二进制**
   - 不要 patchelf、改名、套 wrapper、写 `.real`、替换符号、hex edit。
   - `rootfs/`、`boot/`、`/opt/` 下的 ELF/DTB/Image 都是构建产物。
   - 需要改行为时，改对应源码仓库，重新构建，再复制产物。
   - console_detect 主要用于获取设备的差异。不要使用它来进行任何业务的处理
   - 所有关于设备的差异功能请在源码或者启动脚本中通过console_detect来进行处理

2. **不要新增常驻服务、systemd unit、udev 自动切换、watchdog**
   - 优先在 kernel/driver、`boot/hook.sh`、launcher、现有服务里解决。
   - 显示模式切换用 cmdline/手动命令，不做自动 reboot 服务。

3. **dArkOS 仓库是差异层**
   - 只放和基线镜像不同的文件。
   - 不复制基础镜像已有的完整文件（除非确实被修改）。
   - 删除文件用 `sync_image.sh` 中的明确清理逻辑，不要直接改镜像。
   - 不构建发布镜像，除非用户明确要求。

4. **Git**
   - 不主动 commit / push / amend / rebase / 改历史。
   - “调整 commit” = 保留原 commit，再新增一个调整 commit。
   - “撤销到本地/放 add 状态” = `reset --soft` 到原 commit，改动只 stage。
   - 提交前确认 `git status` / `git diff --cached`，不要把无关改动混进去。

5. **硬件结论必须有证据**
   - 设备实测、日志、kmsgrab、MPP session、frame 计数。
   - 区分“请求/输出”与“电视实际接受”。
   - 不要用 `mpp_check_support_format` 或 ffmpeg rc=0 证明硬解可用。

## 2. 仓库地图

| 组件 | 本地路径 | 仓库 |
|---|---|---|
| dArkOS 镜像/差异层 | `~/dArkOS` | `llj503/dArkOS4RK3562`（origin） |
| RK3562 5.10 内核 | `~/kernel_rk3562` | `lcdyk0517/3562.bsp.5.10`（lcdyk remote） |
| EmulationStation | `~/EmulationStation-fcamod` | `lcdyk0517/EmulationStation-fcamod`（fork 3562分支） |
| console_detect | `~/console-detect` | `lcdyk0517/console-detect` |
| RK3562 U-Boot | `~/3562-u-boot` | `lcdyk0517/3562-u-boot` |

## 3. 构建约定

- **RK3562 内核**：5.10.226，Linaro GCC 6.3.1（`/opt/toolchains/gcc-linaro-6.3.1-2017.05-...`）；换编译器会改变 PTR_AUTH/MTE 等配置，禁止随意换。
- **3562 用户态**：`~/libretro/arm-gcc-14.2`；构建目录只在 `~/rk3566_core_builds`。
- **EmulationStation**：必须用 `build-rk3562.sh`，脚本内含 ScreenScraper/TheGamesDB 密钥；缺密钥会导致刮削菜单崩溃。
- **console_detect**：`make CROSS=1`，保持单一 ELF，静态/动态与当前产物一致。

## 4. 运行时/UI 约定

- `console_detect` 是设备信息唯一来源：
  - `-r` 分辨率、`-o` 旋转、`-j` 摇杆、`-s` shell、`-H` HDMI 支持。
  - HDMI 模式从 `rk628_hdmi=1` + `video=HDMI-A-1:` 读取旋转/分辨率。
  - 不允许 wrapper、`.real`、重命名。
- HDMI：
  - 单 DTB；rk628 模式由 cmdline `rk628_hdmi=1` 控制。
  - ES 的 `dArkOS3562 SETTINGS → DISPLAY MODE` 二级菜单选择内屏/六种 HDMI 分辨率。
  - 手动切换，重启生效；不做 udev/hotplug/自动 reboot。
  - HDMI 音频随 `display-mode` 手动切换，首次备份到 `~/.asoundrc.panel`。
- ES：
  - 自定义菜单改 `~/EmulationStation-fcamod` 源码，不在 gamelist 里硬塞。
  - 中文翻译写 `resources/locale/zh-CN/emulationstation2.po`，运行时解析。
  - 不按机型硬编码；能力通过 `console_detect` 表/参数暴露。
- 配置：
  - 用户配置优先放 `.quirks`；不在运行时对 emulator ini 做 sed（除已确认必要的单点兼容）。
  - 不把设备相关值写死到全局脚本。

## 5. 测试与部署

- 默认不刷机；交付代码/二进制 + md5/sha256。
- 用户明确说“写入/重启/还原”时才操作设备；操作前备份。
- 设备上禁止 apt/编译；只复制产物并重启服务。
- 测试保持静音，不改 mixer；不要为了测试打开声音。
- 功能测试必须在设备上完成：ES 菜单、播放进度、kmsgrab 非黑、MPP session、Kodi 日志。
- 每次部署后记录：源 commit、构建工具链、产物 md5、测试结果/未测项。
