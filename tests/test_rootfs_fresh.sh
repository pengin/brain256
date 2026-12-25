#!/bin/sh
# make check-rootfs-fresh が、overlay のどんな変更でも古い rootfs を見つけることの検証。
set -ue

REPO=$(cd "$(dirname "$0")/.." && pwd)
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

fail() { echo "FAIL: $1"; exit 1; }

RCD="$WORK/profiles/imx28/overlay/etc/rc.d"
# すべて古い時刻にそろえ、その後に作った rootfs を用意する。
setup() {
    rm -rf "$WORK/profiles" "$WORK/output"
    mkdir -p "$RCD" "$WORK/output"
    echo a > "$RCD/../a.conf"
    echo b > "$RCD/../b.conf"
    ln -s ../init.d/svc "$RCD/S10svc"
    find "$WORK/profiles" -exec touch -h -t 202001010000 {} +
    touch -t 202001020000 "$WORK/output/rootfs-imx28.tar"
}
fresh() { make -s -C "$WORK" -f "$REPO/Makefile" check-rootfs-fresh >/dev/null 2>&1; }

setup
fresh || fail "変更していないのに古いと判断した"

echo changed > "$RCD/../a.conf"
if fresh; then fail "ファイルの変更を見逃した"; fi

setup; ln -s ../init.d/new "$RCD/S95new"
if fresh; then fail "リンクの追加を見逃した"; fi

# 親ディレクトリの時刻を戻し、リンク自身の時刻だけでも気付けることを確かめる。
touch -t 202001010000 "$RCD"
if fresh; then fail "リンク自身の更新時刻を見ていない"; fi

setup; rm "$RCD/../b.conf"
if fresh; then fail "ファイルの削除を見逃した"; fi

echo "PASS: test_rootfs_fresh.sh"
