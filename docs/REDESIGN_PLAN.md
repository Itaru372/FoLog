# FoLog UI/UX リデザイン＆改善計画 (`REDESIGN_PLAN.md`)

**対象リポジトリ**: `/Users/okazaki_itaru/Documents/ChatGPT/FoLog`  
**作成日**: 2026-11-18  
**前提**: 本計画は `UI_UX_AUDIT.md` の全問題（`P0-1..P0-7`, `P1-1..P1-10`, `P2-1..P2-8`）と 1対1 で対応し、後続の Codex（GPT-6.2 Sol）実装計画書 `CODEX_HANDOFF.md` への橋渡しを行う。本ドキュメント作成時点では Swift コードへの変更は一切行われていない。

> **検証状態の注記**: Simulator 実画面・実機機能（カメラ/AI/MusicKit/Passkey/Live Activity）は環境・ハードウェア制約により **「未確認」** の項目を含むため、各問題の確認方法には「ビルド検証」と「Simulator/実機確認条件」を明記する。

---

## 1. Phase 1（P0）：致命的不具合・Dark Mode・ナビゲーション・パフォーマンス改善

### P0-1: `FocusTimeline` & `FocusReportView` の状態色衝突と凡例不一致の解消
- **対象画面と問題ID**: `FocusReportView` / `FocusTimeline` / `SessionDetailView`（`P0-1`）
- **現在の問題**: `.focused`（`Palette.coral`）と `.distracted` / `.away`（`Palette.accent`）がほぼ同一のコバルトブルーで描画され、「集中」と「別のこと・離席」が見分けられない。さらに `legend` が「停滞・別のこと」をグレーと表示し `durationRow` と矛盾する。
- **問題の根拠**: `FoLog/Views/RecordsView.swift:264-270, 305-308, 347-351, 366-380`（コード確認済み / 実画面「未確認」）。
- **改善理由**: 自分の集中状態を正しく振り返る中核グラフが誤読を生むため最優先で修正が必要。
- **新しい UI・UX 提案**:
  - `FocusState` の色・凡例・アイコンを一対一で統一する（`.focused` = インタラクティブブルー `Palette.interactive`、`.still` = グレー `Palette.secondary`、`.distracted` / `.away` = 視認性の高い暖色アンバー系 Light/Dark 適応色、`.unknown` = 薄グレー `Palette.secondary.opacity(0.35)`）。
  - `FocusTimeline` の `Canvas` は区間色に加えて `.away`/`.distracted` 等が狭い幅でも視認しやすいよう最小幅（例: `>= 2pt`）と明確なギャップを考慮し、`legend` を 4状態（集中／停滞／別のこと・離席／未判定）へ揃える。
  - **ASCII ワイヤーフレーム比較**:
    ```
    【Before】
    [========青(集中)========|==灰(停滞)==|====青(別のこと/離席)====]
    凡例: ● 集中(青)   ⏸ 停滞・別のこと(灰)   ◌ 未判定(薄灰)  ← 行と矛盾！

    【After】
    [========青(集中)========|==灰(停滞)==|===橙(別のこと/離席)===]
    凡例: ● 集中(青)  ⏸ 停滞(灰)  ↗ 別のこと・離席(橙)  ◌ 未判定(薄灰)
    ```
- **ユーザーメリット**: グラフを一目見るだけで「集中できた時間」と「席を離れた／別のことをした時間」を正確に区別でき、訂正箇所も探しやすい。
- **副作用・実装リスク**: `Palette` に新色を追加する際、`Assets.xcassets` の Dark Mode コントラスト確認と色覚多様性（赤緑色覚での青×橙識別）チェックが必要。
- **優先度**: **P0**
- **確認方法**: `--design-preview`（または `.focused`/`.still`/`.distracted`/`.away` を含むモックデータ）で `SessionDetailView` と `ReflectionView` を Light/Dark 両モードで描画し、色と凡例の一致を確認する。

### P0-2 & P0-3: Dark Mode における `Palette.butter` カードの文字コントラスト修復
- **対象画面と問題ID**: `FocusReturnCard`（`P0-2`）、`GroupDetailView` 招待カード（`P0-3`）
- **現在の問題**: `Palette.butter`（`#FFF0C2` 固定）の背景上に文字色指定がないため、Dark Mode で白/薄灰文字になり判読不能（約 1.18:1）。
- **問題の根拠**: `FoLog/Views/FocusGuardSetupView.swift:55-69`、`FoLog/Views/GroupViews.swift:244-250`（コード確認済み / Dark Mode 実画面「未確認」）。
- **改善理由**: 離席復帰の案内カードとグループ招待カードが Dark Mode ユーザーに完全に読めなくなる致命的不具合。
- **新しい UI・UX 提案**:
  - `FocusDesign.swift` に `Palette.onButter`（`.black.opacity(0.88)`）と `Palette.onButterSecondary`（`.black.opacity(0.62)`）を定義し、`FocusReturnCard`・`GroupDetailView` 招待カード・`AIModelView` カードへ統一適用する。
  - `FocusReturnCard` 内のアイコン丸背景（`Palette.background`）は Dark Mode で黒丸になり白アイコンでも視認可能だが、より統一感を持たせるなら `.white.opacity(0.7)`＋黒アイコン（`AIModelView.swift:18` 準拠）へ揃える。
  - **ASCII ワイヤーフレーム比較（Dark Mode）**:
    ```
    【Before (Dark Mode)】
    ┌────────────────────────────────────┐ (背景: #FFF0C2)
    │ (黒丸) [白文字: 続きから始めよう]    │ ← 背景と白文字が同化
    │        [薄灰: 離れていた時間は…]     │
    └────────────────────────────────────┘

    【After (Dark Mode)】
    ┌────────────────────────────────────┐ (背景: #FFF0C2)
    │ (白半透明丸↩) [黒文字: 続きから始めよう] │ ← 明快な 10:1+ コントラスト
    │               [濃灰: 離れていた時間は…]  │
    └────────────────────────────────────┘
    ```
- **ユーザーメリット**: Dark Mode 使用時でも離席復帰案内とグループ招待情報をはっきり読める。
- **副作用・実装リスク**: `Palette.butter` を使う他箇所（`GroupViews.swift:84, 211` の絵文字背景等）に影響しないよう grep で全参照を確認する。
- **優先度**: **P0**
- **確認方法**: `-AppleInterfaceStyle Dark` で `--design-focus`（`awaySince != nil` 状態）および `GroupDetailView` 招待生成状態を表示し、テキストと `SecondaryButton` の視認性を確認する。

### P0-4: `InviteAcceptView` の認証方式を Web パスキーへ統一
- **対象画面と問題ID**: `InviteAcceptView`（`P0-4`）
- **現在の問題**: `FriendsView` は Web パスキーへ移行済みで `FoLog.entitlements` は空 `<dict/>` なのに、`InviteAcceptView` のみ `SignInWithAppleButton`（`.black` 固定）を残しており動作不能リスクかつ Dark Mode で境界が見えにくい。
- **問題の根拠**: `FoLog/Views/InviteViews.swift:145-149`、`FoLog/FoLog.entitlements:1-3`、`FoLog/Views/FriendsView.swift:33-36`（コード確認済み / 実通信「未確認」）。
- **改善理由**: ディープリンク経由の未ログイン招待受諾が失敗すると友だち/グループ参加フローが詰む。
- **新しい UI・UX 提案**:
  - `InviteAcceptView` の `SignInWithAppleButton` を `FriendsView` と同じ `Button { Task { await social.signInWithPasskey() } }`（`Label("パスキーでログイン", systemImage: "person.badge.key.fill")` + `PrimaryButton()`）へ置き換える。
  - **ASCII ワイヤーフレーム比較**:
    ```
    【Before】                        【After】
          🤝 / 🌱                           🤝 / 🌱
      友だちを追加 / グループに参加       友だちを追加 / グループに参加
        ログインして続ける                  ログインして続ける
    [  Sign in with Apple (黒固定) ]  [ 🔑 パスキーでログイン (Primary) ]
    ```
