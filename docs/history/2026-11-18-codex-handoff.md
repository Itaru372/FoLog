# アーカイブ

この25タスクは2026-11-19・20の作り直しより前の計画です。行番号・色名・画面構成は当時のもので、現行の作業指示ではありません。[現在の引き継ぎ](../CODEX_HANDOFF.md)を参照してください。本文中の相対リンクも当時の位置を前提としています。

# CODEX_HANDOFF — FoLog UI/UX 改善・不具合修正 引き継ぎ計画（Codex `GPT-6.2 Sol` 向け）

**作成日**: 2026-11-18\
**対象リポジトリ**: `/Users/okazaki_itaru/Documents/ChatGPT/FoLog`\
**対象モデル**: Codex (`GPT-6.2 Sol`)

---

## 1. 全体方針・正本ドキュメント

本ファイルは、2026-11-18 に実施した全体調査・設計監査・ドキュメント同期の成果を **Codex（`GPT-6.2 Sol`）が安全かつ段階的に実装へ移すための唯一の作業指示書** です。

実装着手前に、必ず以下の正本ドキュメント一式を読み込んでください：

| 正本ドキュメント | 役割・参照すべき理由 |
|---|---|
| [AGENTS.md](../AGENTS.md) | プロジェクト最優先の作業規約（UI文言原則・実機/Simulator検証の区別・未コミット保護）。 |
| [APP_INVENTORY.md](APP_INVENTORY.md) | 全画面・全View・全Service/Model・起動引数・デッドコードの棚卸し正本。 |
| [DESIGN_BRIEF.md](DESIGN_BRIEF.md) | アプリの目的・ターゲット・体験原則・改悪してはならない価値基準。 |
| [DESIGN_SYSTEM.md](DESIGN_SYSTEM.md) | カラートークン・タイポグラフィ・Glass・余白・コンポーネントの「現状実装」と「将来提案」。 |
| [UI_UX_AUDIT.md](UI_UX_AUDIT.md) | `P0-1..P0-7` / `P1-1..P1-10` / `P2-1..P2-8` の技術的根拠と評価。 |
| [REDESIGN_PLAN.md](REDESIGN_PLAN.md) | 画面別改善設計・段階的ロードマップ・リスク対策。 |
| [DOC_IMPLEMENTATION_SYNC.md](DOC_IMPLEMENTATION_SYNC.md) | 既存ドキュメントとの食い違い・`AGENTS.md` 乖離・未確認事項一覧。 |

### 実装の原則
1. **小さいタスク単位で 1 Task ずつ実装・ビルド・テスト・スクショ確認** を行う（複数フェーズを一括で書き換えない）。
2. **`P0` → `P1` → `P2` の順** で進める。各タスクの `依存関係` を厳守する。
3. **仕様変更・機能追加の判断が必要な論点は勝手に決めない**（特に `CODEX-04` の認証方針、`CODEX-15` のカメラオフ時AI要否、`CODEX-12` のブロック解除RPC有無、`CODEX-16` のホーム2列可否は、実装前に確認するかタスク内の安全側デフォルトに従う）。

---

## 2. 既存の未コミット変更保護・全般的変更禁止事項

### 2.1 既存の未コミット変更の保護（最重要）
調査開始時点から、ワークツリーには直近のUI磨き込みに伴う **未コミット変更15件** と **未追跡パス3件** が存在します：
- 変更済み（15件）: `FoLog/App/FoLogApp.swift`, `FoLog/Design/FocusDesign.swift`, `FoLog/Views/{ClipViews,FriendsView,GroupViews,InviteViews,RecordsView,SchedulesView,SettingsView,TodayView}.swift`, `FoLogTests/FoLogTests.swift`, `FoLogUITests/{AppleMusicUITests,ClipUITests,FoLogUITests}.swift`, `design-qa.md`
- 未追跡（3件）: `docs/design-implementation/2026-11-01-duration-slide/release-fix.md`, `docs/design-implementation/2026-11-01-friends-dialogs/`, `docs/design-implementation/2026-11-01-settings/`

**絶対禁止**:
- `git checkout -- .` / `git restore` / `git reset` / `git clean` 等で既存未コミット変更を巻き戻さないこと。
- 上記ファイルを手動編集する際も、関係ない既存変更（特に `2026-11-01-duration-slide` の `FocusDurationPicker`、`2026-11-01-friends-dialogs` の `SocialDialogFrame`、`2026-11-01-settings` の `SettingsView`/`SettingsGoalEditor`）を壊さないこと。

### 2.2 全般的変更禁止事項
1. **無承認の新機能・画面追加禁止**: ユーザー承認のないSNS機能、ストリーク強制表示、新規タブ、広告/分析SDKを追加しない。
2. **SwiftData スキーマ破壊禁止**: `FocusSession` / `DeskObservation` / `FocusSchedule` / `ShareJob`（`FoLog/Models/FocusModels.swift`）のプロパティ削除・型変更・リネームを行わない（必要なら `ModelConfiguration` 互換な optional 追加のみ、原則本計画では変更不要）。
3. **署名・Entitlements・Bundle ID 勝手変更禁止**: `project.yml` / `FoLog.entitlements` / `Info.plist` / `Backend.json` の Team ID・Bundle ID（`jp.folog.app`）・URLスキーム・課金/Apple Auth Entitlement を無断変更しない。
4. **UI文言ルール（`AGENTS.md`）違反禁止**: 「〜を修正しました」「音声なし撮影」等の技術制約・開発用語・リポジトリ内部名（`docsフォルダー` 等）をUIに表示しない。短い自然な日本語を維持し、自動共有を行わない。
5. **Simulator非対応機能・実機未検証事項の捏造禁止**: Simulator 上で動かない背面カメラ（`CameraService.swift:73`）、実VLM推論（`LFMService.swift:32,139`）、MusicKit実再生、実Supabase Passkey認証等を「実機動作確認済み」と報告しない。

---

## 3. 共通ビルド・テスト・スクリーンショット確認手順

2026-11-18 時点の環境制約として、登録済み Simulator データ欠損（`NSPOSIXErrorDomain Code=2`）および SSD 空き容量不足（約 1.2〜2.0 GiB）が記録されています。実装・画面検証に入る前に十分な空き容量（5 GiB以上推奨）と有効な Simulator コンテナを確保してください。

### 3.1 共通ビルド＆単体テストコマンド
```sh
cd /Users/okazaki_itaru/Documents/ChatGPT/FoLog
# プロジェクト設定変更時のみ: xcodegen generate
xcodebuild -project FoLog.xcodeproj -scheme FoLog \
  -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath /tmp/FoLogDerivedData \
  COMPILER_INDEX_STORE_ENABLE=NO ONLY_ACTIVE_ARCH=YES -jobs 2 build

# Simulator準備後にユニットテスト／UIテスト実行（例: iPhone 17 / 18 Pro）
xcodebuild -project FoLog.xcodeproj -scheme FoLog \
  -destination 'platform=iOS Simulator,name=iPhone 18 Pro' \
  -derivedDataPath /tmp/FoLogDerivedData \
  COMPILER_INDEX_STORE_ENABLE=NO test
```

### 3.2 Launch 引数・外観・Dynamic Type 確認方法
`FoLogApp.swift:74-103` および `FoLogStore.swift` により、DEBUG ビルドではメモリ内ストアを用いたレビュー起動が可能です：
- 基本プレビュー: `--ui-test --design-preview`
- 集中画面プレビュー: `--ui-test --design-preview --design-focus`
- 振り返りプレビュー: `--ui-test --design-preview --design-reflection`
- 友だち画面プレビュー: `--ui-test --design-preview --design-friends`
- Siri Intent 検証: `--ui-test --intent-prepare`, `--ui-test --intent-records`
- Dark Mode 強制: `-AppleInterfaceStyle Dark`（または `xcrun simctl ui booted appearance dark`）
- Dynamic Type 最大確認: `-UIPreferredContentSizeCategoryName UICTContentSizeCategoryAccessibilityXXXL`

### 3.3 実機専用機能（Simulator で確認不可・`未確認` と扱う領域）
背面カメラ録画・発熱サーマル制御・LFM/MLX/GGUF実推論・Apple Music実購読再生・Supabase/Vercel Passkey実通信（Face ID/Safari復帰）・Live Activity実機動的表示・Siri音声起動・外部Share Sheet送信先。コード変更時はロジック・単体テスト・UIテストまで検証し、実機専用部分は必ず「未確認（実機確認要）」として切り分けて記録する。

---

## 4. 実装タスク分割一覧（`CODEX-01` 〜 `CODEX-25`）

| Task ID | 優先度 | 対応問題ID | 対象領域概要 | 依存 |
|---|---|---|---|---|
| `CODEX-01` | P0 | `P0-1` | `FocusState` タイムライン配色衝突・凡例不一致の解消 | なし |
| `CODEX-02` | P0 | `P0-2` | `FocusReturnCard` の Dark Mode コントラスト修正 | なし |
| `CODEX-03` | P0 | `P0-3` | `GroupDetailView` 招待カードの Dark Mode コントラスト修正 | なし |
| `CODEX-04` | P0 | `P0-4` | `InviteAcceptView` の未ログイン導線をパスキーへ統一 | なし |
| `CODEX-05` | P0 | `P0-5` | `RecordsView` `NavigationSplitView` 2ペイン選択と動画詳細分岐修正 | なし |
| `CODEX-06` | P0 | `P0-6` | 1Hz `tick()` 再評価ストーム解消・`@Query`/計算最適化 | なし |
| `CODEX-07` | P0 | `P0-7` | `ClipThumbnail` 非同期デコード・`caption` 保存・`ClipPlayerSurface` 最適化 | なし |
| `CODEX-08` | P1 | `P1-1` | `FocusRoomView` アラート/AI状態表示・`RootView` 起動順/競合解消 | `CODEX-06` |
| `CODEX-09` | P1 | `P1-2` | `ScheduleEditor` 保存失敗時アラートのタイトル/閉じ誤動作修正 | なし |
| `CODEX-10` | P1 | `P1-3` | `ClipDetailView` Apple Music共有非表示説明・ローカル音源表示・教科ラベル | `CODEX-07` |
| `CODEX-11` | P1 | `P1-4` | 44×44pt 未満テキストボタン9箇所のタップ領域拡大 | `CODEX-10` |
| `CODEX-12` | P1 | `P1-5` | ブロック/報告の確認ダイアログ・解除導線・`errorMessage` 競合解消 | `CODEX-03` |
| `CODEX-13` | P1 | `P1-6` | `FriendsView` `.task(id:)`・`GroupDetailView` 状態・重複`refresh`・BG送信 | `CODEX-12` |
| `CODEX-14` | P1 | `P1-7` | 全画面 VoiceOver ラベル・値・ヒント不足の補完 | `CODEX-08,10,12` |
| `CODEX-15` | P1 | `P1-8` | オンボーディング/ホーム/設定/集中/振り返りのフロー・ガード整合 | `CODEX-08` |
| `CODEX-16` | P1 | `P1-9` | Dark Mode 青文字・Widget色文言・横幅溢れ・曜日ピル・`docsフォルダー`露出修正 | `CODEX-01..03` |
| `CODEX-17` | P1 | `P1-10` | `CameraService.frame()` トークン化/CIContext共有・リアクションUI統一 | `CODEX-12` |
| `CODEX-18` | P2 | `P2-1` | `FocusDesign.swift` 余白/角丸トークン化（`Space`/`Radius`）＆ `Palette.coral` → `brandBlue` 整理 | `CODEX-01,16` |
| `CODEX-19` | P2 | `P2-2` | Dynamic Type スケーリング＆AX折返し不具合一括解消（`WelcomeView`/`FocusReportView` 含む） | `CODEX-11,16` |
| `CODEX-20` | P2 | `P2-3` | `SettingsGoalEditor` 外部値追従・`SettingsView` 側未保存破棄確認 | なし |
| `CODEX-21` | P2 | `P2-4` | 重複見出し整理・設定サブ画面の `.readableContent()`・スキップボタン統一 | `CODEX-16` |
| `CODEX-22` | P2 | `P2-5` | `ProfileEditorView` サーバー初期同期＆ `SessionDetailView` 未ログイン共有案内 | `CODEX-13` |
| `CODEX-23` | P2 | `P2-6` | デッドコード・`manifest.json`・`SunMark` 旧アセット整理削除 | `CODEX-04,15` |
| `CODEX-24` | P2 | `P2-7` | `web/auth/`・`render_icon.swift` 統一＆ `AIModelInstaller`/`MusicExcerptEditor` 最適化 | `CODEX-04,18` |
| `CODEX-25` | P2 | `P2-8` | `SecondaryButton` アニメ/`reduceMotion`・`RecordsView` 区切り線・`ClipDetailView` 小調整 | `CODEX-05,07,10,18` |

