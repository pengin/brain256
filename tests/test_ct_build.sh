#!/bin/sh
# scripts/ct.sh build が途中で失敗しても、bundles/<name>/root/ を失わないことの検証。
#
# root/ には Dockerfile が COPY する手書きのファイル（webcam-run など）がある。
# 先に消してから作り直すと、失敗したときに二度とビルドできなくなる。
# Docker は使わず、docker コマンドをスタブに置き換える。
set -ue

REPO=$(cd "$(dirname "$0")/.." && pwd)
command -v rsync >/dev/null 2>&1 || { echo "SKIP: rsync がない"; exit 0; }
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

fail() { echo "FAIL: $1"; exit 1; }

mkdir -p "$WORK/repo/scripts" "$WORK/bin" "$WORK/tmp" "$WORK/img/built/usr/bin" "$WORK/img/base/etc"
cp "$REPO/scripts/ct.sh" "$WORK/repo/scripts/"
B="$WORK/repo/bundles/demo"

# base と、それに app を足したイメージの中身
echo base > "$WORK/img/base/etc/common"
cp -a "$WORK/img/base/etc" "$WORK/img/built/"
echo new > "$WORK/img/built/usr/bin/app"
export IMG="$WORK/img" CALLS="$WORK/calls"

cat > "$WORK/bin/docker" <<'EOF'
#!/bin/sh
echo "$*" >> "$CALLS"
case "$1" in
    create) case "$2" in brainwrt-bundle-*) echo built ;; *) echo base ;; esac ;;
    export)
        [ "$4" != "${FAIL_EXPORT:-}" ] || exit 1
        tar -C "$IMG/$4" -cf "$3" . ;;
    inspect) echo "ct.exec=/usr/bin/app" ;;
esac
EOF
chmod +x "$WORK/bin/docker"

build() { PATH="$WORK/bin:$PATH" TMPDIR="$WORK/tmp" sh "$WORK/repo/scripts/ct.sh" build demo >"$WORK/log" 2>&1; }
setup() {
    rm -rf "$B"; mkdir -p "$B/root/usr/bin"; : > "$CALLS"
    echo FROM > "$B/Dockerfile"; echo handwritten > "$B/root/usr/bin/run"
}
no_leftovers() {
    [ -z "$(ls -A "$WORK/tmp")" ] || fail "$1: 一時ディレクトリが残っている"
    [ "$(ls -d "$B"/root*)" = "$B/root" ] || fail "$1: 作りかけの root が残っている"
}

# 1. どちらの export が失敗しても、root/ は元のまま
for c in built base; do
    setup
    # `FAIL_EXPORT=$c build` と書くと、macOS の sh では関数を抜けても値が残る。
    if (export FAIL_EXPORT="$c"; build); then fail "docker export ($c) の失敗を見逃した"; fi
    [ "$(cat "$B/root/usr/bin/run" 2>/dev/null)" = handwritten ] || fail "$c の失敗で root/ が消えた"
    grep -qx "rm $c" "$CALLS" || fail "$c のコンテナが残っている"
    no_leftovers "$c の失敗"
done

# 2. 成功したときは、差分だけの root/ に入れ替わる
setup
build || { cat "$WORK/log"; fail "build が失敗した"; }
[ "$(cat "$B/root/usr/bin/app")" = new ] || fail "差分が root/ に入っていない"
[ ! -e "$B/root/usr/bin/run" ] || fail "古い root/ の中身が残っている"
[ ! -e "$B/root/etc/common" ] || fail "base と同じファイルが混ざっている"
# root/ は overlay の一番上の階層になる。0700 だと / を読めなくなる。
[ "$(ls -ld "$B/root" | cut -c1-10)" = "$(ls -ld "$WORK/img/built" | cut -c1-10)" ] || fail "root/ の権限が変わった"
grep -qx 'exec="/usr/bin/app"' "$B/manifest.conf" || fail "manifest.conf ができていない"
no_leftovers "成功"

echo "PASS: test_ct_build.sh"
