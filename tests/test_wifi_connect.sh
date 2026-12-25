#!/bin/sh
# brainwrt-wifi-connect が wpa_supplicant へ渡す設定の検証。
#
# wpa_supplicant は "..." の中のエスケープを解釈しない。" や \ を含む SSID / PSK に
# バックスラッシュを足すと、違う値になって認証に失敗する。
set -ue

REPO=$(cd "$(dirname "$0")/.." && pwd)
SCRIPT="$REPO/profiles/imx28/overlay/usr/sbin/brainwrt-wifi-connect"
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

fail() { echo "FAIL: $1"; exit 1; }

mkdir -p "$WORK/bin" "$WORK/net/wlan0" "$WORK/run"
export CALLS="$WORK/calls"
for c in ip killall sleep wpa_supplicant udhcpc; do
    printf '#!/bin/sh\necho "%s $*" >> "$CALLS"\n' "$c" > "$WORK/bin/$c"
done
printf '#!/bin/sh\necho "Connected to 00:00:00:00:00:00"\n' > "$WORK/bin/iw"
chmod +x "$WORK"/bin/*

connect() {
    : > "$CALLS"
    PATH="$WORK/bin:$PATH" SYS_NET="$WORK/net" RUN_DIR="$WORK/run" sh "$SCRIPT" "$@" >/dev/null 2>&1
}
CONF="$WORK/run/wpa_supplicant-wlan0.conf"

# 1. 記号や空白、日本語を含む値を、書き換えずに渡す
connect 'My "Home" \ $AP 無線' 'pa\ss"wo`rd$1' || fail "接続処理が失敗した"
grep -qxF '	ssid="My "Home" \ $AP 無線"' "$CONF" || fail "ssid が書き換わっている: $(grep ssid= "$CONF")"
grep -qxF '	psk="pa\ss"wo`rd$1"' "$CONF" || fail "psk が書き換わっている"
grep -q "^wpa_supplicant .*-c $CONF" "$CALLS" || fail "wpa_supplicant が設定を使っていない"

# 2. 設定の行を増やせる制御文字は断る
nl='
'
for v in "abc${nl}	key_mgmt=NONE" "$(printf 'a\tb')" "abc${nl}"; do
    if connect "$v" password; then fail "制御文字を含む SSID を受け付けた"; fi
    if connect ssid "$v"; then fail "制御文字を含む PSK を受け付けた"; fi
    [ ! -s "$CALLS" ] || fail "断る前に何か実行した"
done

# 3. udhcpc を常駐させ（-q を付けない）、前回のものは止めてから始める
sleep 60 & old=$!
echo "$old" > "$WORK/run/brainwrt-udhcpc-wlan0.pid"
connect ssid password || fail "再接続が失敗した"
wait "$old" 2>/dev/null && fail "前回の udhcpc が止まっていない"
grep -q '^udhcpc .*-p .*/brainwrt-udhcpc-wlan0.pid' "$CALLS" || fail "udhcpc の PID を記録していない"
if grep -q '^udhcpc .* -q' "$CALLS"; then fail "udhcpc が取得後に終了する指定になっている"; fi

echo "PASS: test_wifi_connect.sh"
