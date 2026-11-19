# FoLog デザインシステム (`DESIGN_SYSTEM.md`)

**対象**: FoLog (`jp.folog.app` / `FoLogWidgets`)  
**基準コード**: `FoLog/Design/FocusDesign.swift`, `FoLog/Resources/Assets.xcassets`, 各 View ファイル  
**検証状態**: ソースコード直接確認済み（ビルド成功確認済み、Simulator 実画面レンダリング・スクリーンショット実測は環境制約により **「未確認」**）

> **構造ルール**: 本書は **【Part 1: 現状実装（コードに存在するもの）】** と **【Part 2: 将来提案（未実装の設計案）】** を明確に分離して記述する。未実装のトークンやルールを現状仕様と混同してはならない。

---

# Part 1: 現状実装（コード直接確認済み）

## 1. カラーシステム（現状実装）

### 1.1 `Palette` 定義 (`FoLog/Design/FocusDesign.swift:4-24`) & Asset Catalog
| トークン | 実装値 / 定義 | Light / Dark 適応 | 現状の主な用途・問題点 |
|---|---|---|---|
| `Palette.ink` | `Color.primary` | 適応あり | 通常の本文・見出し。`Palette.butter` 背景上では Dark Mode で白文字になる欠陥あり（`P0-2`, `P0-3`）。 |
| `Palette.secondary` | `Color.secondary` | 適応あり | 補足テキスト・未選択ラベル・`FocusState.still`。 |
| `Palette.interactive` | `Color("InteractiveAccent")` (`InteractiveAccent.colorset`: Light `#2645F0` / Dark `#8FABFF`) | **適応あり** | `.tint`, ブランドロゴ文字, グラフ数値, アクション文字色。 |
| `Palette.accent` | `Color(red: 0.15, green: 0.27, blue: 0.94)` (`#2645F0`) | **非適応（固定値）** | `TodayFocusProgress` / `weeklySummary` / `scoreCard` カード塗り（白文字と組）、`KeyButton` / `PrimaryButton` / `SocialDialogAction` 背景、`FocusState.distracted` & `.away` 前景色（`RecordsView.swift:268, 307` → **Dark Mode 低コントラスト `P1-9` かつ `.coral` と色衝突 `P0-1`**）。 |
| `Palette.coral` | `Color(red: 0.17, green: 0.30, blue: 1)` (`#2B4DFF`) | **非適応（固定値）** | **名称と色が不一致（実体はコバルトブルー、`P2-1`）**。`FocusState.focused` (`RecordsView.swift:267, 305, 348`)、`WelcomeView.startButton` (`WelcomeView.swift:205`)。`Palette.accent` とほぼ同色で区別不能（`P0-1`）。 |
| `Palette.deepBlue` | `Color(red: 0.04, green: 0.11, blue: 0.53)` (`#0A1C87`) | 非適応（暗青固定） | 数字タイル背景 (`TodayView.swift:211`, `RecordsView.swift:174, 322`, `336`)、`FocusMeter` 未達トラック (`FocusDesign.swift:160`)、`KeyButton` 3D エッジ (`FocusDesign.swift:102`)。 |
| `Palette.yellow` | `Color(red: 1, green: 0.9, blue: 0.30)` (`#FFE64D`) | 非適応（明黄固定） | 主 CTA (`TodayView`, `FocusRoomView`)、`FocusDurationPicker` レンズ、`FocusMeter` 充填、`RatingPicker` 選択状態、動画ステッカー、いいね状態（常に `.black` 文字と併用。`SettingsGoalEditor` Dark Mode のみ `.opacity(0.23)`）。 |
| `Palette.yellowEdge` | `Color(red: 0.85, green: 0.65, blue: 0.02)` (`#D9A605`) | 非適応（暗黄固定） | 黄色 `KeyButton`・`RatingPicker` の下部立体エッジ。 |
| `Palette.butter` | `Color(red: 1, green: 0.94, blue: 0.76)` (`#FFF0C2`) | 非適応（薄黄固定） | `GoalTimeControl` 選択ピル (`FocusDesign.swift:432`)、`AIModelView` カード (`AIModelView.swift:14`、`.foregroundStyle(.black)` あり)、`GroupViews` 絵文字枠、**`FocusReturnCard` (`FocusGuardSetupView.swift:67`) & `GroupDetailView` 招待カード (`GroupViews.swift:245`)（文字色指定漏れで Dark Mode 判読不能 `P0-2`, `P0-3`）**。 |
| `Palette.peach` | `Color(red: 1, green: 0.84, blue: 0.77)` | 非適応 | 教科色(`.english`)、アバター0、オンボーディングタブ tint (`WelcomeView.swift:297`)。 |
| `Palette.sky` | `Color(red: 0.79, green: 0.89, blue: 0.94)` | 非適応 | 教科色(`.math`)、アバター3。 |
| `Palette.mint` | `Color(red: 0.83, green: 0.91, blue: 0.83)` | 非適応 | 教科色(`.science`)、アバター1。 |
| `Palette.background` | `Color(.systemBackground)` | 適応あり | 画面全体背景。 |
| `Palette.surface` | `Color(.secondarySystemBackground)` | 適応あり | `Card`, `SessionRow`, `SettingsView`, `ClipThumbnail` 等。ただし `Form` 内ではシステム背景と重なりコントラスト低下（`ScheduleEditor` `P1-9`）。 |
| `Palette.line` | `Color.primary.opacity(0.07)` | 適応あり | 境界線、`FocusTimeline` 空トラック。 |

