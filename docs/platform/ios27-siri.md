# iOS 27 / Siri・App Intents

FoLogの操作をApp Intentsで公開し、Siri、ショートカット、Spotlightから呼び出せるようにする。iOS 27のSiri AIと、従来のSiriに共通する連携基盤を使う。iOS 27専用機能すべてへの対応を意味しない。最小対応OSはiOS 18のまま。

| 操作 | 動作 | 実行場所 |
| --- | --- | --- |
| 集中を準備する | 5〜180分と教科・作業を指定し、準備画面を開く。初期値は25分・おまかせ | アプリを開く |
| 今日の集中時間を確認する | 今日開始して終了した保存済みの記録の回数と時間を返す。戻り値は合計分数（整数） | アプリを開かず実行可。端末認証が必要 |
| 集中のログを開く | ログタブを開く | アプリを開く |

日本語の呼びかけ例は「FoLogで集中する準備」「FoLogの今日の集中時間」「FoLogのログを開いて」。ショートカットアプリでは時間・教科を編集して保存できる。

> **同期注記（2026-11-18）**: 旧仕様にあった「設定の『Siriとショートカット』からショートカットアプリに進める」導線は、[2026-10-29の設定・操作改善](../design-implementation/2026-10-29-controls/README.md) により `SettingsView.swift` から削除済みです（アプリ内へのショートカット導線再設置は**未実装の計画**）。また、`RootView.handleSystemRequest()`（`FoLogApp.swift:129-136`）は各タブのローカルシート開閉状態と競合する課題（`P1-1`）があり、`CODEX_HANDOFF.md` で改善予定です。

## 動作とプライバシー

- 集中の開始とカメラ利用は準備画面で確認する。呼びかけだけでカメラは起動しない。
- 初回案内中の要求は案内終了まで保持し、一度だけ処理する。
- 集中中・振り返り中・準備中・予定や招待の確認中は既存の処理を優先し、再試行を案内する。
- 今日の集計は端末のカレンダーとタイムゾーンによる開始日で区切る。ログ画面と同じ基準で、日付をまたぐ記録は開始日に属する。
- 時間は休憩・一時停止を除く `activeSeconds` の合計。進行中のセッションは含めず、秒を合計してから分に切り捨てる。1分未満は読み上げで区別する。
- AIによる集中率や停滞の推定、自己評価、友だち情報、画像は結果に含めない。外部LLMへの通信は追加しない。Siriの処理方法は端末とOSの設定に従う。
- アプリとIntentは同じSwiftDataコンテナを利用する。保存先や既存スキーマは変更しない。
- iOS 26以降では `supportedModes` で前景・背景の動作を明示し、iOS 18/旧Siriでは従来の `openAppWhenRun` を使用する。
- Siri AI自体の利用可否は端末・言語・地域・Apple側の提供状況による。日本語Siri向けの登録と、Siri AIの日本語提供は別の条件。

## 検証

2026-10-18、iPhone 18 Pro / iOS 27.0 Simulatorでビルド成功。単体23件・UI 9件の計32件が成功、モデルのダウンロード・実機GPU推論の2件はスキップ。

追加した検証は、Intentの時間・教科の受け渡しと範囲外入力、日付境界・進行中の除外・合計後の分換算、初回案内後の準備画面、通常の開始での教科リセット、ログ画面の呼び出し。UIテストは隔離したメモリ内ストアで実際の `perform()` を直接実行しており、Siriの音声認識を通したテストではない。

生成されたSiri用メタデータに日本語の6フレーズ・教科一覧・前景/背景モード・端末認証ポリシーが含まれることを確認。実機のSiri／Siri AI音声操作、ロック中の認証、システムからのコールド起動、Spotlightでの実際の候補表示は未確認。[検証記録](../verification/2026-10-18-ios27/README.md)

## 公式資料

- [App Intents](https://developer.apple.com/documentation/appintents)
- [Accelerating app interactions with App Intents](https://developer.apple.com/documentation/appintents/acceleratingappinteractionswithappintents/)
- [App Shortcuts](https://developer.apple.com/documentation/appintents/app-shortcuts)
- [Spotlight your app with App Shortcuts（日本語呼びかけのローカライズ）](https://developer.apple.com/videos/play/wwdc2023/10102/)
