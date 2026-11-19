# DOC_IMPLEMENTATION_SYNC — 既存ドキュメントと実装の整合性監査・同期レポート

**作成日**: 2026-11-18  
**対象リポジトリ**: `/Users/okazaki_itaru/Documents/ChatGPT/FoLog`  
**正本関連ドキュメント**: [APP_INVENTORY.md](APP_INVENTORY.md) / [DESIGN_BRIEF.md](DESIGN_BRIEF.md) / [DESIGN_SYSTEM.md](DESIGN_SYSTEM.md) / [UI_UX_AUDIT.md](UI_UX_AUDIT.md) / [REDESIGN_PLAN.md](REDESIGN_PLAN.md) / [CODEX_HANDOFF.md](CODEX_HANDOFF.md) / [AGENTS.md](../AGENTS.md)

---

## 1. 調査基準・情報優先順位と検証前提

本レポートは、以下の優先順位で全ソースコード・設定・アセット・既存ドキュメントを突合した結果である。

1. **実際に検証できたアプリの動作**:
   - `FoLog` / `FoLogWidgets` の iOS Simulator 向けビルド（`xcodebuild ... COMPILER_INDEX_STORE_ENABLE=NO ONLY_ACTIVE_ARCH=YES -jobs 2 build`）は **`BUILD SUCCEEDED`** を確認済み（ソース変更ゼロ）。
   - **Simulator 実画面起動・スクリーンショット・実機専用機能はすべて「未確認」**（詳細は第6章）。
2. **現在のソースコード・設定・アセット**: `FoLog/**/*.swift`, `FoLogWidgets/*.swift`, `project.yml`, `FoLog.xcodeproj/project.pbxproj`, `FoLog.entitlements`, `Assets.xcassets`, `scripts/render_icon.swift`, `web/auth/*`, `supabase/*` を直接精査。
3. **既存ドキュメント**: リポジトリ内の全 `.md` / `.txt`（全55件＋未追跡 `2026-11-01-*` 配下）を探索・照合。
4. **未コミット変更の保護**: 調査開始前から存在するトラック済み変更15件（`design-qa.md` の `2026-11-01 — 設定画面` 追記を含む）および未追跡ディレクトリ/ファイル3件（`docs/design-implementation/2026-11-01-*`）は一切破棄・上書きしていない。

---

## 2. 調査した全既存ドキュメント・関連参照一覧

### 2.1 ルート配下

| パス | 言語 | 役割 | 同期前の状態・課題 |
|---|---|---|---|
| `AGENTS.md` | JA | 作業ルール・UI文言原則・検証分離・未コミット保護 | ルール正本（**変更禁止**）。コード側に本ルール違反が複数存在（第3.3節参照）。 |
| `README.md` | JA | アプリ概要・使い方・端末内AI・友だち/グループ・開発手順 | `TodayFocusProgress` / `FoLogWidgets` / `FoLogIntents` の記載不足、`InviteAcceptView` の Apple ボタン残存との矛盾、`2026-11-01-*` や新正本へのリンク欠落。 |
| `design-qa.md` | JA | 時期別ビジュアルQAログ（10-10 Close Circle / 10-11 Setlog / 10-26 CLIP POP & Apple Music / 11-01 設定） | Close Circle 期の記述が現行仕様と誤認され得る構造、`2026-10-29-controls`・`2026-11-01-duration-slide`・`2026-11-01-friends-dialogs` 及び 11-18監査とのリンク欠落。 |

※ `GEMINI.md`, `DESIGN_BRIEF.md`, `DESIGN_SYSTEM.md`, `UI_UX_AUDIT.md`, `REDESIGN_PLAN.md`, `ARCHITECTURE.md`, `PLANS.md`, `CODEX_HANDOFF.md` は調査開始時点で未作成だった（今回の整理で `APP_INVENTORY.md`, `DESIGN_BRIEF.md`, `DESIGN_SYSTEM.md`, `UI_UX_AUDIT.md`, `REDESIGN_PLAN.md`, `CODEX_HANDOFF.md`, `DOC_IMPLEMENTATION_SYNC.md` を新設）。

### 2.2 `docs/` 配下および関連ファイル

