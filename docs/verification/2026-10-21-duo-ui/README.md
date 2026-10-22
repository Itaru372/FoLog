# duo向けリサイズUIの検証

2026-10-21。Xcode 27.0 / iOS 27.0、scheme `FoLog`。

## 最終結果

- 現在のソースでSimulator向けDebugビルド成功。
- 差分の空白チェック、Info.plistの構文チェック成功。
- 以下のUIテスト4項目を既存のiPhone 17eで確認。初回案内の2項目が通過した後、集中設定の開始ボタンを下端に固定し、影響する保存・回転の2項目を再実行して両方通過した。最後のログ行の矢印調整は再ビルドで確認した。

| テスト | 結果 | 確認内容 |
| --- | --- | --- |
| testLandscapeWelcomeCanStartWithoutScrolling | PASS | 横向きでスクロールなしに案内から開始できる |
| testLandscapeWelcomeWithLargestTextCanStartWithoutScrolling | PASS | 横向きと最大文字サイズが重なっても開始できる |
| testLargestTextCanStartAndSave | PASS | 最大文字サイズで開始、終了、自己評価、保存、ログ表示まで進める |
| testResizingKeepsDurationAndActiveSession | PASS | 回転後も50分の選択、一時停止中の時刻、選択中の英語25分のログ詳細が維持される |

ホーム・ログ・友だちのタブ移動は、先行するiPhone 18 Proでの試行の `testHomeLogAndFriendsNavigation` も通過。

## 見つけて修正した点

- 横向きと最大文字サイズで、案内の開始ボタンが画面外へ出る場合があった。機能名・切り替え・開始を残す最小表示を追加した。
- 横向きの集中設定で開始ボタンまでスクロールしづらかった。開始ボタンをsafeAreaInsetで下端に配置した。
- ログを標準Listへ移した結果、行の矢印が二重になっていた。List内は標準の矢印を使うようにした。
- テストで週の合計時間を記録行と取り違えていた。対象の教科を持つボタンを選択し、詳細の時間まで確認するようにした。
- 途中で追加されていた通知サービスにMainActorのデフォルト引数のコンパイルエラーがあった。初期化を同じactor内の本文で行うように最小修正した。

## 検証範囲

duoのランタイム、追加SDK、AIモデルはダウンロードしていない。duoの実機・Simulatorでの開閉、半開き、左右のSplit View、カメラの挙動は未検証。

XcodeBuildMCPでビルド・テストを開始したが、途中で接続が切れたため、標準のxcodebuildと既存キャッシュに切り替えた。UIテストはインメモリのテストストアと表示用データを使う。実アカウントの通信や実機のAI動作を証明するものではない。

XCTestの横向きの `app.screenshot()` 添付は、縦のキャンバスに切り詰められた画像になっていたため、横向きの見た目の完了証拠には採用していない。上記は操作とアクセシビリティ要素による確認結果。duo上での最終的な見た目は別途確認が必要。

全面表示や折り目のreserved regionsへの専用対応には、Xcode 27.1以降が必要。公式資料と実装範囲は [iPhone DuoへのUI対応](../../iphone-duo-ui.md) を参照。

## 今回のローカル結果

- 案内2項目の成功を含む試行: `/tmp/folog-duo-17e-ui.xcresult`（開始ボタン修正前の回転テスト失敗も含む）
- 開始ボタン修正後の保存・回転テスト: `/tmp/folog-duo-17e-final.xcresult`（2 passed, 0 failed）
- 最終ビルドログ: `/tmp/folog-duo-final-build.log`（BUILD SUCCEEDED）

`/tmp`のファイルは一時ファイル。ここに記した結果が検証の要約。