---

### CODEX-01: `FocusState` タイムライン配色衝突と凡例・ラベル整合

- **Task ID**: `CODEX-01`
- **目的**: 対応問題ID **`P0-1`**。「集中（推定）」(`Palette.coral`) と「別のこと・離席」(`Palette.accent`) がほぼ同一のコバルトブルーで描画され、さらに `FocusReportView.legend` が「停滞・別のこと」をグレーで示して `durationRow` と矛盾する致命的なデータ誤認バグを解消する。
- **変更対象画面と関連ファイル**:
  - `FoLog/Views/RecordsView.swift:264-271` (`FocusState.color`)
  - `FoLog/Views/RecordsView.swift:304-309` (`durationRow` 色指定)
  - `FoLog/Views/RecordsView.swift:347-351` (`FocusReportView.legend`)
  - `FoLog/Views/RecordsView.swift:366-380` (`FocusTimeline`)
  - `FoLog/Design/FocusDesign.swift:4-24` (必要に応じ状態用セマンティックカラー追加)
- **具体的な改善内容**:
  1. `FocusDesign.swift`（または `FocusState.color`）に状態別で色覚多様性にも配慮した明確に異なる色を定義する（`REDESIGN_PLAN.md` §1 `P0-1` 準拠：`.focused` = インタラクティブブルー `Palette.interactive`、`.still` = ニュートラルグレー `Palette.secondary`［既存の `pause.circle` と整合］、`.distracted`/`.away` = 視認性の高い暖色アンバー/コーラル系［Light/Dark 両対応、青とグレーに対して明確に分離］、`.unknown` = `Palette.secondary.opacity(0.35)`）。
  2. `FocusState.color`、`durationRow`（`RecordsView.swift:305-308`）、`FocusReportView.legend`（`:347-351`）の3箇所を完全に同一の定義（色＋アイコン＋分類名）に揃える。`legend` にも「集中」「停滞」「別のこと・離席」「未判定」の4種（または表示定義に合わせた正確な対応）を持たせる。
  3. `FocusTimeline` の `.accessibilityLabel`（`:379`）に `distracted + away` 秒数も含める。
- **変更禁止事項**:
  - `DeskObservation` / `FocusSummary` のスコア計算式や SwiftData スキーマを変更しない。
  - 既存の `TodayFocusProgress` や `FocusRoomView` の青い背景色（`Palette.accent`）を変更しない。
- **依存関係**: なし（最初に着手可能）。
- **Acceptance Criteria**:
  - [ ] `FocusState.focused` と `FocusState.distracted` / `.away` が Light / Dark 双方で明確に異なる色相・輝度で識別できる。
  - [ ] `FocusTimeline`、`FocusReportView.legend`、`durationRow` の色・ラベルが 100% 一致している。
  - [ ] `SessionDetailView` 内の判定一覧アイコン色（`RecordsView.swift:229`）も同定義で破綻しない。
- **ビルド・動作確認方法**:
  - `xcodebuild ... build` 成功＋単体テスト実行（`FocusReportView` / `FocusSummary` テスト含む）。
  - `--ui-test --design-preview --design-reflection` で振り返り Step 2（スコア詳細）および「ログ」タブの記録詳細を Light / Dark 双方で確認。
- **必要なスクリーンショット**:
  - `FocusReportView`（タイムライン＋凡例＋内訳行）の Light Mode / Dark Mode 各1枚。
- **ドキュメント更新の必要性**:
  - `UI_UX_AUDIT.md`（`P0-1` 解決済み化）、`DESIGN_SYSTEM.md`（状態カラー追記）、`docs/product/focus-score.md`（`P0-1` 同期注記の解消反映）。

---

### CODEX-02: `FocusReturnCard` の Dark Mode コントラスト修正

- **Task ID**: `CODEX-02`
- **目的**: 対応問題ID **`P0-2`**。Dark Mode で `Palette.butter` 背景上に白/薄灰文字（`Palette.ink`/`Palette.secondary`）が描画されて判読不能になる問題を解消する。
- **変更対象画面と関連ファイル**:
  - `FoLog/Views/FocusGuardSetupView.swift:55-70` (`FocusReturnCard`)
- **具体的な改善内容**:
  1. `FocusReturnCard`（`:56-68`）に `.foregroundStyle(.black)` を設定する（`AIModelView.swift:23` と同じ方式）。
  2. 副題テキスト（`:63`）の `.foregroundStyle(Palette.secondary)` は Dark Mode で薄灰のままになるため、`.foregroundStyle(.black.opacity(0.72))` に変更する。
  3. 左アイコン円背景（`:59`）の `Palette.background` 上のアイコン色も明示的に `Palette.ink`（黒背景に白アイコン）または `.white`背景＋`.black`アイコンのどちらで高コントラストを保つか統一する（例：`Circle` 塗り `.black.opacity(0.08)` に黒アイコン）。
- **変更禁止事項**:
  - `FocusReturnCard` の表示条件（`focus.awaySince != nil`）や文言を変更しない。
- **依存関係**: なし。
- **Acceptance Criteria**:
  - [ ] Light / Dark 双方で `FocusReturnCard` の見出し・補足文・アイコンが WCAG AA（4.5:1 以上）の視認性を満たす。
- **ビルド・動作確認方法**:
  - `--ui-test --design-preview --design-focus`（または UI テストでバックグラウンド復帰状態再現）＋ `-AppleInterfaceStyle Dark` で `FocusReturnCard` 表示を確認。
- **必要なスクリーンショット**:
  - `FocusRoomView` 内の `FocusReturnCard`（Light / Dark 各1枚）。
- **ドキュメント更新の必要性**:
  - `UI_UX_AUDIT.md`（`P0-2` 解決済み化）、`docs/focus-return-support.md`（`P0-2` 注記更新）。

---

### CODEX-03: `GroupDetailView` 招待カードの Dark Mode コントラスト修正

- **Task ID**: `CODEX-03`
- **目的**: 対応問題ID **`P0-3`**。`GroupDetailView` で QR招待発行後に表示される `Card(color: Palette.butter)` が Dark Mode で白文字＋薄灰文字になり読めない問題を解消する。
- **変更対象画面と関連ファイル**:
  - `FoLog/Views/GroupViews.swift:244-251` (`GroupDetailView` 招待カード)
- **具体的な改善内容**:
  1. `Card(color: Palette.butter)`（`:245`）内のテキストに `.foregroundStyle(.black)`、有効期限補足（`:248`）に `.foregroundStyle(.black.opacity(0.72))` を指定する。
  2. `ShareLink` の `SecondaryButton()`（`:249`）のラベルが `Palette.ink` により Dark Mode で白文字になるのを防ぐため、`SecondaryButton` の前景色を上書き可能にするか、`.foregroundStyle(.black)` が効く背景（例：白半透明カプセル）にする。
- **変更禁止事項**:
  - QR招待の有効期限仕様や Supabase RPC 呼び出しを変更しない。
- **依存関係**: なし。
- **Acceptance Criteria**:
  - [ ] Dark Mode で招待カードの見出し・有効期限文・`招待リンクを送る` ボタンがすべて黒系文字でくっきり読める。
- **ビルド・動作確認方法**:
  - `--ui-test --design-preview --design-friends` ＋ Dark Mode で `GroupDetailView` の招待表示状態を確認（または `CODEX-12` のプレビュー確認用導線/UIテスト）。
- **必要なスクリーンショット**:
  - `GroupDetailView` 招待カード表示状態（Light / Dark 各1枚）。
- **ドキュメント更新の必要性**:
  - `UI_UX_AUDIT.md`（`P0-3` 解決済み化）、`docs/design.md`（`P0-3` 注記更新）。

---

### CODEX-04: `InviteAcceptView` の認証導線を Web パスキー認証へ統一

- **Task ID**: `CODEX-04`
- **目的**: 対応問題ID **`P0-4`**。`FriendsView` がパスキーログイン（`social.signInWithPasskey()`）へ移行し `FoLog.entitlements` が空 `<dict/>` であるにもかかわらず、`InviteAcceptView` だけ `SignInWithAppleButton`（黒固定スタイル）が残り実機動作不能・UI不統一になっている問題を解消する。
- **変更対象画面と関連ファイル**:
  - `FoLog/Views/InviteViews.swift:145-150` (`InviteAcceptView`)
  - 参照のみ: `FoLog/Views/FriendsView.swift:33-36`, `FoLog/FoLog.entitlements:1-3`, `FoLog/Services/SocialService.swift`
- **具体的な改善内容**:
  1. `InviteAcceptView`（`InviteViews.swift:145-150`）の `SignInWithAppleButton` を、`FriendsView` と同じ `Button { Task { await social.signInWithPasskey() } }`（`PrimaryButton()`、ラベル `"パスキーでログイン"` + `person.badge.key.fill`、`.disabled(social.busy)`）へ置き換える。
  2. 未使用となる `AuthenticationServices` import が `InviteViews.swift` に残っていれば整理する（他の型が依存していなければ削除）。
  3. 補足文（`"はじめての方は、メールを確認してパスキーを作成します。"`）を `FriendsView` と統一して追加する。
- **変更禁止事項**:
  - `FoLog.entitlements` に Sign in with Apple capability を勝手に戻さない。
  - `SocialService.prepareApple` / `finishApple`（リリース移行用に残置されている場合）や `SocialInvite.parse` のURL仕様を変更しない。
- **依存関係**: なし。
- **Acceptance Criteria**:
  - [ ] 未ログイン状態で `folog://invite/...` 相当の `InviteAcceptView` を開いた際、`パスキーでログイン` ボタン（`PrimaryButton`）が表示され、Light / Dark 双方で視認できる。
  - [ ] `InviteAcceptView` から `SignInWithAppleButton` が除去されている。
- **ビルド・動作確認方法**:
  - `xcodebuild ... build` ＋ UIテスト（未ログイン状態で `InviteAcceptView` を開くテストケース）で描画確認。実機での Passkey 登録〜招待受諾一気通貫は「未確認（実機確認要）」として記録。
- **必要なスクリーンショット**:
  - `InviteAcceptView` 未ログイン状態の Light / Dark 各1枚。
- **ドキュメント更新の必要性**:
  - `UI_UX_AUDIT.md`（`P0-4` 解決済み化）、`README.md`・`docs/web-auth.md`・`docs/product/feature-discussion.md`（`InviteAcceptView` 残課題注記を修正済みへ更新）、`DOC_IMPLEMENTATION_SYNC.md`。

---

### CODEX-05: `RecordsView` の `NavigationSplitView` 2ペイン選択と動画詳細分岐の修正

- **Task ID**: `CODEX-05`
- **目的**: 対応問題ID **`P0-5`**。`RecordsView` が `List(selection: $selectedSessionID)` と `NavigationLink` を混在させ、さらに `detail:` クロージャが常に `SessionDetailView` を返すため、Regular 幅（2ペイン）で動画付きセッションから `ClipDetailView` を開けないバグを修正する。
- **変更対象画面と関連ファイル**:
  - `FoLog/Views/RecordsView.swift:118-165` (`RecordsView.body`)
- **具体的な改善内容**:
  1. `NavigationSplitView` の選択状態を統合する（例：`enum RecordSelection: Hashable { case day(Date); case session(UUID) }` を定義し、`clipDays` 行・`SessionRow` 行ともに統一の選択値または `NavigationLink(value:)` を用いる）。
  2. `detail:` クロージャ内で選択された `RecordSelection` に応じて、`.day(date)` なら `ClipDetailView(sessions: day, isDay: true)`、`.session(id)` で `session.videoURL != nil || session.clipState != nil` なら `ClipDetailView(sessions: [session])`、それ以外は `SessionDetailView(session: session)` を表示する（コンパクト幅での遷移結果と完全一致させる）。
- **変更禁止事項**:
  - `SessionDetailView` 内の `NavigationLink { ClipDetailView(sessions: [session]) }` や `ClipDetailView` の `showsClip` 動作を壊さない。
- **依存関係**: なし。
- **Acceptance Criteria**:
  - [ ] Compact 幅（通常 iPhone）および Regular 幅（横向き大型 / Duo / iPad 分割）双方で、動画付きセッションおよび日別動画行から確実に `ClipDetailView` が開く。
  - [ ] 未選択時の `detail:` で `ContentUnavailableView("ログを選択", ...)` が正しく表示される。
