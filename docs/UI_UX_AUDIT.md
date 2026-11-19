# FoLog UI/UX 多角的監査レポート (`UI_UX_AUDIT.md`)

**対象リポジトリ**: `/Users/okazaki_itaru/Documents/ChatGPT/FoLog`  
**監査日**: 2026-11-18  
**監査チーム視点**:
- **Agent A (SwiftUI Architecture)**: 状態管理・ナビゲーション構造・パフォーマンス・並行性
- **Agent B (Visual UI Design)**: レイアウト・余白・配色・コントラスト・タイポグラフィ・デザインシステム統一感
- **Agent C (UX & Accessibility)**: ユーザーフロー・操作手数・エラー/空状態/ローディング・Dynamic Type・VoiceOver・タップ領域
- **Agent D (Independent Reviewer / HIG & `AGENTS.md` 準拠)**: Apple Human Interface Guidelines 適合・`AGENTS.md` 文言/設計原則遵守・事実検証

> **検証状態の区別**:
> - **確認済み（ビルド）**: `xcodebuild` Debug iphonesimulator ビルド成功 (`BUILD SUCCEEDED`)
> - **確認済み（コード）**: 全 SwiftUI View / Service / Model / Widget / Asset / Entitlements ソースコード直接確認
> - **「未確認」**: Simulator 実画面レンダリング・スクリーンショット（登録済み Simulator データ欠損 + SSD 空き容量約 1.2〜2.0 GiB 制約のため）、実機カメラ・発熱制御・オンデバイス AI 推論・MusicKit 実再生・Passkey/Sign in with Apple 実通信・Live Activity 実機表示・Siri/通知コールドスタート実挙動

---

## 1. 4視点サマリー（多角的監査の総評）

| 視点 | 評価概要 | 主な発見 |
|---|---|---|
| **Agent A (SwiftUI Architecture)** | モダンな `@Observable` + SwiftData + Swift Concurrency 基盤だが、状態更新粒度とモーダル調停に構造欠陥がある。 | `NavigationSplitView` の `selection` と `NavigationLink` 競合 (`P0-5`)、1Hz 更新による無効化ストーム (`P0-6`)、メインスレッド同期画像デコード・毎打鍵保存 (`P0-7`)、`RootView` プレゼンテーション/アラート競合 (`P1-1`)、`FriendsView` `.task` 再起動漏れ (`P1-6`)。 |
| **Agent B (Visual UI Design)** | CLIP POP の青×黄ビジュアルは魅力的だが、過去ピボットの残骸と固定色による Dark Mode 破綻が残存。 | `FocusTimeline` の青色衝突 (`P0-1`)、`Palette.butter` カード上の白文字 (`P0-2`, `P0-3`)、Dark Mode 固定青の低コントラスト・Widget 旧ピーチ色・CTA スタイル混在 (`P1-9`)、余白/角丸トークン不在 (`P2-1`)。 |
| **Agent C (UX & Accessibility)** | 短く優しい日本語表現と `ReduceMotion` 配慮は高評価。ただしエラー伝達・誤操作防止・A11y 細部に抜けが多い。 | 集中中アラート隠蔽 (`P1-1`)、保存失敗時誤アラート (`P1-2`)、Apple Music 共有ボタン無言消失 (`P1-3`)、9箇所の 44pt 未満タップ領域 (`P1-4`)、ブロック/報告の確認なし実行 (`P1-5`)、VoiceOver ラベル欠落 (`P1-7`)、フロー矛盾 (`P1-8`)。 |
| **Agent D (HIG & `AGENTS.md`)** | 全体的に `AGENTS.md` のトーンに合うが、エンタイトルメント不整合と内部開発用語露出の違反が一部存在。 | `InviteAcceptView` の未認可 `SignInWithAppleButton` (`P0-4`)、`LicenseView` の `"docsフォルダー"` 文言露出 (`P1-9`)、カメラオフ時の AI 必須強制 (`P1-8`)、Widget/通知の `"勉強"` 固定文言 (`P1-9`)。 |

