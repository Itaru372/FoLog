# FoLogでの作業

- 日本語を基本に、気軽に相談できる同僚として対応する。間違いや不適切な方針は根拠を添えて伝える。
- ユーザーが選んだデザインと今回の変更範囲を優先する。未採用の案を勝手に実装しない。

## UI・文言

- 会話で指定された技術的な変更点、実装方法、開発上の制約を、そのまま製品のUIへ表示しない。
- 例：「音声なしで撮影する」という実装指示を受けても、「音声なしで撮影されます」などの常設文言・バッジを追加しない。
- 実装の説明や検証の限界は開発資料・完了報告へ書く。製品の画面では、使う人の判断や操作に必要な情報だけを示す。
- キャッチコピー、煽り、長い説明を増やさない。短く自然な日本語の操作名・状態を使う。若者向けの楽しさは、映像、色、反応、動き、軽い触覚で作る。
- 教科メモの絵文字は控えめに使い、AIが確認できない理解度・能力・達成を断定しない。
- 保存・共有・通信失敗など、ユーザーが判断するために必要な状態は正しく表示する。動画の保存だけで自動共有しない。

## スキルと検証

- 目的に必要なスキルと参照資料だけを読む。一般Web検索はWeb検索・公式資料を使い、agent-reachはサービス専用取得が必要な場合に使う。
- iOSのビルド・Simulator操作はxcode-buildと利用可能なXcodeBuildMCPを優先。必要な機能がなければ標準手段に切り替え、確認できた範囲を明記する。
- 候補数と確認済みの不具合数を分ける。ビルド、Simulator、実機カメラ、AI推論、共有、音楽サービスの検証結果を混同しない。
- 無関係な作業や未コミット変更を保護する。

## ビルドとテスト（2026-11-19に確認）

- 対応OSはiOS 26以上。`project.yml` を変えたら `xcodegen generate`。
- ビルド：`xcodebuild -project FoLog.xcodeproj -scheme FoLog -destination 'platform=iOS Simulator,name=FoLog iPhone 17 Pro' -derivedDataPath work/DerivedData COMPILER_INDEX_STORE_ENABLE=NO ONLY_ACTIVE_ARCH=YES build`
- テスト：同じ引数で `build-for-testing` のあと `test-without-building`。全件で約13分。実行中は同じ `work/DerivedData` へビルドしない。
- 画面確認：`xcrun simctl launch <Simulator> jp.folog.app --ui-test --design-preview --reset-controls` に `--design-focus`／`--design-reflection`／`--design-friends`／`--intent-records` を足す。はじめには `--ui-test` のみ。ダークは `xcrun simctl ui <Simulator> appearance dark`。
- 現在のデザインの考え方と部品は `docs/design-implementation/2026-11-19-viewfinder/README.md` と `docs/design-implementation/2026-11-20-second-pass/README.md`。はじめに（紹介→初期設定→開始）は `docs/design-implementation/2026-11-21-onboarding/README.md`、紹介（画面いっぱいの映像を指で送る）は `docs/design-implementation/2026-11-26-intro/README.md`。
- 画面をまとめて撮る：`build-for-testing` のあと `scripts/design-capture.sh <Simulator ID> <出力フォルダー> [testReflection testClip testFriends testDialogs testInvite testSignIn testSettings testWelcome testLargestText testIsland testIslandMidway]`。Dynamic Islandのコンパクト／展開とロック画面も撮れる（`testIsland` は約2分）。UIを変えたら該当するものを撮って目視する。
- 集中サポート：仕様と未検証の範囲は `docs/platform/screen-focus-support.md`。画面は `testSupport` で撮る。止めた状態は `--design-preview --design-focus --design-blocked`、解除後は `--design-granted`、はじめには `--onboarding-step support`。ScreenCaptureKitを使うコードはSimulatorのビルドに入らないので、変えたら `xcodebuild -project FoLog.xcodeproj -scheme FoLog -destination 'generic/platform=iOS' -derivedDataPath work/DerivedDataDevice CODE_SIGNING_ALLOWED=NO build` も通す。
- 追加の確認用引数（`--design-preview` と併用）：`--design-invite`（招待の受け取り）、`--design-cards`（みんなのログのサンプル）、`--design-group-invitation`（グループへの招待）。
- はじめにの確認用引数（`--ui-test` と併用、`--design-preview` は付けない）：`--onboarding-step name|model|support|goal|ready`（そのステップから開く）、`--design-ai-downloading`／`--design-ai-installed`（AIの状態を固定。実際の取得はしない）。画面は `testWelcome testWelcomeStates testWelcomeLargestText testWelcomeLandscape` で撮る。
- モーションの確認：`scripts/motion-capture.sh <Simulator ID> <出力フォルダー> <秒数> <1秒あたりのコマ数> [起動引数…]`。起動から録画し、コマを並べた `sheet-*.png` を作る（ffmpegが必要）。動きを変えたら、スクリーンショットだけでなくコマ割りで見る。
- ガラス（`glass()`）の上の文字は、親の `opacity` を0にしても残る。出し入れは `if` と `transition` で行う。