### 1.2 `Palette` 外のハードコード色・画像アセット残存
- **Widget (`FoLogFocusWidget.swift:14, 65`)**: `islandAccent = Color(red: 1, green: 0.65, blue: 0.42)`（旧ピーチオレンジ）、`.activityBackgroundTint(Color(red: 0.10, green: 0.10, blue: 0.10))`（`P1-9`）。
- **システム色直書き**: `Color.red`（`TodayView.swift:318` 録画中ドット、`SettingsView.swift:77` アカウント削除）、`Color.green`（`FocusDesign.swift:201`, `WelcomeView.swift:518` 集中中ドット）、`Color.black.opacity(0.18)`（`InviteViews.swift:25` ダイアログ背景）。
- **Web 認証 (`web/auth/style.css:1`)**: `--accent: #b8402b`（旧赤色）と旧 `web/auth/brand.png` が残存（`P2-7`）。
- **アセットカタログ (`FoLog/Resources/Assets.xcassets`)**:
  - `AppIcon.png` / `BrandIcon.png` (`1024×1024`, MD5 `c7f771e9708f2a14bfa6472daeed57e2`): 現行 CLIP POP（青＋黄ステッカー＋再生三角）。
  - `ClipPreview.png` (`720×1280`): オンボーディング/プレビュー用机上写真。
  - `SunMark.png` (`512×512`): 旧 Close Circle 太陽マーク（`FocusEmblem`, `EmptyCard`, `FriendsView` ログイン、`WelcomeFriendsDemo` に残存 `P2-6`）。

---

## 2. タイポグラフィ（現状実装）

