#!/bin/bash
# 出来上がった SD イメージの中身を検査する。CI（.github/workflows/rootfs.yml）から
# 呼ぶ。手元の Linux でも、make docker-image のあとに実行できる。
#
#   tests/check_sd_image.sh [イメージ]
#
# マウントはしないので root 権限は要らない。sfdisk、mtools、e2fsprogs（debugfs）を
# 使う。起動するかどうかまでは分からない。それは実機で確かめること。
# pipefail は付けない。grep -q が先に終わると、左側のコマンドの SIGPIPE で失敗になる。
set -ue
export LC_ALL=C.UTF-8

REPO="$(cd "$(dirname "$0")/.." && pwd)"
IMG="${1:-${REPO}/output/sd_wrt.img}"
MODELS="${BRAIN_MODELS:-sh1 sh2 sh3 sh4 sh5 sh6 sh7}"
PATH="${PATH}:/usr/sbin:/sbin"

for t in sfdisk mdir debugfs; do
    command -v "$t" >/dev/null || { echo "error: $t がありません" >&2; exit 1; }
done
[ -f "${IMG}" ] || { echo "error: ${IMG} がありません" >&2; exit 1; }

failed=0
ng() { echo "NG: $1"; failed=1; }

# --- パーティション -------------------------------------------------------
TABLE=$(sfdisk -d "${IMG}" | sed -n 's/.*start= *\([0-9]*\), size= *\([0-9]*\), type=\([0-9a-f]*\).*/\1 \2 \3/p')
echo "${TABLE}"
[ "$(echo "${TABLE}" | awk '{print $3}' | xargs)" = "b 83 83" ] \
    || { echo "NG: パーティションが boot / rootfs / data の 3 つになっていない"; exit 1; }
offset() { echo "${TABLE}" | sed -n "$1p" | awk '{print $1 * 512}'; }
SIZE=$(stat -c %s "${IMG}")
[ "${SIZE}" -le $((3700 * 1024 * 1024)) ] || ng "4GB カードに入らない (${SIZE} バイト)"

# --- p1: BrainLILO がモデルごとに選ぶファイル -----------------------------
P1=$(mdir -b -/ -i "${IMG}@@$(offset 1)" ::)
p1_has() { echo "${P1}" | grep -qixF "::/$1" || ng "p1 に $1 がない"; }
p1_has zImage
p1_has brainwrt_version
for f in index.din AppMain.cfg AppMain.exe AppMain_.exe BrainLILO.dll BrainLILODrv.dll; do
    p1_has "アプリ/Launch Linux/$f"
done
n=0
for m in ${MODELS}; do
    p1_has "imx28-pw${m}.dtb"
    p1_has "loader/gen3_${m#sh}.bin"
    n=$((n + 1))
done
nk=$(echo "${P1}" | grep -ciE '^::/nk/eds.*exe\.bin$' || true)
[ "${nk}" = "${n}" ] || ng "p1 の nk が ${nk} 個 (対象モデルは ${n} 機種)"

# --- p2: rootfs -----------------------------------------------------------
p2() { debugfs -R "$1" "${IMG}?offset=$(offset 2)" 2>/dev/null; }
p2_has() { p2 "stat $1" | grep -q '^Inode:' || ng "p2 に $1 がない"; }
# brainwrt-ct が使うもの
for f in /bin/busybox /sbin/ujail /usr/sbin/brainwrt-ct /usr/sbin/brainwrt-kdreset \
         /usr/sbin/brainwrt-vtreset /etc/init.d/brainwrt-data-grow; do
    p2_has "$f"
done
p2 "stat /usr/sbin/brainwrt-ct" | grep -qE 'Mode: +0755' || ng "brainwrt-ct の権限が 0755 でない"
# ビルドしたユーザーの所有のまま写したり、展開先のファイルシステムが所有者を保持
# しなかったりすると、ここが root でなくなる。
for f in / /etc /etc/init.d/brainwrt-ct /usr/sbin/brainwrt-ct /bin/busybox; do
    p2 "stat $f" | grep -qE 'User: +0 +Group: +0 ' || ng "$f の所有者が root でない"
done

RCD=$(p2 "ls -p /etc/rc.d" | cut -d/ -f6)
for l in S10brainwrt-data S15brainwrt-gadget S95brainwrt-ct; do
    echo "${RCD}" | grep -qxF "$l" || ng "自動起動のリンク $l がない"
done
if echo "${RCD}" | grep -q 'brainwrt-data-grow$'; then
    ng "brainwrt-data-grow が既定で有効になっている"
fi
if p2 "stat /lib/modules" | grep -q '^Inode:'; then
    ng "使えないカーネルモジュールが残っている"
fi
# 拡張に使う resize2fs は、経路によって本体か ipk のどちらかで入る。
if ! p2 "stat /usr/sbin/resize2fs" | grep -q '^Inode:' \
    && ! p2 "ls -p /usr/share/brainwrt-data-grow" | grep -q '/resize2fs_.*\.ipk/'; then
    ng "resize2fs がない (brainwrt-data-grow が完走しない)"
fi

# --- p3: /data ------------------------------------------------------------
debugfs -R "show_super_stats -h" "${IMG}?offset=$(offset 3)" 2>/dev/null \
    | grep -qE '^Filesystem volume name: +data$' || ng "p3 が data の ext4 になっていない"

[ "${failed}" = 0 ] || exit 1
echo "PASS: ${IMG}"
