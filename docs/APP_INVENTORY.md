# FoLog アプリ全体インベントリ (`APP_INVENTORY.md`)

**対象リポジトリ**: `/Users/okazaki_itaru/Documents/ChatGPT/FoLog`  
**調査基準日**: 2026-11-18  
**情報優先順位**: (1) 確認済みビルド・実行結果 → (2) 現行 Swift / 設定ソースコード直接確認 → (3) 既存ドキュメント → (4) 推測（記載しない）

> **重要な区別**: 本書は **「現状実装（コード直接確認済み）」** を基準に記述し、**「未確認（環境・実機制約）」** および **「将来提案・未実装」** を明確に分離している。

---

## 1. 検証状況サマリー（ビルド・Simulator・実機）

| 検証カテゴリ | 状態 | 根拠・詳細 |
|---|---|---|
| **ビルド (`xcodebuild`)** | **確認済み (`BUILD SUCCEEDED`)** | `FoLog` / `FoLogWidgets` の Debug iphonesimulator ビルドが `COMPILER_INDEX_STORE_ENABLE=NO ONLY_ACTIVE_ARCH=YES -jobs 2` で成功（`exit 0`、リポジトリ変更なし）。 |
| **ソースコード静査** | **確認済み（全ファイル直接確認）** | `FoLog/App/`, `FoLog/Design/`, `FoLog/Views/`, `FoLog/Services/`, `FoLog/Models/`, `FoLog/LiveActivity/`, `FoLogWidgets/`, `project.yml`, `FoLog.entitlements`, `Assets.xcassets`, `web/auth/style.css` を直接確認。 |
| **Simulator 実画面表示** | **未確認** | 登録済み Simulator デバイスのデータ実体がディスク上に欠損（`NSPOSIXErrorDomain Code=2`）し、ホスト SSD 空き容量が約 1.2〜2.0 GiB に逼迫しているため起動・スクリーンショット取得は未実施。 |
| **実機専用機能・外部連携** | **未確認** | 背面カメラ撮影 (`CameraService.swift:73` で Simulator は `false`)、発熱制御 (`thermalState`)、オンデバイス VLM 推論 (`LFMService.swift:32` で Simulator はエラー返却)、Apple MusicKit 再生・課金判定、Supabase/Vercel Passkey 認証・Sign in with Apple、Live Activity/Dynamic Island、Siri/通知のコールドスタート実挙動、Share Sheet 送信先。 |

---

## 2. アプリ全体構成・ターゲット・技術スタック

### 2.1 ターゲット構成（`project.yml`）
| ターゲット | Bundle ID | 種別 | 対象 OS / 言語 | 主なソース・備考 |
|---|---|---|---|---|
| `FoLog` | `jp.folog.app` | iOS Application | iOS 18.0+ / Swift 5.0 | `FoLog/`（`Resources/Models` 除外）＋ `Native/LFMBridge/LFMNativeEngine.mm`（C++17, `-lc++`, Bridging Header: `Native/LFMBridge/FoLog-Bridging-Header.h`）。`TARGETED_DEVICE_FAMILY: '1'`（iPhone 想定だが Landscape Left/Right 対応・`NavigationSplitView`/`AdaptiveColumns` 実装あり）。 |
| `FoLogWidgets` | `jp.folog.app.widgets` | WidgetKit Extension | iOS 18.0+ / Swift 5.0 | `FoLogWidgets/`, `FoLog/LiveActivity/FocusActivityAttributes.swift`, `FoLog/Models/FocusGuardModels.swift`（`APPLICATION_EXTENSION_API_ONLY: YES`）。Live Activity & Dynamic Island。 |
| `FoLogTests` | `jp.folog.FoLogTests` | Unit Test Bundle | iOS 18.0+ | `FoLogTests/`（5ファイル）。 |
| `FoLogUITests` | `jp.folog.FoLogUITests` | UI Test Bundle | iOS 18.0+ | `FoLogUITests/`（3ファイル）。 |