- **フォントファミリー**: カスタムフォントなし。`FoLogApp.swift:14`, `WelcomeView.swift:73`, `FoLogFocusWidget.swift:113` でシステムフォントの **`.fontDesign(.rounded)`** を適用。
- **標準テキストスタイル**: `.largeTitle`（画面タイトル・総数）, `.title` / `.title2` / `.title3`（セクション・数値）, `.headline`（カード見出し・行タイトル）, `.body` / `.subheadline`（本文・行補足）, `.footnote` / `.caption` / `.caption2`（注釈・メタ情報）。数値には `.monospacedDigit()` と `.contentTransition(.numericText())` を多用。
- **Display 数値 & 固定サイズ箇所（問題 `P2-2` 対象）**:
  - `TodayFocusProgress` (`TodayView.swift:155, 205`): `@ScaledMetric(relativeTo: .largeTitle) digitSize = 108`（上限 `124`、`minimumScaleFactor(0.36)`）。ただし単位 `"分"` は `.largeTitle`（`minimumScaleFactor(0.55)`）で縮尺比率が異なる。
  - `FocusRoomView` (`TodayView.swift:292`): `@ScaledMetric(relativeTo: .largeTitle) timerSize = 76`（`minimumScaleFactor(0.4)`）。
  - `FocusReportView` (`RecordsView.swift:279, 320`): 非 compact 時は `@ScaledMetric(relativeTo: .largeTitle) scoreSize = 80`（上限キャップなし）、compact 時は **`.system(size: 64)` 固定**。
  - 固定 `.system(size:)` 残存箇所: `ScheduleEditor` 曜日 (`16`, `SchedulesView.swift:63`)、`WelcomeView` ヘッダー `"FoLog"` (`24`, `WelcomeView.swift:228`)、`ProfileAvatar` 頭文字 (`20`, `FocusDesign.swift:195`)、`FocusDurationPicker` の `.dynamicTypeSize(...DynamicTypeSize.xxxLarge)`（`FocusDesign.swift:370`）。

---

## 3. 余白・角丸・レイアウト（現状実装）

- **余白トークン**: **未定義（ゼロ）**。画面外側水平パディングが画面ごとに揺れている：
  - `18pt` (`TodayView.swift:49, 68`)
  - `20pt` (`SettingsView.swift:81`, `AppleMusicPickerView.swift:145`)
  - `22pt` (`RecordsView.swift:240`, `ClipViews.swift:336`, `InviteViews.swift:43`)
  - `24pt` (`FocusRoomView`, `SessionSetupView`, `ReflectionView`, `FriendsView`, `GroupDetailView`, `AIModelView`, `WelcomeView` setup, `PrivacyDetailsView`)
  - `28pt` (`WelcomeView.swift:66` intro, `InviteViews.swift:156`)
- **角丸トークン**: **未定義（ゼロ）**。`5, 11, 12, 14, 16, 18, 20, 23, 24, 26, 28, 30, 32, 36` と **14種** の角丸が直書きされている（`P2-1`、`5` は `FocusMeter` `FocusDesign.swift:160,164`・`RecordsView.swift:181`）。※`22` は SwiftUI 角丸ではなく `WelcomeView.swift:466` の `.shadow(radius: 22)` および `web/auth/style.css:2` の `border-radius: 22px` のみ。
- **レスポンシブ幅制限**:
  - `View.readableContent(maxWidth: 640)` (`FocusDesign.swift:66-69`)
  - `AdaptiveColumns(width:spacing:)` (`FocusDesign.swift:49-63`): Regular 幅 `>= 600pt` / Compact 幅 `>= 700pt` かつ `!typeSize.isAccessibilitySize` で `HStackLayout` 2列化（`FocusRoomView`, `FriendsView`, `WelcomeView` が使用。`TodayView` は 1列のみ `P1-9`）。
  - `RecordsView` (`RecordsView.swift:118, 158`): `NavigationSplitView` (`min: 260, ideal: 340, max: 420`)。

---

## 4. コンポーネント・マテリアル（現状実装）

### 4.1 サーフェス・ガラス表現
| コンポーネント | 実装 (`FocusDesign.swift` / `InviteViews.swift`) | 特徴・フォールバック |
|---|---|---|
| `ControlSurface` | `FocusDesign.swift:27-38` | iOS 26+ かつ `!reduceTransparency` で `.glassEffect(.regular.tint(...).interactive(), in: .capsule)`。それ以外は `Capsule()` に `prominent ? color : Palette.surface`。 |
| `HomeGlassSurface` | `FocusDesign.swift:457-467` | `Palette.surface` 塗りの上に `.glassEffect(.regular, in: .capsule)`（`FocusDurationPicker` 専用）。 |
| `SocialDialogSurface` | `InviteViews.swift:57-66` | iOS 26+ で `.glassEffect(.regular, in: .rect(cornerRadius: 32))`、それ以外は `.regularMaterial` / `Palette.background`。 |
| `Card` / `EmptyCard` | `FocusDesign.swift:206-224` | `padding(24)`, `cornerRadius: 30`, デフォルト `Palette.surface`。読み取り面はソリッド塗り。 |

