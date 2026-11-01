# 検証記録

2026-10-29。既存の未コミット変更を含む現在の作業ツリーで検証。変更前の対象ファイルは `/private/tmp/folog-20261029-before/` に保存した。無関係な未コミット作業は戻していない。

## Simulator

- iPhone 17、iOS 27.0、UDID `49377DB4-C7FF-42DA-B0A2-B5490E2C8074`。
- XcodeBuildMCPを使ったビルド・インストール・起動：成功。
- 単体テスト：50件のうち46件合格、4件スキップ。失敗なし。AI未インストール時はセッション／記録を作成しないことも検証した。
- スキップ：実カメラ2件、モデルダウンロード1件、実機推論1件。これらをSimulatorで確認できたとは扱わない。
- 対象UIテスト12件：修正後の各最終実行で合格。1回の全UIスイート実行ではなく、変更箇所の選択実行と再実行の結果。

| UIの確認 | 最終結果 |
| --- | --- |
| AI未準備では開始しない／案内を閉じても撮影しない／再試行でも案内が出る | 合格 |
| 時間のタップ・ドラッグで3候補の1つだけが選ばれる | 合格 |
| 目標の±刻み・プリセット・設定の再表示時の保持 | 合格 |
| 最大文字サイズで日／週の目標を操作できる | 合格 |
| 通知設定への導線・オフ状態の保持・Live Activityトグルの削除 | 合格 |
| 撮影設定の時間とカメラ設定を保持し、ホームから直接開始できる | 合格 |
| グループのプリセット・任意絵文字・任意絵文字の再入力・キーボードの完了 | 合格 |
| 評価→スコア→動画編集への既存の流れ | 合格 |
| 初回案内の最大文字サイズでも直接開始できる | 合格 |
| 別の最大文字サイズの開始→終了→保存の流れ | 合格 |
| 離れたら一時停止・復帰・意図的な休憩の保持 | 合格 |
| Siriの開始準備で指定時間／教科を維持 | 合格 |
| 設定→プライバシー→撮影設定→閉じる | 合格 |

表はテスト内の確認項目を分けたため13行。XCTestのテストメソッド数は12件（時間選択と目標が同じメソッド）。

画面も目視した。時間選択のラベル配置とガラスの重なり、最大文字サイズの目標表示、ダークモードの選択文字を修正した。最新の通常ホームは `screenshots/home-glass-duration.png`、最大文字サイズは `goals-largest-text-*.png`、ダークモードは `home-dark.jpg` と `goals-dark.jpg`。AIと絵文字の画面も保存した。ダークモードはSimulatorを一時的に切り替え、確認後にライトへ戻した。

## 再実行と注意点

- 最初の選択実行では、起動引数で指定したUserDefaults値がUIによる更新より優先され、2件が失敗した。テスト初期値を保存ドメインへセットするDEBUG専用の `--reset-controls` に変更して、両方が合格した。製品の設定値はこのオプションなしではリセットしない。
- キーボード上の「完了」はシステムのキーとツールバーが同名になり、テストが選べなかった。専用アクセシビリティ識別子で操作対象を指定して合格した。
- 絵文字キーボード表示時に、出力箇所不明の `Invalid frame dimension (negative or non-finite)` 警告が1件ある。対象画面の崩れは目視で確認されず、入力・再入力・キーボードを閉じるテストは合格した。警告の原因を解決したとは扱わない。
- 依存ライブラリのヘッダー警告、動画テストのQoS警告がある。今回のビルド・テストを妨げていない。
- UIテストは画像推論を伴わないフィクスチャーを使用。`--ai-install-required` はモデル未準備の実際の導線を検証するために、通常のUIテスト用開始許可を無効にする。

結果バンドル：

- `/private/tmp/folog-20261029-ui.xcresult`：単体50件＋最初のUI8件。
- `/private/tmp/folog-20261029-ui-recheck.xcresult`：初期値を修正したUI3件。
- `/private/tmp/folog-20261029-ui-final.xcresult`：AI・復帰・Siri・設定など6件（完了ボタンのテスト選択失敗を含む）。
- `/private/tmp/folog-20261029-ui-polish.xcresult`：調整後の時間／最大文字／絵文字3件、すべて合格。
- `/private/tmp/folog-20261029-ui-duration-final.xcresult`：最後のガラスと文字色修正後の時間・目標テスト、合格。

## 実機

