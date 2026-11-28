# AirQuick Diagnostics 0.2.5 — PC不要版

診断用 deb に、状態を記録する tweak、端末内の収集サービス、ホーム画面の「AirQuick診断」アプリを同梱した。**PC・USB・Python・SSHなしで、記録から共有までiPhone上で操作できる。** AirQuick本体は別途必要で、このパッケージには含めない。

## 使い方

1. `com.yyyywaiwai.airquick.diagnostics_<version>_iphoneos-arm64.deb` を Sileo / Zebra / Filza 等からインストールする。対象は **rootless・iOS 15.0以降・arm64 / arm64e**。
2. ホーム画面の **「AirQuick診断」** を開き、**「診断を開始」→「記録を開始」** を押す。前回の端末内ログは上書きするため、残す場合は先に共有する。
3. アプリを離れ、純正AirDrop画面で不具合を再現する。Everyone受信でAndroid→iPhone、続いてiPhone→Androidを試し、結果まで待つ。通常の診断状態は15秒ごとに再記録し、起動時と受信同意要求時には軽量な追加観測を行う。
4. 「AirQuick診断」に戻り、**「停止して共有」** を押す。共有シートから、GitHub の Issue に添付するか **「Save to Files（ファイルに保存）」** を選ぶ。共有するのは **JSONLファイル1本**。

Android側のログ取得やApple Developer Teamは不要。純正AirDrop画面の見た目・ボタンは変更せず、診断操作は別アプリに置いている。

**インストール・更新・削除時には `sharingd` / `AirDrop` を終了して注入状態を反映するため、進行中の共有が中断する。転送していない状態で導入すること。** 端末全体の再起動は行わない。

## 記録する内容

- 機種識別子、OS / ビルド、実行アーキテクチャ、rootless配置の有無。
- AirQuick / 診断パッケージの版・導入状態、Core / tweakのロード状態とディスク上ファイルのSHA-256。
- 必要なクラス・メソッド・引数型・実装元ライブラリ、Combine / Networkシンボルの存在。
- Everyone設定の型・値の分類・取得成否、実際の共有画面のcontroller / navigationのクラスと共有要求メソッドの型。
- 既存通知からの候補件数・送受信の処理段階、既存の `AQBLE-DIAG` 数値イベント。
- iOSのBluetoothログに出る接続結果・エラー値・ready前切断。`4803` / `762` は数値のまま残し、意味を推測で読み替えない。
- 収集サービスの開始・終了・エラー・種類別件数、各記録のUTC時刻。

rootサービスがLoggingSupportのactivity streamを受動的に購読し、保存前にイベント・フィールド・型を許可リストで絞る。**生のシステムログ、端末名、端末UUID、MACアドレス、PIN、ファイル名・本文、任意のエラー文は保存しない。** `session` は診断ごとに新規生成するランダム値で、端末識別子ではない。`localToken`はプロセス内だけの短い連番で、PIDと併せて読む。別プロセス間の同じ番号を結び付けない。

private値を表示する端末全体の設定は変更しない。スキャン・広告・接続、転送のaccept / cancelも新たに実行しない。診断tweakの注入先は `sharingd` / `AirDrop` だけで、Bluetooth daemonへの注入は行わない。

## 保存と上限

- 1回の記録は **最大10分、最大8 MiB**。上限で収集だけを停止し、自動で次の記録は開始しない。
- 通常は開始ボタンを押すまで待機する。アプリを離れてもrootサービスが記録を続ける。
- 原本：`/var/mobile/Library/Logs/AirQuickDiagnostics/current.jsonl`
- 状態：`/var/mobile/Library/Logs/AirQuickDiagnostics/status.json`
- 原本ディレクトリはroot:mobile / 0750、ファイルはroot:mobile / 0640。書き込みはrootサービスだけが行う。
- 共有時は停止・flush完了を待ち、同じセッションの固定コピーをアプリの一時領域へ0600で作成する。書き込み中の原本をそのまま渡さない。
- 共有コピーは共有シートの完了・キャンセル時に削除する。強制終了等があると、一時コピーがアプリの一時領域に残る場合がある。
- 保存先のリンク・所有者・ファイル種別を検査し、シンボリックリンク等を拒否する。ディスク満杯や読取拒否は正常終了と扱わない。