- **ユーザーメリット**: どの導線からログインしても同じパスキー体験になり、Dark Mode の視認性と認証成功率が高まる。
- **副作用・実装リスク**: 将来リリース時に Sign in with Apple を再導入する場合は capability・entitlements と併せて両方対応する方針を `docs/web-auth.md` と同期する。
- **優先度**: **P0**
- **確認方法**: 未ログイン状態で `folog://invite/friend?code=...` を開き、パスキーボタンが表示・押下可能であることを確認する（実 Auth 完了は Supabase/Vercel 環境依存）。

### P0-5: `RecordsView` の `NavigationSplitView` と `ClipDetailView` ルーティング修正
- **対象画面と問題ID**: `RecordsView`（`P0-5`）
- **現在の問題**: `List(selection: $selectedSessionID)` と行ごとの `NavigationLink` が混在し、`detail:` が `SessionDetailView` のみを返すため 2ペイン環境で `ClipDetailView` に遷移しない。
- **問題の根拠**: `FoLog/Views/RecordsView.swift:118-165`（コード確認済み / iPad/2ペイン実画面「未確認」）。
- **改善理由**: 大画面（Landscape/iPad/Split）で動画一覧や動画付きセッションを開けない構造バグの解消。
- **新しい UI・UX 提案**:
  - `enum RecordsSelection: Hashable { case dayClip(Date), session(UUID) }` のような統一選択型を導入し、`List(selection: $selection)` と `.tag(...)`（または `NavigationLink(value:)`＋`navigationDestination`）で単一ソース化する。
  - `detail:` クロージャでも `.dayClip(date)` → `ClipDetailView(sessions:isDay:true)`、`.session(id)` → 動画ありなら `ClipDetailView(sessions: [session])`、動画なしなら `SessionDetailView(session:)` を返すよう統一する。
- **ユーザーメリット**: iPhone 1列でも大画面 2ペインでも同じように動画とセッション詳細へ到達できる。
- **副作用・実装リスク**: `NavigationLink` 選択解除や SwiftUI の `List(selection:)` iOS 18 挙動差に注意し、UI テスト（`FoLogUITests`）での遷移確認を必須とする。
- **優先度**: **P0**
- **確認方法**: Narrow/Wide 両レイアウトで「動画」セクションおよび「これまでのログ」各行をタップし、動画あり時は `ClipDetailView`、なし時は `SessionDetailView` が開くことを確認する。

### P0-6: `FocusCoordinator.tick()` 1Hz 再評価範囲の局所化と `@Query` 走査最適化
- **対象画面と問題ID**: `FocusRoomView` / `TodayView` / `RecordsView` / `FocusCoordinator`（`P0-6`）
- **現在の問題**: 毎秒 `elapsed` と `active.activeSeconds` を書き換えるため、`FocusRoomView` 全体（カメラプレビュー含む）と裏の `TodayView`/`RecordsView` が毎秒再評価される。また `Int(elapsed) % 10 == 0` の保存判定がスリープジッターでスキップされ得る。
- **問題の根拠**: `FoLog/Services/FocusCoordinator.swift:140-166`、`FoLog/Views/TodayView.swift:9,28-33,287-368`、`FoLog/Views/RecordsView.swift:108-115`（コード確認済み / 実機プロファイリング「未確認」）。
- **改善理由**: カメラプレビューのチラつき・CPU/バッテリー消費増大・長時間利用時のリスト遅延を未然に防ぐ。
- **新しい UI・UX 提案**:
  - タイマー表示＋`FocusMeter` を独立した軽量サブビュー（`FocusTimerCard`）へ切り出し、`FocusRoomView` の `CameraPreview` や操作ボタンが毎秒 `focus.elapsed` に依存しない構成にする。
  - `FocusCoordinator` の `activeSeconds` への書き込み・`save()` は `lastSavedElapsed` 等を用いた「前回保存から10秒以上経過」判定（`elapsed - lastSavedAt >= 10`）に改め、UI の 1Hz 表示は `FocusCoordinator.elapsed` のみに留める。
  - `TodayView` は開始日以降のセッションに絞った `@Query` 述語、または `endedAt != nil` 条件の `@Query` を利用する。
- **ユーザーメリット**: 記録中のバッテリー持ちと操作応答性が向上し、ログが増えてもホーム/一覧が重くならない。
- **副作用・実装リスク**: `FocusRoomView` 中にアプリが強制終了された際、`activeSeconds` の最大欠損が最大 9秒になるため、`pause()`/`backgrounded()`/`finish()` 時は従来通り即座に確定保存する。
- **優先度**: **P0**
- **確認方法**: ビルド確認後、Xcode Instruments（SwiftUI View Body / Time Profiler）または DEBUG ログで `FocusRoomView` 本体・`CameraPreview` の再描画回数が 1Hz で発火しないことを確認する。

### P0-7: `ClipThumbnail` 非同期デコード・メモ保存デバウンス・ステッカー即時反映
- **対象画面と問題ID**: `ClipThumbnail` / `ClipDetailView` / `ClipPlayerSurface`（`P0-7`）
- **現在の問題**: `ClipThumbnail` が `@MainActor` 上で JPEG を同期デコードしている。`captionBinding` が 1文字ごとに `context.save()` し 160文字で無言切り捨てする。`ClipPlayerSurface` のステッカーが編集可能な `caption` ではなく `suggestedCaption` を固定表示し、再生進捗を 200ms ポーリングで取得している。
- **問題の根拠**: `FoLog/Views/ClipViews.swift:6-18, 119-129, 249, 409-415`（コード確認済み / 実機 I/O「未確認」）。
- **改善理由**: スクロール時のカクつき、日本語 IME 変換中の入力引っかかり、ユーザーがメモを書き換えても動画上ステッカーが変わらない UX バグを一挙に解消する。
- **新しい UI・UX 提案**:
  - `ClipThumbnail` は `Task.detached` 等でオフメインスレッドにてデコード・ダウンサンプリング（`UIImage.byPreparingForDisplay()` / `ImageIO`）し、簡易キャッシュを併用する。
  - `ClipDetailView` のメモ編集は `@State caption` を直接編集し、保存は `.onDisappear`・完了・デバウンス（例: 400ms）で行い、入力欄の下に残り文字数カウンタ（例 `24 / 160`）を表示する。
  - `ClipDetailView:249` で `ClipPlayerSurface(..., title: isDay ? "" : caption)` を渡し、ユーザー編集メモが動画ステッカーへ即反映されるようにする（空文字ならステッカー非表示）。
  - `ClipPlayerSurface` の時間監視は `AVPlayer.addPeriodicTimeObserver` へ置換する。
- **ユーザーメリット**: メモを書くと動画の黄色ステッカーがリアルタイムに変わり、入力もサムネ表示も滑らかになる。
- **副作用・実装リスク**: `caption` を `ClipPlayerSurface` へ渡す際、タイピングごとに `AVPlayer` が再初期化されないよう `.task(id: url)` の依存キーが `url` のみである状態を維持する。
- **優先度**: **P0**
- **確認方法**: `ClipUITests` および手動操作でメモ編集→ステッカー即時更新・再表示後の永続化・シークバー追従を確認する。

---

## 2. Phase 2（P1）：エラー伝達・認証・共有説明・誤操作防止・A11y

### P1-1: `FocusRoomView` のエラー通知・AI状態・目標到達・起動調停の改善
- **対象画面と問題ID**: `RootView` / `FocusRoomView` / `TodayView` / `ScheduleService`（`P1-1`）
- **現在の問題**:
  1. `.fullScreenCover` 中は `RootView` の `.alert` が表示されない。
  2. `aiStatus`・`isAnalyzing`・`lastInferenceSeconds`・目標時間到達が `FocusRoomView` に表示されない。
  3. `ScheduleService.onOpen` 登録が `await focus.attach` 後でコールドスタート取りこぼしリスクがある。
  4. `handleSystemRequest()` がローカルシート（`showSettings`, `showSchedules`, `showAIInstall`, `showInvite`, `showCreateGroup`）と競合する。
