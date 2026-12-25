#!/bin/sh
# scripts/build_kernel.sh が、必ずピン留めコミットのソースをビルドすることの検証。
#
# 前回の clone をそのまま使うと、古いソースのカーネルを新しい版として配布して
# しまう。カーネルの代わりに小さな git リポジトリを使い、make はスタブにする。
set -ue

REPO=$(cd "$(dirname "$0")/.." && pwd)
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

fail() { echo "FAIL: $1"; exit 1; }

UP="$WORK/upstream"
git init -q "$UP"
git -C "$UP" config uploadpack.allowAnySHA1InWant true
commit() {
    echo "$1" > "$UP/version"
    git -C "$UP" add version
    git -C "$UP" -c user.name=t -c user.email=t@example.com -c commit.gpgsign=false commit -q -m "$1"
    git -C "$UP" rev-parse HEAD
}
C1=$(commit one)
C2=$(commit two)

# make に渡ったソースを記録し、ビルドはそこで止める。
mkdir "$WORK/bin"
export BUILT="$WORK/built"
printf '#!/bin/sh\ncat "$2/version" > "$BUILT"\nexit 1\n' > "$WORK/bin/make"
chmod +x "$WORK/bin/make"

build() { # build <commit> [url]
    rm -f "$BUILT"
    PATH="$WORK/bin:$PATH" KERNEL_BUILD_DIR="$WORK/build" JOBS=1 LINUX_BRAIN_COMMIT="$1" \
        LINUX_BRAIN_URL="${2:-$UP}" bash "$REPO/scripts/build_kernel.sh" >/dev/null 2>&1 || true
}
built() { cat "$BUILT" 2>/dev/null || echo none; }

# 1. 最初の取得が失敗しても、次の実行で復帰する
build "$C1" "$WORK/no-such-repo"
[ "$(built)" = none ] || fail "取得に失敗したのにビルドした"
build "$C1"
[ "$(built)" = one ] || fail "取得に失敗したあと復帰しない ($(built))"

# 2. ピン留めを変えたら、前回の clone が残っていても新しいソースになる
build "$C2"
[ "$(built)" = two ] || fail "古いソース ($(built)) をビルドした"

# 3. 一致していれば取得し直さない（オフラインでも動く）
build "$C2" "$WORK/no-such-repo"
[ "$(built)" = two ] || fail "一致しているのに取得し直した"

echo "PASS: test_build_kernel_pin.sh"
