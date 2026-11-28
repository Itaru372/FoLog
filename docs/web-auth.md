# Web経由のパスキー認証

2026-10-11実装。リリースまではWebのパスキー認証を使い、リリース時にSign in with Appleを追加する方針。

## 現在の状態

- iOS「友だち」（`FriendsView.swift:33-36`）の入口を「パスキーでログイン」に変更。Apple entitlementは現在のビルドから除去し（`FoLog/FoLog.entitlements` は空）、Personal Teamで不要な権限を要求しない。**注記（2026-11-18同期）**: 招待リンク受諾画面 `InviteAcceptView`（`InviteViews.swift:147-149`）のみ `SignInWithAppleButton` が未置換のまま残っており、`P0-4`（`CODEX_HANDOFF.md`）としてパスキーログインへの統一修正を予定している。
- `ASWebAuthenticationSession`でWeb画面を開く。パスキーはSupabase Authがチャレンジ・署名・オリジンを検証。Face IDなどの本人確認を必須とする。
- 初回はメール確認リンクから登録し、パスキーを作成。紛失時は同じメールで復旧できる。メール認証だけでその回を続けることも可能。
- メールを開いてSafariに移った場合も、保留中のログイン操作に一致する暗号化コールバックだけを受理。アプリを終了・ログイン画面をキャンセルした場合はやり直す。
- アカウント削除は同じユーザーのWeb再認証が必要。Edge Functionは5分以内の署名済みAMRを確認し、セッションを取り消してから削除する。Apple連携済みの場合は従来のApple許可取消も要求する。
- 既存Apple用の認証・削除処理はリリース時の移行用に残す。Appleへのアカウント連携UIはまだ実装していない。

## 接続先

- Supabase: `FoLog` / `ddqlwppzooxegasphucm`。登録済みユーザーは作業開始時0人だった。
- Vercel team: `itaru372's projects` / `team_4a97DhrwuSurk4nhDREqRPfC`
- Vercel project: `folog-auth` / `prj_pdPNnTwvaBBXJsVlBuA1vhQk6BzN`
- Web URL: https://folog-auth-itaru372s-projects.vercel.app/
- RP ID: `folog-auth-itaru372s-projects.vercel.app`
- 許可オリジン: `https://folog-auth-itaru372s-projects.vercel.app`
- メールの許可リダイレクト: `https://folog-auth-itaru372s-projects.vercel.app/**`
- iOS戻り先: `folog://auth/callback`。既存の招待URLとはhost/pathで区別する。
- Edge Function `delete-account`: version 2、JWTゲートウェイ検証を維持。

RP IDはパスキーが登録されるドメインなので変更しない。Appleログインを追加するときにもこのドメインを保持する。

## 公開状況と残件

1. 2026-10-12、ユーザーの明示的な承認を受け、新設した`folog-auth`プロジェクトのVercel SSO保護を解除。認証情報なしのHTTP GETで200を取得し、公開URLのログイン画面をブラウザで確認した。一時アクセスリンクは使用していない。
2. 2026-10-27にBrevoの無料枠を用意し、FoLogの本番SupabaseでカスタムSMTPを有効化した。送信元は本人が使用を承認したBrevoの登録メール。キーはSupabaseに保存し、ソースや記録には書かない。設定画面の再読み込みで有効状態を確認した。2026-10-28にはBrevoのテストテンプレートから本人が指定したGmailへ送り、受信トレイへの到着を確認した。無料メールアドレスの送信元はBrevoのドメインに置き換わっていた。これはBrevo単体の確認であり、Supabase経由の登録メールは引き続き未検証。メール確認を無効にして回避しない。
3. 公開後、実機で初回メール確認→パスキー作成→アプリへ戻る→ログアウト→パスキーログイン→同じアカウントで復旧・削除を確認する。現在はFace ID・Mail/Safariから実機アプリへ戻る操作・実アカウント削除の成功を検証していない。