- **問題の根拠**: `FoLog/App/FoLogApp.swift:57,69,71,105-106,132-136`、`FoLog/Views/TodayView.swift:287-380`、`FoLog/Services/FocusCoordinator.swift:131,165,334`（コード確認済み / 実通知起動「未確認」）。
- **改善理由**: 録画開始失敗・保存失敗・目標到達をユーザーが確実に認識でき、通知/Siri 起動が安定するため。
- **新しい UI・UX 提案**:
  - `FocusRoomView` 内に `focus.errorMessage` を受ける `.alert("お知らせ", ...)` を配置する。
  - `FocusRoomView` のステータス領域またはタイマーカード下に、控えめなステータス行（例：発熱休止時や AI 準備中、目標時間到達時のバナー＋軽微なハプティクス `.sensoryFeedback(.success, trigger: targetReached)`）を表示する（ただし技術的詳細を過度に並べない `AGENTS.md` 準拠）。
  - `ScheduleService` のコールバックは `RootView` 初期化直後（`attach` 前）に登録するか、`ScheduleService` 内でペンディング UUID を保持する。
  - `RootView` / タブのシート開閉状態を調停する仕組み（例: `ActiveSheet` 等またはローカルシートの閉じ通知）を整える。
- **ユーザーメリット**: エラーの握りつぶしがなくなり、目標到達の達成感と通知タップ起動の確実性が向上する。
- **副作用・実装リスク**: `RootView` と `FocusRoomView` で `.alert` が二重発火しないよう、`.fullScreenCover` 表示中は `RootView` 側のアラート条件を `!isPresentingFocusRoom` で排他する。
- **優先度**: **P1**
- **確認方法**: DEBUG でエラーを発生させた状態および目標到達状態を再現し、`FocusRoomView` 前面にアラートと到達フィードバックが出ることを確認する。

### P1-2: `ScheduleEditor` 保存失敗アラートのタイトル・動作修正
- **対象画面と問題ID**: `ScheduleEditor`（`P1-2`）
- **現在の問題**: `context.save()` 失敗時や通知許可拒否時もアラートタイトルが `"予定は保存しました"` 固定で、`"閉じる"` ボタンが `dismiss()` を呼んでしまう。
- **問題の根拠**: `FoLog/Views/SchedulesView.swift:76, 82-83`（コード確認済み / 実画面「未確認」）。
- **改善理由**: 保存失敗なのに「保存しました」と嘘を伝えて画面を閉じる重大な信頼性欠陥。
- **新しい UI・UX 提案**:
  - 状態構造体 `enum ScheduleSaveAlert`（`.savedWithNotificationWarning(String)` vs `.saveFailed(String)`）に分離する。
  - `context.save()` 失敗時はタイトル `"保存できませんでした"`、ボタン `"OK"`（シートを閉じない）とする。通知許可のみ拒否された場合（`save()` 成功後）は `"予定は保存しました"`＋`"通知はオフです"` とし、ユーザー確認後に閉じる。
- **ユーザーメリット**: 保存できたか失敗したかを誤認せず、やり直せる。
- **副作用・実装リスク**: 軽微。
- **優先度**: **P1**
- **確認方法**: 通知未許可状態および保存エラー模擬で `ScheduleEditor` のアラート文言とシート残留/閉じ挙動を確認する。

### P1-3: `ClipDetailView` の Apple Music 共有不可理由説明・ローカル音源状態表示・教科ボタン修正
- **対象画面と問題ID**: `ClipDetailView`（`P1-3`）
- **現在の問題**: Apple Music 選択時に「共有」ボタンが無言で消える。ローカル音声（`music != nil`）選択時にファイル名/設定状態が出ない。教科変更ボタン `editingSubject` のラベルが `suggestedCaption`（`"数学タイム ✏️"` 等）になっている。
- **問題の根拠**: `FoLog/Views/ClipViews.swift:276, 296-323`（コード確認済み / MusicKit 実機「未確認」）。
- **改善理由**: 突然共有ボタンが消えて故障と誤解される問題と、選択中 BGM やボタン機能の曖昧さを解消する。
- **新しい UI・UX 提案**:
  - Apple Music 選択時は BGM カード内または共有ボタン位置に、非活性の共有ボタンまたは簡潔な案内文（例: `Apple Musicの曲を選んでいる間は動画を書き出せません（外すと共有できます）`＋「外す」導線）を表示する。
  - `music != nil` 時は BGM カード内に `"選んだ音源ファイル"`（ファイル名または `"音声ファイルを設定中"`）行を表示する。
  - `editingSubject` ボタンは `Label(subjectLabel, systemImage: "tag")` 等のように実際の教科名（例: `"教科：数学"`／`"教科を選ぶ"`）を表示する。
  - **ASCII ワイヤーフレーム比較**:
    ```
    【Before】
    [ ✎ 数学タイム ✏️ ]                  [ ♡ ]
    ┌ BGM ──────────────────────── 曲を選ぶ ┐  ← ローカル音源時に何も出ない
    └────────────────────────────────────────┘
    (Apple Music選択時は「共有」ボタンが丸ごと消滅)

    【After】
    [ 🏷 教科：数学 ]                     [ ♡ ]
    ┌ BGM ────────────────── 外す  曲を選ぶ ┐
    │ ♪ 音声ファイルを設定済み（動画に書き出し）│  ← ローカル音源時
    └────────────────────────────────────────┘
    [ ↗ 共有 (無効/案内) ]
    Apple Musicを設定中は動画を共有できません（「外す」で共有できます）
    ```
- **ユーザーメリット**: なぜ共有できないのか・どの BGM が付いているのか・どのボタンで教科を変えるのかが直感的に分かる。
- **副作用・実装リスク**: `AGENTS.md` に従い技術的・DRM 解説の長文は避け、ユーザーが判断に必要な短い一文に留める。また既存 UI テストとの衝突に注意が必要：
  - **`FoLogUITests/AppleMusicUITests.swift:47`** (`XCTAssertFalse(app.buttons["shareClip"].exists)`): Apple Music 選択時に無効化した `shareClip` ボタンを描画すると本テストが失敗する。共有ボタンは従来通り非表示のまま説明ラベル＋「外す」導線だけを出せば `AppleMusicUITests.swift:47` は緑のまま維持できる（無効ボタンを置く場合は同テスト更新が必要）。
  - **`FoLogUITests/ClipUITests.swift:40`** (`XCTAssertTrue(app.buttons["数学タイム ✏️"].waitForExistence(timeout: 5))`): `editingSubject` ボタンのラベルを `suggestedCaption`（`"数学タイム ✏️"`）から `"教科：数学"` 等へ改めると本アサーションが失敗するため、`ClipUITests.swift:40` の期待文字列（または `accessibilityIdentifier("editClipSubject")` ベース検証）の同期更新が必須となる。
- **優先度**: **P1**
- **確認方法**: 動画詳細で Apple Music 選択状態・ローカルファイル選択状態・教科変更時のラベルを検証する。

### P1-4: 44×44pt 未満タップ領域（9箇所）の一括拡充
- **対象画面と問題ID**: `ClipDetailView` / `ClipPlayerSurface` / `AppleMusicPickerView` / `MusicExcerptEditor` / `SessionDetailView`（`P1-4`）
- **現在の問題**: 9箇所のテキストボタン/リンクが `minHeight: 44` や十分なパディングを持たない。
- **問題の根拠**: `ClipViews.swift:103,276,300,303,327,333`、`AppleMusicPickerView.swift:112,137`、`RecordsView.swift:220`（コード確認済み）。
- **改善理由**: Apple HIG 最小ターゲット（44×44pt）を満たし、指でのタップミスを防ぐ。
- **新しい UI・UX 提案**:
  - 9箇所すべてに `.frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())`（またはピル型背景パディング）を適用する。
- **ユーザーメリット**: 画面端や小さなテキストリンクでもストレスなく確実にタップできる。
- **副作用・実装リスク**: 横幅が狭い箇所ではテキスト折返しに注意し、必要に応じて `ViewThatFits` を併用する。
- **優先度**: **P1**
- **確認方法**: コード検査および Accessibility Inspector / Simulator 実測で全 9要素のヒットフレーム `height >= 44, width >= 44` を確認する。

