# 一時暗号化による10秒動画共有

2026-12-23〜24 実装。バックエンド（DBマイグレーション・Edge Functions）、非UI iOSサービス層、および SwiftUI フロントエンド UI（`FoLog/Views/VideoShareViews.swift`、`FriendsView.swift`、`ClipViews.swift`、`FoLogApp.swift`）の実装まで完了しています。**本番 Supabase（`ddqlwppzooxegasphucm`）への反映は未適用**です。

## 構成と目的

クラウド保存量を最小化し、Supabase Free 枠（保存 1 GB、キャッシュなし下り通信 5 GB/月）に収めるため、次の方式を採用しています。

1. **端末側で圧縮（約1 MB目標・最大10秒）**: 音声トラックを削除し、10秒超の動画は 10.0 秒にタイムラプス圧縮。`540×960`（横長は `960×540`）上限・H.264 で再エンコードし、1.5 MB を超えた場合のみ 0.8 倍解像度で 2 パス目を実施。
2. **端末間エンドツーエンド暗号化（E2EE）**: 受信者の公開鍵（P-256 `x963`）に対して送信ごとに一時鍵ペアを生成し、`ECDH + HKDF-SHA256 + AES-256-GCM` で動画本体とキャプション・教科・記録日時・尺のJSONをまとめて暗号化。Supabase 側は平文動画やキャプションを復号できません。
3. **非公開 Storage へ一時預かり**: バケット `video-shares`（`public = false`、上限 `2 MiB`、`application/octet-stream` のみ）。クライアントへの `storage.objects` RLS ポリシーは作らず、Edge Function が発行する短期署名付き URL（アップロード / ダウンロード120秒）経由でのみ転送します。
4. **受け取り後即時削除＋24時間期限＋定期クリーンアップ**: 受信端末が復号・再生検証・ローカル保存を終えた時点で `confirm_received` を呼び、クラウド上の暗号文を即時削除します。未受け取り分は 24 時間でアクセスを拒否し、`cleanup-video-shares` Edge Function（`pg_cron` + `pg_net` + Vault 推奨）が期限切れと残存オブジェクトを削除します。署名付きアップロード URL（2 時間有効）が失効するまでは `storage_deleted_at` を確定させないため（`upload_url_expires_at` = 作成から 2 時間 5 分）、キャンセル直後の遅延アップロードも最終クリーンアップで回収されます。確定済みメタデータは 7 日後に削除します。
5. **ブロック・アカウント削除との連動**: `public.blocks` 挿入トリガーで進行中・受け取り待ちの共有を即時 `cancelled` に遷移。`delete-account` は `auth.users` 削除前に該当ユーザーの未削除 Storage オブジェクトを削除して掃除試行を記録します。さらに `public.video_shares` の `BEFORE DELETE` トリガーで `storage_deleted_at` 未確定のパスと `upload_url_expires_at` をアカウント非依存の `private.video_share_orphan_cleanup` へ退避し、署名付きアップロード URL 失効後に `cleanup-video-shares` が最終削除してキュー行も破棄します。

## 暗号仕様（v1）

- 鍵アルゴリズム: `P256-HKDF-SHA256-AES256GCM`
- 公開鍵形式: 非圧縮 P-256 `x963Representation`（65 バイト）の base64url（87 文字、先頭 `B`）
- AAD / HKDF salt: `FoLog.VideoShare.v1|<share_id>|<sender_id>|<recipient_id>|<recipient_key_id>`（UUIDは小文字）
- HKDF info: `"FoLog.VideoShare.CEK.v1" || ephemeral_x963 || recipient_x963`（出力 32 バイト）
- 平文エンベロープ: `"FLVS" || 0x01 || metaLen(UInt32 BE) || metaJSON || mp4Data`
- 暗号文: `AES.GCM.seal(plaintext, using: key, authenticating: aad).combined`
- 秘密鍵保管先: Keychain（`jp.folog.video-share-key`、`kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`）
- 受信動画保管先: `Application Support/ReceivedClips/<account_id>/`（`isExcludedFromBackup = true`）

## クォータと上限（Free 枠対策）

- 対象: 明示的な友だち（`public.friendships` かつ非ブロック）のみ。同じグループだけの相手・見知らぬ相手には鍵も共有も露出しません。
- 暗号文サイズ: `64` 〜 `2,097,152` バイト（2 MiB）。
- 動画尺: `100` 〜 `11,000` ミリ秒。
- 送信者同時アクティブ件数（`pending_upload` + `available`）: 最大 5 件。
- 送信者 24 時間作成上限: 最大 20 件。
- 受信者受信箱アクティブ件数（`available`）: 最大 20 件（`prepare_video_share` と `commit_video_share` の両方で原子的に強制）。
- 1 共有あたりダウンロード URL 発行上限: 最大 8 回。
- アップロード枠有効期限: 15 分。
- 共有受け取り有効期限: 24 時間（`commit` 時点から起算）。

