# FoLog 初回申請の入力資料

## ストア掲載文案

- **アプリ名**　FoLog
- **サブタイトル**　勉強タイマーとタイムラプス
- **カテゴリ**　教育
- **キーワード案**　勉強,集中,学習,タイマー,記録,タイムラプス,自習

> 勉強を始めるときにタイマーをセット。その日の集中時間を振り返れます。
>
> 撮影をオンにすると、机の様子をタイムラプスで残せます。もちろん、時間だけの記録もできます。
>
> AIモデルをダウンロードすると、対応するiPhoneで撮影した映像から取り組んだ内容を端末内で推定します。集中サポートでは、iOS 27以降の対応機種で画面共有を許可したときに、ほかのアプリの画面を端末内で確認して、勉強に戻るきっかけを作ります。
>
> 招待した友だちには、選んだ勉強の記録を共有できます。自分の勉強時間を記録するだけなら、ログインせずに使えます。

スクリーンショットは、提出する版の「今日」「集中中」「振り返り」「友だち」のうち実際に使える画面を中心に選ぶ。友だち画面は審査用の架空の名前を使う。英語で掲載する場合は、アプリの表示言語が日本語であることを明記する。 [Appleのスクリーンショット要件](https://developer.apple.com/help/app-review/guideline-reference/2-3-3-screenshots/)

## App Review Information の Notes 文案

> FoLog is a Japanese-language study timer and timelapse journal. From the Today tab (今日), start a focus session. Camera recording is optional. The timer and personal journal work without sign-in or a model download. Allow camera access to try a desk timelapse. The recording stays on the iPhone unless the user chooses to share it.
>
> To test cross-app focus support, use a compatible iPhone running iOS 27 or later, download the AI model, and choose やさしい or しっかり under 設定 → 集中サポート. Start a focus session and approve full-screen sharing in the system picker. No screen frames or microphone audio are uploaded. Switch to another app to exercise the on-device classification. Return to FoLog and tap 共有を停止, 一時停止, 休憩, or 終了 to stop sharing. Resuming after pausing or taking a break requires fresh approval before sharing starts again. If sharing is unavailable or declined, leaving FoLog pauses the focus timer.
>
> Open 友だち and sign in with the review account provided in the App Review Information sign-in fields. To use the email fallback, choose メールで続ける and follow the fresh link received in the review inbox. The account should already have a friend, an invitation-only group, and a shared study log. Use the member menu to report or block a user, and the group menu to report a group name.
>
> To test account deletion, use the separate disposable review account and choose 設定 → アカウントを削除 → 本人確認して削除. Finish reauthentication and return to FoLog. Deletion removes the cloud account and associated social data. Personal logs remain on the iPhone.

Notes を登録する前に、審査担当者が利用できる専用の受信箱を用意して、審査用アカウントと削除テスト用の別アカウントを作る。審査期間中に毎回新しい確認リンクを取得できることを、別の端末または新規インストールから確認する。アカウント情報と受信箱への案内は App Review Information のみに入れる。 [Appleの審査アクセス要件](https://developer.apple.com/app-store/review/guidelines/#app-completeness)

## 年齢レーティング・App Privacy・輸出

| 入力欄 | 提出版で確認する内容 |
|---|---|
| 年齢レーティング | 友だちとグループに表示されるプロフィール名・グループ名、ログ一覧と固定リアクションを元に、ユーザー生成コンテンツとソーシャル機能の設問に回答する。自由文のメッセージ、位置共有、出会い機能は現行の実装にない。年齢区分は回答後にAppleが算出する。 [ソーシャル機能](https://developer.apple.com/news/?id=tlur8uvi) · [追加設問](https://developer.apple.com/news/?id=yxkh08us) |
| App Privacy | 名前、メール、ユーザーID、その他のユーザーコンテンツ、製品の操作情報を候補とし、アプリの機能のためにアカウントと関連付けて扱う。通報には報告者と対象の識別子が含まれる。広告目的のトラッキングは現行実装で確認されていない。アーカイブのPrivacy Reportと、認証・モデル配布先のアクセスログの保持と用途を確認してから確定する。 [AppleのApp Privacy定義](https://developer.apple.com/app-store/app-privacy-details/) |
| 写真・ビデオ、画面フレーム | 机の映像と他アプリの画面のAI処理は端末内。タイムラプスを送るのは、利用者が共有シートで送信先を選んだ場合。実際に事業者や委託先が収集・保持する情報を確認して回答する。 [Appleの収集の定義](https://developer.apple.com/app-store/app-privacy-details/) |
| 輸出コンプライアンス | アプリとウェブ認証は、HTTPSに加えて鍵交換と認証のコールバック保護に標準暗号を使う。アプリが使うOSの暗号機能、アーカイブに含まれる依存関係、配信地域をもとに、提出ビルドの質問に回答する。 [Appleの申告手順](https://developer.apple.com/help/app-store-connect/manage-app-information/overview-of-export-compliance/) |
| Privacy Policy URL・Support URL | 公開ポリシーとサポートページができた時点で入力する。サポートページには利用者が実際に連絡できる窓口を載せる。ポリシーへのアプリ内リンクもその公開先に揃える。 [Apple審査ガイドライン](https://developer.apple.com/app-store/review/guidelines/) |

## 初回配信地域の選び方

App Store Connectの「価格および配信状況」で国・地域を選ぶ。基本は広く配信し、追加の地域固有手続きが残るストアを初回から外す。新規ストアへの自動追加も初回はオフにする。 [Appleの配信地域の設定手順](https://developer.apple.com/help/app-store-connect/manage-your-apps-availability/manage-availability-for-your-app-on-the-app-store/)

| 地域 | 初回の扱い |
|---|---|
| EU加盟国 | 初回は除外。再追加はDSAに基づくトレーダー区分の申告・確認後。フランスを追加するときは暗号化書類の要否も確認する。 [DSAの申告](https://developer.apple.com/help/app-store-connect/manage-compliance-information/manage-european-union-digital-services-act-trader-requirements/) · [暗号化書類](https://developer.apple.com/help/app-store-connect/reference/app-information/export-compliance-documentation-for-encryption/) |
| 中国本土 | 初回は除外。再追加は中国本土用の申告とモデル配布先を含む現地での動作確認後。FoLogのAIは端末内分類なので、申告時には実際の機能に基づいて判断する。 [Appleの中国本土用申告](https://developer.apple.com/help/app-store-connect/manage-compliance-information/view-china-mainland-compliance-information/) |
| 米国・ブラジル | 青少年向けの友だち機能に追加の年齢確認や保護者対応が必要か判断できるまで保留。App Store Connectで米国を選ぶ際は、州単位の法令の適用も確認する。 [Appleの地域別案内](https://developer.apple.com/news?id=f5zj08ey) · [年齢確認の開発者向けQ&A](https://developer.apple.com/support/age-assurance/) |
| その他の地域 | 原則配信候補。確定したレーティングやアカウント情報により、App Store Connectが地域固有の追加申告を表示したストアは手続きが済むまで外す。 [Appleの地域別要件](https://developer.apple.com/help/app-store-connect/reference/app-information/app-and-compliance-information/) |

## 友だち機能の公開前確認

1. `social_moderation` マイグレーションを本番へ適用し、専用アカウントで正常な名前の保存、不適切な名前の拒否、グループ名の報告、ユーザー報告とブロックを確認する。
2. 担当者がSupabaseの `public.reports` を確認できるようにする。`resolved_at` が空の行を受信順に確認し、`target_id` または `group_id` から対象を開く。利用者には通報を送った人の情報を公開しない。
3. 不適切な名前を確認した場合は該当するプロフィール名・グループ名を差し替える。繰り返す場合はアカウントへの措置を判断する。対応が済んだ行の `resolved_at` を記録する。公開窓口にも返信できる担当者を置く。
4. 配布候補を実機に新規インストールし、カメラと画面共有の許可・拒否・停止、ログインと削除を確認する。画面共有中のiOS収録表示が一時停止・休憩・終了後に消えることを確認する。