### P1-5: ブロック/報告の確認ダイアログ追加・解除導線・`SocialService.errorMessage` 競合解消
- **対象画面と問題ID**: `FriendsView` / `GroupDetailView` / `SettingsView` / `SocialService`（`P1-5`）
- **現在の問題**: 「ブロック」「問題を報告」が 1タップ即時実行。ブロック解除 UI 不在。単一 `social.errorMessage` を複数画面が監視して競合し、`GroupDetailView` には `.alert` がなく、報告完了も `errorMessage` に混入している。
- **問題の根拠**: `FriendsView.swift:88-89,46`、`GroupViews.swift:222-223`、`SettingsView.swift:92`、`SocialService.swift:63,340`（コード確認済み / 実通信「未確認」）。
- **改善理由**: 破壊的操作の誤タップ防止と、エラー・完了メッセージの正確な表示。
- **新しい UI・UX 提案**:
  - ブロック／報告メニュー押下時に `.confirmationDialog`（例: `"〇〇さんをブロックしますか？"` / `"問題を報告しますか？"`）を挟む。
  - `SocialService` の状態から報告成功メッセージを切り離し（`statusMessage` またはメソッド戻り値 `Bool`）、`GroupDetailView` にも `.alert` を追加し、表示中の最前面モーダルのみがエラーを消費する仕組みへ整理する。
  - ブロック解除については設定画面または友だち画面に「ブロックした人」管理導線を設ける（サーバー RPC 仕様有無を確認の上、最小導線を用意）。
- **ユーザーメリット**: 誤って友だちをブロックする事故を防ぎ、報告完了や通信エラーも正しく受け取れる。
- **副作用・実装リスク**: バックエンド（Supabase）にブロック一覧取得・解除 RPC が存在するか事前確認が必要（未確認時は `CODEX_HANDOFF.md` で確認項目として明記）。
- **優先度**: **P1**
- **確認方法**: 友だち/グループ詳細のメニューからブロック/報告を押し確認ダイアログが出ることを確認。

### P1-6: `FriendsView` ポーリング起動漏れ・`GroupDetailView` ロード/空状態/重複通信・BG 保護
- **対象画面と問題ID**: `FriendsView` / `GroupDetailView` / `RootView`（`P1-6`）
- **現在の問題**: `FriendsView` の `.task` に `id: social.userID` がなくログイン後に自動更新が始まらず他タブ時も動き続ける。`GroupDetailView` はロード中表示と空ログ表示がなく、`social.refresh()` が重複する。BG 移行時の `presence` に `beginBackgroundTask` 保護がない。
- **問題の根拠**: `FriendsView.swift:42`、`GroupViews.swift:214,228,260,267`、`FoLogApp.swift:125`（コード確認済み / 実通信「未確認」）。
- **改善理由**: ログイン直後のデータ鮮度確保と、不要通信・表示チラつきの解消。
- **新しい UI・UX 提案**:
  - `FriendsView` は `.task(id: "\(social.userID?.uuidString ?? "none")-\(scenePhase)-\(tab == 2)")` 等に限定し、ログイン後・表示中のみ 20秒更新を行う。
  - `GroupDetailView` に `loading` 状態（`ProgressView()`）と「共有されたログはありません」空状態を追加し、`reload()` 内の重複 `social.refresh()` 呼び出しを整理する。
  - `RootView` のバックグラウンド移行時 `social.presence(focusing: false)` に `beginBackgroundTask` を付与する。
- **ユーザーメリット**: ログイン直後から友だちの状態が最新になり、グループ詳細でも「読み込み中」と「0人」を誤認しない。
- **副作用・実装リスク**: タブ切替頻度が高い場合の過剰通信を防ぐため、直前更新からの経過時間ガードを設ける。
- **優先度**: **P1**
- **確認方法**: 未ログイン→ログイン後の自動更新開始、`GroupDetailView` の初回ロード/空状態表示を確認する。

### P1-7: VoiceOver ラベル・値・ヒントの網羅的補強
- **対象画面と問題ID**: `GroupDetailView` / `ClipDetailView` / `SchedulesView` / `SessionDetailView` / `FocusRoomView` / `FocusReportView`（`P1-7`）
- **現在の問題**: メンバーメニュー・リアクション絵文字・削除メニュー・動画サムネリンクにラベル欠落、曜日1文字 `"日"` 読み、プレビューボタンに `accessibilityValue` なし、未算出 `"—"` の読み上げ不備等。
- **問題の根拠**: `GroupViews.swift:216,224,238`、`ClipViews.swift:276,344`、`SchedulesView.swift:19,63`、`RecordsView.swift:208,319,330`、`TodayView.swift:332,365`（コード確認済み / VoiceOver 実聴取「未確認」）。
- **改善理由**: 視覚に頼らない全画面操作を可能にする。
- **新しい UI・UX 提案**:
  - `GroupDetailView`: メンバーメニューに `"\(member.display_name)のメニュー"`、絵文字ボタンに `FriendsView` と同じ読み上げラベル、アバターにヒント追加。
  - `ClipDetailView`: `ellipsis` に `"動画のメニュー"`、`editingSubject` に `"教科を変更"`。
  - `SchedulesView`: トグルに `"\(schedule.title)の予定を有効にする"`、曜日ボタンに `"日曜日"` 〜 `"土曜日"`。
  - `SessionDetailView`: 動画サムネリンクに `"動画を再生"`。
  - `FocusRoomView`: タイマーに `"経過時間"` / `"休憩の残り時間"` ラベル、プレビューボタンに `showCamera ? "表示" : "非表示"` の `accessibilityValue`。
  - `FocusReportView`: `"—"` に対して `accessibilityLabel("未算出")` を付与。
- **ユーザーメリット**: VoiceOver ユーザーが迷わず全機能にアクセスできる。
- **副作用・実装リスク**: なし。
- **優先度**: **P1**
- **確認方法**: Accessibility Inspector / VoiceOver で各要素の `label` / `value` / `traits` を検証する。

### P1-8: オンボーディング・ホーム・設定・集中部屋・振り返りのフロー矛盾解消
- **対象画面と問題ID**: `WelcomeView` / `TodayView` / `SessionSetupView` / `FocusRoomView` / `ReflectionView` / `RecordingPreferencesView`（`P1-8`）
- **現在の問題**:
  1. `WelcomeView` Step 2/3 で「次へ/はじめる」と「あとで」が同一挙動。
  2. カメラ OFF（`cameraEnabled == false`）でもホームが `"撮る"`＋`video.fill`、かつ AI 必須インストールでブロック。
  3. ホーム開始中のローディング表示がない。
  4. `SessionSetupView` の教科 `Picker` ラベルが非表示。
  5. `FocusRoomView` で無効 `"休憩"` が薄くならず、`cameraReady == false` でも目ボタンが残り、カメラ拒否時の設定導線がない。
  6. `ReflectionView` に `.interactiveDismissDisabled()` がなく、動画なしでも「動画を編集」が表示され、Step 2 でツールバーが競合する。
- **問題の根拠**: `WelcomeView.swift:114,126-133`、`TodayView.swift:60,62,134-144,257-259,322,349-350,365`、`RecordsView.swift:47,51-63`、`FocusGuardSetupView.swift:49`（コード確認済み）。
- **改善理由**: 操作前の期待（「動画を残さない設定にしたのに AI インストールや『撮る』が出る」「評価せずスワイプ閉じできる」等）と結果の食い違いをなくす。
- **新しい UI・UX 提案**:
  - **オンボーディング**: Step 2 は「インストール済みなら `次へ`、未インストールなら下部アクションを `あとで設定する`（単一ボタン）」または明確な分岐にし、Step 3 も二重ボタンを整理する。
  - **カメラ OFF と AI ガード**: `RecordingPreferencesView` の `"動画を残す"` に補助文 `"オフにすると手元の撮影とAI自動分類を行わず、時間だけを記録します"` を添え、`cameraEnabled == false` 時は AI 必須ガードをバイパスし、ホーム CTA を `"始める · \(minutes)分"`（`timer` アイコン）へ切り替える。開始中は `starting` 中に `ProgressView()`＋`"準備中…"` を表示する。
  - **`SessionSetupView`**: `NotificationPreferencesView` と同様の `HStack` ラベル付きメニューピッカーに統一。
  - **`FocusRoomView`**: `TactileSelection` で `!enabled` 時 `.opacity(0.45)` を適用。`focus.cameraReady` が `false` のときはプレビュー目ボタンを非表示にし、権限拒否（`"unavailable"`）時は「設定を開く」ボタンを添える。
  - **`ReflectionView`**: `.interactiveDismissDisabled()` を追加。動画なし（`session.videoURL == nil && session.clipState != "creating"`）の Step 1 では主 CTA を `"完了"` にする。Step 2 埋め込み時は `ClipDetailView(sessions: [session], embeddedInReflection: true)` 等で不要なメニューと重複ナビバーを調整する。
  - **ASCII ワイヤーフレーム比較（ホーム CTA / 振り返り Step 1）**:
    ```
    【Before (カメラOFF時ホーム)】         【After (カメラOFF時ホーム)】
    [ 📹 撮る · 25分 ] (AI必須で阻止)    [ ⏱ 始める · 25分 ] (即開始OK)

    【Before (動画なし振り返り Step 1)】   【After (動画なし振り返り Step 1)】
    [ 動画を編集 ] (押すと「動画なし」)    [ 完了 ] (1タップで記録を閉じる)
    ```
