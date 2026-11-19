# FoLog Close Circle — native iOS design QA

> **位置づけ・履歴注記（2026-11-18同期）**: 本ファイルは各時期のデザイン実装における視覚QAログを時系列で保持しています。2026-10-10（Close Circle：クリーム背景・コーラル・310ptリング・`SunMark`中心）および 2026-10-11（Setlog見直し）は**過去の設計記録（現在は2026-10-26 CLIP POP以降の青・黄色基調へ置換済み）**です。現行実装の詳細・未解決UI/UX課題（P0〜P2）は [UI_UX_AUDIT.md](UI_UX_AUDIT.md) / [DESIGN_SYSTEM.md](DESIGN_SYSTEM.md) / [DOC_IMPLEMENTATION_SYNC.md](DOC_IMPLEMENTATION_SYNC.md) を参照してください。

2026-10-10。承認された「3 / Close Circle」の明るい修正版を既存SwiftUIアプリに実装。Product Designのimage-to-code / design-qaとSwiftUI Liquid Glassの手順を、ネイティブiOS実装に適用した。

## 比較対象と状態

- Source visual truth: `docs/design-exploration/2026-10-10/close-circle-light.png`（1487 × 1058 px）。ホームと集中画面を含むコンセプトボードで、OSのステータスバーは含まない。
- 最終実装: `docs/design-implementation/2026-10-10/home-final.jpg`、`focus-final.jpg`。
- 最終viewport: iPhone 17e / iOS 27 Simulator。比較に使用したMCPの実測レビュー画像は369 × 800 px。機種の論理サイズは約390 × 844 pt相当。ネイティブのためCSS viewport / deviceScaleFactorは該当しない。17eの未圧縮密度は今回測定しておらず、比較は同じ画像幅に正規化した。
- 追加検証: iPhone 18 Pro / iOS 27、402 × 874 pt。XCTest添付は1206 × 2622 px（3x）。通常文字サイズと最大アクセシビリティ文字サイズを検証した。
- ホームは英語25分＋数学20分＝45分、友だち3人中2人集中中、25分選択の同じ状態に揃えた。集中画面は英語、目標25分、12:48付近の記録中。
- 比較用データはDebugの明示的な起動引数 `--design-preview` のみでメモリ内に生成する。通常起動・Release・永続ストアにサンプルを入れない。集中時のカメラはレビュー用起動ではオフ。
- ボードの人物写真はコンセプト用。現行プロフィールが持つ表示名と色からイニシャルを表示する仕様に合わせた。架空の人物写真を通常アプリに埋め込まない。

## 比較方法と証拠

ボードのホーム領域 (423,50)-(930,1038)、集中領域 (957,50)-(1468,1038) を切り出し、幅369 pxに等比縮小。実装369 × 800 pxの上54 pxと下20 pxのOS領域を除いて並べた。ソースの縦横比はコンセプトボード由来で、実機の厳密な画面仕様ではない。高さは引き伸ばさず白いキャンバスに並べた。

- 初回の同一画像内比較: `home-comparison-1.png`、`focus-comparison-1.png`。
- 修正後の同一画像内比較: `home-comparison-final.png`、`focus-comparison-final.png`。
- 文字とボタンの拡大比較: `home-detail-final.png`、`focus-detail-final.png`。全体比較だけで済ませず、太さ・選択状態・アイコン・Glass境界・小さい文字を確認した。
- 上記比較画像はすべて `docs/design-implementation/2026-10-10/` に保存。
- 実操作の証拠: `final-test-attachments/manifest.json` と各XCTest画像。`reflection-final.png`、`schedule-editor-final.png`、`largest-text-log-final.png` は確認用に縮小した同じ添付。

## Findings / 比較履歴

### 1 — 初回比較: blocked

- [P2 / typography] FoLogワードマークとホーム見出しが小さく、案の丸く太い文字の印象が弱い。FocusDesign / TodayViewでワードマーク50 pt、見出しは40 ptを基準に拡大し、system rounded / heavyに統一した。
- [P2 / layout] 集中リングが大きすぎ、数字が小さく、操作が下がっていた。リングを画面幅の73%（上限310 pt）、数字80 pt基準に調整し、リング前の余分なSpacerを除いた。操作ボタンも案に近い高さに拡大した。
- [P2 / imagery] SF Symbolsの小さい太陽では承認済みの半円サンマークを再現できていなかった。承認ボードを参照してimagegenで透過アセットを生成し、実際の44〜64 pt表示で確認した。

### 2 — 文字サイズ検証: blocked

- [P2 / accessibility] 最大文字サイズでは固定44 ptのヘッダーアイコンとアバター文字が枠を超え、横3列の時間選択が不自然に折り返した。固定サイズのシンボル・イニシャルを使用し、時間選択を縦3列に切り替えた。
- [P2 / accessibility] ログの横並び行が窮屈だった。最大文字サイズでは教科・時間・日時・自己評価を縦に表示する。集中画面も数字中心の表示と縦並びボタンに切り替えた。
- [P2 / accessibility] 初回案の終了後・初回説明は固定VStackで、拡大文字の操作が画面外に出る。ScrollViewに変更し、評価・保存までスクロールして操作できるようにした。
- テスト側ではFormの画面外のボタンを存在確認してしまっていたため、スクロール後に確認するよう修正した。最終の最大文字テストで開始から評価・保存まで通過した。

