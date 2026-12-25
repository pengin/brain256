DOCKER_IMAGE=brainwrt-builder
ROOTFS_VOLUME=brainwrt-rootfs
PROFILE?=imx28
# U-Boot と BrainLILO を取る buildbrain のリリース。
BUILDBRAIN_RELEASE?=2026-03-25-024518
export BUILDBRAIN_RELEASE
# カーネルは本リポジトリ自身がビルドして配布する。上流のリリースには
# コンテナ基盤に必要な設定が入っておらず brainwrt-ct が動かないため。
KERNEL_RELEASE?=kernel-6.1.70-1
export KERNEL_RELEASE
# docker-dtb は $$PWD を /work へ mount するので cache/ は /work/cache で見える。
# 別の場所の DTB を使う場合は DTB_SRC_DIR を /work 配下のパスで上書きする。
DTB_SRC_DIR?=/work/cache/kernel
# p1=boot(64M)+p2=rootfs(ROOTFS_PART_M、build_image.sh の既定は 160M)+
# p3=data(残り全部)。p3 はこのイメージのサイズまでしか無い。SD カードの実容量
# まで広げる brainwrt-data-grow は既定で無効にしてある（実機で明示的に enable
# する）。使うカードが大きいなら、ここを増やしておくのが手軽である。
# 既定は 2048MiB(=2.15GB)。市販の「4GB」カードの実容量は 3.7GiB 程度しかなく、
# 4096MiB(=4.29GB)では入らない。
IMG_SIZE_M?=2048
# 起動用 payload を作る Brain のモデル。既定で sh1-sh7 すべてを入れる。
# BrainLILO は実機の型番から loader/gen3_N.bin を選ぶので、全モデルぶんを置いて
# おけば 1 枚の SD をどの機種でも起動できる。増える容量は 7 MB ほどで、64 MB の
# boot パーティションに十分収まる。
# a7200/a7400 は入れられない。この 2 機種の nk は名前が同じ edna3exe.bin で
# 中身が違うため、1 枚の SD に同居できない。
BRAIN_MODELS?=sh1 sh2 sh3 sh4 sh5 sh6 sh7

# OpenWrt のリリースを固定する。更新時は意図的に変更し、実機で再テストする。
export OPENWRT_VERSION?=24.10.7
export OPENWRT_DONOR_PROFILE?=i2se_duckbill

# donor 経路（docker-rootfs）に要るもの一式。donor イメージには resize2fs が
# 入っていないので、build_rootfs.sh が同梱する ipk もここで取得する。
.PHONY: fetch
fetch:
	./scripts/fetch_rootfs.sh
	./scripts/fetch_data_grow_ipks.sh

.PHONY: fetch-ib
fetch-ib:
	./scripts/fetch_imagebuilder.sh

.PHONY: fetch-kernel
fetch-kernel:
	BRAIN_MODELS="$(BRAIN_MODELS)" ./scripts/fetch_kernel.sh $(PROFILE)

.PHONY: fetch-boot
fetch-boot:
	BRAIN_MODELS="$(BRAIN_MODELS)" ./scripts/fetch_boot.sh $(PROFILE)

.PHONY: docker-build
docker-build:
	docker build --platform linux/amd64 -t $(DOCKER_IMAGE) -f Dockerfile .

# ここから下はメンテナ専用。読者は実行しない（カーネルは fetch-kernel で取得する）。
KERNEL_DOCKER_IMAGE=brainwrt-kernel-builder
KERNEL_VERSION?=6.1.70-1

.PHONY: kernel-builder
kernel-builder:
	docker build --platform linux/amd64 -t $(KERNEL_DOCKER_IMAGE) -f Dockerfile.kernel .

.PHONY: kernel-release
kernel-release: kernel-builder
	docker run --rm --platform linux/amd64 \
		-e KERNEL_VERSION="$(KERNEL_VERSION)" \
		-v "$$PWD":/work -w /work $(KERNEL_DOCKER_IMAGE) \
		bash -lc "./scripts/build_kernel.sh"

