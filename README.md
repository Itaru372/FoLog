# FoLog

勉強のタイムラプスと時間を残すiPhoneアプリ。1回の動画と1日のまとめを見返し、BGMを付けて共有できます。SwiftUI / SwiftData、iOS 26以降、`jp.folog.app`。

細かい仕様を相談するときは、[機能の壁打ちノート](docs/product/feature-discussion.md)へ。今の動き・決めたいこと・未採用の案を機能ごとにまとめています。

## 使い方

1. ホームで今日の集中時間・目標の進捗（`TodayFocusProgress`）を確認し、時間を選んで「撮る」から開始。「動画を残す」は任意です（オン/オフに関わらず、現在の実装では開始前にAI自動分類の準備が必要です）。
2. 集中画面では目標に達したことが分かり、記録はそのまま続きます。発熱で撮影とAIが休止しても、時間は記録します。ロック画面やDynamic IslandのLive Activity（`FoLogWidgets`）では残り時間を表示し、集中サポート（オフ/やさしい/しっかり/徹底）では、iOS 27以降の対応機種でほかのアプリの画面を端末内のAIが確認し、脱線が続くと通知するか、選んだアプリをスクリーンタイムで止めます（`docs/platform/screen-focus-support.md`）。画面を確認できないときは、アプリを離れると記録を止めて戻る通知を送ります。Siri・ショートカット（App Intents：`FoLogIntents.swift`）からも集中準備・ログ表示・今日の集中時間確認ができます。
3. 終了後は振り返り（自己評価・集中スコア）を経て1回の動画を再生。ホームの「今日の動画」や「ログ」タブから、同じ日の動画をまとめて見返せます。
4. 動画のダブルタップでいいね。ハートで取り消し、教科とメモも変更できます。
5. BGMの「曲を選ぶ」からApple Musicの日本の人気曲・検索で曲を選び、使う範囲を指定。音楽はFoLog内で動画と一緒に再生します。ファイル音源を使う場合は「ファイルから」を選択できます。
6. AI用の画像は録画と並行して処理。「設定 → AI自動分類」から準備でき、未準備の場合は開始前に案内します。
7. 友だち・グループの時間共有と活動表示も引き続き使えます。動画は共有画面で本人が選んだアプリ・相手に渡します。

[CLIP POPの実装と検証](docs/design-implementation/2026-10-26-clip-pop/README.md) / [Apple Musicのアプリ内再生・設定・検証](docs/design-implementation/2026-10-26-apple-music/README.md)。Apple Musicの音源を動画へ埋め込む機能はありません。実際の接続にはApp IDのMusicKit App Service設定と対応する契約・端末が必要で、公開時の音楽利用の権利確認は別途必要です。Spotify連携は追加していません。

## 端末内AI

端末のメモリに応じてモデルを選びます。4GB以下の端末では従来のLFM2.5-VL-450M（MLX、約382 MB）、6GB以上では[LFM3-VL-2B](https://huggingface.co/LiquidAI/LFM3-VL-2B-GGUF)（llama.cpp、約1.43 GB）を使います。物理メモリの公称容量との差を考慮し、4.5 GiBを境に判定します。

モデルは準備画面で本人がダウンロードを開始し、固定リビジョンのファイルサイズと重みのSHA-256を検証します。起動や復帰だけでは取得しません。選択したモデルを読み込めた後、旧1.6Bと3Bモデルのアプリ内キャッシュを削除します。450Mは保持します。ダウンロードや読み込みに失敗した場合は旧モデルを残します。Application Supportに保存し、iCloudバックアップ対象から除外します。通信中断後は確認済みファイルを再利用します。推論時にカメラ画像は外部へ送信しません。

## 友だち・グループ

- QRには`folog://invite/friend?code=…`または`folog://invite/group?code=…`を格納。リンクを開くだけでは追加されず、確認画面で追加・参加します。
- 招待は24時間・1回限り。新しいQRの作成時は同じ発行者の古い招待を無効にします。参加は1分5回まで。
- グループは最大30人、自分が参加するグループは最大20個。グループ参加は友だち追加とは別です。
- 友だちの共有ログには1人1件のリアクションを付けられます。選び直し・取り消しもでき、自分のログでは件数だけを確認できます。
- グループメンバーには、自分で共有したログと、共有をオンにした活動のみが見えます。
- 活動は✏️勉強、💻作業、📖読書、🚶離席、🎨取り組み中、⏱️集中、☕️休憩。AIが不明・古い場合は具体的な活動を表示しません。
- 一時停止・終了・共有オフで活動を消去。通信切断時は150秒で失効。ブロックはグループ内でも双方向に適用。
- 退出時は参加権限・その人の招待を削除。オーナー退出時は残るメンバーに引き継ぎ、最後の人が抜けるとグループを削除します。
- 共有するログは時間・予定の教科のみ。画像、AI判定全文、自己評価は共有しません。

## 開発

`project.yml`がプロジェクト設定の正本です。XcodeGenで生成後、Xcodeで`FoLog`スキームをビルドします。MLX Swift LM 2.31.3 / MLX Swift 0.31.3を利用し、llama.cpp b11960のリビジョンを `scripts/build_runtime.sh` で固定します。Git管理外の `Native/LFMRuntime.xcframework` がない場合は、固定リビジョンのllama.cppとCMake、Ninjaを用意し `LFM_LLAMA_SOURCE=/path/to/llama.cpp scripts/build_runtime.sh` で生成してください。

```sh
xcodegen generate
```

Supabaseの接続先は`FoLog/Resources/Backend.json`の公開用設定。サービスロールキーはアプリに入れません。友だち画面と招待の受け取りは、どちらも`ASWebAuthenticationSession`からWebのパスキー認証へ接続します。はじめにで設定したプロフィールは、サーバー側にまだプロフィール設定がないときにログイン後に同期します。設定・検証・公開待ち事項・リリース時のApple移行は[Web認証の資料](docs/web-auth.md)を参照してください。

- データモデル: `FoLog/Models/`
- AIとダウンロード: `FoLog/Services/LFMService.swift`, `AIModelInstaller.swift`
- ソーシャルAPI: `FoLog/Services/SocialService.swift`
- Live Activity / Siri: `FoLogWidgets/FoLogFocusWidget.swift`, `FoLog/App/FoLogIntents.swift`
- DB変更: `supabase/migrations/`
- DB権限・招待テスト: `supabase/tests/access.sql`, `groups.sql`（一時fixtureをrollback）
- 現在のUIと検証: [ビューファインダー（2026-11-19）](docs/design-implementation/2026-11-19-viewfinder/README.md) / [2回目の作り直し（2026-11-20）](docs/design-implementation/2026-11-20-second-pass/README.md) / [はじめにの作り直し（2026-11-21）](docs/design-implementation/2026-11-21-onboarding/README.md)
- 現在の開発手順: [AGENTS.md](AGENTS.md) / [引き継ぎ](docs/CODEX_HANDOFF.md)
- 実機カメラの検証: [2026-10-28](docs/verification-2026-10-28-physical.md)
- DB反映の記録: [2026-10-27](docs/verification-2026-10-27-backend.md)
- 改修前の資料（2026-11-18）: [デザインブリーフ](docs/DESIGN_BRIEF.md) / [UI/UX監査](docs/UI_UX_AUDIT.md) / [再設計計画](docs/REDESIGN_PLAN.md)

`Native/LFMBridge`と`scripts/build_runtime.sh`はGGUFモデルの実行に使用します。`docs/history/`内の旧FocusLog証跡も現在の実機動作の証明にはなりません。
