# 動画共有を含む審査の準備

App Store Connect の保存済み回答・審査用アカウントは未確認。提出前に次の項目を確認する。

## 審査用アクセス

- 個人のアカウントは使わない。友だち登録済みの審査用アカウントを2つ用意し、初期化した端末で外部の承認なしにサインインできるか試す。認証情報は App Review Information の専用欄だけに入れる。
- 受信鍵を登録した端末で受け取る。受け取り期限が24時間なので、審査担当者自身が動画を送り直せる手順を添える。審査用の映像には顔や個人情報を入れない。
- 審査メモ案は次のとおり。2台で実測してから記載する。

> On two devices, sign in to Friends with the two review accounts. Open Friends on both devices before sending. Record a short desk time-lapse on the first device. Open the clip and send it to the other account. On the second device, open Friends and tap the incoming video. You can report or block before viewing. Choose Watch Clip to save it locally. The video menu lets you report or delete the saved copy. Pickup expires after 24 hours. Received copies remain until deleted.

## 申告の照合

- プライバシーは写真・動画、ユーザーID、教科・長さ・配信状態、通報内容を照合する。動画は選択した相手への暗号化配信に利用。マニフェストではアカウントに関連するアプリ機能用として記載。追跡には利用しない。
- 年齢区分は友だち間の動画・名前・グループ名の投稿、個別送信、通報・ブロックについて回答する。公開フィードの有無と個別送信を区別し、年齢区分は回答後の結果を確認する。
- 暗号化は FoLog/Services/VideoShareCrypto.swift の CryptoKit、P-256 鍵共有、HKDF-SHA256、AES-GCM を確認。通信の暗号化に加えてアプリが動画を暗号化する。配信国・他の依存ライブラリも照合して輸出関連の回答と必要書類を確定する。免除を未確認のまま設定しない。
- 受信前後の通報が reports に届き、対象者と動画識別子が分かるか確認する。通報に動画は添付されない。通報後の調査、ブロック後の再送防止、担当者の対応時間、不適切な映像のフィルタリングは別途実証が必要。