### 3 — 最終比較: passed

- [P2 / colors, closed] 小さい補助文字のコントラストを改善。明示的な濃いグレーのsecondaryを使い、リンク用の濃いコーラルをボタンの塗り色と分けた。最終カラー変更後に再ビルド・再キャプチャ・比較した。
- 以前の文字・リング・サンマーク・拡大文字の問題は修正済み。最終の全体比較と拡大比較を開いて確認した。未解決のP0/P1/P2はない。

## 必須の5項目

1. **Fonts / typography**: Latinはsystem rounded、和文はネイティブの日本語フォールバック。太いワードマーク・見出し・monospacedDigitのタイマー、読みやすい本文の階層を確認。通常の見出しは一行に収まり、最大文字では自然に改行する。固定ダイヤルに大きな文字を押し込めない。
2. **Spacing / layout**: 24〜28 ptの余白、カプセル形の操作、開いたログの行、クリーム背景を維持。小さい画面でも主要操作が収まる。最大文字ではスクロールと縦配置で到達できる。ネイティブのステータスバー・浮いたタブに合わせて上部密度を調整しており、ボードとの座標の完全一致は狙っていない。
3. **Colors / tokens**: クリーム・コーラル・ピーチ・バター・水色に統一。黒い集中背景を廃止。白/コーラルのトークン比は約3.54:1で、大きい太字の操作ラベルに限定。小さいリンク用accent/クリームは約5.33:1。補助文字は濃いグレーで表示する。Glass合成後の視認性も画像で確認した。
4. **Image / asset quality**: アイコンは参照生成の1024 px不透明PNG、外周角丸・余白を含めずiOSがマスクする。SunMarkは512 px透過PNG、表示サイズでハローやノイズが目立たない。ブランドの図形をコード描画で代用していない。通常操作アイコンはSF Symbols、プロフィールは実データに基づくイニシャル表示。
5. **Copy / content**: 「25分、やってみる？」「はじめる」「今日のログ」「一時停止」「休憩」「終了」を軸に短く統一。会話の修正指示や「可愛く」「男女兼用」などの制作指示はUIに出さない。AIは活動の推定、自己評価は非公開、画像は保存・共有しない、アプリを離れると一時停止、という意味を維持した。

## 受け入れた実装上の差分

- タブはユーザーのLiquid Glass指定に合わせてOS標準の3タブ。ボードの平らなタブバーと異なる。予定はホームのカレンダーから開ける。
- 操作はiOS 26以降の実際の `glassEffect` と `GlassEffectContainer`。iOS 26未満・透明度を下げる設定には不透明な同色フォールバックを実装した。コンテンツ全面をガラスにはしない。
- カメラのボタンは、開始前のオン/オフ指定と矛盾しないよう「映り方を確認する」機能にした。停止中は「カメラはお休み中」と表示する。
- リングは12:48 / 25分に対応する約51%を描く。生成ボードの約80%のリングを再現すると誤った進捗になるため修正した。
- 友だちのいない状態は0人の架空プロフィールを作らず、友だち画面への案内を表示。共有は引き続き任意。

## 検証

- Debug: iPhone 18 ProとiPhone 17e / iOS 27でbuild・install・launch成功。
- XCTest: `/private/tmp/folog-close-circle-complete.xcresult`、8 passed / 0 failed。単体5件、UI3件。
- UI: 50分プリセットの引き継ぎ、開始、一時停止、再開、休憩、休憩から再開、終了確認、任意評価の保存、ログの表示、予定の保存。最大アクセシビリティ文字でも初回説明→開始→終了→評価→保存を検証した。
- 最終の補助文字カラー調整後もDebugとRelease（simulator / CODE_SIGNING_ALLOWED=NO）をビルドした。Release成功。ネイティブLFMRuntimeヘッダー由来の既存警告22件あり、アプリのSwiftエラーはなし。
- アイコン書き出しスクリプトを実行し、出力とAsset CatalogのPNGが同一であることを確認した。
- 保存モデルのスキーマ、カメラ画像の保存・送信経路は変更していない。

## 残る検証範囲 / Follow-up Polish

- [P3] 和文の丸さ・ウェイトにはOSのフォント差がありうる。実機での最終の見え方の調整余地はある。
- iOS 18実行と「透明度を下げる」の実設定切替は今回未実施。コードの可用性分岐と両構成のコンパイルを確認した。
- 実機のカメラ・AI判定・発熱・長時間動作、Appleサインインと実アカウント間の共有は今回のUI変更のシミュレータ検証には含めない。未検証を検証済みとは扱わない。
- ここでのpassedはデザイン実装と検証したUI範囲の判定。App Store配布や実機へのインストールの完了を意味しない。

## Implementation Checklist