# donor SD イメージから rootfs パーティションを取り出し、OpenWrt のカーネル
# モジュールを削除する（実際には linux-brain のカーネルを使うため）。profile の
# overlay を適用して output/rootfs-$(PROFILE).tar を作る。rootfs のツリーは
# bind mount したリポジトリではなく、必ず named volume に置く。Docker Desktop
# のホスト共有は mknod (EPERM) を拒否し、uid/gid をホストへ保持しない。また、
# 標準の APFS は大文字小文字を区別しない。これらは rootfs を静かに壊す。
#（APFS でも setuid ビットは正常に保持され、問題ではない。）出力 tarball は
# 属性を tar 内に持つため、bind mount 上に置いて安全である。
.PHONY: docker-rootfs
docker-rootfs: docker-volume-rm docker-volume-create docker-loop-clean
	docker run --rm --platform linux/amd64 --privileged \
		-e OPENWRT_VERSION -e OPENWRT_DONOR_PROFILE \
		-v $(ROOTFS_VOLUME):/work/rootfs \
		-v "$$PWD":/work -w /work $(DOCKER_IMAGE) \
		bash -lc "./scripts/build_rootfs.sh $(PROFILE)"

# ImageBuilder 経路。donor イメージを取り出す代わりに、
# profiles/*/packages.txt と FILES= で渡す overlay から rootfs を作る。
.PHONY: docker-rootfs-ib
docker-rootfs-ib: docker-volume-rm docker-volume-create docker-loop-clean
	docker run --rm --platform linux/amd64 --privileged \
		-e OPENWRT_VERSION -e OPENWRT_DONOR_PROFILE \
		-v $(ROOTFS_VOLUME):/work/rootfs \
		-v "$$PWD":/work -w /work $(DOCKER_IMAGE) \
		bash -lc "./scripts/build_rootfs_imagebuilder.sh $(PROFILE)"

# fetch-kernel が取得した DTB へ profiles/$(PROFILE)/dtb-patch.conf の内容を
# 適用し、output/dtb/ へ書き出す。取得元の DTB は書き換えない。
.PHONY: docker-dtb
docker-dtb:
	docker run --rm --platform linux/amd64 \
		-e BRAIN_MODELS="$(BRAIN_MODELS)" \
		-e DTB_SRC_DIR="$(DTB_SRC_DIR)" \
		-v "$$PWD":/work -w /work $(DOCKER_IMAGE) \
		bash -lc "./scripts/patch_dtb.sh $(PROFILE)"

.PHONY: docker-test-dtb
docker-test-dtb:
	docker run --rm --platform linux/amd64 \
		-v "$$PWD":/work -w /work $(DOCKER_IMAGE) \
		bash -lc "sh tests/test_patch_dtb.sh"

# rootfs tarball を展開し、fetch-kernel と fetch-boot が取得したカーネル・U-Boot・BrainLILO と組み合わせて SD イメージを作る。
# コンパイルは一切行わないので、自前の brainwrt-builder で完結する。
# SD イメージは output/rootfs-$(PROFILE).tar を焼き込む。overlay を直した後に
# rootfs を組み直さず docker-image を回すと、古い rootfs のイメージが黙って
# 出来上がる（実際にやった）。profiles/ のほうが新しければ止める。
# 種類は絞らない。シンボリックリンク（rc.d の自動起動）の変更はリンク自身の、
# ファイルの削除は親ディレクトリの更新時刻にしか現れない。
.PHONY: check-rootfs-fresh
check-rootfs-fresh:
	@test -f output/rootfs-$(PROFILE).tar || { \
		echo "error: output/rootfs-$(PROFILE).tar がありません -- 先に 'make docker-rootfs-ib'" >&2; \
		exit 1; }
	@stale=$$(find profiles/$(PROFILE) -newer output/rootfs-$(PROFILE).tar -print -quit); \
	if [ -n "$$stale" ]; then \
		echo "error: output/rootfs-$(PROFILE).tar より profiles/$(PROFILE) のほうが新しい" >&2; \
		echo "       (例: $$stale)" >&2; \
		echo "       overlay の変更が反映されていません -- 先に 'make docker-rootfs-ib'" >&2; \
		exit 1; \
	fi

