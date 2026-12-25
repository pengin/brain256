#!/bin/sh
# scripts/clean_loops.sh が、本リポジトリのビルドが残した loop だけを外すことの検証。
#
# 特権コンテナで動くため、対象を絞り損ねると Linux ホストの LUKS や LVM、ほかの
# 用途の loop まで外してしまう。losetup と dmsetup はスタブに置き換える。
set -ue

REPO=$(cd "$(dirname "$0")/.." && pwd)
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

fail() { echo "FAIL: $1"; cat "$WORK/calls"; exit 1; }

mkdir "$WORK/bin"
export CALLS="$WORK/calls"
: > "$CALLS"

cat > "$WORK/bin/losetup" <<'EOF'
#!/bin/sh
if [ "$1" = -l ]; then
    cat <<'LIST'
/dev/loop0  /tmp/tmp.abc/brainwrt-donor.img (deleted)
/dev/loop1  /work/output/sd_wrt.img
/dev/loop2  /home/user/My VM/disk.img
/dev/loop3  /var/lib/snapd/snaps/core_1.snap
/dev/loop4  /tmp/tmp.def/brainwrt-ib.img
/dev/loop5  /home/user/other/sd_wrt.img
/dev/loop6  /output/sd_wrt.img
LIST
    exit 0
fi
echo "losetup $*" >> "$CALLS"
EOF

# loop6p1 は使用中で外せない、という状況を作る。
cat > "$WORK/bin/dmsetup" <<'EOF'
#!/bin/sh
if [ "$1" = ls ]; then
    printf '%s\t(252:0)\n' luks-home vg0-root loop0p1 loop0p2 loop1p1 loop10p1 loop2p1 loop6p1
    exit 0
fi
echo "dmsetup $*" >> "$CALLS"
[ "$2" != loop6p1 ]
EOF
chmod +x "$WORK/bin/losetup" "$WORK/bin/dmsetup"

PATH="$WORK/bin:$PATH" sh "$REPO/scripts/clean_loops.sh" >/dev/null 2>&1 \
    || fail "clean_loops.sh が失敗した"

cat > "$WORK/expected" <<'EOF'
dmsetup remove loop0p1
dmsetup remove loop0p2
losetup -d /dev/loop0
dmsetup remove loop1p1
losetup -d /dev/loop1
losetup -d /dev/loop4
dmsetup remove loop6p1
EOF
cmp -s "$WORK/expected" "$CALLS" || fail "外した対象が想定と違う"

# ビルド側のファイル名と食い違うと、残った loop を片付けられなくなる。
grep -q 'kpartx -av "${WORK}/brainwrt-donor.img"' "$REPO/scripts/build_rootfs.sh" \
    || fail "build_rootfs.sh のイメージ名が clean_loops.sh と合っていない"
grep -q 'kpartx -av "${WORKIMG}/brainwrt-ib.img"' "$REPO/scripts/build_rootfs_imagebuilder.sh" \
    || fail "build_rootfs_imagebuilder.sh のイメージ名が clean_loops.sh と合っていない"
grep -q 'build_image.sh output/work/rootfs sd_wrt.img' "$REPO/Makefile" \
    || fail "Makefile のイメージ名が clean_loops.sh と合っていない"

echo "PASS: test_clean_loops.sh"