- **ユーザーメリット**: 設定・権限・動画有無に応じた自然な操作フローになり、空振りや立ち往生が消える。
- **副作用・実装リスク**:
  - **`FoLogTests/FoLogTests.swift:32-42` (`testMissingAIBlocksSessionBeforeCreatingRecord`)**: 同テストは `FocusCoordinator(modelIsReady: { false })` に対して `await focus.start(minutes: 25, cameraEnabled: false)` を呼び出し、`XCTAssertNil(focus.active)` および `XCTAssertNotNil(focus.errorMessage)` を検証している。カメラオフ時に AI 必須ガードをバイパスすると本単体テストが直接失敗するため、仕様変更と合わせて `cameraEnabled: true` 時のブロックと `cameraEnabled: false` 時の開始許可を検証する形へテスト更新が必須。
  - `FoLogUITests` が `editReflectionClip` や `onboardingNext` / `onboardingSkip` 識別子を参照している箇所についても、新フローに合わせてテスト同期計画を `CODEX_HANDOFF.md` で扱う。
- **優先度**: **P1**
- **確認方法**: カメラ ON/OFF 両設定、AI 未導入状態、動画なしセッション終了後の振り返りをそれぞれ通して確認する。

### P1-9: Dark Mode 青色コントラスト・Widget/Web 統一・大画面/ダイアログ/CTA/内部文言修正
- **対象画面と問題ID**: `FocusReportView` / `FoLogFocusWidget` / `FocusReminderService` / `ClipPlayerSurface` / `ScheduleEditor` / `SocialDialogFrame` / `TodayView` / `FocusDesign` / `SettingsView` (`LicenseView`)（`P1-9`）
- **現在の問題**:
  1. `Palette.accent`/`coral` 固定青のテキスト/アイコンが Dark 背景で低コントラスト。
  2. Widget の `islandAccent` が旧ピーチ色で文言が `"勉強に戻る"` 固定。
  3. `ClipPlayerSurface` が大画面で縦に溢れる。
  4. `ScheduleEditor` 未選択曜日ピルが Form 背景と同化。
  5. `SocialDialogFrame` にスクロール救済がない。
  6. `TodayView` の `safeAreaInset` 下部が透明隙間になり、2列未対応。
  7. `KeyButton` と `PrimaryButton` の使い分けが画面間で不統一。
  8. `SettingsView` プロフィール行が汎用アイコンで、`LicenseView` が `"プロジェクトのdocsフォルダー"` を露出（`AGENTS.md` 違反）。
- **問題の根拠**: `RecordsView.swift:305,307,348`, `FoLogFocusWidget.swift:39,65,108`, `FoLog/LiveActivity/FocusActivityAttributes.swift:18`, `FocusReminderService.swift:79`, `ClipViews.swift:74,336`, `SchedulesView.swift:56-69`, `InviteViews.swift:23-54`, `TodayView.swift:34-69`, `FocusDesign.swift:78-137`, `SettingsView.swift:30,339`（コード確認済み）。
- **改善理由**: ブランド統一感、Dark Mode 視認性、大画面での操作性、`AGENTS.md` 遵守を一括改善する。
- **新しい UI・UX 提案**:
  - テキスト・アイコン上の青は Dark Mode 適応の `Palette.interactive` を使用。
  - Widget の `islandAccent` を `Color(red: 1, green: 0.9, blue: 0.30)`（`Palette.yellow`）へ統一し、`"勉強に戻る"` / `"勉強に戻ろう"` を汎用的な `"記録に戻る"` / `"FoLogに戻ろう"` へ変更。
  - `ClipPlayerSurface` に `.frame(maxHeight: 520)` 等の縦上限（または `GeometryReader` 比率上限）を設け、大画面でも再生バーやメモが画面内に収まるようにする。
  - `ScheduleEditor` 曜日ボタンは未選択時に `Palette.background` + `1pt` `Palette.line` 枠線を付与。
  - `SocialDialogFrame` 内部に `ViewThatFits(in: .vertical)`＋`ScrollView` を追加。
  - `TodayView` 下部 `safeAreaInset` に `.background(.bar)` または自然なグラデーション/マテリアル背景を与え、`TodayView` にも `AdaptiveColumns` 検討。
  - `SettingsView` プロフィール行に `ProfileAvatar` を表示し、`LicenseView` のフォールバック文言から `"docsフォルダー"` を除去（`"ライセンス情報を読み込めませんでした。"`）。
  - CTA 階層の統一（`DESIGN_SYSTEM.md` §9 に従い `KeyButton` と `PrimaryButton` の適用基準を揃える）。
- **ユーザーメリット**: どの画面・外観・端末サイズでも統一された CLIP POP 体験と高い視認性を得られる。
- **副作用・実装リスク**: `TodayView` 下部背景を `.bar` 等に変える際は iOS 26 の `HomeGlassSurface` と重なって二重ぼかしにならないよう視覚確認が必要。
- **優先度**: **P1**
- **確認方法**: Light/Dark・Narrow/Wide・`LicenseView`・Widget プレビューで確認する。

### P1-10: `CameraService` タイムアウト競合解消・`CIContext` 再利用・ソーシャル反応/ヘッダ統一
- **対象画面と問題ID**: `CameraService` / `FriendsView` / `GroupDetailView`（`P1-10`）
- **現在の問題**: `CameraService.frame()` の 3秒タイマーが識別子を持たず次リクエストをタイムアウトさせる恐れがあり、フレーム変換ごとに `CIContext` を生成している。また友だち/グループのいいねハートと絵文字リアクションの表面統一・送信済み表示がなく、ヘッダの「作る」ボタンと「＋」ボタンの形状が不統一。
- **問題の根拠**: `FoLog/Services/CameraService.swift:126-135,151`、`FoLog/Views/FriendsView.swift:54,71,123-131`、`FoLog/Views/GroupViews.swift:233-241`（コード確認済み / 実機カメラ「未確認」）。
- **改善理由**: 長時間集中中の AI フレーム取得失敗やメモリ負荷を防ぎ、ソーシャル画面のリアクション操作性を揃える。
- **新しい UI・UX 提案**:
  - `CameraService` はクラスメンバとして `private let ciContext = CIContext(options: [.cacheIntermediates: false])` を保持して再利用し、`pending` に `(id: UUID, continuation: CheckedContinuation<Data?, Never>)` のタプルを持たせ、タイムアウト時は ID 一致時のみ `nil` で再開する。
  - リアクションバーのハートボタンも絵文字ボタンと同じカプセル/ピル表面と選択ハイライト（`Palette.yellow` 等）に揃え、ヘッダボタンのスタイルも統一する。
- **ユーザーメリット**: 推論時の負荷が下がり、リアクションが押されたことも視覚的に分かる。
- **副作用・実装リスク**: `CameraService` は `@unchecked Sendable` で `lock` と `queue` を併用しているため、タプル管理も必ず `lock` 内で原子的に行う。
- **優先度**: **P1**
- **確認方法**: `FoLogTests` に `CameraService` タイムアウト競合テストを追加して検証する（実カメラは実機確認）。

---

## 3. Phase 3（P2）：トークン化・Dynamic Type・設定詳細・デッドコード整理

