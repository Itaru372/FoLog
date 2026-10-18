# FoLog

机に向かった時間と活動を残し、友だちやグループとゆるくつながるiPhoneアプリ。SwiftUI / SwiftData、iOS 18以降、`jp.folog.app`。

細かい仕様を相談するときは、[機能の壁打ちノート](docs/product/feature-discussion.md)へ。今の動き・決めたいこと・未採用の案を機能ごとにまとめています。

## 使い方

1. 時間・教科を選んで集中を開始。カメラは任意。アプリを離れると一時停止します。
2. 画像AIを使うときは「設定 → 端末内AI」または開始画面の「画像AIを準備する」からインストール。
3. 「友だち」でWeb経由のパスキーログイン（初回はメール確認）。QR・招待リンク・12桁コードで友だちを追加できます。
4. 「グループ → 作る」で名前・絵文字・友だちを選択。グループ内のQR招待からも参加できます。
5. 「いまの活動を知らせる」をオンにすると、友だち・グループのアイコンに活動絵文字が表示されます。アイコンを押すと意味を確認できます。

## Siri・ショートカット

「FoLogで集中する準備」「FoLogの今日の集中時間」「FoLogのログを開いて」に対応するApp Intentsを追加。時間・教科はショートカットで指定できます。集中の開始とカメラはアプリで確認し、今日の時間を答える操作には端末認証が必要です。iOS 27でも利用するシステム連携で、最小対応はiOS 18のままです。[仕様と検証範囲](docs/platform/ios27-siri.md)

## 集中スコア

画像AIと動きの比較を10秒ごとを目標に実行。30秒以上の低変化を停滞と推定し、終了時に集中％・タイムライン・自己評価を合わせたスコアを表示します。考え中・読書中の誤判定はログから訂正できます。処理速度・発熱で間隔は延びます。[判定・計算式・変更点](docs/product/focus-score.md)

## 端末内AI

推論は **MLX Swift / MLXVLM**。旧GGUF・llama.cppブリッジはアプリから参照していません。モデルは同梱せず、アプリからHugging Faceへ接続して、端末RAMに応じた1モデルをインストールします。Hugging Faceのアカウント・APIキーは不要です。

| 端末RAM | 選択モデル（4bit） | 配布元 | ダウンロード概算 |
|---|---|---|---|
| 4GB以下 | LFM2.5-VL-450M | [LiquidAI](https://huggingface.co/LiquidAI/LFM2.5-VL-450M-MLX-4bit) | 382MB |
| 6GB | LFM2.5-VL-1.6B | [MLX Community](https://huggingface.co/mlx-community/LFM2.5-VL-1.6B-4bit) | 1.5GB |
| 8GB以上 | LFM2.5-VL-3B | [LiquidAI](https://huggingface.co/LiquidAI/LFM2.5-VL-3B-MLX-4bit) | 2.39GB |

`physicalMemory`の公称容量との差を考慮し、4.5GiB未満を450M、7.5GiB未満を1.6B、それ以上を3Bに振り分けます。現在のiPhoneで一般的でない5GB/7GBの場合は1.6Bになります。

モデルは固定リビジョンから取得し、必要容量・ファイルサイズ・重みのSHA-256を検証後にインストール完了とします。Application Supportに保存し、iCloudバックアップ対象から除外。途中で中断しても確認済みのファイルは次回利用します。インストール後の推論はオフラインで動作します。カメラ画像をAIの提供元へ送信しません。

## 友だち・グループ

- QRには`folog://invite/friend?code=…`または`folog://invite/group?code=…`を格納。リンクを開くだけでは追加されず、確認画面で追加・参加します。
- 招待は24時間・1回限り。新しいQRの作成時は同じ発行者の古い招待を無効にします。参加は1分5回まで。
- グループは最大30人、自分が参加するグループは最大20個。グループ参加は友だち追加とは別です。
- グループメンバーには、自分で共有したログと、共有をオンにした活動のみが見えます。
- 活動は✏️勉強、💻作業、📖読書、🚶離席、🎨取り組み中、⏱️集中、☕️休憩。AIが不明・古い場合は具体的な活動を表示しません。
- 一時停止・終了・共有オフで活動を消去。通信切断時は150秒で失効。ブロックはグループ内でも双方向に適用。
- 退出時は参加権限・その人の招待を削除。オーナー退出時は残るメンバーに引き継ぎ、最後の人が抜けるとグループを削除します。
- 共有するログは時間・予定の教科のみ。画像、AI判定全文、自己評価は共有しません。

## 開発

`project.yml`がプロジェクト設定の正本です。XcodeGenで生成後、Xcodeで`FoLog`スキームをビルドします。MLX Swift LM 2.31.3 / MLX Swift 0.31.3を固定し、`Package.resolved`で依存関係を記録します。

```sh
xcodegen generate
```

Supabaseの接続先は`FoLog/Resources/Backend.json`の公開用設定。サービスロールキーはアプリに入れません。現在はAppleの有料開発者登録を使わず、`ASWebAuthenticationSession`からWebのパスキー認証へ接続します。設定・検証・公開待ち事項・リリース時のApple移行は[Web認証の資料](docs/web-auth.md)を参照してください。

- データモデル: `FoLog/Models/`
- AIとダウンロード: `FoLog/Services/LFMService.swift`, `AIModelInstaller.swift`
- ソーシャルAPI: `FoLog/Services/SocialService.swift`
- DB変更: `supabase/migrations/`
- DB権限・招待テスト: `supabase/tests/access.sql`, `groups.sql`（一時fixtureをrollback）
- 検証結果と実機確認の残件: `docs/implementation-2026-10-11.md`

`Native/`と旧モデル用の`scripts/`は従来実装の保管物です。現在のビルド・モデルインストールには使用しません。`docs/history/`内の旧FocusLog証跡も現在の実機動作の証明にはなりません。
