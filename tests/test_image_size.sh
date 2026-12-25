#!/bin/sh
# 既定の手順で作る SD イメージが、4GB カードに収まることの検証。
#
# README は 4GB 以上のカードを案内している。「4GB」は 40 億バイトで、実容量は
# それより少ない 3.7GiB(=3788MiB)程度しかない。4096MiB のイメージは入らず、dd が
# 途中で止まって p3 が壊れる。
set -ue

REPO=$(cd "$(dirname "$0")/.." && pwd)
LIMIT_M=3700

fail() { echo "FAIL: $1"; exit 1; }

for target in docker-image sd-release; do
    size=$(make -s -n -C "$REPO" "$target" | sed -n 's/.* sd_wrt\.img \([0-9][0-9]*\)".*/\1/p')
    [ -n "$size" ] || fail "$target のイメージサイズを読み取れない"
    [ "$size" -le "$LIMIT_M" ] || fail "$target の既定 ${size}MiB は 4GB カードに入らない"
done

# README の説明と実際の既定値が食い違わないようにする。
def=$(sed -n 's/^IMG_SIZE_M?=//p' "$REPO/Makefile")
grep -q "\`IMG_SIZE_M\`、既定 $def MiB" "$REPO/README.md" \
    || fail "README の IMG_SIZE_M の既定値が Makefile ($def) と違う"

echo "PASS: test_image_size.sh"