### P2-1: 余白・角丸トークンの導入と `Palette.coral` の改名整理
- **対象画面と問題ID**: `FocusDesign.swift` および全画面 View（`P2-1`）
- **現在の問題**: 画面外側パディング（`18, 20, 22, 24, 28`）と角丸（`5, 11, 12, 14, 16, 18, 20, 23, 24, 26, 28, 30, 32, 36` の14種）が各 View にアドホックに直書きされており、さらに青色（`#2B4DFF`）である `Palette.coral` が旧 Close Circle 時代の名称のまま残存している。
- **問題の根拠**: `FoLog/Design/FocusDesign.swift:4-24, 160, 164, 210-212`, `FoLog/Views/TodayView.swift:49, 68, 211`, `FoLog/Views/SettingsView.swift:81, 107`, `FoLog/Views/RecordsView.swift:174, 181, 193, 240`, `FoLog/Views/ClipViews.swift:75, 293, 336`, `FoLog/Views/WelcomeView.swift:66, 205`（コード確認済み）。
- **改善理由**: デザイナーと実装者の間で余白・角丸・色名の認識齟齬を防ぎ、新規画面や調整時の統一感と保守性を高める。
- **新しい UI・UX 提案**:
  - `DESIGN_SYSTEM.md` §7.1 & §8 に準拠し、`FocusDesign.swift` に `enum Space`（`xs = 8, sm = 12, md = 16, lg = 20, xl = 24`）および `enum Radius`（`sm = 12, md = 18, lg = 24, xl = 30, sheet = 36`）を新設して全画面のアドホック値を段階的に置換する。
  - 誤命名の `Palette.coral` を `Palette.brandBlue` へ改名（または `Palette.interactive` との役割整理）する。
- **ユーザーメリット**: 画面を切り替えてもカード角丸や余白リズムが一定になり、洗練された視覚的一貫性が保たれる。
- **副作用・実装リスク**: `TodayFocusProgress`（`TodayView.swift:208-212`）や `FocusDurationPicker`（`FocusDesign.swift:366-376`, `2026-11-01-duration-slide`）の微調整済み寸法を崩さないよう、精密部品の数値は慎重に照合してから置換する。`Palette.coral` の改名時は `FoLog`/`FoLogTests` 全体の参照漏れがないかビルドで確認する。
- **優先度**: **P2**
- **確認方法**: コード grep で `Palette.coral` 残存ゼロと `Space`/`Radius` 適用箇所を確認し、Light/Dark 主要画面のスクリーンショット回帰を目視検証する。

### P2-2: Dynamic Type 拡大時の折返し・固定サイズ・縮尺不整合の解消
- **対象画面と問題ID**: `ClipDetailView` / `NotificationPreferencesView` / `FocusDurationPicker` / `FocusReportView` / `ScheduleEditor` / `TodayFocusProgress` / `RatingPicker` / `WelcomeView`（`P2-2`）
- **現在の問題**: `ClipDetailView` の BGM ヘッダーや `NotificationPreferencesView` が横並び固定で AX サイズ時に圧迫され、`FocusDurationPicker` が高さ 58pt 固定、`FocusReportView` の `compact` スコアが `64pt` 固定（非 `compact` `scoreSize` は上限なし）、`ScheduleEditor` の曜日文字が `16pt` 固定、`WelcomeView` ヘッダー `"FoLog"` が `24pt` 固定、`TodayFocusProgress` の桁（`108pt` 上限 `124pt` / `0.36`）と `"分"`（`.largeTitle` / `0.55`）で縮尺比率が異なり、`RatingPicker` の `.fixedSize()` が横幅圧迫時に折返しを阻害している。
- **問題の根拠**: `FoLog/Views/ClipViews.swift:296`, `FoLog/Views/FocusGuardSetupView.swift:12`, `FoLog/Design/FocusDesign.swift:366, 370`, `FoLog/Views/RecordsView.swift:96, 279, 320`, `FoLog/Views/SchedulesView.swift:63`, `FoLog/Views/TodayView.swift:205-214`, `FoLog/Views/WelcomeView.swift:228`（コード確認済み / AX 実画面「未確認」）。
- **改善理由**: 文字サイズ拡大設定（AX1〜AX5）や3桁分数表示でも文字切れや不自然な縦横比崩れをなくすため。
- **新しい UI・UX 提案**:
  - `ClipDetailView` BGM ヘッダーと `NotificationPreferencesView` 行を `ViewThatFits` または `typeSize.isAccessibilitySize` で縦積み（`VStack`）へ切り替える。
  - `FocusDurationPicker` は `.frame(minHeight: 58)` とし、ラベルが欠けないよう余白と高さを柔軟化する。
  - `FocusReportView` の `scoreSize`（`:279, 320`）は `compact` 固定 `64` と非 `compact` 無制限を改め、双方とも上限付き `@ScaledMetric` に揃える。`ScheduleEditor`（`:63`）は `.font(.headline)`、`WelcomeView`（`:228`）は `@ScaledMetric`（または `.title2.bold()`＋適切な上限）へ置換する。
  - `TodayFocusProgress` は桁と `"分"` の縮小率・ベースラインを揃え、`RatingPicker`（`:96`）は `.fixedSize()` を外し `ViewThatFits` 縦積みフォールバックが安全に働くようにする。
- **ユーザーメリット**: 大きな文字サイズを設定しているユーザーや長時間記録日でも、すべてのラベルと数値が見切れず読みやすくなる。
- **副作用・実装リスク**: `FocusDurationPicker` の高さ変更時は `DurationDragPosition` の横方向スナップ操作（`FoLogTests.swift:22`）やカプセル選択位置がずれないことを確認する。`WelcomeView` ヘッダーを拡大可能にする際は右側の `motionButton`（`44×44`）と重ならないよう `minimumScaleFactor` を併用する。
- **優先度**: **P2**
- **確認方法**: `-UIPreferredContentSizeCategoryName UICTContentSizeCategoryAccessibilityXXXL` 起動で対象画面および 100分超 `TodayFocusProgress` の描画を確認する。

### P2-3: `SettingsGoalEditor` の外部値追従と未保存変更破棄の確認
- **対象画面と問題ID**: `SettingsView` / `SettingsGoalEditor`（`P2-3`）
- **現在の問題**: `SettingsGoalEditor` が `init` で `State(initialValue:)` として `dailyGoal` / `weeklyGoal` をキャプチャしているため表示中の外部変更に追従しない。また目標ウィールを回した後に「完了」を押さず `SheetCloseButton()`（`×`）やスワイプでシートを閉じると、変更が警告なく無言で破棄される。
- **問題の根拠**: `FoLog/Views/SettingsView.swift:24, 41, 133-138, 190-196`、`FoLog/Design/FocusDesign.swift:173`（コード確認済み）。
- **改善理由**: 設定変更後に「完了」を押し忘れて設定画面を閉じ、翌日に目標が変わっていないと気付く事故を防ぐ。
- **新しい UI・UX 提案**:
  - `SettingsGoalEditor` に `.onChange(of: dailyGoal)` / `.onChange(of: weeklyGoal)` を追加して外部更新に同期する。
  - `hasUnsavedGoalChanges`（`dailyDraft != dailyGoal || weeklyDraft != weeklyGoal`）を親の **`SettingsView`** へ引き上げ、`SettingsView` のシートルートに `.interactiveDismissDisabled(hasUnsavedGoalChanges)` を付与し、さらに **`SettingsView.swift:24` の `SheetCloseButton()`**（`FocusDesign.swift:173`）タップ時にも `hasUnsavedGoalChanges == true` なら破棄確認ダイアログ（「変更を保存せずに閉じる」／「編集を続ける」）を表示する。
- **ユーザーメリット**: 目標を回したまま保存し忘れて閉じるミスがなくなり、明示的に破棄または保存を選べる。
- **副作用・実装リスク**: **`FoLogUITests/FoLogUITests.swift:506-511`** はコメント `// Closing without confirmation discards a draft, without overwriting either saved goal.` のもと、目標変更後に確認ダイアログなしで `app.buttons["閉じる"].tap()` して即閉じる挙動を検証している。そのため確認ダイアログを導入する場合は `FoLogUITests.swift:506-511` のアサーション（破棄確認ボタンのタップ等）を同時更新する必要がある。
- **優先度**: **P2**
- **確認方法**: 目標編集→未保存のまま `×` 押下／下スワイプで破棄確認が出ること、未変更時は即閉じられることを `FoLogUITests` 含めて確認する。