### 2.2 依存パッケージ・ネイティブ基盤・権限（`project.yml`, `Package.resolved`, `Info.plist`, `FoLog.entitlements`）
- **Swift Package Manager**:
  - `MLXSwiftLM` (`2.31.3`: `MLXVLM`, `MLXLMCommon`)
  - `MLXSwift` (`0.31.3`: `MLX`, `MLXNN`)
- **ローカルバイナリ / Apple SDK**:
  - `Native/LFMRuntime.xcframework`（`embed: false` / llama.cpp + mtmd）
  - `Metal.framework`, `MetalKit.framework`, `Accelerate.framework`
  - SwiftUI, SwiftData, Observation (`@Observable`), AVFoundation, CoreImage, VisionKit (`DataScannerViewController`), MusicKit, ActivityKit, UserNotifications, AuthenticationServices (`ASWebAuthenticationSession`), CryptoKit, Security (Keychain), AppIntents
- **URL Scheme / Live Activity / Entitlements**:
  - URL Scheme: `folog` (`jp.folog.invite`, `project.yml:73-75`)
  - `NSSupportsLiveActivities: true` (`project.yml:68`)
  - Usage Descriptions: `NSCameraUsageDescription`, `NSPhotoLibraryAddUsageDescription`, `NSAppleMusicUsageDescription` (`project.yml:33-35`)
  - **`FoLog/FoLog.entitlements`**: 空の `<dict/>`（App Groups / Associated Domains / `com.apple.developer.applesignin` なし、`FoLog/FoLog.entitlements:1-3`）。
  - `FoLog/Resources/PrivacyInfo.xcprivacy`: UserDefaults (`CA92.1`), SystemBootTime (`35F9.1`), FileTimestamp (`C617.1`), DiskSpace (`E174.1`)、Tracking = `false`。

---

## 3. 画面遷移・ナビゲーション構造図（現状実装）

```
FoLogApp (FoLogApp.swift:4-20)
 └─ RootView (FoLogApp.swift:21-148) [ja_JP, .fontDesign(.rounded), .tint(Palette.interactive)]
     ├─ Tab 0: "ホーム" (NavigationStack) ─▶ TodayView (TodayView.swift:4)
     │    ├─ Toolbar "予定" ─────────▶ .sheet: SchedulesView (SchedulesView.swift:4)
     │    │                                └─ .sheet: ScheduleEditor (SchedulesView.swift:41)
     │    ├─ Toolbar "設定" ─────────▶ .sheet: SettingsView (SettingsView.swift:5)
     │    │                                ├─ .sheet: ProfileEditorView (:266)
     │    │                                ├─ push: RecordingPreferencesView (FocusGuardSetupView.swift:37)
     │    │                                ├─ push: NotificationPreferencesView (FocusGuardSetupView.swift:3)
     │    │                                ├─ push: AIModelView (AIModelView.swift:3)
     │    │                                ├─ .fullScreenCover: WelcomeView(includesSetup: false) (WelcomeView.swift:28)
     │    │                                ├─ push: PrivacyDetailsView (:234)
     │    │                                ├─ push: LicenseView (:337)
     │    │                                └─ .sheet: AccountDeletionView (:311)
     │    ├─ Card "今日の動画" ──────▶ push: ClipDetailView(sessions:isDay:true) (ClipViews.swift:210)
     │    └─ CTA "撮る · N分"
     │         ├─ !readyForFocus ──▶ .sheet: AIInstallRequiredView (AIModelView.swift:42)
     │         └─ readyForFocus ───▶ focus.start() ─▶ RootView .fullScreenCover: FocusRoomView
     │
     ├─ Tab 1: "ログ" ─▶ RecordsView [NavigationSplitView] (RecordsView.swift:107)
     │    ├─ Section "動画" (日別) ──▶ push: ClipDetailView(sessions:isDay:true)
     │    ├─ Section "これまでのログ" ▶ push: ClipDetailView / SessionDetailView
     │    └─ detail: (2ペイン時) ────▶ SessionDetailView のみ（ClipDetailView 分岐なし ※P0-5）
     │         ├─ サムネ押下 ────────▶ push: ClipDetailView
     │         └─ AI判定区間行押下 ──▶ .sheet: CorrectionView (RecordsView.swift:247)
     │
     ├─ Tab 2: "友だち" (NavigationStack) ─▶ FriendsView (FriendsView.swift:4)
     │    ├─ 未ログイン時 ───────────▶ Web パスキーログイン (SocialService.signInWithPasskey)
     │    ├─ "作る" ────────────────▶ .fullScreenCover: CreateGroupView (GroupViews.swift:4)
     │    ├─ グループ行 ────────────▶ push: GroupDetailView (GroupViews.swift:190)
     │    └─ "+" (友だち追加) ──────▶ .fullScreenCover: FriendInviteView (FriendsView.swift:133)
     │                                     └─ .fullScreenCover: QRScannerSheet (InviteViews.swift:164)
     │
     └─ RootView 横断モーダル / 外部起動
          ├─ !onboarded ───────────▶ .fullScreenCover: WelcomeView(includesSetup: true)
          ├─ focus.showSetup / 予定通知 / Siri ─▶ .sheet: SessionSetupView (TodayView.swift:236)
          ├─ focus.active != nil ──▶ .fullScreenCover: FocusRoomView (TodayView.swift:287)
          ├─ focus.completed != nil ▶ .sheet: ReflectionView (RecordsView.swift:4)
          │                                ├─ Step 0: RatingPicker
          │                                ├─ Step 1: FocusReportView + push SessionDetailView
          │                                └─ Step 2: 埋め込み ClipDetailView
          └─ folog://invite/... ───▶ .sheet: InviteAcceptView (InviteViews.swift:132)
```