- **ビルド・動作確認方法**:
  - `FoLogUITests`（ログタブから動画詳細・セッション詳細への遷移テスト）および Landscape / iPad Simulator での2ペイン確認。
- **必要なスクリーンショット**:
  - Compact 幅のログ一覧 → 動画詳細遷移、および Landscape/Regular 幅 2ペイン表示時の各1枚。
- **ドキュメント更新の必要性**:
  - `UI_UX_AUDIT.md`（`P0-5` 解決済み化）、`docs/iphone-duo-ui.md`（該当追記があれば整合）。

---

### CODEX-06: 毎秒 `FocusCoordinator.tick()` の再評価ストーム解消と `@Query` フィルタ最適化

- **Task ID**: `CODEX-06`
- **目的**: 対応問題ID **`P0-6`**。毎秒 `FocusCoordinator.elapsed` と `FocusSession.activeSeconds` が更新されることで `FocusRoomView` 全体（カメラプレビュー含む）やバックの `TodayView` / `RecordsView` の全件 `@Query` フィルタが毎秒走るパフォーマンス劣化、および `Int(elapsed) % 10 == 0` のジッター取りこぼしを解消する。
- **変更対象画面と関連ファイル**:
  - `FoLog/Services/FocusCoordinator.swift:140-166` (`tick()`)
  - `FoLog/Views/TodayView.swift:9, 28-33, 287-368` (`TodayView`, `FocusRoomView`)
  - `FoLog/Views/RecordsView.swift:108-115` (`RecordsView`)
- **具体的な改善内容**:
  1. `FocusRoomView` から「1秒ごとに変わるタイマーカード（`timerCard` サブビュー）」を独立した `private struct FocusTimerCard: View` へ切り出し、`FocusRoomView.body` 自体は `elapsed` / `restRemaining` を直接読まないようにする（`CameraPreview` やボタン群が毎秒再評価されない）。
  2. `FocusCoordinator.tick()` 内の定期保存判定を `Int(elapsed) % 10 == 0` から `lastSavedAt`（`now - lastSavedAt >= 10` 等）ベースの確実な間隔判定へ改める。また、`active.activeSeconds` の SwiftData `@Model` への書き換えを毎秒ではなく定期保存時（またはポーズ・終了・バックグラウンド移行時）にまとめ、`UI` の秒表示は `@Observable` の `elapsed` / `FocusTimerCard` のみにすることで裏画面の `@Query` 再通知を激減させる（※中断復帰用に `active.activeSeconds` が直近10秒以内精度で保たれること・既存単体テストの `activeSeconds` 期待値を壊さないことを確認する）。
  3. `TodayView` と `RecordsView` の `@Query` フィルタを改善（例：`TodayView` は `endedAt != nil` の当日分に述語を絞るか、必要な計算をキャッシュ/サブビュー分離する）。
- **変更禁止事項**:
  - `FocusClock` の時間計算精度・バックグラウンド停止仕様・10秒推論間隔（`sampleInterval = 10`）を変更しない。
  - 既存の `FoLogTests` における `FocusCoordinator` テストのアサーションを破壊しない。
- **依存関係**: なし（`CODEX-08` の前提）。
- **Acceptance Criteria**:
  - [ ] `FocusRoomView` 稼働中に `CameraPreview` の `updateUIView` が毎秒連続発火しない。
  - [ ] `Int(elapsed) % 10 == 0` のスキップ/二重実行が発生しない。
  - [ ] 既存の全ユニットテスト（`FocusCoordinator` 関連）がパスする。
- **ビルド・動作確認方法**:
  - `xcodebuild test`（全ユニットテスト＋`--ui-test --design-preview --design-focus`）。Instruments SwiftUI View Body 計測またはユニットテストでの `activeSeconds` 永続化確認。
- **必要なスクリーンショット**:
  - `FocusRoomView` 稼働中の表示にレイアウト崩れがないことの Light / Dark 各1枚。
- **ドキュメント更新の必要性**:
  - `UI_UX_AUDIT.md`（`P0-6` 解決済み化）、`APP_INVENTORY.md`。

---

### CODEX-07: `ClipThumbnail` 非同期画像デコード、`captionBinding` 保存デバウンス、`ClipPlayerSurface` 最適化

- **Task ID**: `CODEX-07`
- **目的**: 対応問題ID **`P0-7`**。サムネイルのメインスレッド同期デコード、メモ1文字入力ごとの `context.save()`、編集中メモが `ClipPlayerSurface` 上の黄色ステッカーに反映されないバグ、および 200ms ポーリングを修正する。
- **変更対象画面と関連ファイル**:
  - `FoLog/Views/ClipViews.swift:6-18` (`ClipThumbnail`)
  - `FoLog/Views/ClipViews.swift:119-129` (`ClipPlayerSurface` 再生位置監視)
  - `FoLog/Views/ClipViews.swift:249` (`ClipDetailView` -> `ClipPlayerSurface` `title:` 引数)
  - `FoLog/Views/ClipViews.swift:409-415` (`captionBinding`)
- **具体的な改善内容**:
  1. `ClipThumbnail`（`:16`）のファイル読み込み＋デコード（`UIImage(contentsOfFile:)`＋`preparingForDisplay()` またはサムネイル縮小デコード）を `Task.detached(priority: .userInitiated)` またはバックグラウンド actor で実行し、キャンセル確認後に `@MainActor` の `image` へ代入する。
  2. `ClipDetailView`（`:249`）が `ClipPlayerSurface` に渡す `title:` を `isDay ? "" : caption`（未編集時は `displayCaption` で初期化済みの `caption`）に変更し、ユーザーがメモを編集・または教科を変更した際にステッカー表示へリアルタイム反映されるようにする。
  3. `captionBinding`（`:409-415`）での毎打鍵 `persist()` をやめ、モデルへの代入＋デバウンス保存（例：`task(id: caption)` で 400ms 待機後保存）および `onDisappear` / `scenePhase != .active` / `prepareShare` 時の確定保存へ変更する。また、160文字上限の無言切り捨てに気付かない問題を避けるため、入力欄の下に残り文字数カウンタ（例：`0 / 160`〜`160 / 160`）を表示する（`REDESIGN_PLAN.md` `P0-7` 準拠）。
  4. `ClipPlayerSurface`（`:119-129`）の `200ms while` ポーリングを `AVPlayer.addPeriodicTimeObserver`（＋ `AVPlayerItem.publisher(for: \.status)` または status 監視、終了時 `removeTimeObserver` 必須）へ置き換える。
- **変更禁止事項**:
  - 160文字上限（`String(value.prefix(160))`）や、日別まとめ（`isDay == true`）時にステッカーを非表示にする仕様を変更しない。
  - `ClipDetailView` 共有時に一時ファイルを削除する `onDisappear` クリーンアップを壊さない。
- **依存関係**: なし（`CODEX-10`, `CODEX-25` の前提）。
- **Acceptance Criteria**:
  - [ ] メモを編集すると `ClipPlayerSurface` 上の黄色ステッカーに即座に反映され、画面を戻ってから開き直しても保存されている。
  - [ ] 1文字入力ごとに `context.save()` が走らない。
  - [ ] 動画再生終了・一時停止・シークが `PeriodicTimeObserver` で正確に動作し、リークがない。
- **ビルド・動作確認方法**:
  - `ClipUITests` 全件＋新規UIテスト（メモ編集→ステッカー反映→再オープン保持確認）。
- **必要なスクリーンショット**:
  - メモ編集後の `ClipDetailView`（ステッカー更新済み）1枚。
- **ドキュメント更新の必要性**:
  - `UI_UX_AUDIT.md`（`P0-7` 解決済み化）。

---

### CODEX-08: `FocusRoomView` アラート/AI状態表示・`RootView` 起動順とシステム要求競合解消

- **Task ID**: `CODEX-08`
- **目的**: 対応問題ID **`P1-1`**。`FocusRoomView` 中に `focus.errorMessage` が親 `RootView` の裏に隠れる問題、`aiStatus`/`isAnalyzing`/`lastInferenceSeconds`・目標到達フィードバックが画面から見えない問題、および `ScheduleService.onOpen` の登録遅延と `handleSystemRequest()` のシート競合を解消する。
- **変更対象画面と関連ファイル**:
  - `FoLog/App/FoLogApp.swift:57, 69-71, 105-106, 129-146` (`RootView`)
  - `FoLog/Views/TodayView.swift:287-380` (`FocusRoomView`)
  - `FoLog/Services/FocusCoordinator.swift:131, 165`
- **具体的な改善内容**:
  1. `FocusRoomView` 内にも `focus.errorMessage` の `.alert("お知らせ", ...)` を配置（または `RootView` 側では `focus.active == nil` の時だけ `.alert` を出し、`FocusRoomView` 側で `focus.active != nil` 中のエラーを受け持つことで提示競合を防ぐ）。
  2. `FocusRoomView`（`TodayView.swift` 内、タイマーカード付近）に、録画休止/目標到達/AI準備中などユーザーが判断・安心できる状態（`focus.aiStatus` のうち異常・待機・目標到達・完了等の必要情報、および `docs/product/focus-score.md` 記載の「直近のAI処理秒数」/`isAnalyzing` の控えめな表示）を追加する。ただし `AGENTS.md` に従い技術的内部語や煽り文句は出さない（例：「発熱のためカメラ休止中」「目標時間に到達」など自然な短文＋直近処理時間）。
  3. 目標到達時（`FocusCoordinator.swift:164-166`）に `FocusRoomView` で `.sensoryFeedback(.success, trigger: ...)` と明示的な達成バナー（「目標時間に到達」）を表示する。
  4. `FoLogApp.swift:71, 105-106`: `scheduleService.onOpen` / `onOpenFocus` を `await focus.attach(context)` の**前**（`.task` 先頭、または `onAppear`）に登録し、コールドスタート時の通知タップ取りこぼしを防ぐ。
  5. `RootView` に「どのシートが開いているか」を把握する仕組み、または `handleSystemRequest()` 前に既存シートと衝突しないハンドリング（閉じて開くか適切な案内）を整備する。
- **変更禁止事項**:
  - `FocusCoordinator` のバックグラウンド停止や自動再開禁止ルールを変えない。
  - `AGENTS.md` に反する開発者向けデバッグ表記を通常UIに出さない。
- **依存関係**: `CODEX-06` 完了後。
- **Acceptance Criteria**:
  - [ ] `FocusRoomView` 表示中に発生した `focus.errorMessage` が確実にアラート表示される。
  - [ ] `ScheduleService.onOpen` が `attach()` 待機前に登録されている。
  - [ ] `FocusRoomView` で発熱休止・目標到達・AI判定状態が視認でき、目標到達時に触覚・視覚フィードバックがある。
- **ビルド・動作確認方法**:
  - `xcodebuild test` ＋ `--ui-test --design-preview --design-focus` および `--intent-prepare` テスト。
- **必要なスクリーンショット**:
  - `FocusRoomView`（状態ピル/目標到達バナー表示時）の Light / Dark 各1枚。
- **ドキュメント更新の必要性**:
  - `UI_UX_AUDIT.md`（`P1-1` 解決済み化）、`docs/product/focus-score.md`（未表示注記の解消反映）、`docs/platform/ios27-siri.md`。

---

### CODEX-09: `ScheduleEditor` 保存失敗時アラートのタイトル・閉じ誤動作修正

- **Task ID**: `CODEX-09`
- **目的**: 対応問題ID **`P1-2`**。`ScheduleEditor` が保存失敗時にも `"予定は保存しました"` というタイトルのアラートを表示し、`"閉じる"` 押下で `dismiss()` してしまい入力内容を失う重大UXバグを修正する。
- **変更対象画面と関連ファイル**:
  - `FoLog/Views/SchedulesView.swift:76, 82-83` (`ScheduleEditor`)
- **具体的な改善内容**:
  1. アラートタイトルを `"保存できませんでした"`（または通知スケジュール失敗時は `"予定は保存しましたが、通知を登録できませんでした"`）に正確に修正する（保存成功時はアラートを出さず `dismiss()` する既存意図に合わせる）。
  2. `context.save()` 失敗時（`:82`）はボタンを `"OK"` のみにし、`dismiss()` せずフォームに留まってやり直せるようにする。
  3. `context.save()` は成功したが `service.update(...)`（通知登録、`:83`）だけ失敗した場合は、予定自体は保存済みである旨を明示し `"閉じる"` で閉じられるようにする（またはタイトルを状況別に `enum ScheduleSaveError` 等で切り分ける）。
