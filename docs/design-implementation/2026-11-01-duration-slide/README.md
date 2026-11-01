# 時間選択：外観を保った連続ドラッグ

依頼：15・25・50分の選択部分を、スライド中は中間位置にも動かし、外枠や他の操作の見た目は変えない。

作業開始時の未コミット差分には、GestureStateによる連続移動と、外枠を不透明にする変更が同時に含まれていた。連続ドラッグの処理を残し、外枠はHomeGlassSurface、下部の下地は以前の透過状態に戻した。「撮る」のスタイルは変更していない。

- 指の移動量をそのまま選択表示の位置に反映。端からはみ出す位置は制限する。
- ドラッグ中は時間を確定せず、離したところに最も近い15・25・50分へspringで収める。
- 選択位置の区切りを越えた時にselectionの触覚を返す。
- 通常タップによる選択を維持。
- 外枠・余白・下部の撮影ボタンは以前のデザインを維持。

検証：Simulatorビルド成功。中間位置の計算・離した時の確定・従来の時間と目標操作の3テスト合格。結果バンドル：`/private/tmp/folog-continuous-preserved.xcresult`。

実機：[redacted]（[redacted]）にチーム[redacted]でビルド・更新インストール成功。jp.folog.appの起動も成功。ログ：`/private/tmp/folog-20261101-continuous-device.log`。成果物はインストール用一時フォルダー`install-ios-device.sMV5qp/DerivedData/Build/Products/Debug-iphoneos/FoLog.app`を使用し、正常終了時に自動削除。実機での指の操作感の確認は含まない。

## 数字を固定する追加修正

スライド中のプレビュー数字を選択カプセルの中に描く方式を廃止。15・25・50分を各区画に常時固定し、その下をカプセルが動く。カプセルが重なった部分だけ固定ラベルの色をマスクで切り替える。外枠・撮るボタンには変更なし。関連3テスト合格（`/private/tmp/folog-fixed-duration-labels.xcresult`）。
固定数字版も[redacted]へ更新インストール・起動成功（終了コード0）。ログ：`/private/tmp/folog-fixed-duration-device.log`。実機上の指の操作感は未確認。