---

## 4. 全画面・View・モーダル・Widget・App Intents 一覧

### 4.1 エントリーポイント・システム連携
| 構成要素 | ファイル:行番号 | 状態管理・役割 |
|---|---|---|
| `FoLogApp` | `FoLog/App/FoLogApp.swift:4-20` | `FocusCoordinator`, `SocialService`, `AIModelInstaller`, `FoLogStore.container` を生成・注入。コンテナ失敗時は `ContentUnavailableView`。 |
| `RootView` | `FoLog/App/FoLogApp.swift:21-148` | `TabView` 3タブ、`onboarded` 制御、`onOpenURL` (`folog://focus`, `folog://auth/callback`, `folog://invite`)、`FoLogSystemRouter` 消費、バックグラウンド遷移時の `focus.backgrounded()` / `social.presence(focusing: false)`、60秒周期の `social.presence` & `flush`。 |
| `FoLogStore` | `FoLog/App/FoLogStore.swift:5-47` | SwiftData `ModelContainer` 構成（`--ui-test` / `--design-preview` 時はインメモリ＋プレビュー用ダミーデータ投入）。 |
| `FoLogIntents` | `FoLog/App/FoLogIntents.swift:1-116` | `PrepareFocusIntent` (iOS 26 `.foreground`), `OpenFocusRecordsIntent` (iOS 26 `.foreground`), `GetTodayFocusIntent` (`.requiresLocalDeviceAuthentication`, `.background`), `FoLogShortcuts` (`AppShortcutsProvider`)。 |