---

## 2. 主要画面別評価サマリ

| 画面 / コンポーネント | 良い点（維持すべき要素） | 主な課題・該当 Issue ID |
|---|---|---|
| **`RootView` (`FoLogApp.swift`)** | `ja_JP`・`.fontDesign(.rounded)` の一括適用、URL/Intent ルーティング設計。 | `.fullScreenCover` 背後の `.alert` 隠蔽、コールバック登録順レース、ローカルシートとの競合 (`P1-1`)。バックグラウンド presence の保護不足 (`P1-6`)。 |
| **`WelcomeView` (`WelcomeView.swift`)** | 3機能デモ切替、`ReduceMotion` / `paused` 制御、横幅・AXサイズ分岐。 | Step 2/3 の「次へ/はじめる」と「あとで」が同一分岐 (`P1-8`)、ライブ `WelcomeFriendsDemo` (`:329, 482-528`) の `SunMark` 残存 & デッドコード `WelcomeTimerDemo`/`WelcomeRecordDemo` 残存 (`P2-6`)、24pt 固定ヘッダー (`P2-2`)。 |
| **`TodayView` + `SessionSetupView` (`TodayView.swift`)** | `TodayFocusProgress` のロールアップ演出、`FocusDurationPicker` の滑らかな追従。 | 1Hz の `@Query` 全件走査 (`P0-6`)、カメラオフでも「撮る」表示 & `starting` 中ローディング不在 & カメラオフでも AI 必須 (`P1-8`)、透明 `safeAreaInset` 重なり & 1列固定 (`P1-9`)、`SessionSetupView` ピッカーラベル非表示 (`P1-8`)。 |
| **`FocusRoomView` + `FocusReturnCard` (`TodayView.swift`, `FocusGuardSetupView.swift`)** | `AdaptiveColumns` 2列化、終了確認ダイアログ。 | **`FocusReturnCard` Dark Mode 判読不能 (`P0-2`)**、1Hz 全体再評価 (`P0-6`)、エラーアラート不在・`aiStatus`/目標到達フィードバック不可視 (`P1-1`)、`休憩` 無効時の見た目不変・プレビュー目アイコン常時表示・カメラ拒否時「設定を開く」不在 (`P1-8`)。 |
| **`ReflectionView` (`RecordsView.swift`)** | 3ステップ段階遷移、`RatingPicker` の親しみやすい天気メタファー。 | `.interactiveDismissDisabled()` 欠如・動画なしでも「動画を編集」CTA・Step 2 ツールバー二重化 (`P1-8`)、compact 64pt 固定 (`P2-2`)、`RatingPicker` `fixedSize()` (`P2-2`)。 |
| **`RecordsView` + `SessionDetailView` + `FocusReportView` + `CorrectionView` (`RecordsView.swift`)** | 推定の限界を伝える注釈、手動訂正機能、7日間棒グラフ。 | **`FocusState` 青色衝突 & 凡例矛盾 (`P0-1`)**、**2ペイン時 `ClipDetailView` 不達 (`P0-5`)**、44pt 未満 `"共有を取り消す"` (`P1-4`)、Dark Mode 固定青コントラスト不足 (`P1-9`)、VoiceOver 不足 (`P1-7`)、セパレータ不整合 (`P2-8`)。 |
| **`ClipDetailView` + `ClipPlayerSurface` + `AppleMusicPickerView` + `MusicExcerptEditor` (`ClipViews.swift`, `AppleMusicPickerView.swift`)** | ダブルタップいいね、ステッカー演出、Apple Music 区間リピート設計。 | **同期画像デコード・毎打鍵保存・ステッカーが `caption` 非反映・200ms ポーリング (`P0-7`)**、Apple Music 時共有無言消失・ローカル音源名非表示・教科ボタン文言不一致 (`P1-3`)、44pt 未満多数 (`P1-4`)、大画面縦オーバーフロー (`P1-9`)、BGM ヘッダー AX 崩れ (`P2-2`)。 |
| **`FriendsView` (`FriendsView.swift`)** | パスキー移行、ダブルタップいいね、緩い活動共有表現。 | ブロック/報告確認なし即時実行・解除 UI なし・`errorMessage` 競合 (`P1-5`)、`.task` `id:` 欠落 (`P1-6`)、リアクション面不統一・選択状態なし (`P1-10`)。 |
| **`GroupDetailView` + `CreateGroupView` (`GroupViews.swift`)** | 教科履歴に応じた絵文字候補、脱退確認ダイアログ。 | **`GroupDetailView` 招待カード Dark Mode 判読不能 (`P0-3`)**、ブロック/報告確認なし・`.alert` 欠落 (`P1-5`)、ロード中/空状態なし・二重 `refresh()` (`P1-6`)、VoiceOver 欠落 (`P1-7`)、`SocialDialogFrame` 非スクロール (`P1-9`)。 |
| **`InviteAcceptView` + `FriendInviteView` + `QRScannerSheet` (`InviteViews.swift`, `FriendsView.swift`)** | QRコードの白縁確保・明確な招待説明。 | **`SignInWithAppleButton` & 空 entitlements (`P0-4`)**、`SocialDialogFrame` スクロール不可 (`P1-9`)、`QRScannerSheet` 二重タイトル (`P2-4`)。 |
| **`SchedulesView` + `ScheduleEditor` (`SchedulesView.swift`)** | `.calendarSheet()` 部分高さ、スワイプ削除。 | **保存失敗時も `"予定は保存しました"` アラートで閉じてしまう (`P1-2`)**、曜日ボタン背景同化 (`P1-9`)、曜日 VoiceOver 1文字・トグル (`P1-7`)、16pt 固定フォント (`P2-2`)。 |
| **`SettingsView` + 各種シート (`SettingsView.swift`, `FocusGuardSetupView.swift`, `AIModelView.swift`)** | 丁寧なプライバシー説明、統一目標ウィール。 | 共有 `errorMessage` 競合 (`P1-5`)、`AIInstallRequiredView` (`AIModelView.swift:42-58`) のカメラオフ時必須ガード (`P1-8`) & 二重見出し継承 (`P2-4`)、プロフィール行汎用アイコン・`LicenseView` `"docsフォルダー"` 露出 (`P1-9`)、目標ウィール初期キャプチャ & 破棄 (`P2-3`)、二重見出し & `.readableContent()` 漏れ (`P2-4`)、サーバープロフィール未同期 (`P2-5`)。 |
| **`FoLogFocusWidget` (`FoLogFocusWidget.swift`)** | 期限切れ時の自動中立表示、Dynamic Island 3形態網羅。 | 旧ピーチオレンジ `islandAccent`・`"勉強に戻る"` 固定文言 (`P1-9`)。 |

