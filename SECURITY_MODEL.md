# FoLog 脅威モデル

対象リポジトリ: `Itaru372/FoLog`（インフラ相当: `supabase/`、`web/auth/vercel.json`。Supabase/Vercel のダッシュボード設定はリポジトリ外）。リポジトリに既存のセキュリティモデル資料はなし。本書はコードからの下書き＋ユーザー回答で構成する。

## システム概要と信頼境界

勉強用フォーカスタイマーの iPhone アプリ。動画・AI 判定・記録は端末内（SwiftData）。任意の友だち機能のみ Supabase（`ddqlwppzooxegasphucm`）と通信する。

信頼境界:
1. iOS アプリ ⇔ Supabase（PostgREST/RPC、publishable key + ユーザー JWT）。サーバー側の認可は RLS と RPC のみ。アプリは信頼しない前提。
2. iOS アプリ ⇔ Web 認証画面（`ASWebAuthenticationSession`、戻り先 `folog://auth/callback`、ECDH+HKDF+AES-GCM で暗号化したトークン）。
3. 外部 URL（`folog://invite/...`、`folog://auth/...`、Focus 復帰リンク）⇔ アプリの `onOpenURL`。
4. アプリ ⇔ Hugging Face（モデル DL、固定リビジョン＋SHA-256 検証）。
5. Edge Function `delete-account` ⇔ Supabase Admin（service role）／Apple。

## 構成要素（Component）

| 名前 | 範囲 |
|---|---|
| iOS App | `FoLog/App`, `FoLog/Views`, `FoLog/Models`, `FoLogWidgets`, `FoLog/LiveActivity` |
| Social Client | `FoLog/Services/SocialService.swift`, `FoLog/Services/WebAuthentication.swift`, `FoLog/Models/SocialModels.swift` |
| On-device AI | `FoLog/Services/AIModelInstaller.swift`, `LFMService.swift`, `CameraService.swift`, `TimelapseService.swift`, `Native/` |
| Supabase DB | `supabase/migrations/`（RLS、`public`/`private` スキーマの SECURITY DEFINER RPC） |
| Video Share Backend & Client Layer | `supabase/migrations/20261223223000_ephemeral_video_shares.sql`, `supabase/functions/video-shares/`, `supabase/functions/cleanup-video-shares/`, `FoLog/Services/VideoShare*.swift`, `FoLog/Services/ReceivedClipStore.swift`, `FoLog/Views/VideoShareViews.swift`（本番Supabase未反映） |
| Delete Account Function | `supabase/functions/delete-account/` |
| Web Auth | `web/auth/`（静的 HTML/JS、Vercel 配信、CSP 付き） |
| Dev Tooling | `scripts/`, `docs/`, テスト |

## 入口と到達できる人

- Supabase REST/RPC: publishable key は公開（アプリ同梱・`Backend.json`）。`anon` には権限なし、`authenticated` に限定した SELECT/INSERT と RPC（`create_invite`、`redeem_invite`、`create_group`、`create_group_invite`、`redeem_group_invite`、`leave_group`、`set_activity_presence`、`block_friend`、`set_card_like`、`friend_list`、`friend_cards`、`group_members` など）。
- `delete-account`: 有効な JWT を持つ利用者。5 分以内の AMR（再認証）を要求。
- Web 認証画面: インターネットに公開（Vercel SSO 解除済み）。メール OTP で `create_user: true` のため、メールを持つ誰でもアカウントを作れる（コード上）。
- カスタム URL スキーム: 任意のアプリ・Web ページ・QR から起動可能。招待は確認画面での操作が必要。

## 資産と機密性

- 認証トークン（アクセス／リフレッシュ）: Keychain 保存。漏えいでアカウント乗っ取り。
- 友だち・グループ内でのみ見える情報: プロフィール（表示名・アバター）、共有カード（時間・教科・完了時刻）、活動状態（定型コード、150 秒で失効）、リアクション、所属グループ。
- ソーシャルグラフ（友だち・ブロック・グループ構成）、招待トークン（24 時間・1 回限り）。
- アカウント削除（不可逆）。
- 端末内データ（動画、AI 判定、自己評価、メモ）: サーバー送信なし。
- モデルファイルの完全性（改ざんモデルの読み込み）。

## 攻撃者プロファイル

- A1: アカウントを作れる第三者（友だちでない）— 他人のカード・活動・プロフィールの読み取り、グループへの不正参加、招待の総当たり、他人になりすました書き込み。
- A2: 友だち／グループメンバー — 許可範囲を越える情報（ブロック後、退出後、共有オフ後）の取得、他人のデータの改変・削除、オーナー権限の奪取。
- A3: 悪意ある Web ページ・アプリ — URL スキーム経由の認証コールバック注入、招待の自動受諾、トークン窃取。
- A4: ネットワーク／配布元の攻撃者 — モデル DL の改ざん（SHA-256 で緩和）。
- **ユーザー回答（2026-11-20）**: 現在はリリース前で、利用者は本人と招待した数人だけ。
  - ただしコード上は公開 URL のメール OTP（`create_user: true`）で誰でもアカウントを作れるため、A1 は技術的には排除されていない。リリース後は利用者が増える前提で、A1 を完全に対象外にはしない（実質的な攻撃者人口が小さいことだけを考慮する）。

## 既存の対策

- 全テーブル RLS 有効、`anon` 権限剥奪、SECURITY DEFINER 関数は `search_path=''`。グループ関連の内部関数は `private` スキーマに置くが、初期の `can_read`、`ensure_profile`、`create_invite`、`redeem_invite`、`set_presence`、`block_friend` は `public` スキーマにある（`20261007123415_initial_social.sql`）。
- `can_read`/`social_can_read` で友だち・同一グループかつ非ブロックに限定。
- 招待: 12 桁ランダム、24 時間・1 回限り、試行 1 分 5 回。
- Web 認証: CSP（`connect-src` を Supabase に限定）、no-store、no-referrer、frame 拒否、fragment を即時除去、stateと公開鍵で暗号化コールバック、10 分有効。
- `delete-account`: JWT 検証、AMR の鮮度確認、全セッション取消・未削除動画共有オブジェクト掃除後に削除。
- 一時動画共有（本番Supabase未反映）: 明示的な友だちのみ（グループ同席のみ・ブロックは拒否）、P-256 ECDH + HKDF-SHA256 + AES-256-GCM で動画・キャプションを端末内暗号化（AADで共有ID・送信者・受信者・鍵IDを束縛）、非公開バケット `video-shares` はクライアント直接RLSなし・短期署名付きURLのみ、クォータ（同時5件/24h 20件/受信箱20件/DL8回/2 MiB上限）、受け取り後即時削除＋24時間期限＋定数時間シークレット検証の定期削除。詳細は `docs/platform/ephemeral-video-sharing.md`。
- モデル DL: 固定リビジョン・サイズ・SHA-256 検証。

## ユーザーが重視する資産（ユーザー回答）

1. 友だち・グループ外へのログ（共有カード）や活動の漏えい防止 — 最重要。
2. アカウント乗っ取り・認証トークン — 最重要。

## 対象外・許容するリスク

ユーザー回答: 特になし（すべて対象）。端末の物理アクセス、Apple 移行用コード、DoS・レート制限、開発用ファイルもすべて評価対象とする。

## 未解決の質問

- 公開 URL から誰でも登録できる現状を、リリースまで意図して残すか（Supabase 側で新規登録を止めるかどうか）。
- Supabase Auth のダッシュボード設定（メール確認、レート制限、リダイレクト許可）はリポジトリ外のため未確認。