### 4.2 ホーム・集中セッション・設定サポート (`TodayView.swift`, `FocusGuardSetupView.swift`, `AIModelView.swift`)
| View / Struct | ファイル:行番号 | 役割・親からの遷移 | 主な状態管理 |
|---|---|---|---|
| `TodayView` | `TodayView.swift:4-145` | Tab 0 ホーム。`TodayFocusProgress`、今日の動画サマリ/空状態、`FocusDurationPicker`、`撮る · N分` CTA、予定/設定ボタン。 | `@Query`, `@AppStorage` 5種, `@State` (`showSettings`, `showSchedules`, `starting`, `showAIInstall`) |
| `TodayFocusProgress` | `TodayView.swift:147-234` | 今日の合計集中時間をタイル数字＋`FocusMeter`でアニメ表示。 | `@ScaledMetric digitSize`, `@State animatedSeconds, tick` |
| `SessionSetupView` | `TodayView.swift:236-285` | 予定通知・Siri から開く1ページ設定シート（時間スライダー＋教科ピッカー）。 | `@State minutes, subject, starting, showAIInstall`, `@AppStorage` |
| `FocusRoomView` | `TodayView.swift:287-380` | 集中中のフルスクリーン画面。`AdaptiveColumns` でカメラプレビュー/状態ピル＋復帰カード/タイマー/一時停止・再開/休憩/終了確認。 | `@Environment(FocusCoordinator)`, `@ScaledMetric timerSize`, `@State showCamera, confirmFinish` |
| `NotificationPreferencesView` | `FocusGuardSetupView.swift:3-35` | 戻る通知モード（オフ/控えめ/こまめ）選択・iPhone 通知設定リンク。 | `@AppStorage("focusReminderMode")`, `@Environment(FocusCoordinator)` |
| `RecordingPreferencesView` | `FocusGuardSetupView.swift:37-53` | デフォルト集中時間・休憩時間・「動画を残す」トグル。 | `@AppStorage` 3種 |
| `FocusReturnCard` | `FocusGuardSetupView.swift:55-70` | 離席復帰時に `FocusRoomView` へ表示するバナーカード。 | 静的 View（`Palette.butter` 背景 ※P0-2） |
| `AIModelView` | `AIModelView.swift:3-40` | オンデバイス VLM インストール/進捗/キャンセル/エラー表示画面。 | `@Environment(AIModelInstaller)` |
| `AIInstallRequiredView` | `AIModelView.swift:42-58` | 開始前 AI 未導入時の必須モーダルシートラッパー。 | `@Environment(AIModelInstaller)` |

### 4.3 ログ・振り返り・動画再生/編集 (`RecordsView.swift`, `ClipViews.swift`, `AppleMusicPickerView.swift`, `DoubleTapLike.swift`)
| View / Struct | ファイル:行番号 | 役割・親からの遷移 | 主な状態管理 |
|---|---|---|---|
| `ReflectionView` | `RecordsView.swift:4-76` | セッション終了後3ステップ振り返り（0: 自己評価 → 1: 集中スコア → 2: 埋め込み `ClipDetailView`）。 | `@State step, rating, saveError` |
| `RatingPicker` | `RecordsView.swift:78-106` | 5段階自己評価ピッカー（天気分アイコン＋文言）。 | `@Binding var rating: Int?` |
| `RecordsView` | `RecordsView.swift:107-195` | Tab 1 ログ一覧（`NavigationSplitView`: 7日間サマリ棒グラフ・日別動画・セッション一覧）。 | `@Query`, `@AppStorage("weeklyGoal")`, `@State selectedSessionID` |
| `SessionDetailView` | `RecordsView.swift:197-246` | セッション詳細・サムネリンク・`FocusReportView`・自己評価・友だち共有/取消・AI判定区間リスト。 | `@Bindable session`, `@State selected, errorMessage` |
| `CorrectionView` | `RecordsView.swift:247-262` | AI判定区間の手動訂正フォームシート（集中の状態・活動・教科）。 | `@State activity, subject, focusState, errorMessage` |
| `FocusReportView` | `RecordsView.swift:273-364` | スコアカード（`/ 100`, 集中%）＋`FocusTimeline`＋凡例＋内訳秒数。 | `@ScaledMetric scoreSize` |
| `FocusTimeline` | `RecordsView.swift:366-381` | `Canvas` による区間色分けタイムライン。 | `let session` |
| `ClipThumbnail` | `ClipViews.swift:6-18` | ローカル JPEG サムネイル読み込み表示。 | `@State image` |
| `ClipPlayerSurface` / `PlayerLayerView` | `ClipViews.swift:20-198` | `AVPlayer` タイムラプス再生・シーク・ダブルタップいいね・ステッカー表示・Apple Music 同期再生。 | `@State AVPlayer, ClipMusicPlayer`, `progress` 等 |
| `ClipShareSheet` | `ClipViews.swift:200-208` | `UIActivityViewController` ラッパー（動画＋メモ共有）。 | `URL`, `caption` |
| `ClipDetailView` | `ClipViews.swift:210-494` | 単体/日別動画詳細・メモ入力・いいね・BGM（Apple Music / ローカルファイル）・共有・教科変更・動画削除。 | `@State`, `ClipExporter`, `.fileImporter` |
| `MusicArtwork` | `AppleMusicPickerView.swift:4-12` | `AsyncImage` による曲アートワーク表示。 | `AppleMusicTrack` |
| `AppleMusicPickerView` | `AppleMusicPickerView.swift:14-89` | Apple Music 日本チャート・検索・認可要求・ローカル音声入口。 | `@State AppleMusicCatalog, query` |
| `MusicExcerptEditor` | `AppleMusicPickerView.swift:91-185` | 曲の開始/終了秒指定・試聴プレビュー。 | `@State ClipMusicPlayer, start, end` |
| `DoubleTapLike` | `DoubleTapLike.swift:3-29` | ダブルタップいいね＋黄色ハートアニメ ViewModifier。 | `@State pulse, feedback` |