| パス | 言語 | 役割 | ステータス・同期判定 |
|---|---|---|---|
| `docs/design.md` | JA | 初期 UX 設計意図（2026-10-07）＋友だち設計（10-11） | 配色・AI推論間隔・ストリーク未実装・招待UIに古い記述あり → **更新済み**。 |
| `docs/product/feature-discussion.md` | JA | 機能別壁打ちノート（「現状」と「案」を分離） | 複数箇所の「現状」が 10-26〜11-01 実装と乖離 → **「現状」のみ同期更新（案・論点は保持）**。 |
| `docs/product/focus-score.md` | JA | 10秒推論・停滞推定・集中スコア定義（2026-10-17） | `FocusRoomView` に「直近のAI処理」が未表示、タイムライン色衝突あり → **注記追記**。 |
| `docs/platform/ios27-siri.md` | JA | App Intents / Siri / ショートカット仕様（2026-10-18） | 「設定の『Siriとショートカット』」導線が 10-29 で削除済み → **注記追記**。 |
| `docs/iphone-duo-ui.md` | JA | iPhone Duo / リサイズ対応仕様（2026-10-21） | `TodayView` 2列対応が現行コードに未実装（1列のみ） → **現状と未実装計画を分離更新**。 |
| `docs/web-auth.md` | JA | Web パスキー認証仕様＆Apple移行計画（10-11, 10-27/28更新） | `InviteAcceptView` への Apple ボタン残存・`web/auth` 旧赤テーマ乖離を反映 → **注記追記**。 |
| `docs/focus-return-support.md` | JA | 戻る通知・Live Activity 仕様（2026-10-21） | 「勉強を再開」文言が実コード（「再開する」/「続きから始めよう」/「勉強に戻る」）と相違 → **同期更新**。 |
| `docs/privacy.md` | JA | データ保護・PrivacyInfo・動画/BGMの扱い（2026-10-26） | 実装と概ね一致（`InviteAcceptView` の未移行Appleボタンの注意のみ関連箇所へ整理）。**変更なし**。 |
| `docs/implementation-2026-10-11.md` | JA | 10-11 友だち・グループ・MLX実装記録 | 履歴スナップショット。現行「AI自動分類」・`450M/2B`・CLIP POP配色と相違 → **先頭に履歴注記追加**。 |
| `docs/design-exploration/2026-10-15-timelapse/README.md` | JA | タイムラプス3案（PEEL PLAY / TAPE DAY / CLIP POP） | 「未採用」記載のままだったが後に 03 CLIP POP が採用済み → **履歴ステータス注記追加**。 |
| `docs/design-implementation/2026-10-26-clip-pop/README.md` | JA | CLIP POP 初回実装記録 | 後にホームから「1回ごとのカード」削除・`TodayFocusProgress` 主役化・AI必須化 → **先頭に同期注記追加**。 |
| `docs/design-implementation/2026-10-29-controls/README.md` | JA | 操作・設定改善記録 | 「グループ絵文字36候補」は実コード最大19候補、26.5-73.5%スライドは11-01で置換済み → **先頭に同期注記追加**。 |
| `docs/design-implementation/2026-10-26-apple-music/README.md` | JA | MusicKit 連携・再生範囲選択仕様 | 現行コード（`AppleMusicPickerView.swift` 等）と一致。**変更なし**。 |
| `docs/design-implementation/2026-10-26-setup-flow/verification.md` | JA | 10-26 2ページ準備シート等の検証記録 | 10-29で1ページ化済み（時点検証記録として保持）。**変更なし**。 |
| `docs/design-implementation/2026-10-31-native-duration/README.md`, `2026-10-31-continuous-duration/README.md` | JA | 時間ピッカー試行履歴 | 11-01-duration-slide により置換済みの経緯記録。**変更なし**。 |
| `docs/design-implementation/2026-11-01-duration-slide/{README,release-fix}.md`, `2026-11-01-friends-dialogs/README.md`, `2026-11-01-settings/{README,design-qa}.md` | JA | 最新UI調整（未追跡・未コミット作業中） | 現行コードと一致。**変更禁止（保護対象）**。 |
| `docs/verification.md`, `docs/verification-2026-10-{27-backend,28-physical,29-repository}.md`, `docs/verification/2026-10-{17,18,21}-*/README.md` | JA | 時点別検証・DB・実機検証ログ | 時点スナップショットとしてそのまま保持。**変更なし**。 |
| `docs/design-exploration/2026-10-{08,10,15}/*` | EN/JA | 初期コンセプト探索・プロンプト | 未採用コンセプト（注：`2026-10-10/app-icon-final.png` を `scripts/render_icon.swift:10` が依然参照）。**変更なし**。 |
| `docs/design-implementation/2026-10-11/setlog-analysis.md` | JA | Setlog スクショ分析 | 過去分析記録として保持。**変更なし**。 |
| `docs/history/*.txt`, `docs/*device-build.txt`, `Native/llama-revision.txt`, `FoLog/Resources/*LICENSE*.txt`, `docs/{LFM,LLAMA}-LICENSE.txt`, `work/commit-cleanup-2026-10-29/physical-install.txt` | EN | ビルドログ・リビジョン・ライセンス | `docs/LFM-LICENSE.txt`・`LLAMA-LICENSE.txt` は `FoLog/Resources/` と重複。**変更なし**。 |
| **関連コード・スクリプト参照** | — | `scripts/render_icon.swift:10`, `FoLog/Resources/Models/manifest.json`, `web/auth/style.css:1`, `web/auth/brand.png` | アセット・設定ドリフトを検出（第3章）。**コード/資産は変更せず報告のみ**。 |