[SupabaseのSMTP制限](https://supabase.com/docs/guides/auth/auth-smtp)

## 実装と秘密情報

- `FoLog/Services/WebAuthentication.swift`: ログインごとの秘密鍵とstateを作り、10分以内のコールバックを検証。保留中の継続処理を一度だけ完了する。
- `FoLog/Services/SocialService.swift`: 復号後のaccess tokenを`/auth/v1/user`で検証。削除時は現在のアカウントIDとの一致も確認。
- `web/auth/`: 依存ライブラリなしの静的HTML/CSS/JS。公開キーのみを使用。プロジェクトのsecret/service-roleキーは含めない。
- P-256 ECDH → HKDF-SHA256（salt=state、info=`FoLog web auth v1`）→ AES-256-GCM（AAD=state）。callback fragmentは公開鍵と暗号文だけ。
- 認証トークンはWeb画面のメモリだけで扱い、iOSではKeychainに保存。メール認証後のfragmentは読み取って即座に`history.replaceState`で除去。
- CSP、no-store、no-referrer、frame拒否を設定。解析SDKなし。

## 検証

- Debugテストビルド・Releaseビルドとも成功（iPhone 18 Pro iOS 27 Simulator、署名なし）。実機の署名・インストールは未実施。
- XcodeBuildMCP / iPhone 18 Pro iOS 27 Simulator: 15 passed / 0 failed / 2 skipped。追加4件はWebCryptoの実データとの相互運用、別state・別URL・期限切れ・暗号文改ざんの拒否を検証。スキップ2件はモデルDL/GPU実機用の既存テスト。
- Node: `node --test web/tests/*.test.mjs`、3 passed。WebCrypto暗号化と標準Node暗号処理の相互運用、URLの曖昧性拒否、WebAuthn optionsの変換。
- Deno: `deno test supabase/functions/delete-account/fresh-auth.test.ts`、1 passed。期限切れ、未来、匿名、token_refreshなどを拒否。`deno check .../index.ts`成功。
- 実Supabaseへの公開キーでのチャレンジ要求: challenge ID / challenge / 指定RP IDを取得できた。
- Web画面: IABの通常幅および390×844で表示、メール欄の開閉と必須入力、アプリ操作のないURLの拒否を確認。2026-10-12に公開Vercel URLでもテスト用の公開鍵・stateによるログイン画面と、引数なしURLの拒否を確認。メール送信・実認証はしていない。
- 2026-10-12作成時点の既存デザイン（Close Circle期）からブランド画像（`web/auth/brand.png`）、白い背景、余白、丸いボタン、赤系アクセント（`web/auth/style.css` `--accent: #b8402b`）を継承している。**注記（2026-11-18同期）**: iOS本体が 2026-10-26 に CLIP POP（青・黄色基調の `AppIcon.png` / `BrandIcon.png`）へ移行したため、現在の `web/auth/` の配色・アイコンは本体と乖離している（`P2-7` / **未実装の更新予定**）。小さな認証画面の追加なので新しいデザイン案は生成していない。スマホ幅で文言・入力欄・主ボタン・補足文・上下余白を確認。表示文言はHTMLと表示結果で一致。
- **2026-11-25 本番デプロイ**: ユーザーの明示的な承認を受け、下の作り直しを `folog-auth` の本番へデプロイした（`dpl` URL: `folog-auth-98d0xqwcn-itaru372s-projects.vercel.app`、`web/auth` から `npx vercel@65.17.0 deploy --prod`。プロジェクトはGit未連携）。RP IDのドメインで、配信ファイル5点がローカルと一致、CSPなどのヘッダーが付いていること、ログイン画面の表示（390×844、コンソールエラーなし）、引数なしURLが「やり直し」になることを確認。1つ前の本番は `dpl_JksNAJvEPJAQ4FacprvboxwLc7gw`（ロールバック先）。実認証・メール・実機は引き続き未確認。
- **2026-11-25 画面の作り直し**: `web/auth/` の `index.html`・`style.css`・`app.js`・`brand.png` をアプリの「ビューファインダー」（コバルトのステージ、黄色の主ボタン、ガラスの副ボタン）に合わせて作り直した。上の注記の乖離（`P2-7` のWeb部分）はローカルでは解消。画面は ログイン／メール入力／送信済み／パスキー作成／完了／やり直し の6つで、1画面に主操作1つ。認証中はファインダーの四隅が黄色く締まり、ボタンに進行中を表示する。`protocol.js`・`vercel.json`（CSP）・通信先・送信内容は変更なし。CSPのまま動くよう、外部フォント・インラインstyle・インラインscriptは使っていない。確認：`vercel.json` のヘッダーを付けたローカルサーバーをBraveで表示し、390×844・375×667・320×568・1280×800 で目視（ログイン、メール入力、送信済み＋エラー表示、パスキー作成の進行中、完了、やり直し、本人確認モード）。CSP違反・コンソールエラーなし。`node --test` 3件合格。**未確認**：実際のパスキー認証・メール送信・メールリンクからの復帰、iOSの `ASWebAuthenticationSession`（Safari）での表示、VoiceOver。
- DBスキーマ・RLSはこの変更では触らない。既存advisorsの公開`rls_auto_enable()`と既存ソーシャルRPCのSECURITY DEFINER通知は別作業。非公開招待テーブルのRLS policyなし通知はdeny-by-defaultの既存設定。

## リリース時にAppleへ移行

1. 有料Apple Developer Programへ登録し、App ID `jp.folog.app`でSign in with Appleを設定。Apple capabilityとentitlementを再追加し、実機の署名を確認する。
2. Supabase Apple providerを設定。Apple client secretなどはサーバー側に置く。
3. **既存ユーザーはパスキーでログインした状態でApple identityを同じSupabase userへ連携する。** 単に`finishApple`へ入口を差し替えると別ユーザーができる可能性がある。Appleの非公開メールと登録メールの一致に依存しない。
4. プロフィール・友だち・グループのuser IDが変わらないことを検証してからAppleを主要入口へ。移行期間はパスキー・メール復旧を残す。
5. Apple連携済みユーザーの削除UIをApple再認証へ分岐し、Appleの許可取消→全セッション取消→削除を実機で確認。現在残したApple削除処理だけではUIの分岐は完了しない。
6. App Store申告・Privacy Report・ログイン/復旧/削除を実機で確認する。