### 4.2 ボタン・CTA 階層（現状の混在状態 `P1-9`）
| スタイル名 | 見た目 | 現在の使用箇所 | 課題 |
|---|---|---|---|
| `KeyButton` (黄) | 立体エッジ付き黄カプセル + `.black` | `TodayView` (`撮る`), `FocusRoomView` (`再開する`) | 主操作だが `ReflectionView` や `AIInstallRequiredView` とは統一されていない。 |
| `KeyButton` (青, default) | 立体エッジ付き青カプセル + `.white` | `SessionSetupView`, `ReflectionView`, `ClipDetailView` (`共有`), `FriendsView` (`作る` compact), `SettingsGoalEditor` (`完了` compact) | 画面間で青 `KeyButton` と青 `PrimaryButton` が混在。 |
| `PrimaryButton` (青フラット) | フラット青ガラスカプセル + `.white` | `FriendsView` (ログイン), `GroupDetailView` (招待), `InviteAcceptView` (参加), `AIModelView` / `AIInstallRequiredView`, `ProfileEditorView`, `AccountDeletionView`, `MusicExcerptEditor`, `WelcomeView` (iOS <26 / setupPage) | `KeyButton` (青) との使い分け基準が未定義。 |
| `SocialDialogAction` | `KeyPressFace` 採用の青ボタン | `FriendInviteView`, `CreateGroupView` | モーダル内専用で実態は `KeyButton` に近い。 |
| `SecondaryButton` | フラット背景/ガラスカプセル + `Palette.ink` | `AIModelView` (`中断`), `NotificationPreferencesView`, `GroupDetailView` (招待枠内), `MusicExcerptEditor` (`再生`), `WelcomeView` (`プロフィール`) | **押下スケールアニメ・ハプティクス・`reduceMotion` 欠落 (`P2-8`)**。 |
| `TactileSelection` | 縮小 `0.94` + `.selection` 触覚 | `FocusRoomView` (`休憩`/`終了`), `RatingPicker`, `FriendsView` グループ行/追加, `CreateGroupView`, `SchedulesView` 曜日 | **`@Environment(\.isEnabled)` 未参照のため `.disabled` でも見た目が変わらない (`P1-8`)**。 |

---

## 5. ナビゲーション・モーダル階層（現状実装）

- **3タブ構成 (`RootView`, `FoLogApp.swift:36-52`)**: `ホーム` (`NavigationStack`) / `ログ` (`NavigationSplitView`) / `友だち` (`NavigationStack`)。
- **シート・フルスクリーン規則**:
  - 大型シート: `.fologSheet()` (`large`, dragIndicator `.visible`, cornerRadius `36`, `FocusDesign.swift:74-76`)。
  - カレンダー・予定シート: `.calendarSheet()` (`fraction(0.75)`, dragIndicator `.visible`, `SchedulesView.swift:88-94`)。
  - 中央カスタムダイアログ: `SocialDialogFrame` (`.fullScreenCover` + `.presentationBackground(.clear)`, `InviteViews.swift:14-55`)。

---

## 6. モーション・ハプティクス・アクセシビリティ（現状実装）