### P2-4: 二重見出しの解消・`.readableContent()` 統一・再生スキップボタン整理
- **対象画面と問題ID**: `AIModelView` / `AIInstallRequiredView` / `PrivacyDetailsView` / `QRScannerSheet` / `ProfileEditorView` / `AccountDeletionView` / `LicenseView` / `MusicExcerptEditor`（`P2-4`）
- **現在の問題**: `AIModelView` と `PrivacyDetailsView` で `.navigationTitle` と本文先頭の `.largeTitle` 見出しが重複し、`QRScannerSheet` ではツールバータイトルと本文で `"QRを読み取る"` が二重表示される。`ProfileEditorView`・`AccountDeletionView`・`LicenseView` には `.readableContent()` がなく大画面で横に広がりすぎる。`MusicExcerptEditor` のスキップボタンが裸のアイコンボタンで隣の `SecondaryButton()` と高さ・面が不揃い。
- **問題の根拠**: `FoLog/Views/AIModelView.swift:9, 38, 47`, `FoLog/Views/SettingsView.swift:238, 256, 278, 305, 320, 331, 338`, `FoLog/Views/InviteViews.swift:172, 185`, `FoLog/Views/AppleMusicPickerView.swift:134`（コード確認済み）。
- **改善理由**: 視覚的冗長さと大画面での行長過多を解消し、操作部品の整列品質を高める。
- **新しい UI・UX 提案**:
  - `AIModelView`・`PrivacyDetailsView`・`QRScannerSheet` は標準の `.navigationTitle`（`.large` または `.inline`）と本文見出しのどちらか一方に整理し、同一タイトルの二重表示をなくす。
  - `ProfileEditorView`（`:305`）、`AccountDeletionView`（`:331`）、`LicenseView`（`:338`）に `.readableContent()` を追加する。
  - `MusicExcerptEditor`（`AppleMusicPickerView.swift:134`）のスキップボタンを `SecondaryButton()`（固定幅またはアイコン揃え）等で隣の再生ボタンと高さを揃える。
- **ユーザーメリット**: 画面上部の見出しがすっきりし、iPad/横画面でも設定サブ画面やライセンス文面が読みやすくなる。
- **副作用・実装リスク**: `AIModelView` は `AIInstallRequiredView`（`AIModelView.swift:47`）から `requiredForStart: true` で埋め込まれるため、タイトル統合時にシートの `SheetCloseButton` と見出し配置が干渉しないか確認する。
- **優先度**: **P2**
- **確認方法**: Compact/Regular 両幅で `AIModelView` / `AIInstallRequiredView` / `PrivacyDetailsView` / `QRScannerSheet` / `ProfileEditorView` / `AccountDeletionView` / `LicenseView` / `MusicExcerptEditor` を目視確認する。

### P2-5: `ProfileEditorView` サーバー初期同期 & 未ログイン時 `SessionDetailView` 共有案内
- **対象画面と問題ID**: `ProfileEditorView` / `SocialService` / `SessionDetailView`（`P2-5`）
- **現在の問題**: `ProfileEditorView` は初期表示時に端末内の `UserDefaults` のみ参照しており、`SocialService` にも自分の `profiles` 行を取得する経路がないため、再インストールや別端末で再ログインした際もサーバー上の名前・アバター色が復元されない。また未ログイン時は `SessionDetailView`（`RecordsView.swift:216`）の「友だちに共有」カードが条件分岐ごと消えており、なぜ共有できないのか・どこからログインできるのかが分からない。
- **問題の根拠**: `FoLog/Views/SettingsView.swift:266-310`, `FoLog/Services/SocialService.swift:111, 149, 220-224`（`updateProfile` のみ存在し `fetchProfile` 不在）, `FoLog/Views/RecordsView.swift:216`（`if social.userID != nil` 時のみ表示）（コード確認済み / 実通信「未確認」）。
- **改善理由**: 再ログイン時の設定やり直しを防ぎ、記録詳細画面からでも共有機能の前提（友だちタブでのログイン）を迷わず把握できるようにする。
- **新しい UI・UX 提案**:
  - `SocialService` に自分の `profiles` 行取得（`/rest/v1/profiles?id=eq.\(userID)&select=display_name,avatar`）を追加し、ログイン完了時および `ProfileEditorView.onAppear` でローカル `UserDefaults` が未設定の場合にサーバー値を同期反映する。
  - `SessionDetailView`（`RecordsView.swift:216`）で `social.available && social.userID == nil` の場合、「友だちタブでログインすると、この記録を友だちやグループに共有できます」といった控えめな案内カードを表示する（`social.available == false` 時は非表示）。
- **ユーザーメリット**: 機種変更・再ログイン後もプロフィールが引き継がれ、未ログインユーザーも記録詳細から共有方法にすぐ気付ける。
- **副作用・実装リスク**: Supabase `profiles` テーブルの RLS ポリシーで自分自身の行の `SELECT` が許可されているか確認が必要（実通信 **未確認**）。また未ログイン時にローカル編集済みプロフィールをサーバー初期値（デフォルト名）で上書きしないよう優先順位を制御する。
- **優先度**: **P2**
- **確認方法**: `FoLogTests` でプロフィール取得・マージのモックテストを実行し、`SessionDetailView` の未ログイン時案内表示を UI プレビューで確認する（実サーバー同期は「未確認（実機・実通信要）」）。

### P2-6: デッドコード・未使用 `manifest.json`・旧 `SunMark` アセットの整理
- **対象画面と問題ID**: `WelcomeView` / `FocusCoordinator` / `SocialService` / `FoLog/Resources/Models/manifest.json` / `FocusDesign` (`FocusEmblem`, `EmptyCard`) / `FriendsView` / `WelcomeFriendsDemo`（`P2-6`）
- **現在の問題**: 現行 UI で到達不能な `WelcomeTimerDemo`・`WelcomeRecordDemo`、Swift 本体から未参照の旧 3B モデル用 `manifest.json`、AI必須ガードにより到達不能な `FocusCoordinator.swift:138` の分岐、未接続の `SocialService.deleteAccount(authorization:context:)` が残存している。また Close Circle 時代の太陽アイコン `SunMark.imageset` が `FocusEmblem`（`EmptyCard` 含む）、`FriendsView` ログイン画面、`WelcomeFriendsDemo` に残っており、CLIP POP の世界観と混在している。
- **問題の根拠**: `FoLog/Views/WelcomeView.swift:367-480`（`WelcomeTimerDemo` / `WelcomeRecordDemo`）、`FoLog/Resources/Models/manifest.json:1-16`、`FoLog/Services/FocusCoordinator.swift:138`、`FoLog/Services/SocialService.swift:364-371`、`FoLog/Resources/Assets.xcassets/SunMark.imageset/Contents.json:1`、`FoLog/Design/FocusDesign.swift:185`（`FocusEmblem`）、`FoLog/Design/FocusDesign.swift:220`（`EmptyCard`）、`FoLog/Views/FriendsView.swift:31`、`FoLog/Views/WelcomeView.swift:375, 491`（`WelcomeFriendsDemo`）（コード確認済み）。
- **改善理由**: 死んだコードと旧ブランド資産を取り除き、誤改修やブランド混在を防ぐ。
- **新しい UI・UX 提案**:
  - `WelcomeTimerDemo`・`WelcomeRecordDemo` を削除する。
  - `FocusCoordinator.swift:138` は `P1-8` のカメラオフ時フロー整理と合わせて実際の実行状態と一致させる。
  - `SocialService.deleteAccount(authorization:context:)` は `docs/web-auth.md` のリリース時 Apple 移行計画と紐づくため、維持するか削除するかを方針確認のうえ整理する（維持する場合は意図コメントを明確化）。
  - `FocusEmblem`（`FocusDesign.swift:185`）、`FriendsView.swift:31`、`WelcomeFriendsDemo`（`WelcomeView.swift:491`）の `SunMark` 参照を CLIP POP に合う現行 `BrandIcon` またはモダンな SF Symbol 表現へ置き換え、`SunMark.imageset` を整理する。
  - `FoLog/Resources/Models/manifest.json` は関連スクリプトの扱いと合わせて更新または削除する。
- **ユーザーメリット**: アプリ内の空状態・オンボーディング・ログイン画面のビジュアルが現在の CLIP POP ブランドで統一され、保守性も高まる。
- **副作用・実装リスク**:
  - **`scripts/verify_models.py:3`** および **`scripts/fetch_models.py:47`** が `manifest.json` を直接読み書きしているため、スクリプト側の更新・廃止判断なしに `manifest.json` のみを削除すると両スクリプトが破損する。
  - `WelcomeTimerDemo` 内の文言・ラベルを `FoLogUITests` が参照していないか grep で事前検証する。
