# 画面を確認する集中サポート（2026-12-03）

集中中にほかのアプリを使っているあいだ、その画面を端末内のAIが見て、学習の利用か勉強以外の利用かを推定する。結果は集中スコアに入り、選んだ段階に応じて通知する。

## 実現可能性：確認できたこと

| 項目 | 結果 | 根拠 |
|---|---|---|
| ほかのアプリの画面を取得 | iOS 27以降で可能 | Xcode 27.2のiPhoneOS SDKで `SCStream`・`SCContentSharingPicker` が `ios(27.0)`。Apple「Capturing screen content on iOS」 |
| バックグラウンドで取得を続ける | 可能（資料上） | 同資料：`UIBackgroundModes` の `screen-capture` で全画面の取得が続く |
| 取得の開始 | 毎回システムの共有画面を通す | iOSでは `SCContentFilter` を自分で作るAPIが使えず、`SCContentSharingPicker` 経由のみ |
| iOS 26 | 対象外 | Broadcast Upload Extension（約50MB上限）しかなく、画像AIを載せられない |
| バックグラウンドのAI推論 | CPUのみを前提 | iPhoneはバックグラウンドでGPUを使えないとされる（実機では未確認）。llama.cppをGPUなしで読み直す経路を追加。MLX（450M）は対象外 |
| Simulator | 画面取得もAIも動かない | Simulator SDKに ScreenCaptureKit がない。`#if canImport` で分岐 |

## 未検証（iOS 27の実機が必要）

実機 i-iPhone17 が接続できない状態だったため、次は動かして確かめていない。コードは実機向けにコンパイルできることだけ確認した。

1. 共有画面の表示から `SCStream` の開始、バックグラウンドでのフレーム受信の継続（ロック、通話、DRMで保護された画面）。
2. バックグラウンドでのCPU推論：`n_gpu_layers = 0`・GPUデバイス指定なし（終端だけの配列）・`use_gpu = false`・`offload_kqv/op_offload = false` でMetalに触れずに動くか、1回の秒数、発熱、電池。モデルの読み直しにかかる時間。
3. 画面判定のプロンプトの精度（学習の動画と娯楽の動画の区別など）。評価用の画面を集めていない。
4. 収録中の表示とLive Activityの共存、即時のローカル通知がバックグラウンドから出るか。

## 動き

```
開始 ──▶ 共有を確認（システムの画面）──許可──▶ 画面の確認あり
                                   └─拒否/非対応──▶ 従来どおり（離れたら一時停止＋戻る通知）

FoLogを離れる ──▶ カメラを止め、時計は進める ──▶ 5秒以上の間隔で画面を判定
   study   → 集中（スコアに入る）、脱線の継続を打ち切る
   leisure → 別のこと（スコアに入る）、続いた秒数を数える
   other / unclear → 未判定
FoLogへ戻る ──▶ 画面フレームの取り込みと判定を止め、カメラを再開
一時停止・休憩・終了 ──▶ システムの画面共有も停止
```

| 段階 | 勉強以外の利用が続いたとき |
|---|---|
| オフ | 画面を確認しない。通知もしない |
| やさしい | 30秒で通知、180秒でもう一度（1回の脱線で最大2回） |
| しっかり | 20・60・120秒、その後120秒ごと（最大10回） |

「続いた」は、勉強以外の判定が2回以上続いたときだけ数える。学習の判定で0に戻り、90秒あいたら別の脱線として扱う。

画面をロックしたときや、ほかのアプリを使用中にシステムから共有を止めたときは、離れた扱い（一時停止＋戻る通知）になる。一時停止・休憩後に再開して画面の確認を続ける場合は、もう一度システムの共有画面で許可する。「共有を停止」を選ぶと、そのセッションの再開時に共有の許可を求めない。

## 構成

| 役割 | 場所 |
|---|---|
| 段階、画面の判定、脱線の継続、通知の時期 | `FoLog/Models/FocusSupportModels.swift` |
| 画面の取得（最新の1枚だけを保持、768×768のRGBへ） | `FoLog/Services/ScreenCaptureService.swift` |
| CPUでの読み直し、画面の判定 | `Native/LFMBridge/LFMNativeEngine.mm`、`FoLog/Services/LFMService.swift` |
| セッションへの統合 | `FoLog/Services/FocusCoordinator.swift` |
| 設定・はじめに | `FoLog/Views/FocusSupportViews.swift` |

設定は `focusSupportLevel`（off / gentle / firm）。以前の `focusReminderMode` は初回に引き継ぐ（控えめ→やさしい、こまめ→しっかり）。無効な保存値は起動時に `firm` へ正規化する。

## データ

- 他のアプリを使用中だけ最新のフレームをメモリに保持する。FoLogへ戻るか共有を止めると保持中のフレームを破棄する。判定用のRGBバッファも判定後に消去する。ファイルにもクラウドにも出さない。
- 残るのは判定の結果（`DeskObservation`、`source = "screen"`）と時刻だけ。

## 確認のしかた

- 単体テスト：`FoLogTests/FocusSupportTests`（画面・AI・通知を差し替えて一連の動きを確認）。
- 画面：`scripts/dev.sh capture <出力フォルダー> testSupport`（設定の集中サポート3段階とはじめにのステップを確認）。
- 実機向けコードのコンパイル：`scripts/dev.sh device-build`。ScreenCaptureKitを使う部分はSimulatorのビルドでは通らないので、変えたらこちらも通す。

## 今回入れていないもの

- 小さいモデル（MLX 450M、メモリ4.5GB未満の機種）での画面の確認。

## 参照

- [Apple: Capturing screen content on iOS](https://developer.apple.com/documentation/screencapturekit/capturing-screen-content-on-ios)
- [Apple: ScreenCaptureKit](https://developer.apple.com/documentation/screencapturekit)
- alphaXivの検索で見つけた関連研究（題と概要だけ確認、本文は未読）：画面を扱うエージェントのプライバシー（arXiv 2606.12666）、小型の端末内VLMの実用性（arXiv 2609.31746）。
