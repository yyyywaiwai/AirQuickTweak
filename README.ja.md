# AirQuick

[English](README.md) | 日本語

AirQuick は、rootless 脱獄環境の iOS で、純正の AirDrop 画面から Android 端末と Quick Share で送受信できるようにする tweak です。Apple 端末との通常の AirDrop と併用できます。`sharingd` と `AirDrop` に読み込まれ、共有画面に新しいボタンや切替画面は追加しません。

**実験段階です。** 通信、保存先、純正 UI の状態、端末の安定性には未解決の点があります。導入前にデータをバックアップし、削除手順を確認してください。

## 機能

- Android 端末が純正 AirDrop 画面の候補に表示されます。
- Android からの受信は、純正 AirDrop の承認画面で行います。Quick Share の受信は、AirDrop の受信設定が「すべての人」のときだけ動作します。
- 転送の進捗は純正 AirDrop の進捗表示に出ます。
- 転送は BLE から速い経路へ切り替わります。共通の LAN があればそれを使い、なければ Android 側が転送用に作る Wi-Fi ネットワークを使うため、共通 LAN は不要です（0.1.2 以降、0.1.5 から 5 GHz を優先します）。
- Quick Share 専用の端末名を任意で設定できます。
- 「すべての人」の 10 分制限を任意で解除できます。

## 動作条件

- rootless 脱獄環境。パッケージのアーキテクチャは `iphoneos-arm64` です。
- iOS 15.0 以降、arm64 / arm64e。
- 依存パッケージ: `mobilesubstrate`（Substrate 互換のフック実装）、`preferenceloader`、`ldid`。

実機での確認済み構成は iPhone 12 mini（iOS 17.0）と iPhone 6s（iOS 15.8.8）です。iOS 16 / 18 / 26 / 27 の端末での送受信は未検証です。

## インストール

