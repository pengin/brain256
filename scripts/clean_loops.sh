#!/bin/sh
# 途中で終了したビルドが残した loop device と、その上の kpartx のマッピングを外す。
# brainwrt-builder コンテナ内で --privileged を付けて実行する（Makefile の
# docker-loop-clean 参照）。
#
# 特権コンテナはカーネルをそのまま操作する。Linux ホストで `dmsetup remove_all` や
# `losetup -D` を使うと、ホストの LUKS や LVM、ほかの用途の loop まで外れてしまう。
# そのため、本リポジトリのビルドが作るイメージのファイル名で対象を絞る。
# 名前を変えるときは build_rootfs.sh、build_rootfs_imagebuilder.sh、Makefile の
# docker-image と合わせること。
set -eu

losetup -l -n -O NAME,BACK-FILE | while read -r dev file; do
    # コンテナが消えたあとは、元のファイル名に " (deleted)" が付く。
    case "${file% (deleted)}" in
        */brainwrt-donor.img|*/brainwrt-ib.img|*/output/sd_wrt.img) ;;
        *) continue ;;
    esac

    # kpartx が作るマッピングの名前は loop0p1 のようになる。loop1 の掃除で
    # loop10p1 に触らないよう、番号の直後が p<数字> のものだけを選ぶ。
    n=${dev##*/}
    busy=0
    for map in $(dmsetup ls 2>/dev/null | awk '{print $1}' | grep "^${n}p[0-9][0-9]*\$" || true); do
        dmsetup remove "$map" </dev/null || busy=1
    done
    if [ "$busy" = 1 ]; then
        echo "clean_loops: ${dev} (${file}) は使用中のため残します" >&2
        continue
    fi

    echo "clean_loops: ${dev} (${file}) を外します"
    losetup -d "$dev" || echo "clean_loops: ${dev} を外せませんでした" >&2
done
