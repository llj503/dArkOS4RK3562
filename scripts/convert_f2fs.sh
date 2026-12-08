#!/usr/bin/env bash
# ============================================================
# convert_f2fs.sh — 把镜像里的 btrfs rootfs (p4) 转成 F2FS
#
# F2FS 没有原地转换工具, 这里是"读出来再写回去": 只读挂 p4 的 btrfs, 把内容
# rsync 进一个与 p4 等大的临时 f2fs 镜像, fsck 通过后整分区写回。p4 已经是
# f2fs 时什么都不做, 所以 sync_image.sh --f2fs 每次构建都可以直接调用。
#
# 必须在 repart_image.sh 之后运行: p4 定尺 (11G) 完成后, 临时镜像的大小才等于
# p4 的字节数, 写回时正好铺满分区。写回是整分区写入 (未用区域清零), 不能用
# conv=sparse: 留下的旧 btrfs 数据会让发布镜像的 xz 变大。
#
# mkfs 必须带 -O extra_attr,compression (见 f2fs.conf): f2fs-tools 要求
# compression 与 extra_attr 同时打开, 不带 -O 时特性位为 0。
#
# 压缩的空间要靠"释放"才省得出来 (语义见 f2fs.conf): 内核写压缩文件时按原大小
# 预留逻辑块, 调用 f2fs_io release_cblocks 之后预留才归还。所以每次写完内容
# 都要跑一遍 release_pass, 否则同步 dArkOS 层时会塞不进 11G。
#
# 构建机靠自己的内核往 f2fs 里写文件, 所以内核要启用 CONFIG_F2FS_FS_COMPRESSION
# (Ubuntu 的 azure/generic 内核有, WSL2 自带内核没有)。--supported 用一小块全零
# 数据做探针: 写入、释放之后占用明显变小才算支持 —— 只看挂载成功会漏掉"能挂载
# 但不压缩"的内核, 那种情况下参数被忽略, 做出来的镜像压缩不了、装不进 11G 分区。
#
# 用法:
#   sudo ./scripts/convert_f2fs.sh <img>                # btrfs -> f2fs (已是 f2fs 则跳过)
#   sudo ./scripts/convert_f2fs.sh --release <挂载点>   # 释放压缩预留并打印空间布局
#   sudo ./scripts/convert_f2fs.sh --supported          # 构建机能否产出压缩 f2fs: 能则 exit 0
# ============================================================
set -euo pipefail
D=$(cd "$(dirname "$0")/.." && pwd)
. "$D/scripts/f2fs.conf"
MKFS_FEATURES="extra_attr,compression"

LOOP=""; TLOOP=""; MNT_SRC=""; MNT_DST=""; TMP_DIR=""

cleanup() {
  set +e
  [[ -n "$MNT_DST" ]] && mountpoint -q "$MNT_DST" && umount "$MNT_DST"
  [[ -n "$MNT_SRC" ]] && mountpoint -q "$MNT_SRC" && umount "$MNT_SRC"
  [[ -n "$TLOOP" ]] && losetup -d "$TLOOP"
  [[ -n "$LOOP" ]] && losetup -d "$LOOP"
  [[ -n "$TMP_DIR" && -d "$TMP_DIR" ]] && rm -rf "$TMP_DIR"
}

need_root() {
  if [[ ${EUID:-$(id -u)} -ne 0 ]]; then
    echo "Please run as root (use sudo)." >&2
    exit 1
  fi
}

# 探针: 64M 的 f2fs 带压缩参数挂载, 写 16MiB 零, 释放压缩预留, 看占用是否变小。
#   压缩簇是 4 页, 每簇压缩后至少占 1 页, 所以 16MiB 最多只能压到 1/4 (4096KiB);
#   不压缩时是 16384KiB。取一半 (8192KiB) 作界限。
# 不支持压缩的内核挂载也能成功, 只是参数被丢掉, 释放也腾不出空间。
# 失败时不输出; 设 F2FS_PROBE_DEBUG=1 才把实测数值和出错原因打到 stderr。
f2fs_supported() {
  command -v mkfs.f2fs >/dev/null 2>&1 && command -v fsck.f2fs >/dev/null 2>&1 &&
    command -v f2fs_io >/dev/null 2>&1 || return 1
  local dir img mnt loop="" used opts rc=1
  dir="$(mktemp -d -t f2fs_probe.XXXXXX)" || return 1
  img="$dir/probe.img"
  mnt="$dir/mnt"
  mkdir "$mnt"
  # 链路在当前 shell 里跑 (不放进子 shell), loop 变量才留得到后面的清理
  if {
    truncate -s 64M "$img" &&
    mkfs.f2fs -q -l PROBE -O "$MKFS_FEATURES" "$img" &&
    loop="$(losetup --find --show "$img")" &&
    mount -t f2fs -o "$F2FS_MNT_OPTS" "$loop" "$mnt" &&
    dd if=/dev/zero of="$mnt/zero" bs=1M count=16 status=none &&
    sync -f "$mnt" &&
    f2fs_io release_cblocks "$mnt/zero" &&
    sync -f "$mnt"
  } 2>"$dir/err.log"; then
    used="$(du -k "$mnt/zero" 2>/dev/null | cut -f1 || true)"
    opts="$(findmnt -no OPTIONS "$mnt" 2>/dev/null || true)"
    if [[ "$used" =~ ^[0-9]+$ ]] && (( used < 8192 )); then rc=0; fi
    if [[ -n "${F2FS_PROBE_DEBUG:-}" ]]; then
      echo "f2fs 探针: 16MiB 零写入并释放预留后占用 ${used:-?}KiB (不压缩 16384, 压缩后约 4096), 挂载选项: ${opts:-?}" >&2
    fi
  elif [[ -n "${F2FS_PROBE_DEBUG:-}" ]]; then
    echo "f2fs 探针: mkfs / 挂载 / 写入 / 释放失败:" >&2
    cat "$dir/err.log" >&2
  fi
  [[ -n "$loop" ]] && umount "$mnt" 2>/dev/null
  [[ -n "$loop" ]] && losetup -d "$loop" 2>/dev/null
  rm -rf "$dir"
  return "$rc"
}