- **変更禁止事項**:
  - `FocusSchedule` のデータモデルや `ScheduleService` 通知ID規約を変更しない。
- **依存関係**: なし。
- **Acceptance Criteria**:
  - [ ] `context.save()` 失敗時に「予定は保存しました」と誤表示されず、`"OK"` 後に編集画面が閉じない。
  - [ ] 通知登録のみ失敗した場合、予定が保存されたことと通知失敗の双方が正確に伝わる。
- **ビルド・動作確認方法**:
  - `SchedulesView` / `ScheduleEditor` の保存成功・失敗ユニットテスト／UIテスト確認。
- **必要なスクリーンショット**:
  - `ScheduleEditor` エラーアラート（または保存画面）1枚。
- **ドキュメント更新の必要性**:
  - `UI_UX_AUDIT.md`（`P1-2` 解決済み化）。

---

### CODEX-10: `ClipDetailView` Apple Music共有非表示の理由案内、ローカル音源状態表示、教科ボタン整合

- **Task ID**: `CODEX-10`
- **目的**: 対応問題ID **`P1-3`**。Apple Music 選択時に `"共有"` ボタンが無言で消える混乱、ローカル音声ファイル選択時に設定状態が見えない問題、および教科編集ボタンが `suggestedCaption` を表示している不一致を解消する。
- **変更対象画面と関連ファイル**:
  - `FoLog/Views/ClipViews.swift:276, 296-323` (`ClipDetailView`)
- **具体的な改善内容**:
  1. `appleMusic != nil` のとき（`:319-323`）、`共有` ボタンを無言で消す代わりに、BGMカード内または共有ボタン位置に短い説明（「Apple Musicの曲を選んでいる間は動画ファイルとして共有できません。共有する場合は「外す」で解除できます。」等の簡潔・自然な日本語）を表示する（※既存の `FoLogUITests/AppleMusicUITests.swift:47` は `XCTAssertFalse(app.buttons["shareClip"].exists)` を検証しているため、`shareClip` ボタン自体は非表示のまま説明ラベルを表示する方式を採れば `AppleMusicUITests.swift:47` を壊さず維持できる；無効化した `shareClip` ボタンを置く場合は同UIテストの更新が必須）。
  2. ローカル音声ファイル選択時（`music != nil` かつ `appleMusic == nil`）に、BGMカード内に選択中ファイル名（例：`URL(fileURLWithPath: music).lastPathComponent` または `"選択した音源ファイル"`）を表示する。
  3. 教科変更ボタン（`:276`）のラベルを `sessions.first?.suggestedCaption` ではなく、実際の教科名（例：`sessions.first?.clipSubject == .unknown ? "教科を選ぶ" : sessions.first?.clipSubject.label ?? "教科"`）へ修正する。
- **変更禁止事項**:
  - Apple Music の音声を MP4 へ書き出す実装は絶対に追加しない（権利・App Review規約上禁止）。
  - **UIテスト影響への注意**:
    - `FoLogUITests/AppleMusicUITests.swift:47` (`XCTAssertFalse(app.buttons["shareClip"].exists)`)：無効状態の `shareClip` ボタンを描画する場合は同テストの更新が必要（説明ラベルのみなら緑のまま）。
    - `FoLogUITests/ClipUITests.swift:40` (`XCTAssertTrue(app.buttons["数学タイム ✏️"].waitForExistence(timeout: 5))`)：`editingSubject` の表示ラベルを `suggestedCaption`（`"数学タイム ✏️"`）から変更すると本アサーションが失敗するため、`ClipUITests.swift:40` の期待文字列（または `editClipSubject` ベース検証）を同時に更新すること。
- **依存関係**: `CODEX-07` 完了後（`ClipDetailView` の `caption` 周りと干渉しないため）。
- **Acceptance Criteria**:
  - [ ] Apple Music 選択時、なぜファイル共有できないかがユーザーに簡潔に伝わり、解除方法（`"外す"`）が分かる。
  - [ ] ローカル音源選択時、BGMカードに音源が設定済みであることが表示される。
  - [ ] 教科変更ボタンのラベルが「教科」または現在の教科名になっている。
- **ビルド・動作確認方法**:
  - `AppleMusicUITests` / `ClipUITests` 実行＋UI目視確認。
- **必要なスクリーンショット**:
  - `ClipDetailView`（Apple Music 選択時 / ローカル音源選択時）各1枚。
- **ドキュメント更新の必要性**:
  - `UI_UX_AUDIT.md`（`P1-3` 解決済み化）。

---

### CODEX-11: 44×44pt 未満テキストボタン・リンク9箇所のタップ領域拡大

- **Task ID**: `CODEX-11`
- **目的**: 対応問題ID **`P1-4`**。Apple HIG 最小タップ領域（44×44pt）を下回る9箇所の操作要素をすべて 44pt 以上に拡大する。
- **変更対象画面と関連ファイル**:
  - `FoLog/Views/ClipViews.swift:103` (`曲をスキップ`)
  - `FoLog/Views/ClipViews.swift:276` (`editingSubject` ボタン)
  - `FoLog/Views/ClipViews.swift:300, 303` (`外す`, `曲を選ぶ` / `変更`)
  - `FoLog/Views/ClipViews.swift:327` (`もう一度`)
  - `FoLog/Views/ClipViews.swift:333` (`判定を直す` `NavigationLink`)
  - `FoLog/Views/AppleMusicPickerView.swift:112` (`Link("Apple Music")`)
  - `FoLog/Views/AppleMusicPickerView.swift:137` (`Button("曲を聴く")`)
  - `FoLog/Views/RecordsView.swift:220` (`Button("共有を取り消す")`)
- **具体的な改善内容**:
  - 上記9箇所すべてに `.frame(minWidth: 44, minHeight: 44)` と適切な `.contentShape(.rect)`（または横並び配置に合わせて `.padding(.horizontal, 8).frame(minHeight: 44).contentShape(.rect)`）を付与し、見た目のレイアウトを大きく崩さずにタップ判定 44×44pt 以上を保証する。
- **変更禁止事項**:
  - 既存の `.accessibilityIdentifier(...)` を削除・変更しない。
- **依存関係**: `CODEX-10` 完了後。
- **Acceptance Criteria**:
  - [ ] 上記9箇所すべての実効ヒットターゲット高さ・幅が 44pt 以上になっている。
- **ビルド・動作確認方法**:
  - `ClipUITests` / `AppleMusicUITests` / `FoLogUITests` 実行＋Xcode View Hierarchy / Accessibility Inspector（または Simulator）でフレームサイズ確認。
- **必要なスクリーンショット**:
  - `ClipDetailView` / `MusicExcerptEditor` / `SessionDetailView` の該当ボタン周辺各1枚。
- **ドキュメント更新の必要性**:
  - `UI_UX_AUDIT.md`（`P1-4` 解決済み化）。

---

### CODEX-12: ブロック/報告の確認ダイアログ追加・解除導線検討・`SocialService.errorMessage` 競合解消

- **Task ID**: `CODEX-12`
- **目的**: 対応問題ID **`P1-5`**。誤タップで即実行される「ブロック」「問題を報告」に確認ダイアログを追加し、ブロック解除UIの検討・整備と、単一グローバル `social.errorMessage` によるアラート競合・成功文言混用を解消する。
- **変更対象画面と関連ファイル**:
  - `FoLog/Views/FriendsView.swift:46, 88-89`
  - `FoLog/Views/GroupViews.swift:190-268, 222-223`
  - `FoLog/Services/SocialService.swift:63, 334-342`
- **具体的な改善内容**:
  1. `FriendsView` および `GroupDetailView` の「ブロック」「問題を報告」押下時、即 RPC を呼ばず `.confirmationDialog`（ブロック時は `"双方の共有が見えなくなり、友だちから外れます"` 等の結果説明付き）を挟んでから実行する。
  2. `SocialService.report(_:)`（`:340`）が報告完了メッセージ `"報告を送信しました。"` を `errorMessage` に代入しているのを分離し、`noticeMessage`（またはメソッドの戻り値 `Result` / `Bool`）として扱い、画面側で適切なタイトル（`"報告について"`）で表示する。
  3. 画面間で競合する単一 `social.errorMessage` を整理：各重要アクション（招待受諾、グループ操作、プロフィール保存、アカウント削除、ブロック/報告）が自前の `@State` エラーまたは明示的な戻り値を受け取る構造にし、`FriendsView` と `SettingsView` のアラート同時発火をなくす。また `GroupDetailView` でも `block`/`report`/`like` 失敗が必ずアラートまたはインライン表示で伝わるようにする。
  4. **ブロック解除導線について**: `supabase/migrations/` にブロック一覧取得・解除 RPC が存在するか確認し、未実装なら「ブロック確認ダイアログに元に戻す手段の制限を明記する」か、バックエンド作業別タスクとして記録する（勝手にDBマイグレーションを本番適用しない）。
- **変更禁止事項**:
  - 本番 Supabase への勝手なマイグレーション適用禁止。
- **依存関係**: `CODEX-03` 完了後。
- **Acceptance Criteria**:
  - [ ] 「ブロック」「問題を報告」が1タップで即時実行されず、確認ダイアログが表示される。
  - [ ] `FriendsView` 表示中に `SettingsView` でプロフィール保存エラーが起きても、背後の `FriendsView` とアラートが競合しない。
  - [ ] `GroupDetailView` での操作エラー/報告完了が確実にユーザーへ表示される。
- **ビルド・動作確認方法**:
  - `xcodebuild test` ＋ `--ui-test --design-preview --design-friends` でメニュー〜確認ダイアログ表示を確認。
- **必要なスクリーンショット**:
  - `FriendsView` ブロック確認ダイアログ表示状態 1枚。
- **ドキュメント更新の必要性**:
  - `UI_UX_AUDIT.md`（`P1-5` 解決済み化）、`docs/product/feature-discussion.md`（S07ブロック確認追加反映）。

---

### CODEX-13: `FriendsView` `.task(id:)` 制御、`GroupDetailView` 状態・重複 `refresh()` 除去、BG送信保護

- **Task ID**: `CODEX-13`
- **目的**: 対応問題ID **`P1-6`**。未ログインからログイン直後に自動更新が始まらないバグ、他タブ滞在中の無駄なポーリング、`GroupDetailView` の初回ロード中 `"0人のグループ"` 表示と空状態欠落・二重 `refresh()`、およびバックグラウンド移行時プレゼンス消去のタスク保護欠如を修正する。
- **変更対象画面と関連ファイル**:
  - `FoLog/Views/FriendsView.swift:42`
  - `FoLog/Views/GroupViews.swift:211-267` (`GroupDetailView`)
  - `FoLog/App/FoLogApp.swift:125` (`phase == .background`)
- **具体的な改善内容**:
  1. `FriendsView.swift:42` を `.task(id: social.userID)`（さらにタブ選択状態または `scenePhase == .active` を考慮）に変更し、ログイン直後に自動リフレッシュが開始され、ログアウト・バックグラウンド移行時に停止するようにする。
  2. `GroupDetailView` に初回ロード中状態（`@State private var loading = true`）を追加し、読込完了前は `ProgressView()`、共有ログ空時は `"共有されたログはありません"` の空状態を表示する。
  3. `GroupDetailView.reload()`（`:267`）から二重の `await social.refresh()` を取り除く（必要な場合のみ手動 `.refreshable` 時に呼ぶ）。
  4. `FoLogApp.swift:125` の `phase == .background` 時 `social.presence(focusing: false)` を `UIApplication.shared.beginBackgroundTask` / `endBackgroundTask` で囲み、サスペンド前に完了しやすくする。
- **変更禁止事項**:
  - `SocialService` の 150秒失効仕様やサーバー側レート制限を変更しない。
- **依存関係**: `CODEX-12` 完了後。
- **Acceptance Criteria**:
  - [ ] 未ログイン→ログイン遷移後、`FriendsView` の定期リフレッシュが自動開始される。
  - [ ] `GroupDetailView` で初回読込中に「0人のグループ」が一瞬/継続表示されず、ログ空時の案内が出る。
  - [ ] `GroupDetailView` 表示中に二重ポーリングが走らない。
- **ビルド・動作確認方法**:
  - `xcodebuild test` ＋ `--ui-test --design-preview --design-friends` でグループ詳細の空状態等を確認。