## 取得状態の見方

アプリに状態、保存件数、診断 / BLE / Bluetooth / AirQuick別の件数を表示する。件数があるだけでは、送受信成功・UI互換性確認済みを意味しない。

- `streaming`：収集ストリームが開始した状態。診断イベント0件なら純正AirDrop画面を開き、15秒以上待つ。
- `stream_unavailable`：private API / class / 型を確認できなかった状態。今回のエラー状態をログとして共有できる。
- `stream_error` / `stream_stopped`：ストリームの異常終了。相手側の問題と即断しない。
- `no_events` / `stream_not_started`：0件または開始未確認。成功とは表示しない。
- `time_limit` / `size_limit`：設定した上限に到達した停止。
- `terminated`：サービス終了等による中断。次の起動時にも既存セッションを保持し、共有できるようにする。
- `package_status_unreadable` / `sha256=unavailable`：読取権限等を含む。未導入・ファイル不存在と同義ではない。

収集開始・停止の応答が来ない場合、アプリは10秒で待機を終了する。古い状態ファイルが残る場合もあるため、応答不明の原本を収集完了として共有しない。原本が取得できないときやセッションが違うときは、理由を付けた状態のみのレポートになる場合がある。

異常終了から復元した件数は、直近の状態保存時点（通常最大約2秒前）の値。ログ末尾に残った実際の行数とは一致しない場合がある。

## 削除と復元

Sileo / Zebraで **AirQuick Diagnostics** (`com.yyyywaiwai.airquick.diagnostics`) だけを削除する。専用収集サービスと診断アプリを停止・登録解除し、診断tweakを対象プロセスから外す。AirQuick本体・受信設定・受信済みファイルは変更しない。

調査結果を失わないよう、原本のログディレクトリは削除時も保持する。不要な場合は端末内のFilza等で `/var/mobile/Library/Logs/AirQuickDiagnostics` だけを削除する。「ファイルに保存」や共有先へ渡したコピーは、保存先で別途削除する。

## 実装根拠と制約