### 4.4 友だち・グループ・招待 (`FriendsView.swift`, `GroupViews.swift`, `InviteViews.swift`)
| View / Struct | ファイル:行番号 | 役割・親からの遷移 | 主な状態管理 |
|---|---|---|---|
| `FriendsView` | `FriendsView.swift:4-132` | Tab 2 友だち。未ログイン時はパスキーログイン、ログイン後はグループ/友だち一覧・活動表示・タイムライン・いいね/絵文字リアクション・ブロック/報告。 | `@Environment(SocialService)`, `@State showInvite, showCreateGroup, selectedActivity` |
| `FriendInviteView` | `FriendsView.swift:133-233` | 友だち追加カスタムモーダル（メニュー / QR表示 / QRスキャナ / コード入力）。 | `@State code, page, showScanner, working` |
| `CreateGroupView` | `GroupViews.swift:4-164` | グループ作成カスタムモーダル（概要 / 名前 / 絵文字 / カスタム絵文字 / 友だち選択）。 | `@Query`, `@State name, emoji, page, selected` |
| `GroupDetailView` | `GroupViews.swift:190-268` | グループ詳細（メンバー一覧・活動確認・グループログ・QR招待生成・脱退・ブロック/報告）。 | `@State members, invite, error, working, leaving` |
| `SocialDialogFrame` / `SocialDialogSurface` / `SocialDialogRow` / `SocialDialogAction` / `SocialPageControls` | `InviteViews.swift:14-113` | 友だち追加・グループ作成共通の中央ガラスダイアログUI群。 | `@State visible` |
| `InviteQRCode` | `InviteViews.swift:115-131` | `CIFilter.qrCodeGenerator()` による QR 画像生成。 | `let invite` |
| `InviteAcceptView` | `InviteViews.swift:132-163` | `folog://invite/...` 受諾シート（未ログイン時は `SignInWithAppleButton` ※P0-4）。 | `@State working` |
| `QRScannerSheet` / `QRScanner` | `InviteViews.swift:164-221` | `VisionKit.DataScannerViewController` による QR スキャン。 | `@State error, permission` |