- **モーション**: `accessibilityReduceMotion` 時はスプリング・スケール・シェイクを抑制（`PrimaryButton`, `KeyPressFace`, `TactileSelection`, `FocusDurationPicker`, `TodayFocusProgress`, `ReflectionView`, `RatingPicker`, `ClipPlayerSurface`, `DoubleTapLike`, `SocialDialogFrame`, `WelcomeView`）。※`SecondaryButton` のみ未対応。
- **ハプティクス**: `.sensoryFeedback` を `KeyPressFace` (`.impact`), `TactileSelection` / `FocusDurationPicker` / `GoalTimeControl` / `CreateGroupView` / `SettingsGoalEditor` (`.selection`), `TodayFocusProgress` / `ClipPlayerSurface` / `ClipDetailView` / `DoubleTapLike` (`.impact`) で使用。
- **アクセシビリティ現状の穴**:
  - 44×44pt 未満のテキストボタン 9箇所（`P1-4`）
  - VoiceOver ラベル/値/ヒント不足（`P1-7`）
  - Dynamic Type 拡大時の崩れ・固定サイズ（`P2-2`）

---
---

# Part 2: 将来提案（未実装・次期改善計画）

> **注意**: 以下のセクションは監査結果（`UI_UX_AUDIT.md`）に基づき設計された **未実装の将来提案** である。コード変更前であり、現在のアプリには適用されていない。

## 7. カラーシステム改善提案（未実装）

### 7.1 `Palette.coral` の改名と意味色（Semantic Tokens）の導入
1. **誤命名 `Palette.coral` の廃止/整理 (`P2-1`, `P0-1`)**:
   - 現行 `Palette.coral`（青）は名称と色相が矛盾しているため、`Palette.brandBlue` 等へ統合・改名する。
2. **集中状態専用の識別可能かつ色覚多様性対応カラー (`P0-1`, `P1-9`)**:
   - `FocusState` ごとに色相・明度・記号の3要素を分離する（Light/Dark 両対応のアセットカラーまたは `Color(light:dark:)` 定義を推奨）：
     - `.focused`（集中）: 既存のコバルト/インタラクティブブルー（`Palette.interactive` 系、記号 `pencil.and.outline` / 実線円 `circle.fill`）
     - `.still`（停滞）: ニュートラルグレー（`Palette.secondary`、記号 `pause.circle`）
     - `.distracted` / `.away`（別のこと・離席）: **温かみのあるアンバー/コーラル系**（例: Light `#D9531E` / Dark `#FF8A5B` 等、背景とのコントラスト 4.5:1 以上、記号 `arrow.turn.up.right` / `figure.walk`）※青（集中）ともグレー（停滞）とも明確に異なる暖色を割り当て、色覚多様性（CUD）でも記号＋明度差で判別可能にする。
     - `.unknown`（未判定）: 破線・薄グレー（`Palette.secondary.opacity(0.35)`、記号 `circle.dotted` / `questionmark.circle`）
3. **`Palette.butter` 等の固定明色カード用インク色 (`P0-2`, `P0-3`)**:
   - **`Palette.onButter`（または `Palette.darkInk` = `Color.black.opacity(0.88)` / `Palette.onButterSecondary` = `Color.black.opacity(0.62)`）** を定義し、Appearance に関わらず `Palette.butter` / `peach` / `sky` / `mint` / `yellow` 上のテキストは必ず暗色インクを使用する。
4. **Widget & Web 認証のブランド統一 (`P1-9`, `P2-7`)**:
   - `FoLogFocusWidget` の `islandAccent` を旧ピーチオレンジから CLIP POP の **太陽イエロー (`Palette.yellow` = `#FFE64D`) ＋ ダークカード背景上の高視認構成**（またはインタラクティブブルー＋イエロー）へ統一する。
   - `web/auth/style.css` の `--accent` を `#2645F0`（Dark `#8FABFF`）へ、`web/auth/brand.png` を現行 `BrandIcon.png` へ統一する。

---

## 8. スペーシング・角丸トークン化提案（未実装・`P2-1`）

`FocusDesign.swift` に `enum Space` と `enum Radius` を新設し、既存のアドホック数値を段階的に集約する：