---

## 3. 全問題一覧（Canonical Issue Registry `P0-1..P2-8`）

### P0（致命的：視認不能・機能破綻・データ表示不整合・深刻なパフォーマンス劣化）

| ID | 問題タイトル | 根拠ファイル・行番号 | 詳細・検証状態 |
|---|---|---|---|
| **P0-1** | `FocusTimeline` & `FocusReportView` の「集中」と「別のこと・離席」色衝突および凡例矛盾 | `FoLog/Views/RecordsView.swift:264-270, 305-308, 347-351, 366-380` | `.focused` が `Palette.coral` (`0.17,0.30,1`)、`.distracted`/`.away` が `Palette.accent` (`0.15,0.27,0.94`) でほぼ同じ青。さらに `legend` は「停滞・別のこと」をグレーと表示し `durationRow` と矛盾。（コード確認済み / 実画面 **未確認**） |
| **P0-2** | Dark Mode における `FocusReturnCard` (`Palette.butter`) 上の文字判読不能 | `FoLog/Views/FocusGuardSetupView.swift:55-69` | 明色固定の `Palette.butter` 背景に対し文字色指定がなく、`Palette.ink`（Dark で白）/ `Palette.secondary`（薄灰）が乗るため約 1.18:1 のコントラストになり読めない。（コード確認済み / 実画面 **未確認**） |
| **P0-3** | Dark Mode における `GroupDetailView` 招待カード (`Palette.butter`) 上の文字判読不能 | `FoLog/Views/GroupViews.swift:244-250` | `Card(color: Palette.butter)` に `.foregroundStyle(.black)` 指定が欠落（`AIModelView.swift:23` との実装漏れ）。（コード確認済み / 実画面 **未確認**） |
| **P0-4** | `InviteAcceptView` の未認可 `SignInWithAppleButton` 残存と認証不整合 | `FoLog/Views/InviteViews.swift:145-149`, `FoLog/FoLog.entitlements:1-3`, `FoLog/Views/FriendsView.swift:33-36` | `FriendsView` は Web パスキー移行済みで `FoLog.entitlements` は空 `<dict/>` にもかかわらず、`InviteAcceptView` のみ `SignInWithAppleButton`（`.black` 固定）を残存。（コード確認済み / 実通信 **未確認**） |
| **P0-5** | `RecordsView` の `NavigationSplitView` 混在と 2ペイン時の動画詳細不達 | `FoLog/Views/RecordsView.swift:118-165` | `List(selection: $selectedSessionID)` と `NavigationLink` を混在させ、`detail:` (`:160-161`) は `SessionDetailView` のみ返すため 2ペイン時に `ClipDetailView` へ遷移しない。（コード確認済み / 実画面 **未確認**） |
| **P0-6** | `FocusCoordinator.tick()` 毎秒更新による View 無効化ストーム & `body` 全件走査 | `FoLog/Services/FocusCoordinator.swift:140-166`, `FoLog/Views/TodayView.swift:9,28-33,287-368`, `FoLog/Views/RecordsView.swift:108-115` | 1Hz の `elapsed` / `active.activeSeconds` 更新が `FocusRoomView` 全体（カメラプレビュー含む）と `@Query` 全件 `filter`/`reduce` を毎秒再評価。`Int(elapsed) % 10 == 0` もスリープジッターで飛ぶ恐れ。（コード確認済み / 実機負荷 **未確認**） |
| **P0-7** | `ClipThumbnail` メインスレッド同期デコード・毎打鍵 `save()`・ステッカー未反映 | `FoLog/Views/ClipViews.swift:6-18, 119-129, 249, 409-415` | `ClipThumbnail` が `@MainActor` `.task` で `UIImage(contentsOfFile:)` 同期実行。`captionBinding` が 1文字変更ごとに `context.save()`＋無言 160文字切り捨て。`ClipPlayerSurface` の `title:` が編集後 `caption` ではなく `suggestedCaption` 固定。200ms ポーリング使用。（コード確認済み / 実機 I/O **未確認**） |

