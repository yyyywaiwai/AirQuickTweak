# C browse result → Swift `NWBrowser` fixture

単独の iOS 17 arm64e プロセスで、`_aqfixture._tcp` の公開 `NWBrowser` の C handler を ElleKit の `MSHookFunction` で捕捉し、独立して生成した Bonjour endpoint と TXT を追加イベントとして渡す。Swift handler は endpoint 名・service type・TXT・追加差分を検証する。作成した C result から endpoint を再取得し、device ID を検証する。端末 UI や AirDrop のプロセスには hook しない。

```sh
./tests/modern-discovery/build.sh
```

実行には jailbreak 側 `/var/jb/usr/lib/libsubstrate.dylib` が必要。生成物は `.build/modern-discovery/aq-browser-fixture`。試験結果と実機範囲は `docs/notes/modern-discovery.md` を参照。

この fixture の private C 関数の呼出は iOS 17.0 実体の逆アセンブルと単独試験に基づくもので、公開 API や他 OS での互換性を示さない。Bonjour endpoint は name/model 用 private setter の受理する application-service type ではないため、それらは呼ばない。この試験は native AirDrop の候補表示、選択、転送、削除イベントを検証しない。

## application-service endpoint fixture（独立プロセス実機検証）

```sh
./tests/modern-discovery/build-app-endpoint-fixture.sh
```

別出力 `.build/modern-discovery-appfixture/aq-app-endpoint-fixture` を生成する。スクリプトは署名も起動も転送も行わない。既存 fixture と同様の自前 Bonjour browser の handler に、別途生成した application-service endpoint の C result を渡す試験として準備した。実際の `.applicationService("airdrop")` browser や AirDrop process は使用しない。

検証対象は、独立 endpoint の service UUID 16 bytes、device name/model、endpoint 側 `deviceRelationship=2`、result 側 `fixture=result` の各 C 読み戻し、Swift の `.opaque`・`endpoint.txtRecord`・result metadata・added change。iOS 17 の `NWEndpoint.init(nw:)` 命令列では、endpoint に TXT がある場合、endpoint type 判定より前に opaque 相当の経路へ進む。独立 fixture は iOS 17.0 21A329 で endpoint / TXT / UUID / added の PASS と終了コード 0 を確認した（`research/evidence/modern-app-endpoint-ownership-sh-20261031.txt`）。これは native AirDrop UI の検証ではない。

private 関数の引数形は iOS 17.0 binary の命令列に基づく候補。独立 fixture は通常モードで private 戻りの元の参照を解放せず、明示的に `AQ_FIXTURE_RELEASE_PRIVATE_CREATE=1` を指定した試験のみで解放する。公開 endpoint の対照と private creator 2 種について、追加 retain を持って autorelease pool を抜けた後、その追加参照と元の create 参照を順に解放し、weak の消失を観測した。静的所見と併せて、この正常系の 21A329 における +1 を支持する。別 OS の ABI を保証しない。符号化済みポインタ、native browser の queue、複数 callback、変更・削除やキャンセル競合、UI 表示と送信は検証しない。端末の状態調査を優先し、実機実行の可否はこの build とは別に判断する。

所有権の静的根拠：iOS 17 Network image SHA-256 `25d1c176490bba657293c71710d932989917a2b36f82abb36839c90cef365edf` では `nw_browse_result_create` が入力 endpoint を `_objc_storeStrong`（`0x1883f03a4–0x1883f03ac`）、`nw_endpoint_set_txt_record` が TXT object を `_objc_storeStrong`（`0x18849e638–0x18849e640`）で保持する。fixture の weak-lifetime 検証も当該 binary の private creator の +1 を支持した。公開 `nw_endpoint_copy_txt_record` / `nw_browse_result_copy_endpoint` / `nw_browse_result_copy_txt_record_object` / `nw_txt_record_create_dictionary` は現行 SDK ヘッダ上 `NW_RETURNS_RETAINED`。

## C browser bridge の host mock

```sh
./tests/modern-discovery/test-native-mock.sh
```

`AQModernDiscovery.x` は constructor を持たず、呼出し前には hook を登録しない。明示 install は対象 process、21A329、既知の AirDrop / Network / DeviceDiscoveryUI image UUID と必要 symbol の一致を確認し、selection-ready は既定 NO。管理対象 `applicationService("airdrop")` browser の native result は ready に関係なく process 終了まで抑止し、合成結果のみ保存した元 handler に渡す。非対象 browser の native callback と state callback はそのまま通す。install は browser 作成前の一度だけ行い、元に戻すには AirDrop process を再起動する。

