#!/bin/sh
# brainwrt-usb-mode が udhcpc を常駐させ、role の切り替えで止めることの検証。
#
# udhcpc -q はアドレスを取得すると終了するので、リースの期限が切れても更新されない。
# 常駐させる代わりに、切り替えのたびに前回のものを片付ける必要がある。
set -ue

REPO=$(cd "$(dirname "$0")/.." && pwd)
SCRIPT="$REPO/profiles/imx28/overlay/usr/sbin/brainwrt-usb-mode"
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

fail() { echo "FAIL: $1"; exit 1; }

mkdir -p "$WORK/bin" "$WORK/net/eth0" "$WORK/role/ci_hdrc" "$WORK/run"
export CALLS="$WORK/calls"
for c in ip sleep udhcpc; do
    printf '#!/bin/sh\necho "%s $*" >> "$CALLS"\n' "$c" > "$WORK/bin/$c"
done
chmod +x "$WORK"/bin/*

mode() {
    : > "$CALLS"
    PATH="$WORK/bin:$PATH" USB_ROLE_DIR="$WORK/role" SYS_NET="$WORK/net" \
        RUN_DIR="$WORK/run" sh "$SCRIPT" "$1"
}

# netifd が起動した udhcpc には触らない。
sleep 60 & netifd=$!
echo "$netifd" > "$WORK/run/udhcpc-lan.pid"

for role in host device; do
    sleep 60 & old=$!
    echo "$old" > "$WORK/run/brainwrt-udhcpc-eth0.pid"
    out=$(mode "$role") || fail "$role への切り替えが失敗した"
    [ "$out" = "$role" ] || fail "role の表示が $out になっている"
    wait "$old" 2>/dev/null && fail "$role: 前回の udhcpc が止まっていない"
    [ ! -f "$WORK/run/brainwrt-udhcpc-eth0.pid" ] || fail "$role: 古い PID ファイルが残っている"
    if [ "$role" = host ]; then
        grep -q '^udhcpc -i eth0 .*-p .*/brainwrt-udhcpc-eth0.pid' "$CALLS" || fail "udhcpc を起動していない"
        if grep -q '^udhcpc .* -q' "$CALLS"; then fail "udhcpc が取得後に終了する指定になっている"; fi
    else
        if grep -q '^udhcpc' "$CALLS"; then fail "device で udhcpc を起動した"; fi
    fi
done

kill -0 "$netifd" 2>/dev/null || fail "netifd の udhcpc まで止めた"
kill "$netifd"

echo "PASS: test_usb_mode.sh"