---

## 3. 発見した実装との食い違い・文書間矛盾・`AGENTS.md` との乖離

### 3.1 実装コード vs 既存ドキュメントの主な食い違い

| # | 項目 | 既存ドキュメントの記述 | 実際のコード・設定（根拠パス・行番号） | 対応（本同期 / 後続Codex） |
|---|---|---|---|---|
| 1 | タイムライン配色・凡例 | `focus-score.md`: 集中と停滞・別のことを色分け表示 | `RecordsView.swift:264-270, 305-307, 347-351`: `.focused` (`Palette.coral` `0.17,0.30,1`) と `.distracted`/`.away` (`Palette.accent` `0.15,0.27,0.94`) がほぼ同一の青。`legend` の色も `durationRow` と矛盾 | `P0-1`（`CODEX-01` で修正）＋ `focus-score.md` に注記 |
| 2 | 招待画面の認証方式 | `README.md:43`, `web-auth.md:7`: Apple entitlement を外しパスキーへ移行 | `InviteViews.swift:145-149`: `InviteAcceptView` のみ `SignInWithAppleButton` が残存。`FoLog.entitlements:1-3` は空 `<dict/>` | `P0-4`（`CODEX-04` で修正）＋ `README.md` / `web-auth.md` / `feature-discussion.md` に注記 |
| 3 | 集中中の AI 処理表示 | `focus-score.md:7,33`: 記録中は判定進行と直近のAI処理秒数を表示 | `TodayView.swift:287-380`: `FocusRoomView` は `FocusCoordinator.aiStatus` / `isAnalyzing` / `lastInferenceSeconds` を一切描画していない | `P1-1`（`CODEX-08` で修正）＋ `focus-score.md` に注記 |
| 4 | 設定の Siri 導線 | `ios27-siri.md:11`: 「設定の『Siriとショートカット』からショートカットアプリに進める」 | `SettingsView.swift`: 10-29-controls により削除済みで該当項目なし | `ios27-siri.md` に同期注記（導線復元要否は将来検討） |
| 5 | iPhone Duo 2列対応 | `iphone-duo-ui.md:15`: 「集中ホーム、記録中、友だち画面」が2列対応 | `TodayView.swift:306`, `FriendsView.swift:23` は `AdaptiveColumns` 対応済みだが、`TodayView.swift:34-50` は1列（`.readableContent()`）のみ | `iphone-duo-ui.md` に未実装計画として明記（`P1-9` / `CODEX-16`） |
| 6 | 戻る操作のボタン文言 | `focus-return-support.md:13`: 「『勉強を再開』で記録を続ける」 | `TodayView.swift:345` は `"再開する"`、`FocusGuardSetupView.swift:61` は `"続きから始めよう"`、`FoLogFocusWidget.swift:108` は `"勉強に戻る"` | `focus-return-support.md` を実文言へ同期 |
| 7 | グループ絵文字候補数 | `feature-discussion.md` G02: 「6候補」 / `2026-10-29-controls/README.md:15`: 「36候補」 | `GroupViews.swift:167-182`: `GroupEmojiChoices` は最大**19候補**（履歴教科最大7＋固定12）＋任意1文字入力 | `feature-discussion.md`・`2026-10-29-controls/README.md` を実数へ同期 |
| 8 | 1週間ストリーク表示 | `docs/design.md:18`: 「1分以上取り組んだ日をここ1週間に表示」 | `RecordsView.swift:177-190`: 過去7日間の棒グラフ（分数）のみで、達成日バッジ等は未実装 | `docs/design.md` に「未実装の計画」と明記 |
| 9 | 配色とAIモデル名 | `docs/design.md:25,31`, `implementation-2026-10-11.md:10-12`, `feature-discussion.md` A07: 「コーラルと太陽の黄色」「1分ごと」「450M/1.6B/3B」 | `FocusDesign.swift:4-24` は青・黄色、`FocusCoordinator.swift:65` は 10秒、`AIModelPolicy.swift:32-42` は `450M (MLX)` / `LFM3-VL-2B (GGUF)` | `docs/design.md` / `implementation-2026-10-11.md` / `feature-discussion.md` を同期 |
| 10 | ホーム構成と振り返り文言 | `2026-10-26-clip-pop/README.md:13`, `feature-discussion.md` F02/R01/S04 | `TodayView.swift:35-67` は `TodayFocusProgress`＋単一サマリ行、「撮る」で直接開始、`ReflectionView` は `"評価せずに進む"` (`RecordsView.swift:45`)、`"活動を共有"` は `SettingsView.swift:56` | `2026-10-26-clip-pop/README.md` / `feature-discussion.md` を同期 |
| 11 | カメラオフ時のAI必須ガード | `FocusCoordinator.swift:138`: `"AI未インストール · 時間のみ記録"` / `README.md:9`: 「動画を残すは任意」 | `TodayView.swift:60`, `TodayView.swift:265` (`SessionSetupView`), `FocusCoordinator.swift:96`: `cameraEnabled == false` でも AI未準備なら開始不可（`:138` は到達不能デッドコード） | `README.md` に現状注記、`P1-8`（`CODEX-15` で解消予定） |
| 12 | 時間スライド方式 | `2026-10-29-controls/README.md:43-51`: 26.5-73.5% ヒステリシス＋ガラス黄色ボタン | `FocusDesign.swift:297-377` (`2026-11-01-duration-slide`): 固定ラベル＋マスク、`DurationDragPosition` 線形 `.rounded()`、不透明 `KeyButton` | `2026-10-29-controls/README.md` 先頭に置換注記 |

