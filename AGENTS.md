# FoLog

ビルド・テスト・画面の確認は `scripts/dev.sh`（引数なしで一覧）。終える前に `scripts/check.sh`。

集中サポートの仕様・確認手順・未検証の範囲は [集中サポートの資料](docs/platform/screen-focus-support.md) を参照。画面撮影は `scripts/dev.sh capture <出力フォルダー> testSupport`。ScreenCaptureKitを使うコードを変えたら `scripts/dev.sh device-build` も通す。
