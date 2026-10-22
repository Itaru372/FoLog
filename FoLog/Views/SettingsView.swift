import SwiftUI
import SwiftData
import AuthenticationServices
import AppIntents

struct SettingsView: View {
    @Environment(\.modelContext) private var context
    @Environment(SocialService.self) private var social
    @AppStorage("dailyGoal") private var dailyGoal = 60
    @AppStorage("weeklyGoal") private var weeklyGoal = 300
    @State private var editingProfile = false
    @State private var deleting = false
    @State private var signingOut = false
    @State private var showingWelcome = false
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 32) {
                    Text("設定").font(.largeTitle.bold()).tracking(-1)
                    if social.userID != nil {
                        VStack(alignment: .leading, spacing: 12) {
                            sectionTitle("プロフィール")
                            Button { editingProfile = true } label: {
                                HStack(spacing: 16) {
                                    Image(systemName: "person.crop.circle").font(.largeTitle)
                                    Text("プロフィールを編集").font(.headline)
                                    Spacer(); Image(systemName: "chevron.right")
                                }.padding(24).background(Palette.surface, in: Capsule())
                            }.buttonStyle(.plain)
                        }
                    }
                    VStack(alignment: .leading, spacing: 12) {
                        sectionTitle("目標")
                        Card {
                            Stepper("1日 \(dailyGoal)分", value: $dailyGoal, in: 5...600, step: 5).font(.headline)
                            Divider().padding(.vertical, 8)
                            Stepper("1週間 \(weeklyGoal)分", value: $weeklyGoal, in: 5...4200, step: 25).font(.headline)
                        }
                    }
                    VStack(alignment: .leading, spacing: 12) {
                        sectionTitle("Siriとショートカット")
                        Card {
                            ShortcutsLink().shortcutsLinkStyle(.automatic)
                        }
                        Text("「FoLogで集中する準備」で設定を開きます")
                            .font(.footnote).foregroundStyle(Palette.secondary).padding(.horizontal, 8)
                    }
                    VStack(alignment: .leading, spacing: 12) {
                        sectionTitle("端末内AI")
                        NavigationLink { AIModelView() } label: { settingsRow("端末内AI") }.buttonStyle(.plain)
                    }
                    VStack(alignment: .leading, spacing: 12) {
                        sectionTitle("FoLogについて")
                        Button { showingWelcome = true } label: { settingsRow("使い方を見る") }.buttonStyle(.plain)
                        NavigationLink { PrivacyDetailsView() } label: { settingsRow("プライバシー") }.buttonStyle(.plain)
                        NavigationLink { LicenseView() } label: { settingsRow("ライセンス") }.buttonStyle(.plain)
                        Text("FoLog 0.1 · 開発版").font(.footnote).foregroundStyle(Palette.secondary).padding(.horizontal, 8)
                    }
                    if social.userID != nil {
                        VStack(spacing: 12) {
                            Button { signingOut = true } label: { settingsRow("ログアウト", chevron: false) }.buttonStyle(.plain)
                            Button(role: .destructive) { deleting = true } label: {
                                settingsRow("アカウントを削除", chevron: false).foregroundStyle(.red)
                            }.buttonStyle(.plain)
                        }
                    }
                }.padding(24).readableContent()
            }.toolbar { ToolbarItem(placement: .topBarTrailing) { SheetCloseButton() } }
        }.tint(Palette.interactive)
        .sheet(isPresented: $editingProfile) { ProfileEditorView().fologSheet() }
        .fullScreenCover(isPresented: $showingWelcome) { WelcomeView { showingWelcome = false } }
        .confirmationDialog("ログアウトしますか？", isPresented: $signingOut, titleVisibility: .visible) {
            Button("ログアウト") { Task { await social.signOut(context: context) } }
        } message: { Text("このiPhoneのログは残ります。") }
        .sheet(isPresented: $deleting) { AccountDeletionView().fologSheet() }
        .alert("お知らせ", isPresented: Binding(get: { social.errorMessage != nil && !editingProfile && !deleting }, set: { if !$0 { social.errorMessage = nil } })) {
            Button("OK") { social.errorMessage = nil }
        } message: { Text(social.errorMessage ?? "") }
    }
    private func sectionTitle(_ title: String) -> some View { Text(title).font(.subheadline).foregroundStyle(Palette.secondary).padding(.horizontal, 8) }
    private func settingsRow(_ title: String, chevron: Bool = true) -> some View {
        HStack { Text(title).font(.body.weight(.medium)); Spacer(); if chevron { Image(systemName: "chevron.right") } }
            .padding(.horizontal, 24).padding(.vertical, 24).frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.surface, in: Capsule()).contentShape(Capsule())
    }
}
struct PrivacyDetailsView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                Text("プライバシー").font(.largeTitle.bold())
                Text("FoLogにおける情報の取り扱いについて説明します。利用する機能によって、端末内で扱う情報と、外部サービスに送信する情報が異なります。")
                privacySection("カメラ画像の取り扱い", text: "カメラを有効にした場合、机や手元の画像を使って活動・教科・動きの少なさを端末内で推定します。画像と比較用の特徴は一時的な処理に使用し、写真や動画として保存したり、友だちや外部のAIサービスに送信したりしません。カメラを使わず、時間だけを記録することもできます。")
                privacySection("端末に保存する情報", text: "集中の開始・終了日時、取り組んだ時間、予定、活動や教科の判定、集中・停滞の推定、自己評価、手動で修正した内容をアプリ内に保存します。目標時間やアプリの設定も端末に保存します。個人の記録をアプリから自動で外部に送信することはありません。ただし、iOSのバックアップ設定によってはアプリのデータがバックアップに含まれる場合があります。")
                privacySection("AIによる推定", text: "カメラの確認は10秒ごとを目標に行いますが、処理速度や端末の発熱などによって間隔が長くなる場合があります。動きが少ない状態が30秒以上続くと停滞と推定するため、考え中や読書中の時間も停滞と判定されることがあります。判定できなかった時間は未判定として扱います。判定は集中力や理解度を測定するものではなく、記録から修正できます。アプリを離れたときは記録を一時停止します。")
                privacySection("アカウントとプロフィール", text: "友だち機能を利用する場合、アカウントの識別子、本人確認用メールアドレス、パスキーの公開鍵、プロフィール名、プロフィールの色、友だち関係、グループの情報をSupabaseで扱います。メールアドレスは友だちには表示しません。ログインに必要な認証情報は端末のKeychainに保存します。FoLogが顔や指紋の情報、パスキーの秘密鍵を取得することはありません。")
                privacySection("友だち・グループへの共有", text: "ログごとに共有を選んだ場合、取り組んだ時間、予定の教科、終了日時を送信し、友だちや参加しているグループのメンバーに表示します。カメラ画像、集中スコア、集中率、AIの判定詳細、自己評価は共有しません。活動の共有は初期状態ではオフです。オンにした場合のみ、現在の活動を表す絵文字を表示します。共有したログは、ログの詳細から共有を取り消せます。")
                privacySection("交流に関する情報", text: "友だち機能では、招待、リアクション、ブロック、問題の報告に必要な情報をSupabaseで扱います。プロフィールの一般公開や匿名での閲覧は行いません。招待は受け取った人が追加・参加を選んだときに成立します。友だちをブロックすると、お互いの共有表示を停止します。")
                privacySection("外部サービスとの通信", text: "ログイン画面の提供にはVercel、認証と友だち機能にはSupabase、AIモデルのダウンロードにはHugging Faceを利用します。通信時には、接続先にIPアドレスなど通常の通信情報が渡ります。AIモデルの取得時にカメラ画像や個人のログを送信することはなく、取得後の画像の判定は端末内で実行します。FoLogには広告やトラッキングのためのSDKを組み込んでいません。")
                privacySection("ログアウトと削除", text: "ログアウトすると、この端末の認証情報と未送信の共有データを削除します。端末内の個人のログは残ります。設定の「アカウントを削除」から本人確認を行うと、クラウド上のアカウントと関連するプロフィール、友だち関係、共有データを削除します。この操作は取り消せません。アカウントを削除した場合も、この端末内の個人のログは残ります。")
                privacySection("集中サポート", text: "集中中にFoLogを離れると、記録とカメラを一時停止します。戻る通知を有効にした場合、控えめでは30・90・180秒後、こまめでは10・30・60・120・180・300秒後に端末内の通知を予約します。画面ロック中も対象となり、利用中の他アプリや表示内容は取得しません。FoLogに戻ると通知を取り消します。休憩中や自分で一時停止した場合は戻る通知を送りません。Live Activityを有効にすると、残り時間と記録の状態をロック画面や対応機種のDynamic Islandに表示します。教科、カメラ画像、AI判定、自己評価は表示しません。通知やLive Activityを開くだけで記録やカメラを再開することはありません。iOSの通知設定や集中モードによって、通知の時刻や表示は変わります。")
                privacySection("端末の権限とSiri", text: "カメラと通知の許可は、iPhoneの設定から変更できます。通知をタップしただけでカメラが起動することはありません。Siriやショートカットから集中の設定や記録を開く場合も、集中の開始はアプリ内で確認します。記録の読み上げには端末のロック解除が必要です。Siriの利用には、端末と言語の設定が必要です。")
            }
            .font(.body).foregroundStyle(Palette.ink).lineSpacing(6)
            .textSelection(.enabled).padding(24).readableContent()
        }
        .background(Palette.background)
        .navigationTitle("プライバシー").navigationBarTitleDisplayMode(.inline)
    }

    private func privacySection(_ title: String, text: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.headline).accessibilityAddTraits(.isHeader)
            Text(text)
        }
    }
}
struct ProfileEditorView: View {
    @Environment(SocialService.self) private var social
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var avatar = 0
    @State private var saving = false
    private var profileKey: String { "folog.profile." + (social.userID?.uuidString ?? "local") }
    private let colors = ["コーラル", "みどり", "イエロー", "あお"]
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    Text("プロフィール").font(.largeTitle.bold())
                    ProfileAvatar(name: name.isEmpty ? "自分" : name, style: avatar).frame(maxWidth: .infinity).padding(.vertical, 12)
                    VStack(alignment: .leading, spacing: 12) {
                        Text("名前").font(.headline)
                        TextField("名前", text: $name).textContentType(.nickname).autocorrectionDisabled().padding(22).background(Palette.surface, in: RoundedRectangle(cornerRadius: 24))
                    }
                    VStack(alignment: .leading, spacing: 12) {
                        Text("色").font(.headline)
                        HStack(spacing: 16) {
                            ForEach(0..<4, id: \.self) { index in
                                Button { avatar = index } label: {
                                    Circle().fill(Palette.avatar(index)).frame(width: 44, height: 44)
                                        .overlay { if avatar == index { Image(systemName: "checkmark").font(.headline).foregroundStyle(.black) } }
                                        .padding(5).overlay(Circle().stroke(avatar == index ? Palette.ink : .clear, lineWidth: 2))
                                }.buttonStyle(.plain).accessibilityLabel(colors[index]).accessibilityAddTraits(avatar == index ? .isSelected : [])
                            }
                        }.frame(maxWidth: .infinity).padding(.vertical, 16).background(Palette.surface, in: Capsule())
                    }
                    Button(saving ? "保存しています…" : "保存") {
                        saving = true; social.errorMessage = nil
                        Task {
                            let trimmed = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(30))
                            await social.updateProfile(name: trimmed, avatar: avatar)
                            saving = false
                            if social.errorMessage == nil { UserDefaults.standard.set(trimmed, forKey: profileKey + ".name"); UserDefaults.standard.set(avatar, forKey: profileKey + ".avatar"); dismiss() }
                        }
                    }.buttonStyle(PrimaryButton()).disabled(saving || name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }.padding(24)
            }.toolbar { ToolbarItem(placement: .topBarTrailing) { SheetCloseButton() } }
        }.onAppear { name = UserDefaults.standard.string(forKey: profileKey + ".name") ?? ""; avatar = UserDefaults.standard.integer(forKey: profileKey + ".avatar") }
        .alert("保存できませんでした", isPresented: Binding(get: { social.errorMessage != nil }, set: { if !$0 { social.errorMessage = nil } })) { Button("OK") { social.errorMessage = nil } } message: { Text(social.errorMessage ?? "") }
    }
}
struct AccountDeletionView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(SocialService.self) private var social
    @State private var deleting = false
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    Text("アカウントを削除").font(.largeTitle.bold())
                    Text("友だち関係と共有したログを削除します。この操作は取り消せません。このiPhoneの個人のログは残ります。").foregroundStyle(Palette.secondary)
                    Text("本人確認のあと、アカウントを削除します。").font(.headline)
                    Button(deleting ? "本人確認中…" : "本人確認して削除") {
                        deleting = true
                        Task {
                            let deleted = await social.deleteAccount(context: context)
                            deleting = false
                            if deleted { dismiss() }
                        }
                    }.buttonStyle(PrimaryButton()).disabled(deleting || social.busy)
                }.padding(24)
            }.toolbar { ToolbarItem(placement: .topBarTrailing) { SheetCloseButton() } }
        }.interactiveDismissDisabled(deleting)
        .alert("削除できませんでした", isPresented: Binding(get: { social.errorMessage != nil }, set: { if !$0 { social.errorMessage = nil } })) { Button("OK") { social.errorMessage = nil } } message: { Text(social.errorMessage ?? "") }
    }
}
struct LicenseView: View {
    var body: some View { ScrollView { VStack(alignment: .leading, spacing: 24) { Text("LFM2.5-VL").font(.headline); Text(text("LFM-LICENSE")); Text("MLX Swift / MLX Swift LM (MIT)").font(.headline); Text(text("ThirdParty-LICENSES")); Link("MLX Swiftのライセンス", destination: URL(string: "https://github.com/ml-explore/mlx-swift/blob/main/LICENSE")!); Link("MLX Swift LMのライセンス", destination: URL(string: "https://github.com/ml-explore/mlx-swift-lm/blob/main/LICENSE")!) }.font(.caption).textSelection(.enabled).padding(24) }.navigationTitle("ライセンス") }
    private func text(_ name: String) -> String { Bundle.main.url(forResource: name, withExtension: "txt").flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? "ライセンスはプロジェクトのdocsフォルダーにも同梱しています。" }
}
