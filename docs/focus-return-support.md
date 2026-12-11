# 集中サポート

> 2026-12-03：設定は「通知」から「集中サポート」（オフ／やさしい／しっかり／徹底）に変わった。画面を確認できるiPhoneでの動きは `docs/platform/screen-focus-support.md`。この資料は、画面を確認できないとき（共有を許可しない、iOS 26、Simulator、小さいモデルの機種）の動きとして引き続き有効。「控えめ」は「やさしい」、「こまめ」は「しっかり」「徹底」に対応する。

ホームで時間を選んで開始する。通知は「設定 → 通知」で選び、一度選んだ内容を保存する。Live Activityはアプリ側では常時有効で、毎回の設定やトグルは設けない。iOS側で無効な場合は表示されない。

## 動作

- 集中中は、ロック画面と対応機種のDynamic Islandに残り時間を表示する。
- 集中中にFoLogがバックグラウンドへ移ると、記録・カメラ・AIを一時停止する。
- こまめ：離れて10・30・60・120・180・300秒後に、最大6回通知する。
- 控えめ：30・90・180秒後に、最大3回通知する。オフも選べる。
- 通知や島からFoLogへ戻ると、予約中の催促と表示済みの催促を取り消す。
- 再開せずにもう一度FoLogを離れた場合は、戻る通知を改めて予約する。
- 集中画面の「再開する」（`TodayView.swift:345`）で記録を続ける。戻っただけでカメラを起動しない（復帰時に表示する `FocusReturnCard` は「続きから始めよう」、ロック画面のLive Activityボタンは「勉強に戻る」、通知文言は「勉強に戻ろう」を使用。なお、現行コードの `FocusReturnCard` にはDark Modeコントラスト課題 `P0-2`、Widget配色・文言固定課題 `P1-9` があり、`CODEX_HANDOFF.md` で修正予定）。
- 休憩中・手動で一時停止中は催促しない。休憩の残り時間はアプリを離れても維持する。
- セッション終了時には通知とLive Activityを終了する。プロセス終了後の次回起動時にも古い表示・通知を片づける。

離れた時間は勉強時間に加算しない。予約した通知は回数を制限し、バックグラウンドで無限に繰り返さない。

## 技術

`UserNotifications` の一回限りのローカル通知を使用する。バックグラウンドでアプリのタイマーを動かし続ける必要はない。通知IDは予定の通知と分け、集中サポートだけを取り消す。通知追加の完了より早くアプリに戻った場合も、遅れて追加された通知を削除する。

`ActivityKit` と軽量な `FoLogWidgets` 拡張で、ロック画面・Compact・Expanded・Minimalを表示する。実行中の時間表示はシステムのカウントダウンを使い、毎秒のActivity更新やサーバーは不要。離れている間の残り時間は固定し、記録が一時停止中であることを示す。期限切れの情報は「FoLogで確認」に切り替える。拡張にはカメラ・AIの依存を含めず、教科や個人の判定結果も渡さない。

## iOSの制約

画面ロックも「FoLogを離れた」に含む。通常のアプリの権限では、利用中の別アプリやリール視聴の有無は判定できない。他アプリのブロックは実装していない。Screen Timeによる制限にはFamily Controlsの認可・エンタイトルメントなど別の構成が必要。

通知の表示時刻・音・バナーは、通知の許可、集中モード、通知要約などのiOS設定に左右される。Live Activityはユーザーが無効化・終了でき、島への表示もOSが管理する。強制終了したままの場合、予約済みの通知は最大回数まで残りうる。再度FoLogを開くと取り消す。

## 参照

- [Apple: Displaying live data with Live Activities](https://developer.apple.com/documentation/activitykit/displaying-live-data-with-live-activities)
- [Apple: Scheduling a notification locally from your app](https://developer.apple.com/documentation/usernotifications/scheduling-a-notification-locally-from-your-app)
- [Apple: Family Controls](https://developer.apple.com/documentation/familycontrols)

検証結果と画像は `docs/verification/2026-10-21-focus-return/` に記録する。
