#!/bin/sh
# overlay の rc.d に、起動時に動かすサービスのリンクが揃っていることの検証。
#
# ImageBuilder は /etc/init.d/ の rc.common スクリプトをすべて enable するが、
# donor 経路の build_rootfs.sh は overlay をコピーするだけである。リンクが無いと、
# donor 経路の rootfs でだけサービスが黙って動かない（brainwrt-ct で実際に起きた）。
# brainwrt-data-grow は意図して外してある（test_data_grow_disabled.sh 参照）。
set -ue

REPO=$(cd "$(dirname "$0")/.." && pwd)
ETC="$REPO/profiles/imx28/overlay/etc"

fail() { echo "FAIL: $1"; exit 1; }

# リンク名の番号は init スクリプトの START / STOP から決まる。
check_link() { # check_link <S|K> <START|STOP> <service>
    num=$(sed -n "s/^$2=//p" "$ETC/init.d/$3")
    [ -n "$num" ] || fail "$3 に $2 がない"
    link="$ETC/rc.d/$1$num$3"
    [ -L "$link" ] || fail "$1$num$3 のリンクがない"
    [ "$(readlink "$link")" = "../init.d/$3" ] || fail "$1$num$3 のリンク先が違う"
    [ -x "$link" ] || fail "$3 に実行権限がない"
}

for s in brainwrt-data brainwrt-gadget brainwrt-ct; do
    check_link S START "$s"
done
check_link K STOP brainwrt-ct

echo "PASS: test_rcd_links.sh"
