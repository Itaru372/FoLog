# 設定画面：選択された3案目の実装

選択された画像は `selected-design.png`。既存のiOSアプリへSwiftUIで実装する。

## 変更

- 目標を「1日／1週間」で切り替える一つの時間・分ホイールに変更。
- 日・週の編集中の値は別々に保持し、「完了」で両方を既存の `dailyGoal` / `weeklyGoal` に保存。未確定の変更は設定を閉じると破棄。
- 日は10分〜10時間・10分刻み、週は30分〜70時間・30分刻み。上限の時間では分を0、0時間では最小値以上に制限。以前に保存された刻み外の分数は表示時に書き換えない。
- プロフィール、アプリ、FoLogについてを、同一面内の行と区切り線へ整理。
- 別チャットで移動された「活動を共有」は友だちセクションに保持。共有値やサービスの保存処理を変更しない。
- 標準SwiftUI Picker、セグメント選択、@Stateの編集値、@AppStorageの保存値を使用。製品の実際の保存先と操作を維持するため、Webプロトタイプは新設しない。
- 大きな文字では保存値を縦配置でき、画面をスクロールして操作可能。ホイールのみ文字サイズをxxxLarge以下に抑え、選択肢の重なりを防ぐ。

## 検証

- Simulator: iPhone 18 Pro / iOS 27.0（2AF5973A-FF32-48D2-B61A-01CDE6D3F3F7）。別チャットのiPhone 17とは操作先を分離。
- ビルド・起動成功。最終関連テスト4件合格（単体1件・UI3件）：`/private/tmp/folog-settings-wheel-tests-final.xcresult`。
- 目標の下限・上限、既存の刻み外の値、日・週の編集保持、保存後の再表示、未確定値の破棄、最大文字サイズでの日・週の編集と保存を確認。
- プライバシー・撮影設定への遷移と戻る操作も合格：`/private/tmp/folog-settings-wheel-tests-v2.xcresult`。撮影設定の従来の時間コントロール操作は初回の結果で合格：`/private/tmp/folog-settings-wheel-tests.xcresult`。
- ダークのlaunch引数だけでは画面がライトのままだったため、`simctl ui <専用Simulator ID> appearance dark` で外観を実際に切り替えて再実行。1件合格：`/private/tmp/folog-settings-real-dark.xcresult`。画面でも暗色であることを確認。検証後は専用Simulatorをライトへ戻す。
- 初回2失敗はテストがPickerコンテナーのIDを子PickerWheelのIDとして検索していたため。Pickerの子を参照するよう修正。2回目の最大文字テストの失敗は、上に戻る必要がある位置で下向きにしか探索しないテスト手順が原因。外側の余白を使って上へ戻る手順に修正。最終実行に失敗なし。
- `settings-light.png`、`settings-dark.png`、`settings-lower-dark.png`、`settings-largest-text.png` が実画面。`comparison.png` は選択案・初回実装・修正後実装を同時比較したもの。
- 実機のタッチ感、VoiceOverの読み上げ実操作、横向き、実サービスへの共有の送信は未確認。今回のSimulator検証をカメラ・AI・音楽・共有の実機機能検証とは扱わない。

詳細なデザイン比較は同じフォルダーの `design-qa.md`。リポジトリ直下の既存QAには今回のレポートへのリンクを追加。