# 对 F2FS_RELEASE_DIRS 下的 ELF 文件释放压缩预留, 跳过 F2FS_RELEASE_SKIP 里的子目录。
# 只按文件头判断是不是 ELF, 不看路径和扩展名。已经释放过的文件 ioctl 会报
# EINVAL, 忽略即可 (每次构建都要重跑: 重新同步过的文件是新 inode)。
# 输出处理过的 ELF 文件数。
release_compressed() {
  local root="${1%/}" d f magic n=0
  local -a prune=()
  for d in $F2FS_RELEASE_SKIP; do
    [[ ${#prune[@]} -gt 0 ]] && prune+=(-o)
    prune+=(-path "$root$d")
  done
  while IFS= read -r -d '' f; do
    magic=""
    IFS= read -r -N4 magic < "$f" 2>/dev/null || true
    [[ "$magic" == $'\x7fELF' ]] || continue
    # 只释放真的能腾出空间的: 压缩块数小于逻辑块数。太小的、压不动的文件释放了
    # 也不省空间, 只会白白变只读。get_cblocks 读不到 (文件不是压缩 inode) 也跳过。
    cblocks="$(f2fs_io get_cblocks "$f" 2>/dev/null || true)"
    [[ "$cblocks" =~ ^[0-9]+$ ]] && (( cblocks * 4096 < $(stat -c %s "$f") )) || continue
    f2fs_io release_cblocks "$f" >/dev/null 2>&1 || true
    n=$((n + 1))
  done < <(for d in $F2FS_RELEASE_DIRS; do
             [[ -d "$root$d" ]] || continue
             if [[ ${#prune[@]} -gt 0 ]]; then
               find "$root$d" -xdev \( "${prune[@]}" \) -prune -o -type f -print0
             else
               find "$root$d" -xdev -type f -print0
             fi
           done)
  echo "$n"
}

release_pass() {
  local mnt="$1" before after n
  before="$(df -k --output=used "$mnt" | tail -1 | tr -d ' ')"
  n="$(release_compressed "$mnt")"
  after="$(df -k --output=used "$mnt" | tail -1 | tr -d ' ')"
  echo "   对 $n 个 ELF 文件释放压缩预留, 腾出 $(( (before - after) / 1024 ))MiB"
}

# 打印 F2FS 的空间布局: 分区的记账 (df) 和文件内容的表观大小 / 记账占用。
# "记账占用"是 st_blocks 之和: 释放过预留的压缩文件按压缩后的大小算, 没释放的
# (以及不压缩的文件) 按原大小算。
f2fs_report() {
  local mnt="$1" title="$2" apparent used
  echo "== F2FS 空间布局: $title"
  df -h "$mnt" | awk 'NR == 2 { printf "   分区 %s: 大小 %s, 已用 %s, 可用 %s (%s)\n", $1, $2, $3, $4, $5 }'
  apparent="$(du -sb --one-file-system "$mnt" | cut -f1)"
  used="$(du -s --block-size=1 --one-file-system "$mnt" | cut -f1)"
  awk -v a="$apparent" -v u="$used" 'BEGIN {
    printf "   文件内容: 表观 %.2f GiB, 记账占用 %.2f GiB (%.0f%%)\n", \
           a / 1073741824, u / 1073741824, (a > 0 ? u * 100 / a : 100)
  }'
}

main() {
  need_root

  local img="${1:-}"
  if [[ "$img" == "--supported" ]]; then
    f2fs_supported && exit 0
    exit 1
  fi
  if [[ "$img" == "--release" ]]; then
    local mnt="${2:-}"
    [[ -n "$mnt" && -d "$mnt" ]] || { echo "用法: sudo $0 --release <f2fs 挂载点>"; exit 1; }
    [[ "$(findmnt -no FSTYPE "$mnt" 2>/dev/null || true)" == f2fs ]] \
      || { echo "✗ $mnt 不是 f2fs 挂载点"; exit 1; }
    echo "== 释放 ELF 文件预留的压缩块"
    release_pass "$mnt"
    sync -f "$mnt"
    f2fs_report "$mnt" "最终镜像"
    exit 0
  fi
  [[ -n "$img" && "$img" != -* ]] || { echo "用法: sudo $0 <img> | --release <挂载点> | --supported"; exit 1; }
  [[ "$img" = /* ]] || img="$D/$img"
  [[ -f "$img" ]] || { echo "镜像不存在: $img"; exit 1; }

  local base="$D/dArkOS_rg52mini_trixie_06242026.img"
  if [[ -f "$base" && "$(readlink -f "$img")" == "$(readlink -f "$base")" ]]; then
    echo "✗ 拒绝转换基准镜像 — 它是只读基准"
    exit 1
  fi
  trap cleanup EXIT

  echo "== 解除已有 loop"
  while read -r dev; do [[ -n "$dev" ]] && losetup -d "$dev" || true; done < <(losetup -j "$img" | cut -d: -f1)

  LOOP="$(losetup --find --show -P "$img")"
  command -v udevadm >/dev/null 2>&1 && udevadm settle || sleep 1

  # p4 是 rootfs, 与 repart_image.sh 的分区约定一致
  local p4="${LOOP}p4" p4_type p4_bytes p4_label
  # -c /dev/null: 不读写 blkid 缓存, 写回后才能读到新的文件系统类型
  p4_type="$(blkid -c /dev/null -o value -s TYPE "$p4" 2>/dev/null || true)"
  case "$p4_type" in
    f2fs)  echo "== p4 已是 f2fs, 跳过转换"; exit 0 ;;
    btrfs) ;;
    *) echo "✗ p4 不是 btrfs (检测到: ${p4_type:-无文件系统}), 无法转 F2FS"; exit 1 ;;
  esac

  p4_bytes="$(blockdev --getsize64 "$p4")"
  p4_label="$(blkid -c /dev/null -o value -s LABEL "$p4" 2>/dev/null || true)"
  local work_base new
  work_base="$(cd "$(dirname "$img")" && pwd)"
  # 临时镜像放在工作镜像旁边: 与 p4 等大的稀疏文件, /tmp 可能是很小的 tmpfs
  TMP_DIR="$(mktemp -d -p "$work_base" tmp_f2fs.XXXXXX)"
  MNT_SRC="$TMP_DIR/src"; MNT_DST="$TMP_DIR/dst"
  new="$TMP_DIR/rootfs.f2fs"
  mkdir -p "$MNT_SRC" "$MNT_DST"

  echo "== 只读挂载 btrfs p4, 内容导入临时 F2FS 镜像 (${F2FS_MNT_OPTS})"
  # 工作副本与基准镜像的 btrfs UUID 相同, 清掉内核里残留的设备登记
  btrfs device scan --forget 2>/dev/null || true
  mount -o ro "$p4" "$MNT_SRC"
  truncate -s "$p4_bytes" "$new"
  mkfs.f2fs -q -l "${p4_label:-ROOTFS}" -O "$MKFS_FEATURES" "$new"
  TLOOP="$(losetup --find --show "$new")"
  mount -t f2fs -o "$F2FS_MNT_OPTS" "$TLOOP" "$MNT_DST"
  # -H: perl/klibc 等硬链接; -S: 保留稀疏文件; 属主/权限/设备节点原样带过去
  rsync -aAXHS --numeric-ids --one-file-system "$MNT_SRC"/ "$MNT_DST"/
  sync -f "$MNT_DST"
  # 先释放一遍, 后面同步 dArkOS 层 (约 3G) 才有地方放
  echo "== 释放 ELF 文件预留的压缩块"
  release_pass "$MNT_DST"
  f2fs_report "$MNT_DST" "转换后"
  sync -f "$MNT_DST"
  umount "$MNT_DST"
  losetup -d "$TLOOP"; TLOOP=""
  umount "$MNT_SRC"

  echo "== fsck.f2fs 校验临时镜像"
  local fsck_out rc=0
  fsck_out="$(fsck.f2fs -p "$new" 2>&1)" || rc=$?
  (( rc == 0 )) || { echo "$fsck_out" | tail -40; echo "✗ fsck.f2fs 报错 (rc=$rc), 中止"; exit 1; }
  grep -q 'compression' <<< "$fsck_out" || { echo "✗ 临时镜像没有 compression 特性, mkfs 参数没有生效"; exit 1; }

  echo "== 写回 p4: $(( p4_bytes / 1024 / 1024 ))MiB"
  dd if="$new" of="$p4" bs=16M conv=fsync status=none
  rm -f "$new"
  [[ "$(blkid -c /dev/null -o value -s TYPE "$p4" 2>/dev/null || true)" == f2fs ]] \
    || { echo "✗ 写回后 p4 没有识别为 f2fs"; exit 1; }
  losetup -d "$LOOP"; LOOP=""
  echo "✓ rootfs 已转为 F2FS"
}

main "$@"