- 対象：`i-iPhone17`、UDID `00008150-001848692E46401C`。名前の一致を確認した実機だけを対象にした。
- 最初はスクリプトがチームを `2LDAJR5475` と推定し、Xcodeの「No Account for Team」「No profiles」で失敗。
- プロジェクトに設定済みのチーム `ZXPF859N6C` を明示して再実行。
- 実機向けDebugビルド：成功（`BUILD SUCCEEDED`）。
- 同じビルド成果物を上書きインストール：成功、スクリプト終了コード0。
- `xcrun devicectl device process launch --device 00008150-001848692E46401C jp.folog.app`：成功、終了コード0。
- Bundle ID：`jp.folog.app`。
- 端末上のインストール先：`/private/var/containers/Bundle/Application/BBB482B7-98B7-4AB7-9953-E39DE85F1555/FoLog.app/`。
- 使用したビルド成果物：`/var/folders/yz/7jkzd_p56tq_lchr71rt3fh00000gn/T/install-ios-device.r3DxFQ/DerivedData/Build/Products/Debug-iphoneos/FoLog.app`。スクリプトの正常終了時に一時ビルドフォルダーは自動削除される。
- 完全ログ：`/private/tmp/folog-20261029-device-install-project-team.log`。終了部分の生ログはGit管理外の `work/commit-cleanup-2026-10-29/physical-install.txt` に保管した。
- アプリの削除・データ消去・端末の設定変更は行っていない。

実機の触覚の体感、今回の版でのAIダウンロード完了→推論、通知の配信、Live Activityの表示は、このUI検証には含まない。

## 追加修正：短いスライドでの時間変更

ユーザーから実機でスライド判定がシビアというフィードバック。指の絶対位置が区画境界に到達する方式から、選択中の時間を起点とする移動量の判定へ変更した。

- 約24ptの横移動で隣へ、約64ptで2段階移動（通常幅）。
- 切り替え後の戻り判定に8ptの幅を持たせ、境界付近の小さな揺れで往復しにくくした。
- ドラッグ認識開始は12ptから6ptへ。ボタンより優先してドラッグを受け取り、離した位置でタップ扱いへ戻らない。
- 値は引き続き15／25／50分の3つ。触覚・Liquid Glass・タップ操作は維持。
- Simulator UIテスト2件合格：左右30pt・縦8ptのずれを含む短いスライド、端での停止、タップ、既存の時間選択・目標操作。
- 結果：`/private/tmp/folog-duration-easy-swipes.xcresult`。
- 短いスライド対応版も、チームZXPF859N6Cで実機用ビルド・i-iPhone17への更新インストールに成功（終了コード0）。起動確認は端末ロックのため失敗（Locked、終了コード1）。ログ：`/private/tmp/folog-easy-swipes-device-install.log`。指での実機操作の体感は未確認。

## 25分へのスライド調整の追加検証

- `testDurationDragHasWideMiddleAndStableBoundaries`：240／350／600ptで中央の広い範囲と、境界での選択保持を確認。合格。
- `testDurationDragCanLandComfortablyOn25FromEitherSide`：15分・50分の両方から、25分の左寄り・中央・右寄りへドラッグして選択可能。中央から30ptほど指が動いても25分を保持。合格。
- 既存の時間選択・目標操作テスト：合格。
- 結果：`/private/tmp/folog-duration-wide-middle.xcresult`、3件合格・失敗なし。
- 追加修正版：署名チームZXPF859N6Cで実機ビルド・i-iPhone17への上書きインストール成功（終了コード0）。起動も成功。ログ：`/private/tmp/folog-duration-wide-middle-device.log`。実機での指の操作感は未確認。

## ガラス化と時間バー統一の追加検証

- Simulatorビルド・起動成功。
- `testTimeControlsShareGoalStyleAndSettingsHaveNoSiriSection`：設定のSiriセクションがなく、集中と休憩の±ボタン・時間表示が動く。合格。
- `testDurationDragCanLandComfortablyOn25FromEitherSide`：25分へのドラッグ判定の回帰。合格。
- `testRecordingSettingsPersistAndHomeStartsDirectly`：設定を保持し直接開始する既存フロー。合格。
- 結果：`/private/tmp/folog-glass-shared-controls.xcresult`、3件合格・失敗なし。
- 実画面の画像：`screenshots/home-glass-controls.png`、`screenshots/shared-time-controls.png`。ガラス越しの背景、ラベルの読みやすさ、設定バーの配置を目視確認。
- 実機向けビルドとi-iPhone17への更新インストール成功（スクリプト終了コード0）。起動要求は端末ロックにより拒否された（CoreDeviceError 10002、Locked）。ログ：`/private/tmp/folog-glass-shared-device.log`。今回の版の実機起動・操作感は未確認。