### 4.5 予定・設定・オンボーディング・Widget (`SchedulesView.swift`, `SettingsView.swift`, `WelcomeView.swift`, `FoLogFocusWidget.swift`)
| View / Struct | ファイル:行番号 | 役割・親からの遷移 | 主な状態管理 |
|---|---|---|---|
| `SchedulesView` | `SchedulesView.swift:4-40` | 集中予定一覧（3/4高さ `.calendarSheet()`）。有効トグル・スワイプ削除。 | `@Query FocusSchedule`, `@State adding, editing, errorMessage` |
| `ScheduleEditor` | `SchedulesView.swift:41-85` | 予定作成/編集フォーム（名前・時刻・集中時間・教科・曜日）。 | `@State title, time, days, minutes, subject, errorMessage` |
| `SettingsView` | `SettingsView.swift:5-123` | 設定シート（プロフィール・目標・撮影/通知/AI・活動共有・使い方・プライバシー・ライセンス・ログアウト/削除）。 | `@AppStorage("dailyGoal"/"weeklyGoal")`, `@State` |
| `SettingsGoalEditor` | `SettingsView.swift:125-219` | 1日/1週間切替ウィールピッカーによる目標編集。 | `@Binding dailyGoal/weeklyGoal`, `@State drafts, period` |
| `PrivacyDetailsView` | `SettingsView.swift:234-265` | 11セクションのプライバシー説明書（静的テキスト）。 | 静的 |
| `ProfileEditorView` | `SettingsView.swift:266-310` | 名前・4色アバター編集（UserDefaults＋ログイン時 Supabase 更新）。 | `@State name, avatar, saving` |
| `AccountDeletionView` | `SettingsView.swift:311-336` | Web パスキー再認証後のアカウント削除シート。 | `@State deleting` |
| `LicenseView` | `SettingsView.swift:337-340` | OSS ライセンス本文表示（`LFM-LICENSE`, `LLAMA-LICENSE`, `ThirdParty-LICENSES`）。 | 静的 |
| `WelcomeView` | `WelcomeView.swift:28-337` | 3ステップ初回オンボーディング（紹介 → AI自動分類 → プロフィール）兼「使い方を見る」。 | `@State setupStep, feature, paused, editingProfile` |
| `WelcomeClipDemo` | `WelcomeClipDemo.swift:3-21` | `ClipPreview` を使った動画カードデモ。 | `day, animating` |
| `WelcomeFriendsDemo` | `WelcomeView.swift:329, 482-528` | 友だち機能紹介タブのライブデモ（`SunMark` 残存 ※`P2-6`）。 | `let animating` |
| `WelcomeTimerDemo` / `WelcomeRecordDemo` | `WelcomeView.swift:367-480` | **到達不能デッドコード**（`WelcomeClipDemo` に置換済み）。 | — |
| `FoLogFocusWidget` | `FoLogWidgets/FoLogFocusWidget.swift:9-140` | Lock Screen & Dynamic Island Live Activity UI（`FoLogFocusAttributes`）。 | `ActivityConfiguration` |

---

## 5. 共通 UI コンポーネント (`FoLog/Design/FocusDesign.swift`)
- **カラー (`Palette`, `:4-24`)**: `ink`, `coral`, `secondary`, `interactive`, `accent`, `deepBlue`, `peach`, `yellow`, `yellowEdge`, `butter`, `sky`, `mint`, `background`, `surface`, `line`, `subject(_:)`, `avatar(_:)`
- **サーフェス/レイアウト**: `ControlSurface`, `GlassControls`, `AdaptiveColumns`, `View.readableContent(maxWidth:)`, `View.controlSurface(_:prominent:)`, `View.fologSheet()`, `HomeGlassSurface` (`private`)
- **ボタン・選択部品**: `PrimaryButton`, `SecondaryButton`, `KeyButton`, `KeyPressFace`, `TactileSelection`, `SheetCloseButton`, `FocusDurationPicker` (`DurationDragPosition`)
- **情報表示・入力部品**: `FocusMeter`, `FocusEmblem`, `ProfileAvatar`, `Card`, `EmptyCard`, `SessionRow`, `StepContent`, `MinuteSlider`, `GoalTimeControl`, `timeLabel(_:)`

---

## 6. Models / Services / Persistence / 外部連携

### 6.1 データモデル (`FoLog/Models/`)
- **SwiftData `@Model` (`FocusModels.swift`)**:
  - `FocusSession` (`:51-103`): セッション記録・動画/サムネ/BGM ファイル名・`appleMusicData`・`DeskObservation` カスケードリレーション。
  - `DeskObservation` (`:104-123`): 10秒毎の推論観測区間（`offset`, `coveredUntil`, `activity`, `subject`, `focusStateRaw`, `focusReasonRaw`, `motionValue`, `inferenceDuration`）。
  - `FocusSchedule` (`:124-137`): 曜日・時刻・分・教科・有効フラグ。
  - `ShareJob` (`:138-143`): オフライン時共有再送キュー。