### P1（高：エラー伝達欠落・重大 UX 阻害・誤操作・Tap Target / VoiceOver 不備）

| ID | 問題タイトル | 根拠ファイル・行番号 | 詳細・検証状態 |
|---|---|---|---|
| **P1-1** | `FocusRoomView` 中エラー隠蔽・`aiStatus`/目標到達不可視・`ScheduleService` 登録レース・起動競合 | `FoLog/App/FoLogApp.swift:57,69,71,105-106,132-136`, `FoLog/Views/TodayView.swift:287-380`, `FoLog/Services/FocusCoordinator.swift:131,165,334` | `.fullScreenCover` 中は親 `RootView` の `.alert` が表示されない。`aiStatus` / `isAnalyzing` / `lastInferenceSeconds` / 目標到達が `FocusRoomView` に未表示。`await focus.attach` 後に `onOpen` 登録。`handleSystemRequest` がローカルシートと競合。（コード確認済み / 実通知起動 **未確認**） |
| **P1-2** | `ScheduleEditor` 保存失敗時の「予定は保存しました」誤表示アラート | `FoLog/Views/SchedulesView.swift:76, 82-83` | `errorMessage` 用 `.alert` のタイトルが `"予定は保存しました"` 固定かつボタン `"閉じる"` が `dismiss()` を呼ぶため、保存失敗しても保存成功と誤認させて閉じる。（コード確認済み / 実画面 **未確認**） |
| **P1-3** | Apple Music 選択時の共有ボタン無言消失・ローカル音源状態非表示・教科ボタン文言ズレ | `FoLog/Views/ClipViews.swift:276, 296-323` | `appleMusic != nil` で「共有」ボタンが理由説明なく消失。ローカル音声（`music != nil`）選択中のファイル名/状態が表示されない。`editingSubject` ボタンのラベルが `suggestedCaption`（例 `"数学タイム ✏️"`）になっている。（コード確認済み / MusicKit **未確認**） |
| **P1-4** | 9箇所の 44×44pt 未満タップ領域 | `ClipViews.swift:103,276,300,303,327,333`, `AppleMusicPickerView.swift:112,137`, `RecordsView.swift:220` | `曲をスキップ`, `editingSubject`, `外す`, `曲を選ぶ/変更`, `もう一度`, `判定を直す`, `Apple Music` リンク, `曲を聴く`, `共有を取り消す` がパディング/`minHeight: 44` なし。（コード確認済み / 実画面 **未確認**） |
| **P1-5** | ブロック/報告の確認なし即時実行・解除 UI 不在・`social.errorMessage` 競合 | `FriendsView.swift:88-89,46`, `GroupViews.swift:222-223`, `SettingsView.swift:92`, `SocialService.swift:63,340` | 「ブロック」「問題を報告」に確認ダイアログがなく1タップ実行。ブロック解除画面なし。複数画面が単一 `social.errorMessage` を監視しアラート競合。`GroupDetailView` には `.alert` 自体がなく、報告成功も `errorMessage` に代入。（コード確認済み / 実通信 **未確認**） |
| **P1-6** | `FriendsView` `.task` 再起動不備・`GroupDetailView` ロード/空状態欠落 & 二重通信・BG 保護不足 | `FriendsView.swift:42`, `GroupViews.swift:214,228,260,267`, `FoLogApp.swift:125` | `.task` に `id: social.userID` がなくログイン後に20秒更新が開始されない。`GroupDetailView` は取得完了まで `0人のグループ` 表示・空ログ表示なし・`social.refresh()` 重複呼出。BG 移行時の `presence` が `beginBackgroundTask` 外。（コード確認済み / 実通信 **未確認**） |
| **P1-7** | 複数画面の VoiceOver ラベル・値・ヒント不足 | `GroupViews.swift:216,224,238`, `ClipViews.swift:276,344`, `SchedulesView.swift:19,63`, `RecordsView.swift:208,319,330`, `TodayView.swift:332,365` | メンバーメニュー/リアクション/`ellipsis`/サムネリンクにラベル欠落、曜日1文字 `"日"` 読み、プレビュー切替に `accessibilityValue` なし、未算出 `"—"` の読み上げ対策なし等。（コード確認済み / VoiceOver 実聴取 **未確認**） |
| **P1-8** | オンボーディング重複・ホーム/設定/部屋/振り返りのフロー矛盾 | `WelcomeView.swift:114,126-133`, `TodayView.swift:60,62,134-144,257-259,322,349-350,365`, `RecordsView.swift:47,51-63`, `FocusGuardSetupView.swift:49` | `次へ/はじめる` と `あとで` が同一遷移。動画OFFでもホームが `"撮る"`＋`video.fill` 且つ AI 必須。開始中スピナーなし。`SessionSetupView` ピッカーラベル非表示。`FocusRoomView` 無効 `"休憩"` が薄くならず目アイコンも常時表示・権限拒否時設定導線なし。`ReflectionView` スワイプ閉じ可能・動画なしでも `"動画を編集"`・Step 2 ツールバー混在。（コード確認済み / 実画面 **未確認**） |
| **P1-9** | Dark Mode 固定青低コントラスト・Widget 旧色/固定文言・大画面崩れ・内部パス露出 | `RecordsView.swift:305,307,348`, `FoLogFocusWidget.swift:39,65,108`, `FocusActivityAttributes.swift:18`, `FocusReminderService.swift:79`, `ClipViews.swift:74,336`, `SchedulesView.swift:56-69`, `InviteViews.swift:23-54`, `TodayView.swift:34-69`, `FocusDesign.swift:78-137`, `SettingsView.swift:30,339` | 固定青 `Palette.accent`/`coral` の Dark 背景低コントラスト。Widget 旧ピーチ色 & Dynamic Island/Lock Screen での `"勉強に戻る"` 固定。`ClipPlayerSurface` 大画面縦溢れ。`ScheduleEditor` 曜日ボタン同化。`SocialDialogFrame` スクロールなし。`TodayView` 下部透明隙間 & 1列固定。CTA スタイル不統一。`SettingsView` 汎用アイコン & `LicenseView` `"docsフォルダー"` 露出（`AGENTS.md` 違反）。（コード確認済み / 実画面 **未確認**） |
| **P1-10** | `CameraService.frame()` タイムアウト競合・`CIContext` 毎回生成・ソーシャルヘッダ/リアクション不統一 | `CameraService.swift:126-135,151`, `FriendsView.swift:54,71,123-131`, `GroupViews.swift:233-241` | `frame()` の 3秒タイマーがトークンなしのため次リクエストを誤タイムアウトさせ得る。推論ごとに `CIContext` 新規生成。`heart` と `.controlSurface()` 絵文字の面不統一・送信済み状態不明・ヘッダ `+` ボタン形態混在。（コード確認済み / 実機カメラ **未確認**） |

