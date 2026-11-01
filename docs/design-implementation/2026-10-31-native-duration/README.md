# 標準の集中時間Picker

15／25／50分の独自のガラス表示・黄色い選択面・GeometryReader・DragGesture・境界判定を削除し、SwiftUI標準の `Picker`（`.segmented`）へ置き換えた。Liquid Glassの外観と切り替え操作はOS標準へ任せる。追加のglassEffectや背景は重ねない。選択変更時の軽いselection触覚、AppStorageの設定保持、開始ボタンへ時間を引き継ぐ流れは維持した。

通常の文字サイズと最大文字サイズで、全候補のタップ、選択状態、開始ボタンの時間表示、タブ移動後の選択保持をUIテストで検証する。削除した独自境界ロジックの単体テストとドラッグテストは、標準Pickerの利用テストへ置き換えた。

2026-10-29の独自スライド判定は、この変更で廃止する。

## 検証結果

- iPhone 17 Simulator（iOS 27.0）でビルド成功。
- 通常・最大文字サイズのUIテスト2件合格、失敗なし。
- 結果バンドル：`/private/tmp/folog-native-duration-20261031.xcresult`。
- `native-duration.png` と `native-duration-largest-text.png` を保存。通常画面を目視確認し、標準の白い選択表示・ラベル配置に問題がないことを確認した。

## 実機

- i-iPhone17（UDID `00008150-001848692E46401C`）へ、署名チーム `ZXPF859N6C` でビルドした現在の作業ツリーを更新インストール。終了コード0。
- ビルド成果物：`/var/folders/yz/7jkzd_p56tq_lchr71rt3fh00000gn/T/install-ios-device.DzHnxq/DerivedData/Build/Products/Debug-iphoneos/FoLog.app`（インストールスクリプト終了時に一時ビルドを自動削除）。
- インストール先：`/private/var/containers/Bundle/Application/B31F543D-3A72-4E87-898D-EE21A15C6879/FoLog.app/`。
- `devicectl device process launch` で `jp.folog.app` の起動成功を確認。実機での操作感は未確認。
- ログ：`/private/tmp/folog-native-duration-device-20261031.log`。

## 視認性・元の色と文字の保持

ユーザーから透けすぎと文字の見た目の変更を指摘されたため、ホーム下部に不透明な背景を戻した。開始ボタンはPalette.yellowの下地と同色のガラスのハイライトを組み合わせ、元のはっきりした黄色と黒い太字を維持する。

時間の切り替えはネイティブのUISegmentedControlをUIViewRepresentableで使用する。SwiftUIのsegmented Pickerでは状態ごとの文字属性を指定できないため、このコントロールだけに17ptのシステム太字・選択時の黄色と黒文字・通常時の薄いグレーを指定する。グローバルなappearanceは変更しない。元の58ptの高さと、最大文字サイズで読みやすくなる拡大を維持する。独自のドラッグ処理は復活させない。

視認性修正後も通常・最大文字サイズのUIテスト2件が合格（`/private/tmp/folog-native-duration-contrast-20261031.xcresult`）。`native-duration-contrast.png` で、背後の文字が重ならず黄色と太字が戻っていることを目視確認した。

- 文字のフォントは元のSwiftUIのfontDesign(.rounded)へ合わせ、ネイティブ側も丸みのある17pt太字に指定した。
- 視認性修正版の実機ビルド・上書きインストール・起動は成功。対象はi-iPhone17（`00008150-001848692E46401C`）、Bundle IDは`jp.folog.app`。
- ビルド成果物：`/var/folders/yz/7jkzd_p56tq_lchr71rt3fh00000gn/T/install-ios-device.EZOgii/DerivedData/Build/Products/Debug-iphoneos/FoLog.app`（スクリプト終了時に一時フォルダーを自動削除）。
- 実機インストール先：`/private/var/containers/Bundle/Application/9E595E8D-B0F2-43BD-9768-B9DD2726C803/FoLog.app/`。
- ログ：`/private/tmp/folog-original-colors-device-20261031.log`。実機上での見た目・操作感の確認は含まない。
