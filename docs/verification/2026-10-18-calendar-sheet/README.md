# カレンダーのシート表示（2026-10-18）

ホームのカレンダーボタンから開く「予定」を、横方向の画面遷移から下から現れるシートに変更。高さは `.fraction(0.75)` の1段階とし、全画面まで広げる段階は設けていない。予定の追加・編集も同じシート設定を使用する。アプリ設定画面と共通の `fologSheet()` は変更していない。

リストとフォームの不透明な背景を外し、システムのシート背景と角形状を使用。iOS 26以降の中間高さのシートには標準のLiquid Glassが適用される（[Appleの解説](https://developer.apple.com/videos/play/wwdc2025/323/)）。iOS 18では標準のシート表示を使用する。

## 検証

- 実行先: iPhone 18 Pro / iOS 27.0 Simulator
- XcodeBuildMCP `build_run_sim`: ビルド・インストール・起動成功。
- 画面操作: 予定シートの表示、追加画面の表示、キャンセルで一覧へ戻る、閉じるボタンでホームへ戻ることを確認。
- 既存UIテスト `FoLogUITests/testRecurringScheduleSaves`: 1成功、0失敗。予定作成から保存後の一覧表示まで確認。
- テスト結果: `/Users/okazaki_itaru/Library/Developer/XcodeBuildMCP/workspaces/FoLog-03b45d32bdc9/result-bundles/test_sim_2026-10-18T11-13-22-038Z_pid33199_82338bcc.xcresult`
- 実機、iOS 18、横向きでの表示は未確認。

## 表示画像

- [予定の一覧](calendar.jpg)
- [予定の追加](editor.jpg)

画像はシミュレーターの一時ストアで撮影。
