# AirQuick

[English](README.md) | 日本語

AirQuick は、rootless 脱獄環境の iOS で、純正の AirDrop 画面から Android 端末と Quick Share で送受信できるようにする tweak です。Apple 端末との通常の AirDrop と併用できます。`sharingd` と `AirDrop` に読み込まれ、共有画面に新しいボタンや切替画面は追加しません。

通信、保存先、純正 UI の状態、端末の安定性には未解決の点があります。導入前にデータをバックアップし、削除手順を確認してください。

<img src="havoc/ja/01-send.png" alt="AirDrop の画面から Android に送信" width="46%"> <img src="havoc/ja/02-receive.png" alt="Android から届いた共有を AirDrop の通知で受け入れる" width="46%">

## 機能

- Android 端末が純正 AirDrop 画面の候補に表示されます。
- Android からの受信は、純正 AirDrop の承認画面で行います。Quick Share の受信は、AirDrop の受信設定が「すべての人」のときだけ動作します。
- 転送の進捗は純正 AirDrop の進捗表示に出ます。
- ファイルのデータは Wi-Fi で送ります。共通の LAN で Android 端末に届く場合はその LAN を使います。届かない場合は BLE で接続を始め、Android 側が転送用に作る Wi-Fi ネットワークへ切り替えるため、共通 LAN は不要です（0.1.2 以降、0.1.5 から 5 GHz を優先します）。
- Quick Share 専用の端末名を任意で設定できます。
- 「すべての人」の 10 分制限を任意で解除できます。

## 仕組み

AirQuick は専用のアプリや画面を追加しません。近くにある Quick Share 対応の Android 端末を、AirDrop の相手と同じように純正 AirDrop の画面へ表示します。その候補を選ぶと、同じ画面の裏で Quick Share のプロトコルを使って相手と通信します。受信では、AirDrop の受信設定が「すべての人」の間だけ iPhone を Quick Share から見える状態にし、届いた要求を純正 AirDrop の承認画面に表示します。Apple 端末との送受信は AirDrop がそのまま処理します。

