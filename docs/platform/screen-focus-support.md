# 画面を確認する集中サポート（2026-12-03）

集中中にほかのアプリを使っているあいだ、その画面を端末内のAIが見て、学習の利用か勉強以外の利用かを推定する。結果は集中スコアに入り、選んだ段階に応じて通知するか、スクリーンタイムでアプリを止める。目的はスマホの利用を禁じることではなく、勉強に必要な利用を認めながら脱線を止めること。

## 実現可能性：確認できたこと

| 項目 | 結果 | 根拠 |
|---|---|---|
| ほかのアプリの画面を取得 | iOS 27以降で可能 | Xcode 27.2のiPhoneOS SDKで `SCStream`・`SCContentSharingPicker` が `ios(27.0)`。Apple「Capturing screen content on iOS」 |
| バックグラウンドで取得を続ける | 可能（資料上） | 同資料：`UIBackgroundModes` の `screen-capture` で全画面の取得が続く |
| 取得の開始 | 毎回システムの共有画面を通す | iOSでは `SCContentFilter` を自分で作るAPIが使えず、`SCContentSharingPicker` 経由のみ |
| iOS 26 | 対象外 | Broadcast Upload Extension（約50MB上限）しかなく、画像AIを載せられない |
| バックグラウンドのAI推論 | CPUのみを前提 | iPhoneはバックグラウンドでGPUを使えないとされる（実機では未確認）。llama.cppをGPUなしで読み直す経路を追加。MLX（450M）は対象外 |
| 前面のアプリの特定 | 不可 | スクリーンタイムはアプリ名も前面アプリも渡さない。止める対象は `FamilyActivityPicker` で事前に選んだもの |
| シールドからFoLogを開く | iOS 26.5以降で可能な見込み | SDKに `ShieldActionResponse.openParentalControlsApp` がある。動作は未確認、今回は未使用 |
| Simulator | 画面取得もAIも動かない | Simulator SDKに ScreenCaptureKit がない。`#if canImport` で分岐 |

## 未検証（iOS 27の実機が必要）

実機 i-iPhone17 が接続できない状態だったため、次は動かして確かめていない。コードは実機向けにコンパイルできることだけ確認した。

1. 共有画面の表示から `SCStream` の開始、バックグラウンドでのフレーム受信の継続（ロック、通話、DRMで保護された画面）。
2. バックグラウンドでのCPU推論：`n_gpu_layers = 0`・GPUデバイス指定なし（終端だけの配列）・`use_gpu = false`・`offload_kqv/op_offload = false` でMetalに触れずに動くか、1回の秒数、発熱、電池。モデルの読み直しにかかる時間。
3. 画面判定のプロンプトの精度（学習の動画と娯楽の動画の区別など）。評価用の画面を集めていない。
4. 解除の会話：文法つき生成（`{m,n}` は使わず `char+` と上限トークン）で日本語の返答が安定するか。
5. Family Controlsの認可（`.individual`）、アプリの選択、バックグラウンドからの `ManagedSettingsStore` への適用と解除。
6. 収録中の表示とLive Activityの共存、即時のローカル通知がバックグラウンドから出るか。
7. 自動署名で `com.apple.developer.family-controls` を含むプロファイルを作れるか。配布にはAppleへの申請が要る。

## 動き

```
開始 ──▶ 共有を確認（システムの画面）──許可──▶ 画面の確認あり
                                   └─拒否/非対応──▶ 従来どおり（離れたら一時停止＋戻る通知）

FoLogを離れる ──▶ カメラを止め、時計は進める ──▶ 5秒以上の間隔で画面を判定
   study   → 集中（スコアに入る）、脱線の継続を打ち切る
   leisure → 別のこと（スコアに入る）、続いた秒数を数える
   other / unclear → 未判定
FoLogへ戻る ──▶ 画面の判定を止め、カメラを再開
```

| 段階 | 勉強以外の利用が続いたとき |
|---|---|
| オフ | 画面を確認しない。通知もしない |
| やさしい | 30秒で通知、180秒でもう一度（1回の脱線で最大2回） |
| しっかり | 20・60・120秒、その後120秒ごと（最大10回） |
| 徹底 | 20秒で予告、45秒で選んだアプリを止める。止めたあとと、止めるアプリがないときは「しっかり」と同じ通知 |

「続いた」は、勉強以外の判定が2回以上続いたときだけ数える。学習の判定で0に戻り、90秒あいたら別の脱線として扱う。

