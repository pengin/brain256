Brain 用のビルド済み SD イメージです。展開して Micro SD カードへ書き込めば、そのまま起動します。Docker も OpenWrt ImageBuilder も要りません。

## 使い方

1. `brain256-sd-@VERSION@.zip` を展開し、`brainwrt-sd.img` を取り出す
2. 4GB 以上の Micro SD カードへ書き込む（Raspberry Pi Imager、balenaEtcher、`dd` のいずれでも可）
3. Brain に挿し、メニューから「アプリ」→「Launch Linux」を選ぶ
4. USB ケーブルでホスト PC とつなぐと、Brain が USB Ethernet 機器として見える

```sh
# ホスト PC 側（macOS の例。en5 は環境で変わります）
sudo ifconfig en5 192.168.28.1 netmask 255.255.255.0 up
ssh root@192.168.28.2          # root、パスワードなし
```

詳しい手順は [README の「超クイックスタート」](https://github.com/pengin/brain256#超クイックスタートビルドせずに動かす) を参照してください。

## 対応機種

**PW-SH1 から PW-SH7 のどれでも起動します。** 機種ごとにイメージを分けていません。BrainLILO が実機の型番を読み取り、対応する U-Boot を選びます。

PW-A7200 / A7400 には対応していません。この 2 機種の `nk` はどちらも `edna3exe.bin` という同じ名前で中身が違うため、1 枚のカードに同居できないためです。

## 中身

| 項目 | 内容 |
|---|---|
| ベース | OpenWrt 24.10.7（mxs / generic、arm_arm926ej-s） |
| カーネル | Linux 6.1.70（linux-brain 由来、本リポジトリでビルド） |
| イメージサイズ | 2048 MiB |
| パーティション | p1 boot 64MB（FAT32） / p2 rootfs 160MB / p3 data 約 1.8GB |
| コンテナ基盤 | `brainwrt-ct`（overlayfs + ujail + cgroup v2） |
| USB | dual-role。起動時は device role（USB Ethernet）、`brainwrt-usb-mode host` で切り替え |

## 注意

- **イメージは 2048 MiB（約 2.15GB）です。** 4GB カードには収まりますが、2GB カードには入りません。
- **データ領域は自動では広がりません。** 大きなカードを使い切りたい場合は、実機で次を実行してください。MBR を書き換えたあと自動で再起動し、`resize2fs` が走ります。

  ```sh
  /etc/init.d/brainwrt-data-grow enable
  reboot
  ```

- 実機での動作確認は PW-SH3 を中心に行っています。

## 検証

```
sha256  @SHA256@  brain256-sd-@VERSION@.zip
```

ビルド元のコミット: @COMMIT@

## ライセンス

このイメージには GPL-2.0 のソフトウェア（Linux カーネル、U-Boot、OpenWrt の各パッケージ）が含まれます。対応するソースの所在は [NOTICE.md](https://github.com/pengin/brain256/blob/main/NOTICE.md) の第 5 節にまとめています。
