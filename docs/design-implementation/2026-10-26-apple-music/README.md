# Apple Musicでのアプリ内再生

2026-10-26。CLIP POPのBGMを、Apple Musicの曲をFoLog内で再生する形へ拡張した。Apple Musicの音源を動画へ合成・ダウンロード・再配布する処理は追加しない。

[曲選択](catalog.png) / [範囲指定](range.png) / [動画へ設定した状態](attached.png) / [許可拒否時](denied.png)。画面の曲はすべて架空のテストデータで、実際の人気曲・音声配信ではない。

## 操作

1. 動画の「曲を選ぶ」からApple Musicを許可する。
2. 「日本で人気」か、曲名・アーティストの検索から選ぶ。
3. 「開始」「終了」で秒単位の範囲を指定。「再生」で聴いて「使う」で保存する。
4. 動画の再生ボタンから、選んだ範囲の音楽を一緒に再生する。曲は繰り返し、動画終了・一時停止・画面を離れたときに止める。「曲をスキップ」で音楽だけを止められる。

単発と1日のまとめの設定は別々に保存する。範囲選択中には「曲を聴く」から曲全体も再生できる。曲の再生は本人の操作で始める。通常画面へMP4やMusicKitの実装説明を追加していない。

Apple Music選択中は、従来の外部ファイル共有の主ボタンを出さない。音楽付きMP4が渡せると誤認させず、アプリ内の再生として扱う。元の音源ファイルからのBGMと共有は「ファイルから」に残している。

## 技術

- `AppleMusicCatalog.swift`：MusicKitの`MusicDataRequest`が自動生成するトークンを使う。Japan storefrontを明示した `/v1/catalog/jp/charts?types=songs&chart=most-played` と `/v1/catalog/jp/search` へ接続する。端末やアカウントの地域が海外でも、人気曲の取得先を日本に固定する。
- おすすめはAppleが返したチャート順を保持する。曲名を固定せず、取得失敗・許可拒否時に架空のおすすめへ置き換えない。検索は待機を入れ、古い応答が新しい検索結果を上書きしないようにした。
- `ClipMusicPlayer.swift`：`ApplicationMusicPlayer`を使用する。ユーザーのミュージックアプリのキューを操作する`SystemMusicPlayer`は使わない。曲の地域での再生可否と契約状態を確認し、`MusicPlayer.Queue.Entry(startTime:endTime:)`で選択範囲を指定する。
- `ClipMusic.swift`：保存するのは曲ID・曲名・アーティスト・アートワーク情報・開始秒・終了秒のみ。録音ファイル・ストリームURLを保存しない。保存済みの不正な範囲、非有限値、曲長を超えた範囲は採用しない。
- `ClipViews.swift`：動画はAVPlayer、曲はMusicKitの別プレイヤーで再生する。再生・一時停止・シーク・終了に合わせて音楽を制御する。準備中のキャンセル後に勝手に再開しないよう世代を管理する。シーク後は選んだ曲の範囲内の対応する位置から再生する。
- `ClipAudioSession.swift`：音楽選択画面と動画画面の切り替えで、古い画面の停止処理が新しい再生を止めないよう所有者と操作順を管理する。ブロックしうるセッション設定は専用Actorで行う。
- `FocusSession.appleMusicData` / `dayAppleMusicData`：任意のData項目を追加。既存の時間・教科・動画・ファイルBGMの保存項目を維持する。
- `project.yml`：Apple Musicを使う目的を`NSAppleMusicUsageDescription`に追加。存在しないMusicKit entitlementを追加する構成にはしていない。

フレーム単位の映像・音楽の同期は保証していない。OSのストリーム再生開始やシークの遅延、選択範囲のループ境界は実機での確認が必要。

## 実際の接続に必要な設定

Apple DeveloperのIdentifiersで、**`jp.folog.app` のMusicKit App Service** を有効にする必要がある。これはApple側にある実行時の設定で、ソースにInfo.plistキーを追加したり、署名なしビルドが成功するだけでは有効にならない。今回はDeveloper Portalの設定変更・確認を行っていない。