### P2（中〜低：トークン化・Dynamic Type・設定の細部・デッドコード整理）

| ID | 問題タイトル | 根拠ファイル・行番号 | 詳細・検証状態 |
|---|---|---|---|
| **P2-1** | 余白・角丸トークンの不在および `Palette.coral` の誤命名 | `FoLog/Design/FocusDesign.swift:4-24` ほか全 View | 外側余白 `18..28`、角丸 `5..36`（14種）がアドホック定義。`Palette.coral` が青色。（コード確認済み） |
| **P2-2** | Dynamic Type 拡大時の折返し・固定サイズ・縮尺不整合 | `ClipViews.swift:296`, `FocusGuardSetupView.swift:12`, `FocusDesign.swift:366,370`, `RecordsView.swift:96,279,320`, `SchedulesView.swift:63`, `TodayView.swift:208,214`, `WelcomeView.swift:228` | BGM ヘッダ・通知行の横並び衝突、`FocusDurationPicker` 58pt 固定、`compact` スコア 64pt 固定（非 compact `scoreSize` 上限なし）、曜日 16pt 固定、`TodayFocusProgress` 数字/`"分"` 縮尺差、`RatingPicker` `fixedSize()`、Welcome 24pt 固定。（コード確認済み / AX 実画面 **未確認**） |
| **P2-3** | `SettingsGoalEditor` 初期値キャプチャと未保存変更の無言破棄 | `FoLog/Views/SettingsView.swift:24, 41, 133-138, 190-196`, `FoLog/Design/FocusDesign.swift:173` | `init` で `State(initialValue:)` キャプチャ。「完了」未押下で閉じると警告なく破棄（`SettingsView` の `SheetCloseButton()` 含む）。（コード確認済み） |
| **P2-4** | 二重見出し・`.readableContent()` 漏れ・再生コントロール不統一 | `AIModelView.swift:9,38`, `SettingsView.swift:238,256,305,331,338`, `InviteViews.swift:172,185`, `AppleMusicPickerView.swift:134` | `navigationTitle` と本文 `largeTitle` 重複、`QRScannerSheet` 二重 `"QRを読み取る"`、`ProfileEditorView`/`AccountDeletionView`/`LicenseView` で幅制限漏れ、`MusicExcerptEditor` のスキップアイコン不揃い。（コード確認済み） |
| **P2-5** | `ProfileEditorView` サーバー同期欠落 & 未ログイン時共有導線不足 | `SettingsView.swift:266-310`, `SocialService.swift:111,149,220-224`, `RecordsView.swift:216` | 再インストール/別端末時にサーバープロフィールがローカル欄へ復元されない。未ログイン時 `SessionDetailView` に共有案内が出ない。（コード確認済み / 実通信 **未確認**） |
| **P2-6** | デッドコード・旧アセットの残存 | `WelcomeView.swift:367-480, 491`, `FoLog/Resources/Models/manifest.json`, `FocusCoordinator.swift:138`, `SocialService.swift:364-371`, `FocusDesign.swift:185, 220`, `FriendsView.swift:31`, `SunMark.imageset` | `WelcomeTimerDemo`, `WelcomeRecordDemo`, 旧 3B `manifest.json`, 到達不能分岐, 未接続 `deleteAccount(authorization:)`, 旧太陽マーク (`SunMark` in `FocusEmblem`/`EmptyCard`/`FriendsView`/`WelcomeFriendsDemo`) 残存。（コード確認済み） |
| **P2-7** | Web 認証・アイコンスクリプトの旧色残存 & 進捗/再生ポーリング最適化余地 | `web/auth/style.css:1`, `web/auth/brand.png`, `scripts/render_icon.swift:10`, `AIModelInstaller.swift:31-33`, `AppleMusicPickerView.swift:150-153` | Web 認証が旧赤色 `#b8402b` と旧ロゴ。`render_icon.swift` が旧 `app-icon-final.png` を参照。`AIModelInstaller` 進捗 `Task` 多発、`MusicExcerptEditor` 250ms ポーリング。（コード確認済み） |
| **P2-8** | `SecondaryButton` アニメ欠如・`RecordsView` 区切り線・`ClipDetailView` 小調整 | `FocusDesign.swift:90-98`, `RecordsView.swift:125-153`, `ClipViews.swift:66-72, 388-395` | `SecondaryButton` の押下反応・ハプティクス欠落、`clipDays` 行のセパレータ不整合、教科選択シートの現在選択チェックマーク漏れ、動画ステッカーの `lineLimit`/最大幅未設定。（コード確認済み） |