host mock は非対象 browser の透過、対象 native result の常時抑止、元 handler の寿命、ready / waiting、2 browser の探索共有、合成 add/change/remove、世代不一致と callback 中の cancel、UUID lookup/tombstone、同名端末の PIN、広告消失中の PIN 表示と再出現時の非再活性化を検査する。消失・全 browser 停止後に同じ device ID が再出現した場合は新 UUID を発行し、以前の UUID は unavailable のまま残す。tombstone は process あたり最大 2048 件で、上限後の新候補は追加しない。

同一 UUID の表示名変更を検出させるため、合成 result 側 TXT に browser ごとの単調増加 `aqRevision` を加える。endpoint 側 TXT は変更しない。21A329 の `nw_browse_result_get_changes`（Network `0x1883f1f80–0x1883f2110`）は interface と result TXT を比較し、endpoint 名を比較しない。TXT の差により change flag が立つことは静的推定であり、実 Swift callback と AirDrop UI で新しい名前が描画されるかは未検証。mock は revision の変化と TXT の配置を確認する。

**未完成・未有効化**：独立 fixture の 21A329 +1 証拠に基づき private creator を retained で型付けしたが、実 AirDrop の browser には接続していない。host mock は builder 正常系と TXT 設定失敗時の解放も検証する。synthetic callback は native queue を target とする serial queue 上で順序付けるが、native callback と合成 callback の並行順序や queue identity、cancellation の並行競合、hook の部分失敗、picker と同じ descriptor を持つ別 browser の区別、native UI／実選択／実送信は host mock の対象外。選択 gate・安全な送信フローも揃うまで selection-ready を YES にしない。

## 実機での起動経路について

ビルドスクリプトは端末への配置・実行・trustcache の変更を行わない。iOS 17.0 の実機では、同一の署名済み arm64e の単純な C marker が `/tmp` では exit 137、一方 `/var/jb/usr/local/libexec/AirQuickFixture/` では constructor と main に到達し exit 0 となった。これは比較時の観測であり、失敗の根本原因や application-service fixture の動作を証明しない。実機テストが必要な場合はこの rootless 側の専用ディレクトリを優先し、実行・署名・trust に関する操作と結果を別途記録する。


### 所有権試験の再現上の注意

`research/evidence/modern-app-endpoint-ownership-sh-20261031.txt` は、専用テストプロセス自身の PID のみ debugged とした後、3 種の weak 消失、C result → Swift の `.opaque`、UUID、endpoint 側と result 側の別々の TXT、added change、および終了コード 0 を記録している。先行する zsh の `fixture_exit=145` は停止中 child の wait による観測で、最終的な失敗コードとして扱わない。後続の `sh` wrapper で終了コード 0 を確認した。

再現する場合は専用の試験プロセスと保有ファイルだけを対象にし、停止状態・PID を確認してその PID のみ `proc_set_debugged` の対象とする。trust が必要なときも当該バイナリの CDHash のみに限定し、trustcache 全体を clear しない。試験後の終了・削除も所有するプロセスとパスに限る。追加した CDHash は残る可能性があるため記録し、既存の trustcache は消去しない。build script 自体はこれらを実行しない。private 参照の解放は対象 ABI の限定された検証であり、任意の OS や製品プロセスに適用しない。

## 専用画面 decoration の enum / PAC fixture

```sh
./tests/modern-discovery/test-decoration.sh
./tests/modern-discovery/build-device-decoration-fixture.sh /absolute/path/to/decoration-fixture
```

前者はホスト mock、resilient Swift mock dylib、および iOS 17 arm64e の単独コンパイルを実行する。後者は別プロセス用の未署名 arm64e executable を生成するだけで、端末への配置・署名・起動・trustcache 操作はしない。出力パスを省略すると一時ディレクトリに生成する。

実機 fixture は DeviceDiscoveryUI の特定 UUID を照合し、`waiting`、`sending(0.25)`、`sent`、`cancelled`、`failed("", nil)` の enum 構築、tag と payload、value witness による破棄を試す。native picker や `decorate` は呼ばない。iOS 17.0 21A329 の独立プロセスで 5 case と終了コード 0 を確認した記録は 実機ログ（`research/evidence/modern-decoration-device-enum-20261031.txt`）、証拠と制限は [native integration](https://github.com/yyyywaiwai/AirQuick-research/blob/main/docs/notes/native-integration.md#専用画面-decoration-の独立-enum-fixtureios-170-21a329) を参照。Swift mock およびこの enum fixture は、実際の UI・進捗単位・PIN・送信・取消を確認するものではない。

予約・PIN API は main queue 専用。接続前に available な UUID・device ID・transfer ID を予約し、同じ転送の PIN は広告消失後でも設定できる。PIN は 4 桁 ASCII のみ受理し、nil は同じ transfer ID の予約だけを解除する。異なる transfer ID は予約を上書きできない。最後の browser 停止または selection-ready NO で全予約を解除する。実機 UI で PIN が十分に読めることは未検証。ログは lifecycle の状態／件数のみで PIN や端末 ID を出力しない。