[Releases](https://github.com/yyyywaiwai/AirQuickTweak/releases) から `com.yyyywaiwai.airquick_<version>_iphoneos-arm64.deb` を取得し、Sileo / Zebra / Filza または `dpkg -i` でインストールします。

インストール・更新時には `sharingd` と `AirDrop` を終了して新版を読み込みます。respring や再起動は不要です。**進行中の共有は中断するため、転送していない状態で導入してください。**

iOS 15 のみ、インストール時に AirDrop 拡張の Bluetooth 権限レコードが存在しない場合だけ追加します。既存の権限設定は上書きせず、このパッケージが追加したレコードは内容が変わっていなければ削除時・ダウングレード時に取り消します。

旧 `dev.airquick` パッケージは `Conflicts` / `Replaces` により導入時に置き換えられます。

リリースごとの変更は [CHANGELOG.ja.md](CHANGELOG.ja.md)（[English](CHANGELOG.md)）にまとめています。

## 使い方

- **Apple 端末との AirDrop:** いつもの純正 AirDrop 画面から相手を選択します。
- **iPhone → Android:** Android で Quick Share の受信画面を開き、iOS の共有画面から純正 AirDrop 画面の Android 候補を選択します。表示された 4 桁の PIN と共有内容を照合し、Android 側で承認します。
- **Android → iPhone:** iPhone の AirDrop 受信設定を「すべての人（10分間のみ）」にし、Android の Quick Share で対象の iPhone を選択します。PIN と内容を照合し、iPhone の純正受信確認で承認します。

## 設定

「設定」→「AirQuick」から変更できます。

- **Quick Share device name:** Quick Share で使う名前を設定します。純正 AirDrop とシステムの端末名は変更しません。制御文字を除く UTF-8 で 100 バイトまでです。空欄または無効な名前の場合はシステムの端末名を使います。変更は転送がないときに反映されます。
- **Disable 10min restrictions**（既定は OFF）: ON の間、AirDrop の「すべての人」は 10 分後に自動解除されません。このスイッチだけでは「すべての人」には変更されず、「受信しない」「連絡先のみ」への手動の切り替えはそのまま反映します。OFF に戻すと、元の選択時刻を基準に純正の期限監視を再開します。**ON の間は、手動で公開範囲を変えるまで近くの端末から発見され続けます。**

## 制限

- Quick Share の受信は「すべての人」のときに限ります。「連絡先のみ」での受信は対象外です。
- Quick Share のテキスト・URL は UTF-8 で最大 4 MiB です。
- 送信するファイルは合計 4 GiB までです。端末には 64 MiB の空き容量を残します。共有元アプリからの項目の読み込みは 30 秒でタイムアウトします。
- 受信時は純正 AirDrop が返したディレクトリを使用し、有効な保存先が得られない場合は受信を拒否します。
- 動画、連絡先、Live Photo、フォルダ、共有形式の混在、ほかのアプリのファイルプロバイダは未検証です。

## 不具合の報告

別パッケージの **AirQuick Diagnostics**（`com.yyyywaiwai.airquick.diagnostics`、同じ [Releases](https://github.com/yyyywaiwai/AirQuickTweak/releases) にある rootless deb）をインストールします。

1. ホーム画面の **「AirQuick診断」** を開き、記録を開始します。
2. 純正 AirDrop 画面で不具合を再現します。
3. アプリに戻って停止し、JSONL ファイル 1 本を共有します。[GitHub の Issue](https://github.com/yyyywaiwai/AirQuickTweak/issues) に、試した内容（送受信の方向、時刻、相手側で実際に保存されたか）とあわせて添付してください。

PC は不要です。1 回の記録は最大 10 分・8 MiB で、生のシステムログ、端末名、UUID、MAC アドレス、PIN、ファイル名・本文は保存しません。詳しくは [diagnostics/README.md](diagnostics/README.md) を参照してください。

## アンインストール

パッケージマネージャで `com.yyyywaiwai.airquick` を削除します（または SSH 越しに `./scripts/uninstall.sh`）。転送していない状態で実施してください。受信済みのファイルは削除しません。

## ソースからビルド

macOS、iPhoneOS SDK を含む Xcode、XcodeGen、Theos（既定は `$HOME/theos`、`THEOS` で変更可能）、`ldid`、`dpkg-deb`、SwiftPM の依存関係と固定した Google Nearby ソースを取得できるネットワークが必要です。

```sh
git clone --recursive https://github.com/yyyywaiwai/AirQuickTweak.git
cd AirQuickTweak
./scripts/build-package.sh
```

スクリプトは固定した Nearby ソースの準備・検証、core framework と tweak のビルド、`.deb` の内容検査を行います。`gmake` があればそれを使い、`AQ_MAKE` で明示的に指定することもできます。パッケージのパスは `.theos/last_package` に記録されます。

USB 経由の SSH で導入する場合（`iproxy` は別ターミナルで起動します）:

```sh
iproxy --source 127.0.0.1 --udid <UDID> 2222:22
./scripts/install.sh "$(cat .theos/last_package)"
```

接続先は `SSH_HOST` / `SSH_PORT` / `SSH_USER` で変更できます（既定値は `127.0.0.1` / `2222` / `root`）。

その他のスクリプト:

- `./scripts/build-diagnostics.sh` — 診断パッケージのビルド。
- `./scripts/test.sh` — ホスト試験。
- `./AirQuickCore/scripts/test.sh` — 通信コアの試験。

## 関連リポジトリ

- [AirQuickCore](https://github.com/yyyywaiwai/AirQuickCore) — 共通の Quick Share 通信コア（このリポジトリでは `AirQuickCore` submodule として使用）。
- [AirQuickApp](https://github.com/yyyywaiwai/AirQuickApp) — 同じ通信コアを使う、未脱獄 iOS 向けの独立アプリ。
- [AirQuick-research](https://github.com/yyyywaiwai/AirQuick-research) — 調査メモと実機検証の記録。

## 依存コードのライセンス

[THIRD_PARTY_NOTICES.md](https://github.com/yyyywaiwai/AirQuickCore/blob/main/THIRD_PARTY_NOTICES.md) を参照してください。バイナリパッケージには `/var/jb/usr/share/doc/com.yyyywaiwai.airquick/` にライセンス本文を同梱しています。Quick Share と AirDrop はそれぞれの所有者の商標であり、このプロジェクトは Google および Apple とは無関係です。