# rootfs の展開先は、コンテナ自身のファイルシステム（/tmp/rootfs）である。/work は
# bind mount なので、macOS ではデバイスノードや所有者が壊れる（docker-rootfs の
# 説明を参照）。
.PHONY: docker-image
docker-image: check-rootfs-fresh docker-dtb docker-loop-clean
	docker run --rm --platform linux/amd64 --privileged \
		-e BRAIN_MODELS="$(BRAIN_MODELS)" \
		-e BRAINWRT_VERSION="$(BRAINWRT_VERSION)" \
		-v "$$PWD":/work -w /work $(DOCKER_IMAGE) \
		bash -lc "mkdir -p /tmp/rootfs && \
			tar -xpf output/rootfs-$(PROFILE).tar -C /tmp/rootfs && \
			./scripts/build_image.sh /tmp/rootfs sd_wrt.img $(IMG_SIZE_M)"

# 配布用の SD イメージを作って zip に固める。読者は「超クイックスタート」で
# この成果物をダウンロードするだけで済む（README 参照）。
#
# 容量は IMG_SIZE_M の指定に左右されないよう、ここで 2048MiB に固定する。
# 大きなカードを活かしたい読者は brainwrt-data-grow を enable するか、
# IMG_SIZE_M を上げて自分でビルドする。
# カーネルのリリースと同じ形にそろえる。タグと zip 名は sd-<version> で、
# イメージ内の /brainwrt_version にも同じ文字列を書き込む。
# 公開するものは .github/workflows/sd-release.yml が作る（版は起動時に指定する）。
SD_RELEASE_VERSION?=2026-08-13
SD_RELEASE_SIZE_M?=2048

.PHONY: sd-release
sd-release:
	$(MAKE) docker-image \
		IMG_SIZE_M=$(SD_RELEASE_SIZE_M) \
		BRAINWRT_VERSION=sd-$(SD_RELEASE_VERSION)
	rm -f output/brain256-sd-$(SD_RELEASE_VERSION).zip output/brainwrt-sd.img
	cp output/sd_wrt.img output/brainwrt-sd.img
	cd output && zip -q -9 brain256-sd-$(SD_RELEASE_VERSION).zip brainwrt-sd.img
	rm -f output/brainwrt-sd.img
	@ls -lh output/brain256-sd-$(SD_RELEASE_VERSION).zip
	@cd output && (sha256sum brain256-sd-$(SD_RELEASE_VERSION).zip 2>/dev/null \
		|| shasum -a 256 brain256-sd-$(SD_RELEASE_VERSION).zip)

# loop device はホスト（macOS では Docker Desktop VM）全体で共有される。kpartx を
# 使うコンテナが detach 前に終了すると残り、古い loop が 8 個あるだけで後続の
# イメージビルドがすべて壊れるため、先に掃除する。外すのは本リポジトリの
# ビルドが作ったものだけである（ビルドを直列実行する場合だけ安全）。
.PHONY: docker-loop-clean
docker-loop-clean:
	docker run --rm --platform linux/amd64 --privileged \
		-v "$$PWD":/work -w /work $(DOCKER_IMAGE) \
		sh ./scripts/clean_loops.sh

.PHONY: docker-volume-create
docker-volume-create:
	docker volume create $(ROOTFS_VOLUME)

.PHONY: docker-volume-rm
docker-volume-rm:
	docker volume rm $(ROOTFS_VOLUME) 2>/dev/null || true

.PHONY: clean
clean:
	rm -rf output/*.tar

.PHONY: distclean
distclean: clean docker-volume-rm
	rm -rf cache/*