- **優先度**: **P2**
- **確認方法**: `xcodebuild test` 成功、全ファイル grep による `SunMark` / 削除対象シンボル未参照確認、および `FriendsView` 未ログイン・`EmptyCard`・`WelcomeFriendsDemo` の視覚確認。

### P2-7: Web 認証・アイコン生成スクリプトのブランド同期＆ダウンロード/MusicKit ポーリング最適化
- **対象画面と問題ID**: `web/auth/` / `scripts/render_icon.swift` / `AIModelInstaller` / `MusicExcerptEditor`（`P2-7`）
- **現在の問題**: `web/auth/style.css` の `--accent` が旧 Close Circle 赤 `#b8402b`、`web/auth/brand.png` が旧ロゴのままになっており、iOS アプリの CLIP POP 青×黄と乖離している。`scripts/render_icon.swift` も旧 `docs/design-exploration/2026-10-10/app-icon-final.png` を参照している。さらに `AIModelInstaller` が進捗コールバックごとに毎回 `@MainActor Task` を生成しており、`MusicExcerptEditor` が 250ms ポーリングで `playback.refresh()` を回し続けている。
- **問題の根拠**: `web/auth/style.css:1`, `web/auth/brand.png`（MD5 `0e7f13f1e0e6707a8a32a454c3a10b80`）, `scripts/render_icon.swift:10`, `FoLog/Services/AIModelInstaller.swift:31-33`, `FoLog/Views/AppleMusicPickerView.swift:150-153`（コード確認済み）。
- **改善理由**: アプリ本体と Web パスキー認証画面・生成ツールのビジュアル一貫性を揃え、ダウンロードや再生試聴時の無駄な CPU 負荷を減らす。
- **新しい UI・UX 提案**:
  - `web/auth/style.css:1` の `--accent` を `#2645F0`（Dark `#8FABFF` 考慮）へ、`web/auth/brand.png` を現行 `BrandIcon.png` 由来へ同期する。
  - `scripts/render_icon.swift:10` の参照先を現行 CLIP POP アイコン生成元へ更新する。
  - `AIModelInstaller.swift:31-33` の進捗反映を一定間隔（例: 100ms）または 1% 刻みのスロットリングに改め、`MusicExcerptEditor`（`AppleMusicPickerView.swift:150-153`）は `ClipMusicPlayer` 側の状態通知（`ApplicationMusicPlayer.shared.state.objectWillChange` 等）へ移行する。
- **ユーザーメリット**: Web ログイン画面を開いたときもアプリと同じブランド感で安心でき、モデル DL や曲試聴時の動作も軽快になる。
- **副作用・実装リスク**:
  - `web/auth/` は本番 Vercel 認証画面（`folog-auth`）に直結するため、ローカル変更後は `node --test web/tests/*.test.mjs` を必ず通過させ、明示承認なしに本番デプロイしない。
  - `MusicExcerptEditor` 変更時は `FoLogUITests/AppleMusicUITests.swift:41, 55-59` の再生・一時停止状態遷移が壊れないことを検証する。
- **優先度**: **P2**
- **確認方法**: `node --test web/tests/*.test.mjs`、ローカルブラウザでの `web/auth/index.html` 表示、`swift scripts/render_icon.swift` の出力 MD5 確認、および `AppleMusicUITests` / `xcodebuild test` 実行（実 Vercel デプロイ・実 MusicKit 再生は「未確認」）。

### P2-8: `SecondaryButton` 押下アニメ・`RecordsView` 区切り線統一・`ClipDetailView` 小調整
- **対象画面と問題ID**: `FocusDesign` (`SecondaryButton`) / `RecordsView` / `ClipPlayerSurface` / `ClipDetailView`（`P2-8`）
- **現在の問題**: `PrimaryButton` / `KeyButton` / `TactileSelection` には押下スケールアニメーションと `accessibilityReduceMotion` 対応があるが、`SecondaryButton` のみ `.opacity` 変化だけで縮小アニメ・`reduceMotion` 考慮がない。`RecordsView` では「これまでのログ」が `.listRowSeparator(.hidden)` なのに上の「動画（`clipDays`）」セクションだけ区切り線が表示されている。`ClipDetailView` の教科選択シートで現在選択中の教科にチェックマークがなく、`ClipPlayerSurface` の黄色ステッカーに `lineLimit`・最大幅制限がないため長文メモ時に動画中央へ被る。
- **問題の根拠**: `FoLog/Design/FocusDesign.swift:90-98` (`SecondaryButton`), `FoLog/Views/RecordsView.swift:125-153` (`clipDays` 行), `FoLog/Views/ClipViews.swift:66-72, 388-395`（コード確認済み）。
- **改善理由**: ボタンの触覚的フィードバック品質をアプリ全体で揃え、リスト見た目と長文メモ時の動画視認性・選択分かりやすさを仕上げる。
- **新しい UI・UX 提案**:
  - `SecondaryButton`（`FocusDesign.swift:90-98`）に `@Environment(\.accessibilityReduceMotion)` を追加し、`PrimaryButton` と同じ `.scaleEffect(!reduceMotion && configuration.isPressed ? 0.97 : 1)` と `.animation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.65), value: configuration.isPressed)` を適用する。
  - `RecordsView.swift:128-137` の `clipDays` 行にも `.listRowSeparator(.hidden)` を付与し、ログ一覧全体のスタイルを揃える。
  - `ClipPlayerSurface`（`ClipViews.swift:67`）のタイトルステッカーに `.lineLimit(2)` と `.frame(maxWidth: 240, alignment: .leading)`（またはコンテナ相対幅制限）を設定し、`ClipDetailView`（`ClipViews.swift:389-394`）の教科選択シートで現在の教科行右端にチェックマークを表示する。
- **ユーザーメリット**: 補助ボタンの押し心地が良くなり、ログ一覧の視覚ノイズが減り、長いメモを書いても動画が見やすく現在の教科も一目で分かる。
- **副作用・実装リスク**: `SecondaryButton` に `reduceMotion` を追加する際、`PrimaryButton` とスプリング定数を揃えて操作感に違和感を残さない。ステッカーを `lineLimit(2)` で省略しても入力欄には 160文字全文が保持・編集できることを `ClipUITests` で確認する。
- **優先度**: **P2**
- **確認方法**: `ClipUITests` 全件、160文字長文メモ入力時の `ClipDetailView` 表示、`RecordsView` の 2セクション並び目視、`SecondaryButton` の通常／`reduceMotion` 押下挙動を確認する。

---

## 4. 段階的実装ロードマップ（`CODEX_HANDOFF.md` への橋渡し）

| フェーズ | 対象 Issue ID | ゴール | 主な依存・注意点 |
|---|---|---|---|
| **Phase 1: 致命的バグ & 状態/パフォーマンス修正** | `P0-1`, `P0-2`, `P0-3`, `P0-4`, `P0-5`, `P0-6`, `P0-7` | Dark Mode 崩壊・色衝突・認証不能・2ペイン遷移不能・1Hz 再評価・同期画像デコード/毎打鍵保存を解消 | `P0-1` の色設計を先に確定し、`DESIGN_SYSTEM.md` 提案色と同期する。 |
| **Phase 2: エラー伝達・フロー整合・A11y** | `P1-1` 〜 `P1-10` | 全画面でエラーと制約を隠さず伝え、確認ダイアログ・44pt・VoiceOver・Widget/設定を統一 | `P1-8`（オンボーディング/振り返り/カメラOFF時）は `FoLogUITests` 識別子変更有無に注意。 |
| **Phase 3: デザインシステム統一・保守性向上** | `P2-1` 〜 `P2-8` | `Space`/`Radius` トークン化、Dynamic Type 完遂、デッドコード除去、Web 認証統一 | `manifest.json` 削除前は `scripts/*.py` の参照要確認。 |

> **後続担当（Codex / GPT-6.2 Sol）への引き継ぎ**: 上記フェーズおよび ID (`P0-1..P2-8`) に対応する具体的な変更ファイル、変更禁止事項、Acceptance Criteria、ビルド/スクリーンショット検証手順、および実装後のドキュメント同期ルールは `CODEX_HANDOFF.md` に定義される。