- **必要なスクリーンショット**:
  - `GroupDetailView`（空状態またはメンバー・ログ表示）1枚。
- **ドキュメント更新の必要性**:
  - `UI_UX_AUDIT.md`（`P1-6` 解決済み化）、`docs/product/feature-discussion.md`（S04の注記更新）。

---

### CODEX-14: 全画面 VoiceOver ラベル・値・ヒント不足の補完

- **Task ID**: `CODEX-14`
- **目的**: 対応問題ID **`P1-7`**。全画面横断の VoiceOver 検査で特定されたラベル・値・ヒント欠落を修正し、読み上げ体験を完結させる。
- **変更対象画面と関連ファイル**:
  - `FoLog/Views/GroupViews.swift:216, 224, 238` (アバターボタンヒント、メンバーメニューラベル、リアクション絵文字ラベル)
  - `FoLog/Views/ClipViews.swift:276, 344` (教科変更ヒント、削除メニューラベル)
  - `FoLog/Views/SchedulesView.swift:19, 63` (予定有効トグルの予定名、曜日フルネーム「日曜日」〜「土曜日」)
  - `FoLog/Views/RecordsView.swift:208, 319, 330` (`SessionDetailView` 動画リンクラベル、`FocusReportView` `"—"` 時の「未算出」読み上げ)
  - `FoLog/Views/TodayView.swift:332, 365` (`FocusRoomView` タイマー文脈ラベル、プレビュー切替の現在値)
- **具体的な改善内容**:
  1. `GroupDetailView`: メンバーアバターボタン（`:216`）に `.accessibilityLabel("\(member.display_name)、\(member.currentActivity?.label ?? "活動非公開")")`＋`.accessibilityHint("活動の意味を見る")`、メニュー（`:224`）に `.accessibilityLabel("\(member.display_name)のメニュー")`、リアクション絵文字ボタン（`:238`）に `FriendsView` と同じラベル（`拍手を送る` 等）を追加。
  2. `ClipDetailView`: 削除メニュー（`:344`）に `.accessibilityLabel("動画のメニュー")`、教科変更（`:276`）に `.accessibilityHint("教科を変更する")`。
  3. `SchedulesView`: トグル（`:19`）に `.accessibilityLabel("\(schedule.title)、\(String(format: "%02d:%02d", schedule.hour, schedule.minute))の予定")`、曜日ボタン（`:63`）に `.accessibilityLabel(["", "日曜日", "月曜日", "火曜日", "水曜日", "木曜日", "金曜日", "土曜日"][day])`。
  4. `RecordsView`: `SessionDetailView` 動画サムネイル（`:208`）に `.accessibilityLabel("動画を再生")`、スコア・集中率の `"—"` 表示（`:319, 330`）に `.accessibilityLabel` / `.accessibilityValue("算出なし")` を設定。
  5. `TodayView`: `FocusRoomView` タイマー（`:332`）に「休憩の残り時間」または「集中経過時間」の `.accessibilityLabel`、プレビューボタン（`:365`）に `.accessibilityValue(showCamera ? "表示中" : "非表示")` を追加。
- **変更禁止事項**:
  - 既存の UIテスト用 `.accessibilityIdentifier(...)` を変更しない。
- **依存関係**: `CODEX-08`, `CODEX-10`, `CODEX-12` 完了後。
- **Acceptance Criteria**:
  - [ ] 上記すべての要素に適切な日本語 VoiceOver ラベル・値・ヒントが設定されている。
  - [ ] UIテストの `accessibilityIdentifier` 検索がすべて引き続き成功する。
- **ビルド・動作確認方法**:
  - `xcodebuild test` ＋ Accessibility Inspector（または Xcode Previews / VoiceOver シミュレータ確認）で読み上げツリー検証。
- **必要なスクリーンショット**:
  - Accessibility Inspector 確認時の代表画面1枚（またはテスト結果ログ）。
- **ドキュメント更新の必要性**:
  - `UI_UX_AUDIT.md`（`P1-7` 解決済み化）。

---

### CODEX-15: オンボーディング・ホーム・設定・集中・振り返りのフロー＆ガード整合

- **Task ID**: `CODEX-15`
- **目的**: 対応問題ID **`P1-8`**。オンボーディングのボタン重複、カメラOFF時の「撮る」文言＆AI必須ガード矛盾、開始ローディング表示欠如、`SessionSetupView` Pickerラベル非表示、`FocusRoomView` 無効「休憩」見た目＆カメラ不可時プレビュー切替露出、`ReflectionView` スワイプ閉じ・動画なし時主CTA・ツールバー重複をまとめて整合させる。
- **変更対象画面と関連ファイル**:
  - `FoLog/Views/WelcomeView.swift:114, 126-133`
  - `FoLog/Views/TodayView.swift:60, 62, 134-144, 257-259, 265, 322-327, 349-350, 365` (`TodayView`, `SessionSetupView`, `FocusRoomView`)
  - `FoLog/Views/FocusGuardSetupView.swift:49`
  - `FoLog/Services/FocusCoordinator.swift:96, 138`
  - `FoLog/Design/FocusDesign.swift:139-151` (`TactileSelection`)
  - `FoLog/Views/RecordsView.swift:47, 51-63` (`ReflectionView`)
- **具体的な改善内容**:
  1. **カメラOFF時の「AI必須」矛盾解消**: `RecordingPreferencesView`（`FocusGuardSetupView.swift:49`）の `"動画を残す"` トグル下に短い説明（「オフにすると動画の撮影とAI自動分類を休み、時間だけを記録します」）を追加。`TodayView.swift:60` / `TodayView.swift:265`（`SessionSetupView`）/ `FocusCoordinator.swift:96` の AI必須チェックを `if cameraEnabled && !installer.readyForFocus`（または `start(...)` 内の `if cameraEnabled` ガード）へ改め、カメラOFF時は AI未インストールでもそのまま開始できるようにする（これにより `FocusCoordinator.swift:138` の分岐も一貫する）。
  2. **ホームCTA文言＆開始中インジケータ**: `TodayView.swift:62` で `cameraEnabled` が `false` のときは `"始める · \(minutes)分"` + `"timer"`（`true` 時は `"撮る · \(minutes)分"` + `"video.fill"`）とし、`starting == true` 中は `ProgressView()` または `"準備中…"` を表示する。
  3. **オンボーディング重複解消**: `WelcomeView.swift:126-133` で、Step 1（AI自動分類）はインストール完了時は `"次へ"` のみ／未完了時は `"あとで準備する"`（1ボタン、またはDL中・完了と整合したラベル）にし、Step 2（プロフィール）は `"はじめる"` に整理して同一遷移ボタンが2つ並ぶ違和感をなくす。
  4. **`SessionSetupView` Picker ラベル表示**: `TodayView.swift:257-259` を `HStack` + `Text("教科・作業")` + `Spacer()` + `Picker` 構成にし、`NotificationPreferencesView` と同様に見出しが隠れないようにする。
  5. **`FocusRoomView` 状態整合**: `TactileSelection`（`FocusDesign.swift:139-151`）に `@Environment(\.isEnabled)` を追加し、`!enabled` 時に `opacity(0.45)` にして無効な `"休憩"` ボタン（`TodayView.swift:349-350`）を明確に識別できるようにする。また `TodayView.swift:365` のプレビュー切替ボタンは `focus.cameraReady`（または撮影有効時）のみ表示し、カメラ拒否時メッセージ（`:322-324`）には「設定を開く」ボタンを追加する。
  6. **`ReflectionView` 改善**: `ReflectionView`（`RecordsView.swift:63`）に `.interactiveDismissDisabled(step == 0 && rating != nil)`（またはシート全体保護＋明示的な「評価せずに進む」/「完了」）を検討。`step == 1`（`:47`）で動画がないセッション（`session.videoURL == nil && session.clipState == nil`）の主CTAを `"完了"` にし、Step 2 で `ClipDetailView` 埋め込み時は重複ツールバー/ナビゲーションが衝突しないよう `ClipDetailView(..., embeddedInReflection: true)` 等で制御する。
- **変更禁止事項**:
  - **単体テスト影響（`FoLogTests/FoLogTests.swift:32-42`）**: `testMissingAIBlocksSessionBeforeCreatingRecord` は `FocusCoordinator(modelIsReady: { false })` に対し `await focus.start(minutes: 25, cameraEnabled: false)` を呼んで `XCTAssertNil(focus.active)` を検証している。カメラOFF時に AI チェックをバイパスする仕様へ変えると本テストが失敗するため、仕様変更と同時に同テストを「`cameraEnabled: true` 時はブロック、`cameraEnabled: false` 時は開始可」を検証する形へ必ず更新すること。
  - `FoLogUITests` 内の `onboardingNext` / `onboardingSkip` / `startFocus` / `editReflectionClip` 等の `accessibilityIdentifier` テストが落ちる場合、新フローに合わせてUIテストも整合させること（ただし無断でテストを削除しない）。
- **依存関係**: `CODEX-08` 完了後。
- **Acceptance Criteria**:
  - [ ] 「動画を残す」オフ時、ホームボタンがタイマー開始表現になり、AI未インストールでもタイマー記録を開始できる。
  - [ ] `FocusRoomView` で休憩中の `"休憩"` ボタンが視覚的に無効（半透明）になり、カメラ不使用時はプレビュー切替ボタンが出ない。
  - [ ] `ReflectionView` で動画なしセッション時に「動画を編集」が表示されない。
- **ビルド・動作確認方法**:
  - `xcodebuild test` ＋ `--ui-test --design-preview`（各モード）でのフロー遷移確認。
- **必要なスクリーンショット**:
  - ホーム（動画OFF時）、`SessionSetupView`、`FocusRoomView`（休憩中）、`ReflectionView`（動画なし時）各1枚。
- **ドキュメント更新の必要性**:
  - `UI_UX_AUDIT.md`（`P1-8` 解決済み化）、`README.md`・`docs/product/feature-discussion.md`（カメラオフ時挙動の同期）。

---

### CODEX-16: Dark Mode 青系視認性、Widget色文言、`ClipPlayerSurface` 横幅、曜日ピル、`docsフォルダー` 露出修正

- **Task ID**: `CODEX-16`
- **目的**: 対応問題ID **`P1-9`**。Dark Mode での固定青アイコン視認性低下、`FoLogFocusWidget` の旧ピーチ色＆「勉強」固定、ワイド画面での `ClipPlayerSurface` 縦溢れ、`ScheduleEditor` 曜日ピル埋没、`SocialDialogFrame` スクロール不可、`TodayView` 下部隙間・2列未対応、CTA階層統一、`SettingsView` プロフィール表示・`LicenseView` `"docsフォルダー"` 露出を修正する。
- **変更対象画面と関連ファイル**:
  - `FoLog/Views/RecordsView.swift:305, 307, 348` & `FoLog/Views/WelcomeView.swift:205` (背景上の青アイコンに `Palette.interactive` 使用)
  - `FoLogWidgets/FoLogFocusWidget.swift:39, 65, 108` & `FoLog/LiveActivity/FocusActivityAttributes.swift:18` & `FoLog/Services/FocusReminderService.swift:79`
  - `FoLog/Views/ClipViews.swift:74, 336` (`ClipPlayerSurface` 高さ上限)
  - `FoLog/Views/SchedulesView.swift:56-69` (`ScheduleEditor` 曜日ピル境界線/背景)
  - `FoLog/Views/InviteViews.swift:23-54` (`SocialDialogFrame`)
  - `FoLog/Views/TodayView.swift:34-69` (`TodayView` 下部 `safeAreaInset` 背景・`AdaptiveColumns` 適用検討)
  - `FoLog/Design/FocusDesign.swift:78-137` (`KeyButton` / `PrimaryButton` 使い分け整理)
  - `FoLog/Views/SettingsView.swift:30, 339` (`ProfileAvatar` 表示、`LicenseView` フォールバック文言)
