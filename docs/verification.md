# FoLogの検証

アプリIDは `jp.folog.app`、認証保存先は `jp.folog.auth` です。

2026-10-08に全識別子を改名しました。これ以前のログ・履歴の名称はFoLogへ置換済みのため、現在の識別子で実行された証拠ではありません。カメラの実分類、無音、長時間の発熱、Appleログインと友だち機能の通し確認は引き続き未確認です。

## 新しい識別子での確認

- iPhone 17シミュレーター向けビルド成功。生成されたInfo.plistのCFBundleIdentifierは `jp.folog.app`。
- i-iPhone17向けビルド成功。新しいIDの開発プロファイルで署名し、モデル2本のハッシュを検証して同梱。
- SupabaseのApple Client IDsを `jp.folog.app` のみに置き換えて保存・再表示確認済み（`folog-apple-auth.png`）。Appleの実ログインは未確認。
- 作業用ビルドキャッシュを除くプロジェクトのテキストで旧名称は0件。

実機への新ID版インストールはMIInstallerErrorDomain 13（無料開発アプリ3本枠）で失敗。旧ID版が枠を使用しており、本人の削除承認待ちです。ビルド成功とインストール成功は別の結果です。
