# Siri・App Intents検証（2026-10-18）

- 対象: FoLog / jp.folog.app / Debug
- 実行先: iPhone 18 Pro、iOS 27.0 Simulator（2AF5973A-FF32-48D2-B61A-01CDE6D3F3F7）
- XcodeBuildMCP `build_sim`: 成功
- XcodeBuildMCP `test_sim`: 32成功、0失敗、2スキップ（単体23成功・2スキップ、UI 9成功）
- スキップ: 明示オプトインのモデルダウンロード、シミュレーター対象外の実機MLX推論
- テスト結果: `/Users/okazaki_itaru/Library/Developer/XcodeBuildMCP/workspaces/FoLog-03b45d32bdc9/result-bundles/test_sim_2026-10-18T09-04-39-784Z_pid22384_68cc1113.xcresult`
- XcodeGenの解決後設定でも `developmentLanguage: ja` を確認。

追加の単体テストは時間・教科のIntent引き継ぎと範囲外入力、ローカル日付境界、進行中記録の除外、合計後の分換算を確認。追加UIテストは初回案内後の40分・数学の引き継ぎ、カメラやタイマーが自動開始されないこと、通常の準備で教科がリセットされること、ログタブへの遷移を確認。

生成された `Metadata.appintents/root.ssu.yaml` の全3操作に `locale: ja` と6フレーズを確認。`extract.actionsdata` では準備・ログ表示に前景実行、今日の時間に背景実行と明示の端末認証を確認。

実機Siri／Siri AIの音声認識・ロック中認証・システムからのコールド起動、Spotlightの候補表示は未検証。UIテストのIntent呼び出しはアプリ内からの直接実行であり、実機Siriによる動作確認とは区別する。