| 種別 | 提案トークン | 推奨値 | 適用対象 |
|---|---|---|---|
| **余白 (`Space`)** | `Space.xs` | `8pt` | インライン要素間・チップ間 |
| | `Space.sm` | `12pt` | カード内要素間・行内ギャップ |
| | `Space.md` | `16pt` | 標準カード内パディング・セクション内間隔 |
| | `Space.lg` | `20pt` | 一覧系・シート内側水平マージン統一候補 |
| | `Space.xl` | `24pt` | 全画面/シートの標準外側余白・大きなセクション間 |
| **角丸 (`Radius`)** | `Radius.sm` | `12pt` | タイル数字・小アートワーク |
| | `Radius.md` | `18pt` | 入力欄・リスト内行・教科アイコン枠 |
| | `Radius.lg` | `24pt` | 中型カード（`FocusReturnCard`, `FocusReportView` の小カード等） |
| | `Radius.xl` | `30pt` | 主カード（`Card`, `ClipPlayerSurface`, `TodayFocusProgress` 28→30統一） |
| | `Radius.sheet` | `36pt` | `.fologSheet()` プレゼンテーション角丸 |

---

## 9. コンポーネント階層の統一ルール提案（未実装・`P1-9`, `P1-8`, `P2-8`）

1. **CTA 階層ルール**:
   - **最優先の「集中・体験開始」アクション**: `KeyButton(tint: Palette.yellow, edge: Palette.yellowEdge, ink: .black)`（ホームの開始、集中中の再開）。
   - **画面・フロー内の主決定アクション**: `KeyButton`（デフォルト青）または `PrimaryButton`（青）のどちらかに統一（現行は同一フロー内で混在しているため、**「1画面に主 CTA は1つ、立体 `KeyButton` は主要集中/完了フロー、フラット `PrimaryButton` は認証/インストール/フォーム確定」** のように役割を明文化する）。
   - **補助アクション**: `SecondaryButton`（押下時の `.opacity` に加え、`scaleEffect(0.97)`・`.spring`・`accessibilityReduceMotion` 対応を追加）。
2. **`TactileSelection` の無効状態対応 (`P1-8`)**:
   - `@Environment(\.isEnabled)` を参照し、`!enabled` 時は `.opacity(0.45)` を適用して「押せないボタン（例: 休憩中の `休憩` ボタン）」を視覚的に明示する。
3. **共通カード・ダイアログ枠の改善**:
   - `SocialDialogFrame` 内部の `content` 領域を `ViewThatFits(in: .vertical)`＋`ScrollView` で包み、小画面・Accessibility サイズでの見切れをゼロにする（`P1-9`）。
   - 最小タップ領域保証モディファイア（`.frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())`）をテキストボタン・リンクへ標準適用する（`P1-4`）。

---

## 10. アクセシビリティ & レスポンシブ設計基準提案（未実装・`P1-4`, `P1-7`, `P2-2`）

- **タップ領域**: 例外なく全インタラクティブ要素で **44×44pt 以上**。
- **Dynamic Type**:
  - `.system(size:)` の固定サイズ指定を原則禁止し、`@ScaledMetric`（必要に応じて適切な最大値上限を設定）または標準セマンティックフォントスタイルへ移行する。
  - ラベル＋ピッカー等の横並び要素は `typeSize.isAccessibilitySize` または `ViewThatFits` で縦積みへ切り替える。
  - `ClipPlayerSurface` は大画面（iPad/横画面）で高さが画面を突き抜けないよう、利用可能高さの割合または `maxHeight` 制約を設ける（`P1-9`）。
- **VoiceOver**:
  - すべてのアイコンボタン・絵文字リアクション・メニュー・サムネイルリンクに明確な `accessibilityLabel`、状態を持つボタン（プレビュー表示/非表示、選択済みリアクション等）に `accessibilityValue` / `.isSelected` トレイト、未算出値 `"—"` には `"未算出"` 等の読み上げラベルを付与する。
