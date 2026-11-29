# 起動時間の比較

| 起動先 | 変更前 (中央値・範囲) | 変更後 (中央値・範囲) | 中央値の差 |
| --- | ---: | ---: | ---: |
| はじめに | 3.970 秒 (3.728–4.486) | 3.393 秒 (3.334–3.617) | 0.577 秒短縮 (14.5%) |
| ホーム | 3.885 秒 (3.355–4.713) | 3.863 秒 (3.410–4.704) | 0.022 秒短縮 (0.6%、測定のばらつきの範囲内) |

変更前は `b3bb001` に同じ計測テストだけを追加したもの。Xcode 26.6、同一の iPhone 17 シミュレーター (iOS 27.0)、Release ビルドで各画面を各 10 回計測した。毎回プロセスを終了・再起動し、`XCTApplicationLaunchMetric` で起動開始から最初のフレームが表示されるまでを測った。記録が空の通常の永続ストアを使い、`-onboarded` で起動先のみ切り替えた。初回インストール直後や実機での測定ではない。

## 再計測

変更前・変更後とも同じ専用シミュレーターを使い、永続ストアを空にする。計測前に専用シミュレーターを消去するか、新規に作成して FoLog を新規インストールし、両方の計測が終わるまで記録を作成しない。

Xcode で `FoLog` スキームを `FoLogLaunch` に複製し、Build と Test から `FoLogTests` (ユニットテスト) を外す。`FoLogUITests` のみを実行することで、`@testable` を使わない通常の Release ビルドを計測できる。変更前を測るときは計測テストだけをベース版に適用する。

```sh
xcodebuild test -project FoLog.xcodeproj -scheme FoLogLaunch -configuration Release \
  -destination "platform=iOS Simulator,id=<同じシミュレーターのUDID>" \
  -parallel-testing-enabled NO -resultBundlePath launch.xcresult \
  -only-testing:FoLogUITests/FoLogUITests/testHomeLaunchPerformance \
  -only-testing:FoLogUITests/FoLogUITests/testOnboardingLaunchPerformance \
  CODE_SIGNING_ALLOWED=NO COMPILER_INDEX_STORE_ENABLE=NO ONLY_ACTIVE_ARCH=YES
xcrun xcresulttool get test-results metrics --path launch.xcresult
```
