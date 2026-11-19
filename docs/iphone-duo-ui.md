# iPhone DuoへのUI対応

2026-10-21にApple公式資料とローカルSDKを確認。

## 確認した仕様

- 外側画面はcompact幅、内側画面は縦横ともregular。画面の向きや機種名ではなく、サイズクラスと実際のコンテナの大きさでレイアウトを決める。
- 開閉やSplit Viewでアプリがリサイズされる。選択内容、開いているログ、進行中の記録を維持する。
- 標準のTabView、NavigationSplitView、ツールバー、シートを利用する。27.1 SDKでビルドすると、側面へのバー配置などduoの表示規則に追従する。
- safe areaは左右対称とは限らない。操作要素はSwiftUIが提示するsafe area内に置き、背景だけを外へ広げる。
- 折り目やカメラのreserved regionsを扱うArrangementViewなどのAPIはiOS 27.1で追加された。ArrangementViewを採用する場合はScrollViewの外側に配置する。

## 今回の実装（2026-10-21時点・2026-11-18コード照合済み）

- 記録中（`FocusRoomView`、`TodayView.swift:306`）と友だち画面（`FriendsView.swift:23`）は、`AdaptiveColumns` により regular幅で600pt以上、compact幅で700pt以上の場合に2列を使う。値はコンテンツを収めるための目安であり、duo固有の画面寸法ではない。
- （**未実装の計画 / 改善候補 P1-9**）集中ホーム（`TodayView`、`TodayView.swift:34-50`）は当初2列対象に含まれていたが、CLIP POP移行後の現行実装では1列（`.readableContent()` `maxWidth: 640`）のみとなっている。2列対応の要否は `REDESIGN_PLAN.md` / `CODEX_HANDOFF.md` にて再整理している。
- AnyLayoutで列を切り替え、レイアウト変更で子ビューの状態を失わないようにする。アクセシビリティ文字サイズでは1列にする。
- ログはNavigationSplitViewで一覧と詳細を構成し、システムに列の展開・折りたたみを任せる。選択はセッションIDで保持する。
- 予定・設定・カメラ確認は標準ツールバーに配置。タブは標準Tab APIを使う。
- 初回案内は広い画面でサンプルと説明を横に並べる。狭い画面や大きな文字では既存の省スペース表示を使い、スクロールなしで開始できる構成を維持する。
- 横向きと最大文字サイズが重なる場合は、初回案内を機能名・機能切り替え・動きの停止・開始操作に絞る。
- 集中設定の開始ボタンはsafeAreaInsetで下端に配置し、設定項目をスクロールしていても押せるようにする。
- 設定、AI、招待、ログ詳細などは本文の幅を抑える。外側画面の横向きを含むリサイズに備え、portraitと左右のlandscapeを宣言する。

## 開発環境による制限

確認時の環境はXcode 27.0（27A266a）、iOS 27.0 SDK。ArrangementView、reservedRegions、onHingeChangeはインストール済みSDKには存在しない。

この変更は現SDKで扱えるリサイズ対応。duoの全面表示、側面ツールバー、折り目による領域分割の最終対応にはXcode 27.1以降でのビルドと確認が必要。新APIを推測したコードや、機種固有のヒンジ寸法による回避は追加していない。

容量に配慮し、duoのシミュレータ・追加SDK・AIモデルはダウンロードしない。既存のiOS 27.0 Simulatorを使用し、最終検証先はiPhone 17eとした。途中でXcodeBuildMCPの接続が切れたため、標準のxcodebuildと既存のビルドキャッシュに切り替えた。これはduoの開閉、半開き、左右のSplit View、カメラ切り替えの検証にはならない。

## 一次資料

検証結果は [duo向けリサイズUIの検証](verification/2026-10-21-duo-ui/README.md) を参照。

- [Preparing your app for iPhone Duo](https://developer.apple.com/documentation/technologyoverviews/preparing-your-app-for-iphone-duo)
- [Designing for iPhone Duo](https://developer.apple.com/design/human-interface-guidelines/designing-for-iphone-duo)
- [Prepare your app for iPhone Duo — Tech Talk](https://developer.apple.com/videos/play/tech-talks/111461/)
- [Strike a pose with adaptive layouts on iPhone Duo — Tech Talk](https://developer.apple.com/videos/play/tech-talks/111463/)
- [SwiftUI updates — September 2026](https://developer.apple.com/documentation/updates/swiftui)
