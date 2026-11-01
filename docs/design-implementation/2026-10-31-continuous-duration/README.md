# 連続して動く時間選択

15／25／50分の間の位置も、ドラッグ中は指の移動量に追従する。指を離したときにだけ最寄りの候補へ確定し、springで停止位置へ収める。確定する時間は15／25／50分の3候補で、17分などは作らない。

UISegmentedControlは選択面の任意の中間位置を公開していないため、時間選択の部分だけSwiftUIのDragGestureとGestureStateへ置き換えた。ガラス自体は標準のglassEffectを使用。黄色・黒い丸みのある太字・不透明な外側背景は維持した。透明度を下げる設定ではガラスを省き、動きを減らす設定では停止時のアニメーションを省く。

GestureStateに移動量だけを保持し、AppStorageの時間は終了時だけ更新する。キャンセル時は未確定の移動量が自動で消える。候補の境界を通過したときだけselection触覚を鳴らす。

2026-10-29の幅を広げて段階的に切り替える判定と、2026-10-31のUISegmentedControlによる離散的な表示は、この部分では使用しない。

## 検証

- Simulatorビルド成功。
- 中間位置（例：区画幅100ptで125pt、75pt）を保持する位置計算、端の制限：単体テスト合格。
- 小さいドラッグからの確定、50分へのドラッグと開始ボタンへの反映：UIテスト合格。
- 通常文字・最大文字での全候補タップと設定保持：UIテスト2件合格。
- 合計4件合格・失敗なし。`/private/tmp/folog-continuous-duration.xcresult`。
- 停止後の画面を目視確認。`continuous-duration-released.png`。

- i-iPhone17（00008150-001848692E46401C）、署名チームZXPF859N6Cで実機ビルド・更新インストール成功。起動も終了コード0で成功。
- 実機ビルド成果物は`install-ios-device.v1M364/DerivedData/Build/Products/Debug-iphoneos/FoLog.app`（スクリプト終了時に一時ビルドを自動削除）。端末上のインストール先は`/private/var/containers/Bundle/Application/C60175D2-7F42-4612-97C2-A1161A34BED9/FoLog.app/`。
- ログ：`/private/tmp/folog-continuous-duration-device.log`。実機での指の追従感・触覚の体感は未確認。