- **値型・ドメインロジック**:
  - `Activity`, `Subject`, `DeskResult`, `TokenChoiceConstraint`, `VisualCue`, `FocusState`, `FocusReason`, `FocusEvidence`, `FocusSummary`, `FocusClock`, `SharedCard` (`FocusModels.swift`)
  - `ClipCaption` (`ClipCaption.swift`), `AppleMusicTrack` / `ClipMusicSelection` (`ClipMusic.swift`)
  - `FocusReminderMode` / `FocusReturnLink` (`FocusGuardModels.swift`)
  - `SharedActivity` / `FriendGroup` / `SocialInvite` (`SocialModels.swift`)
  - `AIModelChoice` (`AIModelPolicy.swift`): RAM 4.5GB 未満 → `LFM2.5-VL-450M-MLX-4bit` (`MLX`), 4.5GB 以上 → `LFM3-VL-2B-GGUF` (`GGUF`)
  - `FoLogFocusAttributes` (`FocusActivityAttributes.swift`)

### 6.2 永続化マトリクス
| 保存先 | 保存対象 | 根拠 |
|---|---|---|
| **SwiftData** | `FocusSession`, `DeskObservation`, `FocusSchedule`, `ShareJob` | `FoLogStore.swift:21, 44` |
| **UserDefaults** | `onboarded`, `preferredFocusMinutes`, `dailyGoal`, `weeklyGoal`, `preferredBreakMinutes`, `preferredCameraEnabled`, `focusReminderMode`, `folog.profile.<userID\|local>.name`, `.avatar` | `FoLogApp.swift:27`, `TodayView.swift:10-14`, `SettingsView.swift:272, 302, 307` |
| **Keychain** | Supabase `AuthSession` JSON (`service: jp.folog.auth`, `account: session`) | `SocialService.swift:373-381` |
| **FileManager (`Application Support`)** | `Clips/` (`.mp4`, `.jpg`, `music-*.m4a`)、`FoLog/{MLX\|GGUF}/...`（バックアップ除外） | `TimelapseService.swift:17-39`, `AIModelPolicy.swift:13-18`, `AIModelInstaller.swift:68` |

### 6.3 Services & 外部連携 (`FoLog/Services/` + `Native/` + `web/` + `supabase/`)
| サービス / 基盤 | ファイル | 責務・外部接続先 |
|---|---|---|
| `FocusCoordinator` | `FocusCoordinator.swift` | セッション状態機械・1秒タイマー・10秒間隔AI推論・発熱制御 (`thermalState`)・録画セグメント結合・バックグラウンド復帰支援。 |
| `CameraService` | `CameraService.swift` | `AVCaptureSession` 背面カメラ制御、`768×768` RGB 抽出、`MotionSignature` 輝度差分計算。 |
| `TimelapseWriter` / `ClipSegmentJoiner` / `ClipExporter` | `TimelapseService.swift` | 150倍速 H.264 720×1280 MP4 録画（5秒毎1フレーム）、セグメント結合、ローカル音声マージ。 |
| `LFMService` (`MLXService` / `GGUFService`) + `LFMNativeEngine` | `LFMService.swift`, `Native/LFMBridge/LFMNativeEngine.mm` | JSON 制約付きオンデバイス VLM 推論（`MLXSwiftLM` / `llama.cpp` + `mtmd` + GBNF）。 |
| `AIModelInstaller` | `AIModelInstaller.swift` | **Hugging Face API** からレジューム対応・SHA-256 検証付き重みダウンロード。 |
| `SocialService` + `WebAuthentication` | `SocialService.swift`, `WebAuthentication.swift` | **Supabase** REST/RPC/Edge Function (`delete-account`) ＋ **Vercel** Web パスキー認証 (`ASWebAuthenticationSession` + P256/HKDF/AES-GCM)。 |
| `AppleMusicCatalog` / `ClipMusicPlayer` / `ClipAudioSession` | `AppleMusicCatalog.swift`, `ClipMusicPlayer.swift`, `ClipAudioSession.swift` | **MusicKit** 日本ストアチャート・検索・区間リピート再生（音声ファイルの保存・動画書き出しは非対応）。 |
| `FocusLiveActivityService` / `FocusReminderService` / `ScheduleService` | 各 `.swift` | ActivityKit Live Activity・ローカル復帰通知・週間予定ローカル通知。 |

