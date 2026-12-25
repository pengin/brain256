#!/bin/sh
# dry-run seam を使い、up が正しい overlay / cgroup / ujail コマンドを組むか検証する。
set -eu
here=$(cd "$(dirname "$0")" && pwd)
CT="$here/../../profiles/imx28/overlay/usr/sbin/brainwrt-ct"
root=$(mktemp -d)
mkdir -p "$root/data/apps/webcam/root" "$root/data/apps/webcam/work" "$root/data/apps/webcam/merged"
cp "$here/fixtures/webcam/manifest.conf" "$root/data/apps/webcam/manifest.conf"

out=$(BRAINWRT_CT_DRYRUN=1 BRAINWRT_CT_APPS="$root/data/apps" \
      BRAINWRT_CT_CGROOT="$root/sys/fs/cgroup" "$CT" up webcam)

fail=0
check() { echo "$out" | grep -qF -e "$1" || { echo "MISSING: $1"; fail=1; }; }
check "mount -t overlay overlay -o lowerdir=/,upperdir=$root/data/apps/webcam/root,workdir=$root/data/apps/webcam/work $root/data/apps/webcam/merged"
check "memory.max <- 33554432"
check "cpu.max <- 50000 100000"
check "ujail"
check "-R $root/data/apps/webcam/merged"
check "-w /dev/video0"
check "/usr/bin/webcam-run"

# 制限値の書式。正しい値は変換し、不正な値は何も実行せずに止まる。
try() { # try <key> <value>
  printf 'exec="/x"\n%s="%s"\n' "$1" "$2" > "$root/data/apps/webcam/manifest.conf"
  BRAINWRT_CT_DRYRUN=1 BRAINWRT_CT_APPS="$root/data/apps" \
    BRAINWRT_CT_CGROOT="$root/sys/fs/cgroup" "$CT" up webcam 2>/dev/null
}
good() { # good <key> <value> <expected>
  out=$(try "$1" "$2") || { echo "should accept $1=$2"; fail=1; }
  check "$3"
}
bad() { # bad <key> <value>
  if out=$(try "$1" "$2"); then echo "should reject $1=$2"; fail=1; fi
  [ -z "$out" ] || { echo "$1=$2 ran something before failing: $out"; fail=1; }
}
good mem_max 1048576 "memory.max <- 1048576"
good mem_max 512k "memory.max <- 524288"
good mem_max 1G "memory.max <- 1073741824"
good cpu_max 25 "cpu.max <- 25000 100000"
for v in 32MB 1.5M M -1 0 010M '3 2M' max; do bad mem_max "$v"; done
for v in half 12.5% % 0% -5% '5 0%'; do bad cpu_max "$v"; done

[ "$fail" = 0 ] && echo "PASS" || { echo "FAIL"; exit 1; }
rm -rf "$root"
