# FoLog

ビルド・テスト・画面の確認は `scripts/dev.sh`（引数なしで一覧）。終える前に `scripts/check.sh`。

集中サポートの仕様・確認手順・未検証の範囲は [集中サポートの資料](docs/platform/screen-focus-support.md) を参照。画面撮影は `scripts/dev.sh capture <出力フォルダー> testSupport`。ScreenCaptureKitを使うコードを変えたら `scripts/dev.sh device-build` も通す。

## 多言語対応（英語・日本語）

- 対応言語は英語（`en`）と日本語（`ja`）の2言語。デフォルト言語（開発言語・フォールバック）は **英語（`en`）** とし、端末言語に自動追従させる（`Locale(identifier:)` でのロケール固定は禁止）。
- `FoLog/`・`FoLogWidgets/` の Swift コードに日本語文字列を直書きしない。ユーザー向け文字列は英語キー（`LocalizedStringKey` / `LocalizedStringResource` / `String(localized:)`）で書き、同じ変更で [Localizable.xcstrings](FoLog/Resources/Localizable.xcstrings)（権限文言は [InfoPlist.xcstrings](FoLog/Resources/InfoPlist.xcstrings)、ショートカット発話は [AppShortcuts.xcstrings](FoLog/Resources/AppShortcuts.xcstrings)、Web認証画面は [i18n.js](web/auth/i18n.js)）に `en` と `ja` の両方を必ず追加する。
- 三項演算子・`switch`・変数代入の文字列は `String` と推論されて未翻訳になるため、必ず `String(localized:)` または明示的な `LocalizedStringKey` / `LocalizedStringResource` を使う。
- 英語UIに日本語文字や全角日本語記号を一切残さない。日本語UIに許可済み固有名詞・定番略語・ライセンス原文以外の英語（`OK`, `Live Activity`, 生の `error.localizedDescription` 等）を出さない。未知のエラーは各サービスの `userMessage(for:)` を経由してローカライズ済み文言を返す。
- 終える前に `scripts/check.sh`（`scripts/lint.py` の言語分離・カタログ整合チェックを含む）を通す。