- **具体的な改善内容**:
  1. **`SettingsView.swift:339` (`AGENTS.md` 違反修正)**: `"ライセンスはプロジェクトのdocsフォルダーにも同梱しています。"` を `"ライセンス情報を読み込めませんでした。"` 等のユーザー向け日本語へ修正する。
  2. **`SettingsView.swift:30`**: プロフィール行アイコンを `person.crop.circle` から保存済み名前・色を使った `ProfileAvatar`（未設定時は名前初期値「自分」等）へ変更する。
  3. **Dark Mode 青文字/アイコン**: 白・黒背景上に直接乗るアイコン・テキスト（`WelcomeView.swift:205` 等、`CODEX-01` 後の `FocusReportView`）に Light/Dark 適応の `Palette.interactive` を使用する（青カード上の白文字は除く）。
  4. **`FoLogFocusWidget.swift:39, 65, 108` & `FocusActivityAttributes.swift:18`**: `islandAccent` を CLIP POP の `Color(red: 1, green: 0.9, blue: 0.30)`（黄色、黒文字とペア）または適応ブルーへ変更し、`FocusActivityAttributes.swift:18`（`.away` ラベル `"勉強に戻る"`）・`FoLogFocusWidget.swift:39`（Dynamic Island `.accessibilityLabel`）・`:108`（ロック画面ボタン）・`FocusReminderService.swift:79`（`"勉強に戻ろう"`）の `"勉強"` 固定文言を汎用表現（`"記録に戻る"` / `"集中に戻る"` 等）へ改める。
  5. **`ClipPlayerSurface` 縦溢れ防止 (`ClipViews.swift:74`)**: `.frame(maxWidth: .infinity).aspectRatio(0.7, contentMode: .fit)` に `.frame(maxHeight: 520)` 等（または横画面・Regular幅で左右分割 / 高さキャップ）を加え、再生ボタンやシークバーが画面外に押し出されないようにする。
  6. **`ScheduleEditor` 曜日ピル (`SchedulesView.swift:56-69`)**: 未選択ピルに `Palette.background` または `Capsule().stroke(Palette.line)` を付与し `Form` 背景から識別できるようにする。
  7. **`SocialDialogFrame` スクロール対応 (`InviteViews.swift:23-54`)**: 内容領域に `ViewThatFits` または `ScrollView` を組み込み、コンパクト高さや `AX3` でもボタンが切れないようにする。
  8. **`TodayView` 下部インセット背景 (`TodayView.swift:56-68`)**: `.safeAreaInset(edge: .bottom)` 領域に `.background(Palette.background.opacity(0.92))`（または `ultraThinMaterial`）と薄い境界を設定し、背後スクロール文字の透け衝突を防ぐ。また `TodayView` の2列対応（`docs/iphone-duo-ui.md` 整合）は `AdaptiveColumns` を適用するか、意図的に1列維持とするかを `DESIGN_SYSTEM.md` / `REDESIGN_PLAN.md` の方針と揃える（`REDESIGN_PLAN.md` に従う）。
  9. **CTA 階層整理**: `DESIGN_SYSTEM.md` / `REDESIGN_PLAN.md` で定義した役割（最主要開始/保存アクション=`KeyButton` 黄色、画面内決定=`PrimaryButton` 青、補助=`SecondaryButton`）に合わせて主要CTAの揺れを整理する。
- **変更禁止事項**:
  - `FocusDurationPicker`（`2026-11-01-duration-slide`）のドラッグ位置判定やマスク追従アニメーションを壊さない。
- **依存関係**: `CODEX-01`, `CODEX-02`, `CODEX-03` 完了後。
- **Acceptance Criteria**:
  - [ ] `SettingsView.swift:339` から `"docsフォルダー"` 文字列が消滅している。
  - [ ] `FoLogFocusWidget` の色が CLIP POP パレットと一致し、「勉強」固定文言が汎用表現になっている。
  - [ ] Dark Mode・Landscape・AX3 でも `ClipPlayerSurface`、`ScheduleEditor` 曜日ピル、`SocialDialogFrame`、`TodayView` 下部バーが破綻しない。
- **ビルド・動作確認方法**:
  - `xcodebuild ... build`（`FoLogWidgets` ターゲット含む）＋ `--ui-test --design-preview` での Light/Dark/Landscape/AX3 確認。Live Activity 実機表示は「未確認」。
- **必要なスクリーンショット**:
  - `SettingsView`、`ScheduleEditor`、`ClipDetailView`(Landscape/Wide)、`TodayView`（スクロール時下部）各1枚。
- **ドキュメント更新の必要性**:
  - `UI_UX_AUDIT.md`（`P1-9` 解決済み化）、`DOC_IMPLEMENTATION_SYNC.md`（`AGENTS.md` 違反解消反映）、`docs/iphone-duo-ui.md`、`docs/focus-return-support.md`。

---

### CODEX-17: `CameraService.frame()` トークン化／`CIContext` 共有化・リアクションバー UI 統一

- **Task ID**: `CODEX-17`
- **目的**: 対応問題ID **`P1-10`**。`CameraService.frame()` の3秒タイムアウト競合バグおよび毎フレーム `CIContext` 生成コストを解消し、`FriendsView` / `GroupDetailView` のリアクションバー見た目・選択状態・ヘッダーボタン不統一を改善する。
- **変更対象画面と関連ファイル**:
  - `FoLog/Services/CameraService.swift:126-135, 151`
  - `FoLog/Views/FriendsView.swift:54-55, 70-73, 123-131`
  - `FoLog/Views/GroupViews.swift:233-241`
- **具体的な改善内容**:
  1. `CameraService` に共有 `private let ciContext = CIContext(options: [.cacheIntermediates: false])` を保持させ、`:151` の毎回生成を廃止する。
  2. `frame()`（`:126-135`）に `pendingToken: UUID?` を導入し、`asyncAfter(deadline: .now() + 3)` は `self.pendingToken == token` のときだけタイムアウト `nil` を返すようにして直前のタイマーによる誤タイムアウトを防ぐ。
  3. `FriendsView.reactions(_:)` と `GroupDetailView` のリアクションバーを共通コンポーネント化し、`heart` も絵文字ボタンと同じカプセル面または統一の並びにする（また自分が送信したリアクションが視覚的に分かる状態保持を検討）。`作る` と `友だち追加` ボタンの視覚バランスも揃える。
- **変更禁止事項**:
  - `CameraService` の RGB 出力サイズ（768×768）やメモリ解放（`rgba` ゼロクリア）処理を削らない。
- **依存関係**: `CODEX-12` 完了後。
- **Acceptance Criteria**:
  - [ ] `CameraService.frame()` の古いタイムアウトクロージャが新しいフレーム待機をキャンセルしない（単体テストまたは状態ロジックで確認可能）。
  - [ ] `FriendsView` と `GroupDetailView` のリアクションバーが共通部品で統一表示されている。
- **ビルド・動作確認方法**:
  - `xcodebuild test` ＋ `--ui-test --design-preview --design-friends`。`CameraService` 実機カメラフレーム取得は「未確認（実機確認要）」。
- **必要なスクリーンショット**:
  - `FriendsView` 共有ログカード（リアクションバー）1枚。
- **ドキュメント更新の必要性**:
  - `UI_UX_AUDIT.md`（`P1-10` 解決済み化）、`DESIGN_SYSTEM.md`。

---

### CODEX-18: `FocusDesign.swift` の余白・角丸トークン化と `Palette.coral` リネーム

- **Task ID**: `CODEX-18`
- **目的**: 対応問題ID **`P2-1`**。全画面に散在する外側余白（18〜28pt）と角丸（5〜36pt の14種）を `FocusDesign.swift` に集中定義し、中身が青色なのに名前が `coral` のまま残っている `Palette.coral` を `DESIGN_SYSTEM.md` §7.1 & §8 定義に合わせてリネーム・整理する。
- **変更対象画面と関連ファイル**:
  - `FoLog/Design/FocusDesign.swift:4-24, 160, 164, 210-212` および全 `FoLog/Views/*.swift` の余白・角丸・`Palette.coral` 参照箇所
- **具体的な改善内容**:
  1. `FocusDesign.swift` に `DESIGN_SYSTEM.md` §8 定義の **`enum Space`**（`xs = 8`, `sm = 12`, `md = 16`, `lg = 20`, `xl = 24`）および **`enum Radius`**（`sm = 12`, `md = 18`, `lg = 24`, `xl = 30`, `sheet = 36`）を新設し、各 View のアドホック値を順次置換する。
  2. `Palette.coral` を `DESIGN_SYSTEM.md` §7.1 定義の **`Palette.brandBlue`** へリネーム（および `Palette.onButter` / `Palette.onButterSecondary` が `CODEX-02` で未追加なら併せて定義）する。
- **変更禁止事項**:
  - `FocusDurationPicker` や `TodayFocusProgress` の精密調整済み寸法（`2026-11-01-*`）の視覚バランスを崩す変更をしない。
- **依存関係**: `CODEX-01`, `CODEX-16` 完了後。
- **Acceptance Criteria**:
  - [ ] プロジェクト内に誤解を招く `Palette.coral` が残っていない。
  - [ ] 主要カード・シート・入力欄の余白・角丸が `Space` / `Radius` トークンを参照している。
- **ビルド・動作確認方法**:
  - `xcodebuild test` ＋主要画面 Light/Dark スクリーンショット回帰比較。
- **必要なスクリーンショット**:
  - ホーム / ログ / 友だち / 設定 各1枚。
- **ドキュメント更新の必要性**:
  - `DESIGN_SYSTEM.md`（トークン実実装反映）、`UI_UX_AUDIT.md`（`P2-1` 解決済み化）。

---

### CODEX-19: Dynamic Type スケーリング＆AX折返し不具合一括解消

- **Task ID**: `CODEX-19`
- **目的**: 対応問題ID **`P2-2`**。最大文字サイズ（AX1〜AX5）や大きめ標準文字で発生する文字切れ・横並び衝突・固定フォント非スケーリングを一括で修正する。
- **変更対象画面と関連ファイル**:
  - `FoLog/Views/ClipViews.swift:296-306` (`ClipDetailView` BGMヘッダー)
  - `FoLog/Views/FocusGuardSetupView.swift:12-18` (`NotificationPreferencesView` HStack+Picker)
  - `FoLog/Design/FocusDesign.swift:366, 370` (`FocusDurationPicker` 58pt固定高さ・サイズ上限)
  - `FoLog/Views/RecordsView.swift:96, 279, 320` (`RatingPicker` `.fixedSize()`, `FocusReportView` 非compact `scoreSize` 上限なし＆`compact ? 64 : scoreSize`)
  - `FoLog/Views/SchedulesView.swift:63` (`ScheduleEditor` 曜日ボタン固定 `.system(size: 16)`)
  - `FoLog/Views/TodayView.swift:208, 214` (`TodayFocusProgress` 3桁以上時の数字と「分」の縮小率差)
  - `FoLog/Views/WelcomeView.swift:228` (`"FoLog"` ヘッダー固定 `.system(size: 24)`)
- **具体的な改善内容**:
  1. `ClipDetailView` BGMヘッダー（`:296`）と `NotificationPreferencesView`（`:12`）を `ViewThatFits` または `typeSize.isAccessibilitySize` 時に縦積み（`VStack`）へ切り替える。
  2. `FocusDurationPicker`（`FocusDesign.swift:366`）の高さ・ラベル折返しを AX サイズでも文字が欠けないよう調整する（必要時は `.frame(minHeight: 58)`＋文字サイズ追従）。
  3. `RecordsView.swift:279, 320` の `FocusReportView` は、非 compact 時 `@ScaledMetric scoreSize` にも最大値上限を設け、compact 時固定 `64` も上限付き `@ScaledMetric` ベースに揃える。`RatingPicker`（`:96`）の `.fixedSize()` を外して `ViewThatFits` が安全に縦配置へフォールバックできるようにする。
  4. `SchedulesView.swift:63` の曜日文字を `.font(.headline)` 等の Dynamic Type 対応フォントにし、`WelcomeView.swift:228` の `"FoLog"` ヘッダーも `@ScaledMetric`（`motionButton` と重ならない適切な最大サイズ＋`.minimumScaleFactor` 付き）へ置換する。
  5. `TodayFocusProgress`（`TodayView.swift:208, 214`）の 100分以上表示時に数字タイルと `"分"` の縮小バランスが崩れないよう `minimumScaleFactor` / ベースサイズを揃える。
- **変更禁止事項**:
  - `FocusDurationPicker` の 15/25/50分スナップロジックを変更しない。
- **依存関係**: `CODEX-11`, `CODEX-16` 完了後。
- **Acceptance Criteria**:
  - [ ] `-UIPreferredContentSizeCategoryName UICTContentSizeCategoryAccessibilityXXXL` 起動で全対象画面の文字が見切れ・重なりなく読める。
  - [ ] 100分以上の `TodayFocusProgress` で数字と「分」の高さ関係が自然。
  - [ ] `WelcomeView` ヘッダーと `FocusReportView` スコアが AX1〜AX5 でも見切れや画面幅超過を起こさない。