---

## 4. `AGENTS.md` 準拠チェック結果

| `AGENTS.md` ルール | 準拠状況 | 具体箇所・所見 |
|---|---|---|
| 技術的変更点・開発制約・内部構成を UI へ出さない | **一部違反 (`P1-9`)** | `SettingsView.swift:339` の `"ライセンスはプロジェクトのdocsフォルダーにも同梱しています。"` は開発リポジトリ構造を露出しており修正必須。プライバシー説明や `FocusReportView` は適切。 |
| 短く自然な日本語・煽りなし | **概ね準拠** | 全体的に自然で落ち着いたトーン。ただし一部（`"勉強に戻る"`、`FoLogFocusWidget.swift:108` / `FocusReminderService.swift:79`）が勉強以外のユーザーとズレる（`P1-9`）。 |
| 絵文字控えめ・AI 断定禁止 | **概ね準拠** | `FocusModels.swift:169-200` は推定の限界を明記。`InviteViews.swift:141` の 72pt 絵文字はやや大きくアイコン化検討余地あり。 |
| 保存・共有・通信失敗を正しく表示、自動共有しない | **一部不備 (`P1-1`, `P1-2`, `P1-3`)** | 自動共有しない設計は厳守。一方で `ScheduleEditor` 保存失敗時の成功タイトル (`P1-2`)、`FocusRoomView` 中のアラート隠蔽 (`P1-1`)、Apple Music 時の共有ボタン無言非表示 (`P1-3`) が判断情報の伝達を阻害している。 |
| 無関係な作業や未コミット変更の保護 | **完全準拠** | 既存未コミット変更（15件＋未追跡3件）を一切改変せず保護。 |