### 3.2 アセット・スクリプト・Web設定のドリフト（報告のみ・コード非変更）

- **`scripts/render_icon.swift:10`**: 旧 Close Circle アイコン `docs/design-exploration/2026-10-10/app-icon-final.png`（MD5 `a7471064...`）を参照しており、現行 CLIP POP アイコン `AppIcon.png`（MD5 `c7f771e9708f2a14bfa6472daeed57e2`）と不一致。
- **`FoLog/Resources/Models/manifest.json`**: 旧モデル `LiquidAI/LFM2.5-VL-3B-GGUF` を定義したまま残存（Swiftコードからは未参照、`scripts/*.py` のみ使用）。
- **`web/auth/style.css:1` & `web/auth/brand.png`**: 旧 Close Circle 赤アクセント（`#b8402b`）と旧アイコン（MD5 `0e7f13f1e0e6707a8a32a454c3a10b80`）のまま（`P2-7` / `CODEX-24` で整理対象）。
- **`FoLogWidgets/FoLogFocusWidget.swift:65`**: `islandAccent = Color(red: 1, green: 0.65, blue: 0.42)` が旧ピーチ色のまま（`P1-9` / `CODEX-16`）。

### 3.3 `AGENTS.md` との乖離（`AGENTS.md` は未変更・コード側違反を報告）

`AGENTS.md` の内容・意味は一切変更していない。一方で、現行 Swift コード内に以下の `AGENTS.md` 違反・緊張関係を確認した：