以下はソースコードに沿った説明です。実機で確認できているのは、[動作条件](#動作条件) に挙げた構成だけです。

### 各部品が動く場所

```mermaid
flowchart TB
    subgraph SETTINGS["設定アプリ"]
        PREFS["AirQuickPrefs.bundle<br/>（PreferenceLoader<br/>経由で開く）"]
    end
    FILTER["AirQuick.plist<br/>（MobileSubstrate の<br/>フィルタ）"]
    BLEPERM["AirQuickBLEPermission<br/>（インストール時に実行、<br/>iOS 15 のみ）"]
    subgraph SHARINGD["sharingd（AirDrop を受け持つ iOS のシステムデーモン）"]
        T1["AirQuick.dylib"]
        C1["AirQuickCore.framework"]
        T1 -- "利用" --> C1
    end
    subgraph AIRDROP["AirDrop（AirDrop 専用の画面を表示する拡張）"]
        T2["AirQuick.dylib"]
        C2["AirQuickCore.framework"]
        MP["AirQuickModernProgress18.dylib<br/>AirQuickModernProgress27.dylib<br/>（必要なときだけ読み込む）"]
        T2 -- "利用" --> C2
        T2 -- "利用" --> MP
    end
    ANDROID["Android 端末<br/>（Quick Share）"]
    HELPER["AirQuickWiFiHelper<br/>（root で動く LaunchDaemon）"]
    WIFI["iPhone の Wi-Fi"]

    PREFS -- "保存した設定と<br/>変更の通知" --> SHARINGD
    FILTER -. "AirQuick.dylib を<br/>読み込ませる" .-> SHARINGD
    FILTER -. "AirQuick.dylib を<br/>読み込ませる" .-> AIRDROP
    BLEPERM -. "Bluetooth 権限レコードを<br/>なければ追加" .-> AIRDROP
    SHARINGD -- "ローカル UNIX ソケット" --> HELPER
    AIRDROP -- "ローカル UNIX ソケット" --> HELPER
    HELPER -- "転送用 Wi-Fi に参加し、<br/>終了後に元の<br/>ネットワークへ戻す" --> WIFI
    SHARINGD <-- "Quick Share<br/>（BLE / Wi-Fi）" ----> ANDROID
    AIRDROP <-- "Quick Share<br/>（BLE / Wi-Fi）" ----> ANDROID
```

パッケージは次の部品をインストールします。

- `AirQuick.dylib` が tweak の本体です。`AirQuick.plist` は MobileSubstrate のフィルタ（tweak をどのプロセスに読み込むかをフック実装へ伝えるファイル）で、`sharingd` と `AirDrop` だけを指定しています。
- `sharingd` は AirDrop を受け持つ iOS のシステムデーモンです。tweak はこの中で、共有画面に並ぶ AirDrop の候補へ Android 端末を追加し、その候補が選ばれると送信を始めます。受信もすべてここで処理します。AirDrop の受信設定を約 2 秒ごとに読み取り、「すべての人」の間だけ iPhone を Quick Share から見える状態にして、届いた要求を純正の承認画面へ渡します。10 分制限を解除するオプションもここで働きます（`Sources/AirQuickTweak/Tweak.x`、`AQLifecycle.x`、`AQReceiving.x`、`AQEveryoneTimeout.xm`）。
- `AirDrop` は AirDrop 専用の画面を表示するシステムの拡張です。tweak はこの中で、画面の一覧に Android 端末を追加し、送信を始め、進捗を画面へ渡します。この画面の作りは iOS のバージョンによって違うため、古い画面（`AQBrowser.x`）と新しい画面（`AQModern*.x*`）を別々に処理しています。
- `AirQuickCore.framework` は Quick Share の通信を受け持ちます。端末を探し、接続し、データを送受信します。tweak は両方のプロセスでこれを使います。[AirQuickCore](https://github.com/yyyywaiwai/AirQuickCore) からビルドしたものです。
- `AirQuickModernProgress18.dylib` と `AirQuickModernProgress27.dylib` は、iOS 18 と iOS 27 の AirDrop 画面に進捗を表示します。tweak は `AirDrop` の中で、その画面があるときだけ対応するほうを読み込みます。動作するのは解析した 2 つのシステムビルド（iOS 18.0 22A3354 と iOS 27.0 24A437）だけで、どちらも実機では未検証です。進捗を渡す経路を使えない画面では、候補名に状態を文字で表示します。
- `AirQuickWiFiHelper` は root で動く LaunchDaemon（システムが起動して動かし続ける常駐プログラム）です。Wi-Fi の接続先を切り替えるのはこの部品だけです。tweak はローカル UNIX ソケット（端末の外に出ない接続）でこのヘルパーにつなぎます（[Wi-Fi ヘルパーの安全策](#wi-fi-ヘルパーの安全策) を参照）。
- `AirQuickPrefs.bundle` は設定ページです。「設定」アプリが PreferenceLoader 経由で開き、保存された値を tweak が読み取ります。
- `AirQuickBLEPermission` は、インストールスクリプトが iOS 15 でだけ実行します。iOS 15 では tweak の Bluetooth スキャンが `AirDrop` 拡張からの要求として扱われ、この拡張に Bluetooth の権限レコードがないとスキャンが始まりません。そのため、レコードがない場合に限って追加します（[インストール](#インストール) を参照）。

### Android への送信

```mermaid
sequenceDiagram
    actor U as 利用者
    participant UI as 純正 AirDrop の画面
    participant AQ as AirQuick.dylib
    participant CORE as AirQuickCore
    participant DROID as Android 端末

    U->>UI: 共有画面または AirDrop 専用の画面を開く
    UI->>AQ: 近くの端末の一覧を開始（ここをフック）
    AQ->>CORE: Quick Share 端末の探索を開始
    CORE-->>DROID: BLE と LAN で探索
    DROID-->>CORE: 発見
    CORE->>AQ: 端末一覧の変化を通知
    AQ->>UI: Android 端末の候補を追加
    UI-->>U: Apple 端末と並んで Android 端末が表示される
    U->>UI: Android の候補をタップ
    UI->>AQ: 送信の要求（AirQuick が追加した候補だけを引き取る）
    AQ->>CORE: 共有する項目をこの端末へ送信
    CORE->>DROID: 接続して UKEY2 の鍵交換
    Note over CORE,DROID: 両方の端末が同じ 4 桁の確認コードを導き出す
    CORE->>AQ: 承認待ち（確認コード付き）
    AQ->>UI: Android の候補に確認コードを表示
    U->>DROID: 確認コードと共有内容を見比べ、Android 側で承認
    DROID->>CORE: 承認
    CORE->>DROID: ファイルのデータ（通信経路は後の図のとおり）
    loop データの送信中
        CORE->>AQ: 進捗
        AQ->>UI: 純正の画面が使う形式で進捗を更新
    end
    CORE->>AQ: 完了
    AQ->>UI: 候補を送信済みにする
    UI-->>U: 純正の進捗表示が送信済みになる
```

- tweak が Quick Share 端末を探すのは、純正 AirDrop の一覧が開いている間だけです。
- Quick Share で送信するのは、AirQuick が追加した候補をタップしたときだけです。Apple 端末へのタップはこれまでどおり純正 AirDrop の処理に渡ります。
- 4 桁の確認コードは UKEY2（Quick Share が接続時に行う鍵交換）から作られます。両方の端末が同じコードを導き出すので、承認する前に利用者が 2 つを見比べます。iPhone では AirDrop の一覧の Android 端末名と一緒に表示され、画面によっては `PIN` と書かれています。
- AirQuickCore は転送の状態を、承認待ち、送信中（それまでに送った割合つき）、完了として知らせます。tweak はこの知らせを、純正の画面がもともと使っている進捗の更新に変換します。そのため、表示されるのは純正の進捗表示です。変換できない画面では、候補名に状態を文字で表示します。

### Android からの受信

```mermaid
sequenceDiagram
    actor U as 利用者
    participant IOS as 純正 AirDrop
    participant AQ as sharingd 内の AirQuick.dylib
    participant CORE as AirQuickCore
    participant DROID as Android 端末

    U->>IOS: AirDrop の受信設定を「すべての人」にする
    AQ->>IOS: 受信設定を読み取る（約 2 秒ごと）
    AQ->>CORE: 「すべての人」なので受信を開始
    CORE-->>DROID: iPhone が Quick Share から見えるようになる
    DROID->>CORE: Android の利用者が iPhone を選択（接続、UKEY2 の鍵交換）
    Note over CORE,DROID: 両方の端末が同じ 4 桁の確認コードを導き出す
    DROID->>CORE: これから送る内容（名前とサイズ）
    CORE->>AQ: 承認が必要（端末名、確認コード、項目）
    AQ->>IOS: 純正 AirDrop の受信要求を作る
    IOS-->>U: 純正の承認画面（送信者名のあとに確認コード）
    U->>IOS: 確認コードを見比べて「受け入れる」をタップ
    IOS->>AQ: 承認と、保存先のフォルダ
    AQ->>CORE: 承認し、そのフォルダへ保存
    CORE->>DROID: 承認
    DROID->>CORE: ファイルのデータ
    loop データの受信中
        CORE->>AQ: 進捗
        AQ->>IOS: 純正の受信要求の進捗を更新
    end
    CORE->>AQ: 完了（保存した項目付き）
    AQ->>IOS: 保存した項目を渡して受信要求を完了
    IOS-->>U: 純正 AirDrop が通常どおり受信を終える
```

- Quick Share の受信が動くのは、AirDrop の受信設定が「すべての人」の間だけです。「受信しない」や「連絡先のみ」にすると tweak は受信を止めます。AirQuick は Quick Share の連絡先確認を実装していないため、「連絡先のみ」では iPhone を Quick Share から見える状態にしません。
- 自動で受け入れることはありません。tweak が Android 端末へ承認を返すのは、利用者が純正の承認画面で「受け入れる」をタップし、純正 AirDrop から保存先のフォルダが返ったあとです。ファイル名やサイズが不正な要求は、承認画面を出す前に拒否します。有効な保存先が返らなかった要求も拒否します。
- 承認画面の送信者は Android 端末の名前のあとに確認コードを付けた `<端末名> (PIN: 1234)` の形で表示されます。
- 受信したファイルは、純正 AirDrop が返したフォルダに書き込みます。そのあと tweak が保存した項目を純正 AirDrop に知らせ、純正 AirDrop が AirDrop の転送と同じ方法で受信を終えます。iPhone 12 mini（iOS 17.0）で記録した試験では、ファイルは iCloud Drive の Downloads フォルダに保存され、写真 1 枚は写真ライブラリに取り込まれました。

### 使われる通信経路

```mermaid
flowchart TD
    START["Quick Share の接続が必要<br/>（端末は BLE または<br/>LAN で発見済み）"]
    Q1{"両方の端末がつながる<br/>LAN で Android 端末に<br/>届くか"}
    LAN["Wi-Fi LAN<br/>（その LAN で送る）"]
    BLE["BLE で接続を始める"]
    Q2{"tweak から<br/>AirQuickWiFiHelper に<br/>つながるか"}
    STAY["BLE のまま転送する<br/>（大幅に遅い）"]
    ASK["Android 端末に転送用<br/>Wi-Fi ネットワークの<br/>作成を頼む（5 GHz の<br/>チャンネルを先に伝え、<br/>Android 側が決める）"]
    JOIN["ヘルパーがそれを探して<br/>参加する（WPA で保護<br/>されたものだけ）"]
    Q3{"時間内に<br/>参加できたか"}
    FAIL["その試行は終了<br/>（端末を選び直す）"]
    DATA["転送用 Wi-Fi でデータを<br/>送る（iPhone はいつもの<br/>Wi-Fi から離れる）"]
    RESTORE["終了後、ヘルパーが元の<br/>ネットワークへ戻し、<br/>一時的なネットワーク<br/>設定を削除する"]

    START --> Q1
    Q1 -- "はい" --> LAN
    Q1 -- "いいえ" --> BLE
    BLE --> Q2
    Q2 -- "いいえ" --> STAY
    Q2 -- "はい" --> ASK
    ASK --> JOIN
    JOIN --> Q3
    Q3 -- "いいえ" --> FAIL
    Q3 -- "はい" --> DATA
    DATA --> RESTORE
```

- 端末同士は BLE（Bluetooth Low Energy。省電力の Bluetooth 通信）で互いを見つけます。両方が同じ LAN にいるときは、LAN でも見つけます。BLE でも接続はできますが遅いため、ファイルのデータはできるだけ Wi-Fi に移します。
- 両方の端末がつながっている LAN で Android 端末に届く場合は、その LAN でデータを送ります。
- 届かない場合は BLE で接続を始め、転送用の一時的な Wi-Fi ネットワークを作るよう AirQuick が Android 端末に頼みます。`AirQuickWiFiHelper` がそのネットワークに参加すると、データはそのネットワークで Android 端末へ直接送られ、インターネット上の中継は通りません。このように、すでにつながっている接続をより速い通信路へ移すことを、Nearby Connections（AirQuickCore が使っている Google のライブラリ）では bandwidth upgrade（帯域アップグレード）と呼びます。
- 0.1.5 以降、AirQuick は iPhone が参加できる Wi-Fi のチャンネルを Android 端末に伝えます。5 GHz のチャンネルを先に、2.4 GHz のチャンネルをそのあとに並べます。最後に選ぶのは Android 端末なので、転送用ネットワークが 2.4 GHz になることもあります。記録した試験のうち、どちらの端末も既存の Wi-Fi ネットワークに接続していなかった 1 回では、Android 端末が 2.4 GHz を選びました。
- 転送用ネットワークを使っている間、iPhone はいつもの Wi-Fi ネットワークから離れます。転送が終了、失敗、またはキャンセルされると、ヘルパーは iPhone が元いたネットワークに接続し直します。元から未接続だった場合は、未接続のままにします。元のネットワークへ戻ることは、iPhone 12 mini（iOS 17.0）で記録した試験で確認しています。ヘルパーは iOS の非公開の Wi-Fi 機能を使うため、ほかの iOS バージョンや脱獄環境では別に検証が必要です。
- ヘルパーは転送用ネットワークを最大 15 秒探し、そのあと参加できるまで最大 25 秒待ちます。転送用ネットワークへの切り替えが時間内に終わらなかった場合、その試行は終了し、もう一度候補を選び直せます。tweak からヘルパーにつながらない場合、Android 端末には BLE しか伝わらず、転送は BLE のまま進むため大幅に遅くなります。

### 通常の AirDrop との共存

AirQuick は純正 AirDrop に動作を追加するだけで、ほかの部分は変えません。Apple 端末は同じ一覧に残り、tweak はその横に自分の候補を追加します。Quick Share で送信するのは AirQuick が追加した候補をタップしたときだけで、それ以外のタップは純正 AirDrop の処理にそのまま渡ります。Apple 端末からの受信も変更していません。Quick Share の受信は `sharingd` の中で並行して動き、要求を同じ純正の承認画面に表示します。

iPhone 12 mini（iOS 17.0）で記録した試験では、追加のボタンがない同じ一覧に Mac と Android 端末が並び、小さな試験ファイルを 4 方向すべてで転送できました。同じ画面から両方の相手へ 1 つずつ続けて送る操作も、どちらの順でも成功しています。ほかの転送が終わらないうちに Quick Share の転送を始める使い方は未検証のため、1 つの転送が終わってから次を始めてください。

### 10 分制限の解除オプションで変わること

純正の 10 分制限は AirDrop の受信設定を「すべての人」から「連絡先のみ」へ戻します。「10分間の制限を解除」を ON にすると、AirQuick は `sharingd` の中でこの切り替えだけを止め、まだ残っている期限のタイマーを取り消します。ほかは変えません。このオプションが利用者の代わりに「すべての人」を選ぶことはなく、受信設定を書き換えることもありません。「受信しない」や「連絡先のみ」への手動の切り替えは、通常どおり純正の処理で反映されます。

OFF に戻すと期限の管理は iOS に戻り、期限は「すべての人」を最初に選んだ時刻から数えます。すでに 10 分を過ぎていれば、設定はすぐに「連絡先のみ」へ戻ります。「設定」アプリの純正の項目名「すべての人（10分間のみ）」は変わりません。このオプションは iPhone が発見される時間を延ばすもので、受信時の承認画面を省くものではありません。AirQuick が前提にしている期限切れの処理が iOS にない場合は、フックを入れず、純正の動作のままにします。

ON の間は 11 分を超えても「すべての人」が保たれることと、OFF にすると制限が戻ることは、iPhone 12 mini（iOS 17.0）で確認しています。

### Wi-Fi ヘルパーの安全策

`AirQuickWiFiHelper` は root で動くため、できることを次のように絞っています。

- 待ち受けるのはローカル UNIX ソケットだけで、ネットワークのポートは開きません。接続を受けるたびに、相手のユーザー ID と、カーネルが返す相手の実行ファイルのパスを調べ、`sharingd` と `AirDrop` 拡張だけを受け付けます。tweak の側も、ソケットの所有者が root であることを確かめてから Wi-Fi のパスフレーズを送ります。
- 要求に含められるのは、ネットワーク名（SSID）、パスフレーズ、省略できる周波数だけです。型、長さ、文字を検査し、コマンドやファイルのパスは要求に含められません。
- 参加するのは WPA で保護されたネットワークだけで、保護のないネットワークは拒否します。同じ名前のネットワークが iPhone に保存済みの場合は、保存済みの設定を上書きせずに拒否します。
- 転送用ネットワークへの参加は、ソケットがつながっている間だけ保ちます。転送が終了、失敗、またはキャンセルされるか、要求したプロセスが終了すると、ソケットの接続が切れます。ヘルパーはそこで元のネットワークへ戻し、自分が追加した一時的な設定だけを削除します。
- ネットワーク名、パスフレーズ、ファイルの内容はログに書きません。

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
- **iPhone → Android:** Android で Quick Share の受信画面を開き、iOS の共有画面から純正 AirDrop 画面の Android 候補を選択します。表示された 4 桁の確認コードと共有内容を照合し、Android 側で承認します。
- **Android → iPhone:** iPhone の AirDrop 受信設定を「すべての人（10分間のみ）」にし、Android の Quick Share で対象の iPhone を選択します。確認コードと内容を照合し、iPhone の純正受信確認で承認します。

## 設定

「設定」→「AirQuick」から変更できます。設定ページは iOS の言語に合わせて、英語、日本語、簡体字中国語のいずれかで表示されます。

- 「10分間の制限を解除」（Disable 10min restrictions、既定は OFF）: ON の間、AirDrop の「すべての人」は 10 分後に自動解除されません。このスイッチだけでは「すべての人」には変更されず、「受信しない」「連絡先のみ」への手動の切り替えはそのまま反映します。OFF に戻すと、元の選択時刻を基準に純正の期限監視を再開します。**ON の間は、手動で公開範囲を変えるまで近くの端末から発見され続けます。**
- 「Quick Share のデバイス名」（Quick Share device name）: Quick Share で使う名前を設定します。純正 AirDrop とシステムの端末名は変更しません。制御文字を除く UTF-8 で 100 バイトまでです。空欄または無効な名前の場合はシステムの端末名を使います。変更は転送がないときに反映されます。
- 「ライセンス」: 設定ページの一番下にあります。AirQuick の AGPLv3 本文と、サードパーティの通知・ライセンス本文を読めます。内容は、パッケージが `/var/jb/usr/share/doc/com.yyyywaiwai.airquick/` にインストールするライセンスファイルから読み込みます。

## 制限

- Quick Share の受信は「すべての人」のときに限ります。「連絡先のみ」での受信は対象外です。
- Quick Share のテキスト・URL は UTF-8 で最大 4 MiB です。
- 送信するファイルは合計 4 GiB までです。端末には 64 MiB の空き容量を残します。共有元アプリからの項目の読み込みは 30 秒でタイムアウトします。
- 受信時は純正 AirDrop が返したディレクトリを使用し、有効な保存先が得られない場合は受信を拒否します。
- 「ファイル」アプリでフォルダを選び、「共有」→「AirDrop」から Android 端末に送れます。サブフォルダの階層は保たれますが、隠しファイルと空のフォルダは送信されません。iPhone 12 mini（iOS 17.0）と Android の間で、同名ファイルを別々のサブフォルダに入れて双方向の転送を確認しました。
- 動画、連絡先、Live Photo、共有形式の混在、ほかのアプリのファイルプロバイダは未検証です。

## 不具合の報告

別パッケージの **AirQuick Diagnostics**（`com.yyyywaiwai.airquick.diagnostics`、同じ [Releases](https://github.com/yyyywaiwai/AirQuickTweak/releases) にある rootless deb）をインストールします。

1. ホーム画面の **「AirQuick診断」** を開き、記録を開始します。
2. 純正 AirDrop 画面で不具合を再現します。
3. アプリに戻って停止し、JSONL ファイル 1 本を共有します。[GitHub の Issue](https://github.com/yyyywaiwai/AirQuickTweak/issues) に、試した内容（送受信の方向、時刻、相手側で実際に保存されたか）とあわせて添付してください。

PC は不要です。1 回の記録は最大 10 分・8 MiB で、生のシステムログ、端末名、UUID、MAC アドレス、確認コード（PIN）、ファイル名・本文は保存しません。詳しくは [diagnostics/README.md](diagnostics/README.md) を参照してください。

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

## ライセンス

AirQuickTweak の独自部分には [GNU Affero General Public License v3.0（AGPL-3.0-only）](LICENSE) が適用されます。第三者のコードや素材には、それぞれのライセンスが適用されます。

[THIRD_PARTY_NOTICES.md](https://github.com/yyyywaiwai/AirQuickCore/blob/main/THIRD_PARTY_NOTICES.md) を参照してください。バイナリパッケージには `/var/jb/usr/share/doc/com.yyyywaiwai.airquick/` にライセンス本文を同梱しています。同じファイルは端末の「設定」→「AirQuick」→「ライセンス」でも読めます。Quick Share と AirDrop はそれぞれの所有者の商標であり、このプロジェクトは Google および Apple とは無関係です。