2026-10-27にApple Developerへサインインして確認したところ、現在のアカウントでは開発者プログラム参加者向けのIdentifiersにアクセスできなかった。このためMusicKitの有効・無効は確認できず、設定変更もしていない。対象App IDを管理できる開発者プログラムのアカウントが必要。

実機でApple Musicへのアクセスを許可し、カタログ再生が可能な契約・地域・曲で確認する。SimulatorのUIテストは、契約・トークン発行・Appleからの音声配信の成功の証拠にはならない。Apple Musicが使えない場合でも動画は再生でき、曲のエラーを短く表示する。

## 規約・権利

アプリ内でのユーザー操作による再生と、音源ファイルの合成・配布は別の処理として実装した。ただし「MP4へ書き出さなければ映像との音楽同期に許諾が不要」とは判断しない。Appleの4.5.2(ii)は、特定のタイミングで特定の曲を流すなどの複雑な連携について、必要な権利者の許諾・素材を別途得ることを案内している。公開前の権利・審査の確認は残る。

- [MusicKitの概要](https://developer.apple.com/musickit/)
- [App IDにMusicKit App Serviceを設定する手順](https://developer.apple.com/documentation/musickit/using-musickit-to-integrate-with-apple-music)
- [日本のカタログチャート取得](https://developer.apple.com/jp/documentation/applemusicapi/charts)
- [再生開始・終了位置](https://developer.apple.com/documentation/musickit/musicplayer/queue/entry)
- [App Review Guidelines 4.5.2](https://developer.apple.com/app-store/review/guidelines/#apple-music)

## 検証

結果は `verification.json` に保存する。単体テストでは再生範囲、Japan storefront、APIの並び順、許可拒否、通信失敗、古い検索結果の排除、準備中の停止、単発・日別の独立保存を確認する。UIテストでは曲選択、範囲変更、再生・一時停止、保存後の再表示、曲を外す操作、許可拒否からの回復導線を確認する。

- 新規の単体7件はすべて合格。既存の動画単体4件と動画UI3件も合格した。
- 最初の16件の実行は15 passed / 1 failed。曲の設定画面を初めて開く際、選択範囲が確定する前のスライダーがクラッシュした。1秒未満の表示範囲に1秒刻みを設定しないよう修正した。
- 修正後に対象UI1件が合格。さらに動画の再生・一時停止・シーク・バックグラウンドからの復帰を加えて新規UI2件を再実行し、**2 passed / 0 failed**。このUIテストの音楽は音の出ないテスト用プレイヤーである。
- DebugのSimulatorビルドと、iPhoneOS 27.1 SDKのReleaseビルドが成功。Releaseは`CODE_SIGNING_ALLOWED=NO`で、インストールや音声配信を確認したものではない。
- ビルド済みのInfo.plistに、日本語のApple Music利用目的が含まれることを確認した。`git diff --check`も成功。
- 既存のAVAssetWriter単体テストではQoSの実行時警告が1件ある。新規UI2件の最終実行と最終Releaseビルドでは警告は報告されていない。

画像はXCTest添付の1206×2622 pxを変更せず保存し、範囲指定の読みやすさ、再生・保存操作、選曲情報、不要な実装説明が出ていないことを目視確認した。取得元は `screenshot-sources.json`。

UIテストのカタログと音楽プレイヤーはDebug専用の明示的な起動引数で差し替える。曲名は「テスト曲 A/B」、再生は音の出ないテスト用で、実際の日本の人気曲やApple Musicの再生成功として扱わない。通常起動・Releaseではこれらを返さない。

実機での音声出力、初回許可ダイアログ、実際の日本のチャート取得、契約・地域制限、シークやループ境界、他端末・外部アプリとの共有は未確認。動画のFoLog内ホスティング・配信やSpotify連携は今回追加していない。