1. **内部開発フォルダ名のUI露出（明確な違反）**: `FoLog/Views/SettingsView.swift:339` `LicenseView.text(_:)` のフォールバック文言が `"ライセンスはプロジェクトのdocsフォルダーにも同梱しています。"` となっており、`AGENTS.md` の「実装方法、開発上の制約を、そのまま製品のUIへ表示しない」に反する（`P1-9` / `CODEX-16` で修正）。
2. **「勉強」固定・状態の断定（緊張関係）**: `FoLog/Models/SocialModels.swift:15`（`.focusing` デフォルト `"集中してる"`）・`FoLog/LiveActivity/FocusActivityAttributes.swift:16`（`"集中中"`）・`FoLogFocusWidget.swift:108`（`"勉強に戻る"`）・`FocusReminderService.swift:79`（`"勉強に戻ろう"`）が、カメラ/AIオフ時や読書・制作など勉強以外の教科でも一律に「集中中」「勉強」と表示する。
3. **大きな絵文字の多用（検討要）**: `InviteViews.swift:141` で `72pt` の絵文字（`🤝` / `🌱`）をヒーローアイコンとして使用し、`FriendsView.swift:127-130`・`GroupViews.swift:237-239` では生の絵文字をリアクションボタンに用いている（`AGENTS.md` の「絵文字は控えめに使い」と意図を要照合）。

---

## 4. 更新した文書と変更内容一覧

| ファイル | 変更種別 | 主な変更内容 |
|---|---|---|
| `CODEX_HANDOFF.md` | **新規作成** | `GPT-6.2 Sol` 向け実装計画（`CODEX-01`〜`CODEX-25`）、変更禁止事項、ビルド/UIテスト検証手順、実装後ドキュメント照合手順、開始プロンプト。 |
| `DOC_IMPLEMENTATION_SYNC.md` | **新規作成** | 本ファイル（全既存文書調査・食い違い一覧・更新履歴・残置差異・未確認事項）。 |
| `README.md` | **更新** | 使い方に `TodayFocusProgress`・Live Activity・Siri App Intents を反映、カメラオフ時のAI準備現状と `InviteAcceptView` 残課題を明記、`2026-11-01-*` および7本の正本文書へリンク追加。 |
| `design-qa.md` | **更新** | 既存の未コミットセクション（`2026-11-01 — 設定画面`）を**完全保持**した上で、冒頭に Close Circle/Setlog が過去記録である注記を追加、末尾に `2026-10-29〜11-01` 資料および 11-18 監査文書へのリンクと残課題・未確認注記を追加。 |
| `docs/design.md` | **更新** | 1週間ストリークを「未実装の計画」と明記、配色（CLIP POP 青・黄）とAI間隔（10秒）を現行仕様へ同期、友だち・グループ招待面の現状（`SocialDialogFrame` 移行と `GroupDetailView` `P0-3` 残存）を追記。 |
| `docs/product/feature-discussion.md` | **更新** | 既存の「論点」「案」「決定メモ」を保持し、全体表・`F02`・`A07`・`R01`・`S04`・`G02`・`U01` の「現状」記載を 10-26〜11-01 実装に合わせて同期。 |
| `docs/product/focus-score.md` | **更新** | `FocusRoomView` に「直近のAI処理」が未表示である点（`P1-1`）と、`FocusTimeline` の色衝突・凡例不一致（`P0-1`）の同期注記を追記。 |
| `docs/platform/ios27-siri.md` | **更新** | 設定画面の「Siriとショートカット」導線が `2026-10-29` で削除済みであること、及び `RootView.handleSystemRequest()` 競合（`P1-1`）の注記を追加。 |
| `docs/iphone-duo-ui.md` | **更新** | `FocusRoomView`・`FriendsView` の2列実装済みと、`TodayView` の2列未実装（「未実装の計画 / P1-9」）を分離明記。 |
| `docs/web-auth.md` | **更新** | `InviteAcceptView` の `SignInWithAppleButton` 残存（`P0-4`）と `web/auth/` の旧赤アクセント乖離（`P2-7`）の同期注記を追加。 |
| `docs/focus-return-support.md` | **更新** | 「勉強を再開」を実コードの表示文言（`"再開する"` / `"続きから始めよう"` / `"勉強に戻る"` / `"勉強に戻ろう"`）へ同期し、`P0-2` / `P1-9` を参照。 |
| `docs/implementation-2026-10-11.md` | **更新** | 冒頭に 2026-10-11 時点の過去記録である旨の履歴ステータス注記（現行の「AI自動分類」・`450M/2B`・CLIP POP配色への置換）を追加。 |
| `docs/design-exploration/2026-10-15-timelapse/README.md` | **更新** | 冒頭に「作成時は未採用だったが、2026-10-26 に `03 CLIP POP` を採用・実装（`01`/`02` は未実装提案）」の履歴ステータス注記を追加。 |
| `docs/design-implementation/2026-10-26-clip-pop/README.md` | **更新** | 冒頭に 10-29〜11-01 でのホーム構成変化（`TodayFocusProgress` 主役化・単一動画サマリ化・AI必須化）の同期注記を追加。 |
| `docs/design-implementation/2026-10-29-controls/README.md` | **更新** | 冒頭に `2026-11-01` 置換箇所（時間スライド・下部バー・設定・友だちモーダル）および絵文字候補数実数（36ではなく最大19＋任意1文字）の同期注記を追加。 |