- **ビルド・動作確認方法**:
  - AX3 起動での UIテスト＆全対象画面スクリーンショット目視確認。
- **必要なスクリーンショット**:
  - AX3 環境下のホーム（100分超）、`ClipDetailView`、`NotificationPreferencesView`、`ReflectionView`、`ScheduleEditor`、`WelcomeView` 各1枚。
- **ドキュメント更新の必要性**:
  - `UI_UX_AUDIT.md`（`P2-2` 解決済み化）。

---

### CODEX-20: `SettingsGoalEditor` 外部値追従と未保存変更破棄の確認

- **Task ID**: `CODEX-20`
- **目的**: 対応問題ID **`P2-3`**。`SettingsGoalEditor` が `init` で初期値キャプチャするため表示中の外部更新に追従しない問題と、編集後に「完了」を押さず閉じた際（`×` ボタンやスワイプ）に無言破棄される点を改善する。
- **変更対象画面と関連ファイル**:
  - `FoLog/Views/SettingsView.swift:24, 41, 125-219` (`SettingsView`, `SettingsGoalEditor`)
  - 参照のみ: `FoLog/Design/FocusDesign.swift:170-177` (`SheetCloseButton`)
  - テスト更新: `FoLogUITests/FoLogUITests.swift:506-511`
- **具体的な改善内容**:
  1. `SettingsGoalEditor` に `.onChange(of: dailyGoal)` / `.onChange(of: weeklyGoal)` を追加して外部更新とドラフト値を同期する。
  2. `SettingsGoalEditor` は `SettingsView` の `ScrollView` 内に**インライン埋め込み**（`SettingsView.swift:41`）されており独立シートではないため、`hasUnsavedGoalChanges`（`dailyDraft != dailyGoal || weeklyDraft != weeklyGoal`）の判定を **`SettingsView` 側へ引き上げる**（または `@Binding var hasUnsavedGoalChanges: Bool` で受け取る）。
  3. `SettingsView` のシートルートに `.interactiveDismissDisabled(hasUnsavedGoalChanges)` を設定してスワイプ閉じを抑制し、さらに `SettingsView.swift:24` の `SheetCloseButton()`（`FocusDesign.swift:173` は直接 `dismiss()` を呼ぶため）を `hasUnsavedGoalChanges == true` 時は破棄確認ダイアログ（「変更を保存せずに閉じる」／「編集を続ける」）を出すボタン動作でラップ/置換する。
- **変更禁止事項**:
  - `2026-11-01-settings` で整えたウィールピッカーと10分/30分刻み・プリセット仕様を変更しない。
  - **UIテスト競合への注意**: `FoLogUITests/FoLogUITests.swift:506-511`（`// Closing without confirmation discards a draft, without overwriting either saved goal.`）は現在、未保存のまま `app.buttons["閉じる"].tap()` で即閉じられる前提でテストしている。破棄確認ダイアログを追加する際は、同 UI テストを新フロー（確認ダイアログ上の破棄ボタン押下）へ同期更新すること。
- **依存関係**: なし。
- **Acceptance Criteria**:
  - [ ] 目標変更後に「完了」を押さず `×` ボタンまたは下スワイプで閉じようとすると破棄確認が出る（未変更時は即閉じられる）。
  - [ ] 更新後の `FoLogUITests`（目標設定テスト含む）がパスする。
- **ビルド・動作確認方法**:
  - `FoLogUITests`（`SettingsView` 目標編集テスト）実行および手動操作確認。
- **必要なスクリーンショット**:
  - 破棄確認ダイアログ表示状態 1枚。
- **ドキュメント更新の必要性**:
  - `UI_UX_AUDIT.md`（`P2-3` 解決済み化）。

---

### CODEX-21: 重複見出し整理・設定サブ画面の `.readableContent()` 統一・スキップボタン整備

- **Task ID**: `CODEX-21`
- **目的**: 対応問題ID **`P2-4`**。`navigationTitle` と本文先頭 `.largeTitle` の二重見出し、`ProfileEditorView`・`AccountDeletionView`・`LicenseView` で欠落している `.readableContent()`、および `MusicExcerptEditor` のスキップボタン不統一を整理する。
- **変更対象画面と関連ファイル**:
  - `FoLog/Views/InviteViews.swift:172, 185` (`QRScannerSheet` 二重 `"QRを読み取る"`)
  - `FoLog/Views/SettingsView.swift:238, 256, 278, 305, 320, 331, 338` (`PrivacyDetailsView`, `ProfileEditorView`, `AccountDeletionView`, `LicenseView`)
  - `FoLog/Views/AIModelView.swift:9, 38, 47` (`AIModelView`, `AIInstallRequiredView`)
  - `FoLog/Views/AppleMusicPickerView.swift:134` (`MusicExcerptEditor` スキップボタン)
- **具体的な改善内容**:
  1. `QRScannerSheet` の重複見出し（`:172` または `:185`）、`PrivacyDetailsView` / `AIModelView` の二重タイトル（`navigationTitle` + 本文 `largeTitle`）を 1箇所へ整理する（iOS標準の `.navigationTitle` + `.navigationBarTitleDisplayMode(.large)` またはインライン＋本文見出しのどちらかに統一し、`AIInstallRequiredView` 埋め込み時とも整合させる）。
  2. `ProfileEditorView`（`:305`）、`AccountDeletionView`（`:331`）、`LicenseView`（`:338`）に `.readableContent()` を追加し、Wide/iPad 幅でも行長が640pt以内に収まるようにする。
  3. `MusicExcerptEditor`（`AppleMusicPickerView.swift:134`）のスキップボタンを、隣の再生ボタン（`SecondaryButton()`）と高さ・面が揃う `SecondaryButton`（または統一された固定幅カプセルボタン）へ整える。
- **変更禁止事項**:
  - `PrivacyDetailsView` の11セクションの法的/プライバシー説明文言を削らない。
- **依存関係**: `CODEX-16` 完了後。
- **Acceptance Criteria**:
  - [ ] 同一見出しが画面上部に二重表示されない。
  - [ ] 設定内の全サブ画面に `.readableContent()` が適用されている。
  - [ ] `MusicExcerptEditor` の再生ボタンとスキップボタンの高さ・面が揃っている。
- **ビルド・動作確認方法**:
  - Regular 幅 Simulator で設定各サブ画面および `MusicExcerptEditor` を確認。
- **必要なスクリーンショット**:
  - `QRScannerSheet` / `AIModelView` / `ProfileEditorView` / `MusicExcerptEditor` 各1枚。
- **ドキュメント更新の必要性**:
  - `UI_UX_AUDIT.md`（`P2-4` 解決済み化）。

---

### CODEX-22: `ProfileEditorView` サーバー初期同期 & 未ログイン時 `SessionDetailView` 共有案内

- **Task ID**: `CODEX-22`
- **目的**: 対応問題ID **`P2-5`**。再インストールや別端末ログイン時に自分のプロフィール名・色がサーバーから復元されない問題と、未ログイン時の `SessionDetailView`（`RecordsView.swift:216`）で共有カードごと消えて共有導線が分からなくなる問題を解消する。
- **変更対象画面と関連ファイル**:
  - `FoLog/Views/SettingsView.swift:266-310` (`ProfileEditorView`)
  - `FoLog/Services/SocialService.swift:111, 149, 220-224` (`profiles` 取得メソッド追加)
  - `FoLog/Views/RecordsView.swift:216` (`SessionDetailView` 未ログイン時共有案内)
- **具体的な改善内容**:
  1. `SocialService` に自分のプロフィール取得（Supabase `/rest/v1/profiles?id=eq.\(userID)&select=display_name,avatar`）を追加し、サインイン完了時および `ProfileEditorView.onAppear` でローカル `UserDefaults` が未設定または初期値の場合にサーバー値を反映する。
  2. `SessionDetailView`（`RecordsView.swift:216`）で `social.available && social.userID == nil` のとき、共有操作ボタンの代わりに控えめな案内カード（「友だちタブでログインすると、この記録を友だちやグループに共有できます」）を表示する（`social.available == false` 時は非表示のまま維持）。
- **変更禁止事項**:
  - `SocialService` の RLS やテーブルスキーマ変更が必要な場合は勝手に行わない（既存の `profiles` 読み取り権限で可能か先に確認）。
  - 動画の保存だけで自動共有せず、共有前の説明表現（時間・教科のみ共有）を維持する。
- **依存関係**: `CODEX-13` 完了後。
- **Acceptance Criteria**:
  - [ ] 自分の `profiles` 取得メソッドが単体テスト可能な形で実装され、`ProfileEditorView` に反映される。
  - [ ] 未ログイン状態の `SessionDetailView` で `social.available == true` なら共有案内が表示される。
- **ビルド・動作確認方法**:
  - `xcodebuild test`（モックURLProtocol等でのプロフィール同期テスト）＋未ログイン状態の `SessionDetailView` プレビュー確認。実サーバー同期は「未確認（実機・実通信要）」。
- **必要なスクリーンショット**:
  - 未ログイン状態の `SessionDetailView`（共有案内カード表示）1枚。
- **ドキュメント更新の必要性**:
  - `UI_UX_AUDIT.md`（`P2-5` 解決済み化）、`APP_INVENTORY.md`。

---

### CODEX-23: デッドコード・未使用 `manifest.json`・旧 `SunMark` アセット整理

- **Task ID**: `CODEX-23`
- **目的**: 対応問題ID **`P2-6`**。到達不能な `WelcomeTimerDemo`/`WelcomeRecordDemo`、未使用の旧3B `manifest.json`、到達不能分岐 `FocusCoordinator.swift:138`、未接続 `SocialService.deleteAccount(authorization:context:)`、および旧 Close Circle 太陽マーク `SunMark` 参照を整理・置換する。
- **変更対象画面と関連ファイル**:
  - `FoLog/Views/WelcomeView.swift:367-480` (`WelcomeTimerDemo`, `WelcomeRecordDemo`), `:375, 491` (`WelcomeFriendsDemo` の `SunMark`)
  - `FoLog/Design/FocusDesign.swift:185, 220` (`FocusEmblem`, `EmptyCard` の `SunMark`)
  - `FoLog/Views/FriendsView.swift:31` (`FocusEmblem` の `SunMark` 表示)
  - `FoLog/Resources/Assets.xcassets/SunMark.imageset/`
  - `FoLog/Resources/Models/manifest.json`（参照元スクリプト: `scripts/verify_models.py:3`, `scripts/fetch_models.py:47`）
  - `FoLog/Services/FocusCoordinator.swift:138`
  - `FoLog/Services/SocialService.swift:364-371` (`deleteAccount(authorization:context:)`)
- **具体的な改善内容**:
  1. 到達不能な `WelcomeTimerDemo`・`WelcomeRecordDemo`（`WelcomeView.swift:367-480`）を削除する（削除前に `FoLogUITests` での文言参照有無を grep 確認）。
  2. `FocusEmblem`（`FocusDesign.swift:185`、`EmptyCard` `:220`、`FriendsView.swift:31`）および `WelcomeFriendsDemo`（`WelcomeView.swift:491`）に残る旧 `SunMark` 参照を、現行 CLIP POP に合う `BrandIcon` またはモダンな SF Symbol 表現へ置き換え、未参照となった `SunMark.imageset` を整理する。
  3. `FocusCoordinator.swift:138` の到達不能分岐は `CODEX-15`（`P1-8`）のカメラオフ時挙動と整合させて不要文言を整理する。
  4. `SocialService.deleteAccount(authorization:context:)`（`:364-371`）は `docs/web-auth.md` のリリース時 Apple 移行計画と紐づくため、維持する場合は意図コメントを保ち、不要判断が出た場合のみ削除する。
  5. `FoLog/Resources/Models/manifest.json` は **`scripts/verify_models.py:3`** および **`scripts/fetch_models.py:47`** が直接読み書きしているため、これらスクリプトの更新・廃止方針をユーザー/設計と確認した上で更新または削除する。
- **変更禁止事項**:
  - `scripts/verify_models.py:3`・`scripts/fetch_models.py:47` の動作を壊す形で `manifest.json` だけを単独削除しない。
  - `FoLogTests` / `FoLogUITests` が壊れる削除をしない。
- **依存関係**: `CODEX-04`, `CODEX-15` 完了後。
- **Acceptance Criteria**:
  - [ ] `WelcomeView.swift` に未参照 View が残っていない。
  - [ ] `FocusEmblem` / `EmptyCard` / `FriendsView` / `WelcomeFriendsDemo` から旧 `SunMark` が現行 CLIP POP 表現へ置き換わっている。
  - [ ] `manifest.json` と `scripts/{verify,fetch}_models.py` の整合が取れている。