### 6.4 DEBUG プレビュー／テスト用フィクスチャ (`#if DEBUG`)
| 型名 | ファイル:行番号 | 起動引数・役割 |
|---|---|---|
| `ClipPreviewFixture` | `FoLog/Services/ClipPreviewFixture.swift:5-34` | `--design-preview` 起動時（`--music-catalog-fixture` 併用時は 300フレーム、通常 60フレーム）に `ClipPreview` 画像からレビュー用 MP4/JPEG サムネイルを生成（実撮影映像ではない）。 |
| `MusicPreviewFixture` / `MusicPreviewStreamPlayer` | `FoLog/Services/MusicPreviewFixture.swift:6-29` | `--music-catalog-fixture` / `--music-denied-fixture` 用の UI テスト向け仮想 `AppleMusicCatalogClient`（`テスト曲 A/B`）および無音 `MusicStreamPlayer`。 |

---

## 7. 実装ステータス分類（実装済み / 部分的・不整合 / デッドコード / 未実装・制限）

1. **実装済み（コード結線完了・実機/Simulator動作は「未確認」を含む）**:
   - 集中タイマー・休憩・離席復帰サポート・発熱カメラ休止復帰
   - オンデバイス VLM ダウンロード・JSON制約推論・`FocusEvidence` スコア算出
   - タイムラプス撮影・複数セグメント結合・再生/シーク/メモ/いいね/ローカルBGM/Share Sheet 共有
   - Apple Music 検索・区間編集・プレビュー再生
   - Live Activity / Dynamic Island・ローカル通知・Siri App Shortcuts
   - Web パスキーログイン・友だち/グループ招待・タイムライン・リアクション・ブロック/報告・アカウント削除
2. **部分的実装・不整合**:
   - **`InviteAcceptView` の認証方式不整合 (`P0-4`)**: `FriendsView` は Web パスキーへ移行済みだが、`InviteAcceptView` (`InviteViews.swift:147-149`) のみ `SignInWithAppleButton` を残存（かつ `FoLog.entitlements` は空）。
   - **カメラオフ時の AI 必須ガード歪み (`P1-8`)**: 「動画を残す」オフ時でも AI モデル導入が必須で、`FocusCoordinator.swift:138` のフォールバック分岐は到達不能。
   - **`RecordsView` の `NavigationSplitView` 不整合 (`P0-5`)**: 2ペイン時の `detail:` で `ClipDetailView` に遷移しない。
   - **プロフィールサーバー同期の片方向性 (`P2-5`)**: `ProfileEditorView` は `UserDefaults` のみから初期値読込し、サーバー保存済みプロフィールの取得経路がない。
   - **`SessionDetailView` の未ログイン時共有非表示 (`P2-5`)**: `social.userID != nil` 時のみ共有カードを表示。
3. **到達不能コード（デッドコード）**:
   - `WelcomeTimerDemo` / `WelcomeRecordDemo` (`WelcomeView.swift:367-480`)
   - `FocusCoordinator.swift:138` の `"AI未インストール · 時間のみ記録"`
   - `SocialService.deleteAccount(authorization:context:)` (`SocialService.swift:364-371`)
   - `FoLog/Resources/Models/manifest.json`（旧 3B モデル定義、アプリ本体未参照）
4. **未実装・意図的仕様制限（ソース内 `TODO`/`FIXME` は 0件）**:
   - Apple Music 選択曲の動画への書き出し・共有（DRM 制約のため意図的非対応、`ClipViews.swift:319`）
   - ブロック解除 UI、ログ個別削除 UI（動画のみ削除可）
   - 1週間連続記録（ストリーク）表示（`docs/design.md:18` に記述はあるがコード未実装）
