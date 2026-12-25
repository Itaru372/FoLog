# FoLog

[English](./README.md) | 日本語

![FoLogの紹介画像](./folog-readme-hero.png)

机で勉強しているときスマホでショートを見てドパってしまう時がよくあります。そんな時にiPhoneにFoLogを入れてカメラを自分に向け、自分を撮影しましょう。あなたの集中を点数にしてくれたり、勉強を10秒の動画にして友達と共有できます。

**紹介ホームページ:** [folog.vercel.app](https://folog.vercel.app/ja/)

このアプリは予算の関係でまだApp Storeへの公開ができていませんが、近日中に申請をする予定です。

## なぜ作ったか

- 勉強中にTikTokやInstagramをいじってしまう！<br>誰かに見られていたら集中するのに、、、<br>そこで**スマホに自分を監視させるアプリ**を思いついた！！<br>でもスマホが近くにあったら触っちゃうー！<br>だから**別のアプリを開いても遊んでたら通知する**ようにした！
- なんか友達と共有すんの流行ってるからそれも追加した！(BeRealみたいにね)
- 自分の勉強してる姿とかプライベートだからAI判定をローカルにした！

## できること
- **自分の頑張りを10秒の動画に！**: 一回の勉強の集中の動画を10秒のタイムラプスにします。簡単に自分の勉強してる姿を見れます！
- **自分の勉強の集中度スコア**: AIがあなたの勉強している姿を判断して集中をどのくらいしているかのスコアをつけます。
- **プライバシーを重視した友達との共有**: 友達と共有する範囲を自分で設定でき、10秒のタイムラプス動画を共有するときは暗号化されています。

## スクリーンショット

<p align="center">
  <img src="./01-today.png" alt="ホーム" width="23%">
  <img src="./02-focusing.png" alt="集中中" width="23%">
  <img src="./03-reflection.png" alt="振り返り" width="23%">
  <img src="./04-focus-score.png" alt="集中スコア" width="23%">
</p>

<p align="center">
  <img src="./05-timelapse.png" alt="タイムラプス" width="23%">
  <img src="./06-records.png" alt="ログ" width="23%">
  <img src="./07-friends.png" alt="友だち" width="23%">
  <img src="./08-video-sharing.png" alt="動画の送信" width="23%">
</p>

## どうやって作ったか・工夫したところ

- TikTokとかInstagramとか関係ないことをしたらすぐに通知が行くように**iOSのScreenCaptureKit**を使った。さらにそれを判定する**AIのバックグラウンドCPU推論**を掛け合わせた
- RAMが4.5GBより小さい端末では2Bのモデルが載らないので、**RAM容量でLFM3-VL-2BとLFM2.5-VL-450Mを自動で切り替わる**ようにした。
- 勉強中にスマホを何をいじっているかを判断するためにバックグラウンドで判断する必要があるが、**iOSのバックグラウンドではGPUが使えない**という制約があったためバックグラウンドの判断が必要なときは**自動的にCPU推論に切り替える**ようにした。
- **画面フレームなどは端末内でAIの処理をし終えた次第、自動的に削除**されるようになっています。**動画を共有する際は暗号化してプライバシーを守る**設計にしました！

## 使用技術

- **iOS アプリ / ウィジェット**: Swift, SwiftUI（iOS 26.0+）, WidgetKit / ActivityKit（ライブアクティビティ・Dynamic Island）, SwiftData, AVFoundation, App Intents, ScreenCaptureKit（iOS 27+ 実機）<br>*このような技術を使うため、このアプリはiOS26以上でフル機能はiOS27以上となっています。
- **端末内 AI**:
  - `llama.cpp`（Objective-C++ ブリッジ）+ LiquidAI `LFM3-VL-2B`（GGUF Q4_0、RAM 4.5GB 以上の端末）
  - `mlx-swift` / `mlx-swift-lm` / `swift-transformers` + LiquidAI `LFM2.5-VL-450M`（4-bit、RAM 4.5GB 未満の端末）<br>*今後ファインチューニングした自作のモデルに変更する可能性はあります。
- **バックエンド / 認証 / Web**: Supabase（PostgreSQL, RLS, Edge Functions）, 静的 HTML/CSS/JS（Vercel 配信：認証画面・紹介ページ）（今後PostHogによるA/Bテストなどのために導入するかも。これはアプリ本体でもホームページでもです。）
- **開発ツール**: XcodeGen, 自作のスクリプト（`scripts/dev.sh`, `scripts/check.sh`）

## 動かし方（インストール・実行手順）

### 必要な環境
- macOS / Xcode 27 以降（iOS 26.0以降のSDK）
- [XcodeGen](https://github.com/yonaskolb/XcodeGen)
- `cmake`, `ninja`（`llama.cpp` ランタイムのビルドに必要）
- Node.js（任意ですがもしWeb テストを実行する場合）

### 手順

1. まずこのリポジトリをクローンする
   ```sh
   git clone https://github.com/Itaru372/FoLog.git
   cd FoLog
   ```

2. 検証済みリビジョンの `llama.cpp` から `Native/LFMRuntime.xcframework` をビルドする
   （容量が大きいため Git 管理外になっています。注意してください）
   ```sh
   git clone https://github.com/ggml-org/llama.cpp.git ../llama.cpp
   git -C ../llama.cpp checkout 8642541b255bfb5dc39cd351a178be09013a55d6
   LFM_LLAMA_SOURCE=../llama.cpp ./scripts/build_runtime.sh
   ```

3. Simulator 向けにビルドしてユニットテストを実行する
   ```sh
   ./scripts/dev.sh build
   ./scripts/dev.sh test
   ```
   ※ もし Simulator 名が異なる場合は `FOLOG_SIM="iPhone 17 Pro" ./scripts/dev.sh build` のように指定してください。

4. デモデータ入りのプリセットで画面を確認する
   ```sh
   ./scripts/dev.sh launch home
   ```
   ほかに `focus` / `reflection` / `friends` / `records` / `schedules` / `onboarding` などのプリセットがあります（一覧は `./scripts/dev.sh launch --list`）。

5. もし実機で動かす場合
   - カメラによる撮影やその動画の10秒のタイムラプス動画生成や端末のAI推論などは**シミュレーターの制約でできないためiPhone本体の実機が必要**になります。
   - 実機ビルド時は `project.yml` の `DEVELOPMENT_TEAM` を自分の Apple Developer Team に変更してから `xcodegen generate` を実行してください（署名なしのビルド確認だけなら `./scripts/dev.sh device-build` で実行できます）。
   - AI モデルはアプリ初回利用時に実機から任意で Hugging Face経由で自動的にダウンロードできます。

6. （任意）lint・Web テストの実行（これはログイン用のパスキーなどを実行したいとき）
   ```sh
   ./scripts/check.sh
   npm --prefix web test
   ```

## AIの利用について
- **開発での利用**: このアプリのほとんどのコードはAIによって生成されています。<br>僕自身Swiftのみを専門にしていることもあって**AIによるコードレビューなどAIエージェントなどのハーネスエンジニアリング**によってコードの品質を担保しています。<br>具体的に**Codex, Antigravity, Devin**を使用しています。
- **アプリ内のAI機能**: 集中スコアのためにこのアプリにはAI機能を入れています。具体的に端末内に任意にインストールできる**LiquidAIのLFMモデル**を使用しています。
- **このREADMEについて**: 僕の母国語が日本語なのもあって**全て日本語で自分でタイピングして執筆**し、**英語版の翻訳のみGemini 4 Neon**を使っています。