徹底で止めたあと：集中画面の「理由を伝える」からAIと話す。AIが認めると会話の中に時間の選択（5〜30分のスライダーと「制限なし」）が出る。選ぶと解除する。その後も勉強以外の利用が45秒続いたとき、または選んだ時間が過ぎたときは、もう一度止める。期限付きの解除中に共有が止まった場合や、共有せずにFoLogを離れた場合も、制限を戻す。その時点で休憩中なら集中の再開時に戻す。集中を終えると解除し、次の起動時にも残っていれば記録の読み込み前に解除する。

画面をロックしたとき、共有を途中で止めたときは、離れた扱い（一時停止＋戻る通知）になる。

## 構成

| 役割 | 場所 |
|---|---|
| 段階、画面の判定、脱線の継続、通知の時期、会話の返答の読み取り | `FoLog/Models/FocusSupportModels.swift` |
| 画面の取得（最新の1枚だけを保持、768×768のRGBへ） | `FoLog/Services/ScreenCaptureService.swift` |
| スクリーンタイム（FoLog専用の `ManagedSettingsStore`） | `FoLog/Services/AppShieldService.swift` |
| CPUでの読み直し、画面の判定、会話 | `Native/LFMBridge/LFMNativeEngine.mm`、`FoLog/Services/LFMService.swift` |
| セッションへの統合 | `FoLog/Services/FocusCoordinator.swift` |
| 設定・はじめに・集中画面のカード | `FoLog/Views/FocusSupportViews.swift` |
| 理由を伝える会話 | `FoLog/Views/FocusAppealView.swift` |

設定は `focusSupportLevel`（off / gentle / firm / strict）。以前の `focusReminderMode` は初回に引き継ぐ（控えめ→やさしい、こまめ→しっかり）。

「ツール呼び出し」は、モデルの出力を `{"tool":"offer_time"|"none","reply":"…"}` の形に文法で縛って実現している。`offer_time` のときだけ時間の選択を出す。モデルが時間を決めることはなく、選ぶのは本人。

## データ

- 画面の画像は判定のあとすぐにバッファを消す。ファイルにもクラウドにも出さない。
- 残るのは判定の結果（`DeskObservation`、`source = "screen"`）と時刻だけ。
- 会話は画面を閉じるまでメモリにあるだけで、保存しない。
- 止めるアプリの選択はスクリーンタイムのトークンとしてUserDefaultsに置く。アプリ名はFoLogから読めない。

## 確認のしかた

- 単体テスト：`FoLogTests/FocusSupportTests`（画面・AI・スクリーンタイム・通知を差し替えて一連の動きを確認）。
- 画面：`scripts/design-capture.sh <Simulator ID> <出力フォルダー> testSupport`。止めた状態は `--design-preview --design-focus --design-blocked`、解除後は `--design-granted`、はじめには `--ui-test --onboarding-step support`。Simulatorの会話は決まった返答（`ScriptedAdvisor`）で、モデルは動いていない。
- 実機向けコードのコンパイル：`xcodebuild -project FoLog.xcodeproj -scheme FoLog -destination 'generic/platform=iOS' -derivedDataPath work/DerivedDataDevice CODE_SIGNING_ALLOWED=NO build`。ScreenCaptureKitを使う部分はSimulatorのビルドでは通らないので、変えたらこちらも通す。

## 今回入れていないもの

- シールドの見た目と「FoLogを開く」ボタン（Shield Configuration / Action 拡張）。いまはシステム標準の表示で、解除は通知かFoLogを開いて行う。
- アプリが強制終了されたまま時間が過ぎたときの自動解除（Device Activity Monitor 拡張）。いまは次にFoLogを開いたときに解除する。
- 小さいモデル（MLX 450M、メモリ4.5GB未満の機種）での画面の確認。

## 参照

- [Apple: Capturing screen content on iOS](https://developer.apple.com/documentation/screencapturekit/capturing-screen-content-on-ios)
- [Apple: ScreenCaptureKit](https://developer.apple.com/documentation/screencapturekit)
- [Apple: Family Controls](https://developer.apple.com/documentation/familycontrols)
- alphaXivの検索で見つけた関連研究（題と概要だけ確認、本文は未読）：意図を述べてから使う介入（arXiv 2510.14513）、画面を扱うエージェントのプライバシー（arXiv 2606.12666）、小型の端末内VLMの実用性（arXiv 2609.31746）。