目安: 1 本 1 MB なら 5 GB/月の下り枠で動画のみ月約 5,000 回（認証・記録共有分を残して毎日 100 本受け取りでも約 3 GB/月）。

## 非UI iOS サービス API

- `FoLog/Models/VideoShareModels.swift`: 定数・送受信モデル・`VideoShareError`
- `FoLog/Services/VideoShareCrypto.swift`: Keychain 鍵管理・E2EE 暗号/復号
- `FoLog/Services/VideoShareCompressor.swift`: 10 秒・約 1 MB 圧縮（音声なし）
- `FoLog/Services/ReceivedClipStore.swift`: 受信動画とサムネイルのローカル保存（バックアップ除外）
- `FoLog/Services/VideoShareService.swift`:
  - `checkSupport() async -> Bool`
  - `ensureLocalKeyRegistered() async throws -> StoredVideoShareKey`
  - `refresh() async throws`
  - `sendVideo(fileURL:to:subject:caption:recordedAt:) async throws -> OutgoingVideoShare`
  - `receive(_ share: IncomingVideoShare) async throws -> ReceivedVideoClip`
  - `cancelOutgoingShare(_ shareID: UUID) async throws`
  - `deleteReceivedClip(_ shareID: UUID) throws`
  - `videoURL(for:) -> URL?` / `thumbnailURL(for:) -> URL?`
  - `resetDisplayedState()` / `clearLocalAccountData(for account: UUID)`

## フロントエンド UI 導線

- `FoLog/App/FoLogApp.swift`: `VideoShareService` を環境注入し、サインイン時にサポート確認・公開鍵登録・60 秒ごとの更新、サインアウト時に表示状態をリセット。デザインプレビュー（`--design-preview`）では模擬データで UI を確認可能。
- `FoLog/Views/VideoShareViews.swift`:
  - `SendVideoShareDialog`: 単発動画画面から開く中央ガラスダイアログ（スクロールなし・ページ送り対応）。宛先選択→送信中→送信完了の演出後に自動で閉じる。
  - `FriendsVideoStrip`: 友だちタブに表示する横スクロール動画欄（新着カード・受信済みプリントカード・受け取り待ちピル行と送信取り消しメニュー）。該当データが空のときは非表示。
  - `ReceivedClipPlayerSheet`: 既存の `ClipPlayerSurface` を再利用した受信動画プレイヤーシート（削除確認ダイアログ付き）。
- `FoLog/Views/FriendsView.swift`: `FriendsVideoStrip` を組み込み、手動更新と定期更新を `videoShare.refresh()` と連動。
- `FoLog/Views/ClipViews.swift`: 単発動画（`!isDay`）かつ友だち機能対応時に「友だちに送る」ボタンと丸型ガラスの共有ボタンを並べ、`SendVideoShareDialog` を開く。

## 本番 Supabase 反映チェックリスト（未適用）

この変更時点では本番 `ddqlwppzooxegasphucm` には適用していません。反映時は次の順で行います。

1. マイグレーション適用:
   - `supabase/migrations/20261223223000_ephemeral_video_shares.sql` を適用し、`storage.buckets` に `video-shares`（非公開、`file_size_limit = 2097152`）が作成されたことを確認。
   - `supabase/tests/video_shares.sql` をトランザクション内で確認。
2. Edge Functions シークレット設定:
   - 24 文字以上のランダム文字列で `VIDEO_SHARE_CLEANUP_SECRET` を設定。
3. Edge Functions デプロイ:
   - `video-shares`（JWT は関数内で `auth.getUser` 検証）
   - `cleanup-video-shares`（`--no-verify-jwt`、ヘッダー `x-cleanup-secret` を定数時間比較で検証）
   - `delete-account`（再デプロイで削除前 Storage 掃除を有効化）
4. 定期クリーンアップ登録（`pg_cron` + `pg_net` + Vault）:

```sql
create extension if not exists pg_cron with schema extensions;
create extension if not exists pg_net with schema extensions;

select vault.create_secret('https://<project-ref>.supabase.co', 'folog_project_url');
select vault.create_secret('<VIDEO_SHARE_CLEANUP_SECRET>', 'folog_video_cleanup_secret');

select cron.schedule(
  'cleanup-video-shares-hourly',
  '17 * * * *',
  $$
  select net.http_post(
    url := (select decrypted_secret from vault.decrypted_secrets where name = 'folog_project_url') || '/functions/v1/cleanup-video-shares',
    headers := jsonb_build_object(
      'Content-Type', 'application/json',
      'x-cleanup-secret', (select decrypted_secret from vault.decrypted_secrets where name = 'folog_video_cleanup_secret')
    ),
    body := '{}'::jsonb
  );
  $$
);
```

5. 動作確認:
   - 2 アカウント間で `upsert_video_share_key` → `sendVideo` → `receive` → Storage から `.bin` が削除されることを確認。
   - `cleanup-video-shares` の手動 POST（誤シークレット 401、正シークレット 200）を確認。
   - `docs/privacy.md` と App Store プライバシー申告を、UI を公開する前に最終確認。
