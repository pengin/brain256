#!/bin/sh
# donor 経路（make fetch → make docker-rootfs）で要るものを、make fetch が
# すべて取得することの検証。
#
# build_rootfs.sh は donor イメージのほかに data-grow 用の ipk も同梱する。
# 取得する手順が抜けていると、新しい clone では必ず失敗する（実際に抜けていた）。
set -ue

REPO=$(cd "$(dirname "$0")/.." && pwd)
fail() { echo "FAIL: $1"; exit 1; }

plan=$(make -s -n -C "$REPO" fetch)
for s in fetch_rootfs.sh fetch_data_grow_ipks.sh; do
    echo "$plan" | grep -q "scripts/$s" || fail "make fetch が $s を呼んでいない"
done

# 前提条件は、時間のかかる donor イメージの展開より前に確かめる。
check=$(grep -n '^ls "${IPK_CACHE}"/\*.ipk' "$REPO/scripts/build_rootfs.sh" | cut -d: -f1)
unpack=$(grep -n '^gunzip -c "${IMG_GZ}"' "$REPO/scripts/build_rootfs.sh" | cut -d: -f1)
[ -n "$check" ] && [ -n "$unpack" ] || fail "build_rootfs.sh の検査か展開が見つからない"
[ "$check" -lt "$unpack" ] || fail "ipk の検査が donor イメージの展開より後にある"

echo "PASS: test_donor_fetch.sh"