- [x] 全体の色・文字・アプリアイコン・サンマーク更新
- [x] ホーム、明るい集中画面、ログ、友だち、設定、予定、初回説明、振り返りの統一
- [x] ネイティブLiquid Glassと可用性・透明度のフォールバック
- [x] 8件のテスト、Debug/Releaseビルド、2サイズのシミュレータ確認
- [x] 修正後の同一画像内比較と証拠保存

final result: passed

## 2026-10-11 · 実際のSetlogスクショに基づく見直し

- 分析：[setlog-analysis.md](design-implementation/2026-10-11/setlog-analysis.md)。個人情報・写真・コードは転載していない。
- UI：白・グレーの面、大きく短い見出し、共通のログ行、24ptの基準余白。ブランドのコーラルと太陽は継続。
- 操作：時間選択、ガラスのボタン、シートの閉じる操作、招待・プロフィール編集、任意の振り返りを統一。
- 可読性：最大文字サイズでの開始・保存を確認。ダークモードの操作色は明るいコーラルへ切り替え、主要ボタンの白文字とのコントラストは濃い塗りで保った。
- 検証：Debug/Releaseのシミュレータビルド成功。回帰9件＋追加のタブ移動・時間選択保持1件、合計10件が合格。最後の色だけの調整は両構成のビルドと画面で確認。
- 実装画面：[review.html](design-implementation/2026-10-11/review.html)。実行結果：[verification.json](design-implementation/2026-10-11/verification.json)。友だち画面はメモリ上の架空データ。
- 未確認：実機カメラ、端末内AIの判定、Apple認証、友だちとの実通信、iOS 18–25上の代替表示。既存のLFMRuntimeヘッダー警告は残る。

## 2026-10-26 · CLIP POP

動画を主役にした採用案03の実装へ更新した。以前のClose Circleの画像・検証結果は履歴であり、現在の画面の証拠として使わない。

- 現在の画面：[review.html](design-implementation/2026-10-26-clip-pop/review.html)
- 比較と調整：[design-qa.md](design-implementation/2026-10-26-clip-pop/design-qa.md)
- 実装・BGMの対応範囲・本番反映状況：[README.md](design-implementation/2026-10-26-clip-pop/README.md)
- 検証：[verification.json](design-implementation/2026-10-26-clip-pop/verification.json)

今回の判定は検証したネイティブUIの範囲でpassed。実機の撮影・AI同時負荷、音楽サービスとの連携は未確認。2026-10-26時点で未適用だったSupabaseの変更は、2026-10-27に[本番へ反映](verification-2026-10-27-backend.md)した。

## 2026-10-26 · Apple Musicのアプリ内再生

[画面・実装・検証](design-implementation/2026-10-26-apple-music/README.md)。曲選択、範囲指定、選んだ曲の表示、許可拒否時の回復を追加した。動画の主導線と青の操作色を維持し、制作上の指示やMP4の実装説明をUIへ表示していない。

曲設定の初期スライダーで起きたクラッシュを修正し、単体7件・新規UI2件および既存の動画関連テストを確認した。画像の曲は架空のUIテスト用データ。実際のApple Music接続・音声配信は、App IDのMusicKit App Service設定と実機での確認を要する。UIの合格とサービスの本番接続を混同しない。

## 2026-11-01 — 設定画面（選択された3案目）

final result: passed

設定画面の比較・修正履歴・検証範囲は [今回のデザインQA](design-implementation/2026-11-01-settings/design-qa.md) に記録。参照・初回実装・最終実装を同一画像で比較し、日・週の編集と保存、最大文字、実ダーク表示を確認した。以前の画面のQA記録は上記に保持。

## 2026-10-29〜2026-11-01 関連デザイン実装と 2026-11-18 監査

- 操作改善（2026-10-29）：[README.md](design-implementation/2026-10-29-controls/README.md) / [verification.md](design-implementation/2026-10-29-controls/verification.md)
- 時間スライド調整（2026-11-01）：[README.md](design-implementation/2026-11-01-duration-slide/README.md) / [release-fix.md](design-implementation/2026-11-01-duration-slide/release-fix.md)
- 友だち・グループダイアログ（2026-11-01）：[README.md](design-implementation/2026-11-01-friends-dialogs/README.md)
- 全体設計・UI/UX監査・引き継ぎ（2026-11-18）：[APP_INVENTORY.md](APP_INVENTORY.md) / [DESIGN_SYSTEM.md](DESIGN_SYSTEM.md) / [UI_UX_AUDIT.md](UI_UX_AUDIT.md) / [REDESIGN_PLAN.md](REDESIGN_PLAN.md) / [CODEX_HANDOFF.md](CODEX_HANDOFF.md) / [DOC_IMPLEMENTATION_SYNC.md](DOC_IMPLEMENTATION_SYNC.md)
- 注記：2026-11-18時点のコード精査では、上記の各UI改善後も `FocusTimeline` の色衝突（P0-1）、`FocusReturnCard`・`GroupDetailView` 招待カードのDark Modeコントラスト（P0-2/P0-3）、`InviteAcceptView` の未移行Appleボタン（P0-4）等が検出されている。同日はSimulator実体欠損・容量制約により実画面レンダリング「未確認」。