- **ビルド・動作確認方法**:
  - `xcodebuild test` ＋全検索 grep で `SunMark` / 削除済みシンボルの未参照確認。
- **必要なスクリーンショット**:
  - `WelcomeView` 3機能タブ、`FriendsView` 未ログイン画面、`EmptyCard` 表示画面 各1枚。
- **ドキュメント更新の必要性**:
  - `APP_INVENTORY.md`, `UI_UX_AUDIT.md`（`P2-6` 解決済み化）, `DESIGN_SYSTEM.md`, `DOC_IMPLEMENTATION_SYNC.md`。

---

### CODEX-24: Web 認証・アイコンスクリプトのブランド統一＆ダウンロード/MusicKit ポーリング最適化

- **Task ID**: `CODEX-24`
- **目的**: 対応問題ID **`P2-7`**。旧赤テーマのまま残る `web/auth/` と旧アイコンを参照する `scripts/render_icon.swift` を現行 CLIP POP ブランドへ統一し、併せて `AIModelInstaller` の進捗 Task 過剰生成と `MusicExcerptEditor` の 250ms ポーリングを最適化する。
- **変更対象画面と関連ファイル**:
  - `web/auth/style.css:1`, `web/auth/brand.png`
  - `scripts/render_icon.swift:10`
  - `FoLog/Services/AIModelInstaller.swift:31-33`
  - `FoLog/Views/AppleMusicPickerView.swift:150-153` (`MusicExcerptEditor`)
- **具体的な改善内容**:
  1. `web/auth/style.css:1` の `--accent: #b8402b` を現行 CLIP POP コバルトブルー `#2645F0`（および必要に応じ Dark 対応カラー）へ、`web/auth/brand.png` を現行 `BrandIcon.png` へ更新する（**注意**: `web/auth/` のデプロイは本番 Vercel 影響があるため、ローカル修正＋`node --test web/tests/*.test.mjs` 通過までに留め、無断デプロイしない）。
  2. `scripts/render_icon.swift:10` の参照先 `docs/design-exploration/2026-10-10/app-icon-final.png` を現行 CLIP POP アイコン生成元へ更新する。
  3. `AIModelInstaller.swift:31-33` の進捗更新を一定間隔（例: 100ms）または変化閾値（例: 1%刻み）でスロットリングし、チャンク毎の無制限 `@MainActor Task` 生成を抑止する。
  4. `MusicExcerptEditor`（`AppleMusicPickerView.swift:150-153`）の 250ms ポーリングを、`ClipMusicPlayer` 側（`ApplicationMusicPlayer.shared.state.objectWillChange` 等）のイベント駆動監視へ移行する。
- **変更禁止事項**:
  - Vercel への無断デプロイ禁止。`web/tests/*.test.mjs` を壊さない。
  - `FoLogUITests/AppleMusicUITests.swift:41, 55-59` の再生・一時停止アサーションを壊さない。
- **依存関係**: `CODEX-04`, `CODEX-18` 完了後。
- **Acceptance Criteria**:
  - [ ] `web/auth/brand.png` と `AppIcon.png` / `BrandIcon.png` のビジュアルが整合し、`node --test web/tests/*.test.mjs` が全件通過する。
  - [ ] `AIModelInstaller` が毎チャンク無制限に `@MainActor Task` を量産しない。
  - [ ] `MusicExcerptEditor` が 250ms タイマーポーリングに依存せず状態更新される。
- **ビルド・動作確認方法**:
  - `xcodebuild test` ＋ `node --test web/tests/*.test.mjs` ＋ローカルブラウザでの `web/auth/index.html` 表示確認。本番 Vercel デプロイ・実 MusicKit 再生は「未確認（実環境/実機確認要）」。
- **必要なスクリーンショット**:
  - ローカルブラウザ表示の `web/auth/index.html` 1枚。
- **ドキュメント更新の必要性**:
  - `UI_UX_AUDIT.md`（`P2-7` 解決済み化）, `docs/web-auth.md`, `DOC_IMPLEMENTATION_SYNC.md`。

---

### CODEX-25: `SecondaryButton` 押下アニメ・`RecordsView` 区切り線統一・`ClipDetailView` 小調整

- **Task ID**: `CODEX-25`
- **目的**: 対応問題ID **`P2-8`**。`PrimaryButton` 等と比べ欠落している `SecondaryButton` の押下スプリングと `accessibilityReduceMotion` 配慮を追加し、`RecordsView` の `clipDays` セクションだけ区切り線が露出している不整合、`ClipDetailView` の教科選択シートに現在値チェックマークがない問題、および `ClipPlayerSurface` の黄色ステッカーに `lineLimit` / 最大幅がない問題を修正する。
- **変更対象画面と関連ファイル**:
  - `FoLog/Design/FocusDesign.swift:90-98` (`SecondaryButton`)
  - `FoLog/Views/RecordsView.swift:125-153` (`clipDays` セクション)
  - `FoLog/Views/ClipViews.swift:66-72` (`ClipPlayerSurface` タイトルステッカー)
  - `FoLog/Views/ClipViews.swift:388-395` (`ClipDetailView` 教科選択シート)
- **具体的な改善内容**:
  1. `SecondaryButton`（`FocusDesign.swift:90-98`）に `@Environment(\.accessibilityReduceMotion)` を追加し、`PrimaryButton` と同等の `.scaleEffect(!reduceMotion && configuration.isPressed ? 0.97 : 1)` および `.animation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.65), value: configuration.isPressed)` を付与する。
  2. `RecordsView.swift:128-137` の `NavigationLink` 行に `.listRowSeparator(.hidden)` を付与（またはカード風スタイルへ統一）し、「これまでのログ」セクションと区切り線ルールを揃える。
  3. `ClipPlayerSurface`（`ClipViews.swift:67`）のタイトルステッカーに `.lineLimit(2)` と `.frame(maxWidth: 240, alignment: .leading)`（またはコンテナ相対幅制限）を設定し、長いメモ入力時でも動画中央を覆い隠さないようにする。
  4. `ClipDetailView` の教科選択シート（`ClipViews.swift:389-394`）で、現在選択中の教科（`sessions.first?.clipSubject` または `plannedSubject`）行の右端に `Image(systemName: "checkmark").foregroundStyle(Palette.interactive)` を表示する。
- **変更禁止事項**:
  - `SecondaryButton` の背景ガラス (`controlSurface(color)`) や文字色仕様を変えない。
  - 教科選択時の `clipCaption = nil` リセット仕様を勝手に変えない（変更する場合は `CODEX-07` の表示仕様と矛盾しない範囲に留める）。
- **依存関係**: `CODEX-05`, `CODEX-07`, `CODEX-10`, `CODEX-18` 完了後。
- **Acceptance Criteria**:
  - [ ] `SecondaryButton` が通常時スプリング縮み・`reduceMotion` 時はフェードのみで反応する。
  - [ ] `RecordsView` の全リスト行で区切り線ルールが統一されている。
  - [ ] 長文メモ（160文字上限付近）を入力しても `ClipPlayerSurface` の再生UIや映像全体がステッカーで覆われない。
  - [ ] 教科選択シートで現在の教科にチェックマークが表示される。
- **ビルド・動作確認方法**:
  - `ClipUITests` ＋長文メモ入力状態の `ClipDetailView`・`RecordsView` 確認・`SecondaryButton` 押下確認。
- **必要なスクリーンショット**:
  - 長文メモ時の `ClipDetailView`、教科選択シート、および `RecordsView` 各1枚。
- **ドキュメント更新の必要性**:
  - `DESIGN_SYSTEM.md`, `UI_UX_AUDIT.md`（`P2-8` 解決済み化）。

---

## 5. 実装後のドキュメント照合・更新手順

コード変更（1タスクまたはフェーズ完了ごと）を実施した後は、**必ず以下の順でドキュメントを照合・更新** し、コードと資料が再び乖離しない状態を保ってください：

1. **実測状態・未確認範囲の区分確認**:
   - Simulator で確認できた項目（ビルド、UIテスト、Light/Dark/AX3 スクリーンショット）と、依然として実機確認待ちの項目（「未確認」：実カメラ、AI推論、MusicKit本番再生、Passkey実通信、Live Activity実機表示）を厳密に区別する。
2. **正本5ファイルの同期**:
   - [APP_INVENTORY.md](APP_INVENTORY.md): 追加・削除した View / Service / デッドコード、行番号、起動引数を更新する。
   - [DESIGN_SYSTEM.md](DESIGN_SYSTEM.md): 昇格したトークン（`Space`, `Radius`, 状態カラー, `Palette.brandBlue`, `Palette.onButter` 等）を「将来提案」から「現状実装」欄へ移動する。
   - [UI_UX_AUDIT.md](UI_UX_AUDIT.md): 完了した `P0-x`/`P1-x`/`P2-x` に完了日・修正コミット/確認結果（Simulator 済み or 実機要確認）を追記する。
   - [REDESIGN_PLAN.md](REDESIGN_PLAN.md): フェーズ進捗と実装時に採用/調整した判断を記録する。
   - [DOC_IMPLEMENTATION_SYNC.md](DOC_IMPLEMENTATION_SYNC.md): 解消した乖離（`SettingsView.swift:339`、`InviteAcceptView` 等）のステータスを更新する。
3. **関連する `docs/`・`design-qa.md`・`README.md` の更新**:
   - 今回修正の影響を受ける個別資料（例：`docs/product/focus-score.md`, `docs/web-auth.md`, `docs/iphone-duo-ui.md`, `docs/focus-return-support.md`）の同期注記を最新化し、`design-qa.md` に検証結果とスクリーンショット保存先を追記する。
4. **最終チェックコマンド**:
   - `git status --short` / `git diff --stat` で意図しないファイル変更や既存の未コミット作業の破壊がないことを確認し、`xcodebuild ... test` がすべて通過することを確認する。

---

## 6. Codex 開始プロンプト（そのままコピーして使用可能）

以下のプロンプトをそのまま Codex（`GPT-6.2 Sol`）へ渡して作業を開始してください：

```text
あなたは FoLog（/Users/okazaki_itaru/Documents/ChatGPT/FoLog）のシニアiOSエンジニアです。
まず最初に以下の正本ドキュメントをすべて読み、作業規約と既存未コミット変更の保護ルールを厳守してください：
1. AGENTS.md
2. CODEX_HANDOFF.md
3. APP_INVENTORY.md
4. DESIGN_SYSTEM.md
5. UI_UX_AUDIT.md
6. REDESIGN_PLAN.md
7. DOC_IMPLEMENTATION_SYNC.md

【絶対厳守ルール】
- ワークツリーに既に存在する未コミット変更15件および未追跡ディレクトリ3件（docs/design-implementation/2026-11-01-*）を絶対に破棄・上書きしないこと（git checkout/restore/reset/clean 禁止）。
- 指示されていない新機能追加、SwiftDataスキーマ破壊、署名/Entitlements勝手変更、AGENTS.md のUI文言ルール違反を行わないこと。
- Simulatorで動作しない実機専用機能（背面カメラ撮影、実MLX/GGUF推論、MusicKit実購読再生、実Supabase Passkey認証、Live Activity実機表示）を「動作確認済み」と報告せず、必ず「未確認」と明記すること。

【進め方】
CODEX_HANDOFF.md のタスク分割に従い、まず最初のタスク **CODEX-01（P0-1: FocusState タイムライン配色衝突と凡例・ラベル整合）** から着手してください。
1タスクごとに：
1. 対象ファイル（CODEX-01 なら FoLog/Views/RecordsView.swift と FoLog/Design/FocusDesign.swift）の該当行を直接読み、現状を確認する。
2. タスクの「具体的な改善内容」と「変更禁止事項」に従って最小限かつ的確なコード修正を行う。
3. xcodebuild でビルド・テストを実行し、可能なら Simulator（--ui-test --design-preview --design-reflection、Light/Dark両モード）でスクリーンショットを取得して視覚確認する（環境制約でSimulator起動できない場合は理由と未確認範囲を明記する）。
4. CODEX_HANDOFF.md 第5章に従い関連ドキュメントのステータスを更新する。
5. CODEX-01 の変更内容・テスト結果・スクリーンショット・未確認事項・次のタスク（CODEX-02）への準備状況を報告し、確認を得てから次のタスクへ進む。
```
