#!/bin/sh
# make docker-image が rootfs を bind mount（/work）の外に展開することの検証。
#
# macOS のホスト共有は mknod を拒否し、uid/gid も保持しない。そこに展開すると、
# デバイスノードや所有者の壊れた rootfs が黙って SD イメージに入る。
set -ue

REPO=$(cd "$(dirname "$0")/.." && pwd)
fail() { echo "FAIL: $1"; exit 1; }

plan=$(make -s -n -C "$REPO" docker-image)
dest=$(echo "$plan" | sed -n 's/.*tar -xpf output\/rootfs-[^ ]* -C \([^ ]*\).*/\1/p')
used=$(echo "$plan" | sed -n 's/.*build_image\.sh \([^ ]*\) .*/\1/p')
[ -n "$dest" ] || fail "rootfs の展開先を読み取れない"
[ "$dest" = "$used" ] || fail "展開先 ($dest) と build_image.sh に渡す場所 ($used) が違う"
case "$dest" in
    /work|/work/*) fail "$dest は bind mount の中" ;;
    /*) ;;
    *) fail "$dest は作業ディレクトリ（bind mount）からの相対パス" ;;
esac

echo "PASS: test_rootfs_location.sh"
