# FoLog

ビルド・テスト・画面の確認は `scripts/dev.sh`（引数なしで一覧）。終える前に `scripts/check.sh`。

集中サポートの仕様・確認手順・未検証の範囲は [集中サポートの資料](docs/platform/screen-focus-support.md) を参照。画面撮影は `scripts/dev.sh capture <出力フォルダー> testSupport`。ScreenCaptureKitを使うコードを変えたら `scripts/dev.sh device-build` も通す。

## 多言語対応（英語・日本語）

- 対応言語は英語（`en`）と日本語（`ja`）の2言語。デフォルト言語（開発言語・フォールバック）は **英語（`en`）** とし、端末言語に自動追従させる（`Locale(identifier:)` でのロケール固定は禁止）。
- `FoLog/`・`FoLogWidgets/` の Swift コードに日本語文字列を直書きしない。ユーザー向け文字列は英語キー（`LocalizedStringKey` / `LocalizedStringResource` / `String(localized:)`）で書き、同じ変更で [Localizable.xcstrings](FoLog/Resources/Localizable.xcstrings)（権限文言は [InfoPlist.xcstrings](FoLog/Resources/InfoPlist.xcstrings)、ショートカット発話は [AppShortcuts.xcstrings](FoLog/Resources/AppShortcuts.xcstrings)、Web認証画面は [i18n.js](web/auth/i18n.js)）に `en` と `ja` の両方を必ず追加する。
- 三項演算子・`switch`・変数代入の文字列は `String` と推論されて未翻訳になるため、必ず `String(localized:)` または明示的な `LocalizedStringKey` / `LocalizedStringResource` を使う。
- 英語UIに日本語文字や全角日本語記号を一切残さない。日本語UIに許可済み固有名詞・定番略語・ライセンス原文以外の英語（`OK`, `Live Activity`, 生の `error.localizedDescription` 等）を出さない。未知のエラーは各サービスの `userMessage(for:)` を経由してローカライズ済み文言を返す。
- 終える前に `scripts/check.sh`（`scripts/lint.py` の言語分離・カタログ整合・Jev 文言承認チェックを含む）を通す。

## Jev 若者向け文言ゲート（必須）

- FoLog の日英文言は TypeSafe Jev（Hack Club AI 経由 `jev-1.16.0`）を優先。利用枠切れ・通信障害・認証不可で判定できない場合は Gemini Decision 2（Decisions API、`gemini-decision-2`、`GEMINI_API_KEY`、`GOOGLE_API_KEY` または `~/.config/gemini/api_key`）へ自動切替する。Flash系は使用しない。両方使えない場合は未承認のまま停止。両言語とも適合度0.65以上、スコア2.20以上が必要。却下を理由にモデルを切り替えない。
- Hack Club AI API キーはローカルの `~/.config/hackclub-ai/api_key`（`chmod 600`、Git 管理外）または環境変数 `HACKCLUB_AI_API_KEY` から自動読み込みする（毎回 1Password 認証しなくてよい）。
- 文言を追加・変更したら、必ず `python3 scripts/jev_copy_gate.py verify` を実行して 文言判定を通す。いずれかのモデルに却下された文言はそのまま使わず、中高生向けの自然な文言に作り直して再度 `verify` を通すこと。
- 通過した文言の SHA-256 ハッシュと判定スコアは [scripts/jev-approved-copy.json](scripts/jev-approved-copy.json) に記録され、`scripts/check.sh`（`scripts/lint.py`）が毎回オフラインで照合する。`jev-approved-copy.json` の手編集・ゲート迂回は禁止。
- ライブ判定の可視化や全件再監査は `python3 scripts/jev_copy_gate.py audit --serve`（録画は `scripts/record_jev_dashboard.py`）を使う。
