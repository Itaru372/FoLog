# 集中スコアの検証（2026-10-17）

## 確認できたこと

- シミュレーター向けビルド成功。
- 単体テスト：21件成功、0件失敗、2件スキップ。スキップは明示的なモデルダウンロードと実機GPU推論。
- UIテスト：通常の開始・停止・休憩・終了・自己評価保存、最大文字サイズでの開始と保存、自己評価によるスコア更新と保存の3シナリオが成功。
- 新規のスコア画面テストで見つかったaccessibility identifierの重複を修正し、当該テストを再実行して成功。
- 集中％の分母、未判定の扱い、スコアの重み、30秒の低変化条件、動きによるリセット、撮影間隔の空白、重複区間の集計、暗い/単色画像、露出の変化、状態・理由の保存と再読み込みを確認。
- 過去相当の集中状態がnilの観測は未判定になることを確認。実際の旧バージョンで作ったデータベースからの移行と、実機内の既存記録の確認は未実施。
- ライト/ダーク表示の配置、数字と文字の読みやすさ、自己評価の選択状態をシミュレーターで確認。
- 自己評価の配置変更後に通常・最大文字サイズの2シナリオを再実行し、2件とも成功。

## 画面

以下は**合成データによるUI確認用**。AIが人の集中を測った結果ではない。

- [結果画面・ライト](report-light.png)
- [結果画面・ダーク](report-dark.jpg)
- [タイムライン・ダーク](timeline-dark.jpg)

サンプルは記録20分、集中15分、停滞3分、未判定2分、AI判定90％。集中75％、判定済み区間の集中率83％、自己評価4/5でスコア81。

## 実機と未確認事項

対象は i-iPhone17、UDID `00008150-001848692E46401C`、bundle ID `jp.folog.app`。

CoreDeviceの読み取りでは登録済みだが開発用tunnelはdisconnected。ユーザーから「今は接続できない」と回答あり。モデルの準備状況も実機から取得できていない。

実機インストール補助スクリプトは表示の「No」を端末IDとして誤解釈して失敗。確認済みUDIDを直接使うビルドへ切り替えたが、Xcodeは `No Accounts` / `No profiles for 'jp.folog.app'` と報告。現在の唯一有効なApple Development証明書のチームとプロジェクトのチームも異なる。署名を除いた実機向けビルドは成功。`Debug-iphoneos/FoLog.app` の実行ファイルがMach-O arm64であること、bundle IDが `jp.folog.app` であることを確認した。署名なしのため、この成果物のままではインストールできない。

**実機への更新インストール・起動は未実施。** 実際の机・手元での判定精度、10秒間隔の達成、30分以上の電池・発熱、現物での旧ログ保持は未検証。画像AIの精度や継続10秒実行を確認済みとは扱わない。

再開時は対象iPhoneの接続・ロック解除を確認し、Xcodeで使えるApple DeveloperアカウントとFoLogのプロファイルを整え、現在のソースを署名付きで再ビルドしてからインストール・起動を別々に確認する。既存アプリやデータは削除しない。

## ローカルの検証成果物

- 単体テスト結果：`~/Library/Developer/XcodeBuildMCP/workspaces/FoLog-03b45d32bdc9/result-bundles/test_sim_2026-10-17T08-42-37-212Z_pid41997_0fad970c.xcresult`
- 通常・最大文字サイズのUI結果：`~/Library/Developer/XcodeBuildMCP/workspaces/FoLog-03b45d32bdc9/result-bundles/test_sim_2026-10-17T08-43-53-829Z_pid41997_1f1feab7.xcresult`（スコアテストの初回失敗を含む）
- スコアテストの修正後結果：`~/Library/Developer/XcodeBuildMCP/workspaces/FoLog-03b45d32bdc9/result-bundles/test_sim_2026-10-17T08-47-57-510Z_pid41997_d4e7a1f4.xcresult`
- 配置変更後のUI再検証：`~/Library/Developer/XcodeBuildMCP/workspaces/FoLog-03b45d32bdc9/result-bundles/test_sim_2026-10-17T08-54-48-679Z_pid41997_a0111700.xcresult`
- 実機向け署名なしビルド：`/tmp/folog-focus-device-derived/Build/Products/Debug-iphoneos/FoLog.app`（このままではiPhoneにインストールできない）
- 実機向け署名なしビルドログ：`/tmp/folog-focus-device-unsigned-build.log`