- Activity streamの関数宣言は [LLDB ActivityStreamSPI.h](https://github.com/llvm-mirror/lldb/blob/master/tools/debugserver/source/MacOSX/DarwinLog/ActivityStreamSPI.h) を参照。entryの構造体レイアウトは直接読まず、OS自身の `OSActivityEvent` factoryを使う。
- LoggingSupportのwrapper利用は [Antoineの実装](https://github.com/NSAntoine/Antoine/tree/main/Antoine/Backend) を参照。private API / entitlementに依存するため、class・selectorの型・symbolを起動時検査する。参照ライセンスはdeb内のdocディレクトリに同梱。
- 記録はiOS側のみ。ログが抑制・非公開化された内容や、Android側の切断理由までは補わない。
- rootful用debは含めない。iOS 15.0以降をビルド対象とすることと、各OSで実機検証したことは別。
- 通信を変更しない診断でも、ログ処理・状態取得の負荷は増える。調査後は削除する。

## ビルドとテスト

```sh
tests/diagnostics/test.sh
scripts/build-diagnostics.sh
```

ホストfixtureでは、許可リスト・機微情報除去、設定・パッケージ解析、SHA-256、所有者・リンク拒否、書込失敗と上限、statusの原子的更新、共有セッション照合と部分行の処理を確認する。USB用の旧PC収集スクリプトも任意で残すが、0.2.1の記録・共有には使わない。

0.2.0では報告者のiPhone 8 / iOS 16.7.9でログ取得・共有の記録を得た。0.2.1の追加診断については、検証記録に確認したOSと範囲を残す。iPhone 8 / iOS 16.7.9での0.2.1実機動作は未検証。

## 変更履歴

### 0.2.5の追加診断

AirQuick 0.1.13の探索・広告開始結果を`discovery result`／`advertising result`として保存する。`ok`は成功1・失敗0、`code`は数値のエラーコード。探索開始失敗と「探索は開始したが候補0件」を切り分けるための情報で、端末名・PIN・任意のエラー文は記録しない。

### 0.2.4の追加診断

転送通知の進捗を`progressPermille`として保存する。値は0〜1000の整数で、850は85%、1000は100%を表す。記録時刻と進捗を照合し、終盤の表示が止まっている間に進捗通知がどう変化したか調べられる。これはAirQuickが通知した進捗であり、実測速度や相手側の保存完了を証明する値ではない。PIN・端末名・ファイル名は追加で保存しない。

### 0.2.3の追加診断

- AirQuick 0.1.9の通常受信delegateへのhook導入状態を `fallbackInstalled` で保存する。通常delegateのクラス・受諾／取消メソッドもruntime snapshotへ追加した。
- `receive queue-entry` に、ユーザー承認の反映（`accepted`）、保存先準備の完了（`askReady`）、通信への応答済み（`responded`）、保存先の有無（`destinationPresent`）を数値で保存する。転送失敗時にも、どの承認条件が残っていたかを確認できる。

### 0.2.2で追加した診断

- LAN受信の終了理由とフレーム解析の失敗段階を、固定カテゴリだけ保存する。以前の診断で捨てていた情報であり、過去のログには補完されない。
- AirQuick 0.1.8以降では、P2Pの段階変更を `p2p phase`、失敗位置を `p2p failure` として保存する。`phase` は -1=セッション生成前、0=暗号化確認、1=鍵確認結果、2=共有内容待ち、3=受信承認待ち、4=保存許可の登録、5=データ受信・保存、6=相手の終了待ち、7=完了、8=失敗。`site` はそのビルドの `AQP2PTransport.swift` の呼び出し元行番号で、別版のソース行とは比較しない。
- 端末名・PIN・ファイル名・保存先・任意のエラー文は引き続き保存しない。再現操作の前に記録を開始すると、承認前後の段階も確認できる。

### 0.2.1で追加した診断

- 数値0/1として出力された存在判定もJSONのtrue/falseへ正規化し、`present` / `loaded` / `bridgePresent`等が保存時に消える不具合を修正した。旧ログで失われた値を復元するものではない。
- 起動時に軽量なruntime観測を非同期で開始する。ファイルのハッシュ計算・設定取得は後に回し、短命のAirDropプロセスでもクラス・メソッド・symbolを残しやすくした。
- `capability`として、UIKit lifecycle、Combine symbol、必須Network symbols、controller送信、legacy browser、受信APIの各条件を記録する。個々のsymbol・メソッドの型も併記する。
- ClassroomKit / ClassKit / Sharing / Network / Combine / UIKitCoreの既ロード状態も保存し、クラスが見つからない場合に候補frameworkの未ロードかどうかを区別する。任意の画像一覧やパスは保存せず、frameworkのロード操作も行わない。
- `phase`は `initial` / `periodic` / `consent`。受信同意通知が来た際も、1秒の通常スナップショット抑止とは別にruntime状態を再観測する。キュー実行時点の情報であり、通知の瞬間と原子的に一致するものではない。
- 既存ログから、同意時のclass / metadata判定、native UI生成、manager / queueの有無、completionの成否、受信UIからのaccept / cancel callbackを数値・固定ラベルだけ保存する。
- 既存通知の同一転送をプロセス内の `t1` / `t2`等の `localToken`で対応付ける。元IDはログへ保存しない。対応表は最大128件、600秒以上更新されていない項目を次のイベント時に除去し、終端後に同じIDで新しく開始した場合は別トークンにする。容量超過等でトークンがない行は対応関係不明として扱う。

**capabilityは観測時点の静的な利用条件であり、実際のhook成功・初期化の戻り分岐を示すものではない。** 全条件が利用可能でも、未実行のendpoint往復テストやhookのoriginal取得で失敗する可能性は残る。診断ではこれらを新しく実行せず、ClassKit等のframeworkを追加ロードしない。