---

## 5. 意図的に残した差異・履歴とその理由

1. **`docs/verification/2026-10-*`・`docs/verification-2026-10-{27,28,29}-*.md`・`docs/verification.md`・`docs/history/*.txt`**:
   - **理由**: 特定日時のテスト結果・デバイス検証記録・DB作業証跡であり、当時の事実を書き換えると証跡の信頼性が失われるためそのまま保持した。
2. **`docs/product/feature-discussion.md` の「論点」「案」「決定メモ」「検証残件」および `docs/design-exploration/` 配下**:
   - **理由**: 未採用案や将来の検討材料を誤って削除しない方針（R1/R3）に従い、「未実装の計画」「過去の検討案」として区別して保持した。
3. **`docs/design-implementation/2026-11-01-*`（未追跡）および既存の未コミット変更15ファイル**:
   - **理由**: 調査開始前からユーザーが作業中の最新UI変更であり、保護対象のため無変更で維持した。
4. **`AGENTS.md`**:
   - **理由**: プロジェクト作業規約の正本であり、勝手な改変禁止ルールに従い一切編集せず、コード側との乖離のみ第3.3節で報告した。
5. **コード・アセット・設定ファイル内のバグ・ドリフト（`P0-1`〜`P2-8`, `render_icon.swift`, `manifest.json`, `web/auth/`）**:
   - **理由**: 本フェーズはドキュメント整備のみに限定されており、ソース・資産変更禁止（R4）のため修正せず、[CODEX_HANDOFF.md](CODEX_HANDOFF.md) のタスクへ引き継いだ。

---

## 6. 未確認事項（「未確認」）

本調査・同期時点において、以下は環境制約および調査範囲（非実機・非実画面）により **「未確認」** である：

| 分類 | 未確認項目 | 理由・制約 |
|---|---|---|
| **Simulator 実画面・レイアウト** | Light / Dark Mode 実描画、iOS 26/27 Liquid Glass の実際の透過合成、Dynamic Type（特に AX1〜AX5）の折返し、VoiceOver 実読み上げ、全画面スクリーンショット比較 | ローカル環境の登録済み Simulator 実体がディスク上になく（`NSPOSIXErrorDomain Code=2`）、ホスト SSD 空き容量約 1.2〜2.0 GiB 逼迫のため新規 Simulator コンテナ作成・起動を実施しなかった。 |
| **実機カメラ・録画** | 背面カメラ撮影（`CameraService.swift:73` はシミュレータで `false` 返却）、5秒間隔 720×1280 タイムラプス書き込み、バックグラウンドセグメント結合（`ClipSegmentJoiner`）、サーマルスロットリング自動停止・復帰 | 実機未接続・ハードウェア依存。 |
| **オンデバイス AI 推論** | `MLXService`（450M）/ `GGUFService`（LFM3-VL-2B）の実機メモリ消費、推論所要時間、日本語プロンプト＋GBNF制約の判定精度（`LFMService.swift:32,139` はシミュレータでエラー返却） | 実機 GPU/Metal 依存・モデル重み未配置。 |
| **Apple Music / BGM** | `MusicKit` サブスクリプション判定、日本ストアチャート/検索、実機同期再生、外部音源ファイルの書き出し品質 | Apple Music App Service 設定・実機確認が必要。 |
| **認証・ソーシャル通信** | Vercel + Supabase Passkey 登録/ログイン/メール復旧/アカウント削除、`InviteAcceptView` の `SignInWithAppleButton` 実挙動、2台間での招待・共有・20秒ポーリング・150秒プレゼンス失効・いいね/リアクション・ブロック/報告 | 本番通信・実アカウント・実機 Face ID / Safari コールバック未実施。 |
| **OS連携機能** | Lock Screen / Dynamic Island の Live Activity 実表示、ローカル通知タップによるコールドスタート遷移、Siri / Spotlight 音声起動、Share Sheet からの他アプリ受け渡し | 実機・Simulatorランタイム未起動のため未確認。 |
