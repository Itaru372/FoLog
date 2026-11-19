import SwiftUI
import SwiftData
import AuthenticationServices

struct SettingsView: View {
    @Environment(\.modelContext) private var context
    @Environment(SocialService.self) private var social
    @AppStorage("dailyGoal") private var dailyGoal = 60
    @AppStorage("weeklyGoal") private var weeklyGoal = 300
    @State private var editingProfile = false
    @State private var deleting = false
    @State private var signingOut = false
    @State private var showingWelcome = false
    @State private var profileName = ""
    @State private var profileAvatar = 0

    private func loadProfile() {
        let key = "folog.profile." + (social.userID?.uuidString ?? "local")
        profileName = UserDefaults.standard.string(forKey: key + ".name") ?? UserDefaults.standard.string(forKey: "folog.profile.local.name") ?? ""
        profileAvatar = UserDefaults.standard.integer(forKey: key + ".avatar")
    }

    var body: some View {
        @Bindable var social = social
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    HStack {
                        Text("設定").font(.largeTitle.bold()).tracking(-1)
                            .accessibilityAddTraits(.isHeader)
                        Spacer()
                        SheetCloseButton(floating: true)
                    }
                    settingsSection("プロフィール") {
                        settingsGroup {
                            Button { editingProfile = true } label: {
                                HStack(spacing: 16) {
                                    ProfileAvatar(name: profileName.isEmpty ? "自分" : profileName, style: profileAvatar, size: 44)
                                        .accessibilityHidden(true)
                                    Text("プロフィールを編集").font(.headline)
                                    Spacer(minLength: 4)
                                    chevron
                                }.padding(16).frame(maxWidth: .infinity, alignment: .leading)
                                    .contentShape(Rectangle())
                            }.buttonStyle(.plain)
                        }
                    }
                    settingsSection("目標") {
                        SettingsGoalEditor(dailyGoal: $dailyGoal, weeklyGoal: $weeklyGoal)
                    }
                    settingsSection("アプリ") {
                        settingsGroup {
                            NavigationLink { RecordingPreferencesView() } label: { settingsRow("撮影の設定") }
                                .accessibilityIdentifier("recordingSettings")
                            rowDivider
                            NavigationLink { NotificationPreferencesView() } label: { settingsRow("通知") }
                                .accessibilityIdentifier("notificationSettings")
                            rowDivider
                            NavigationLink { AIModelView() } label: { settingsRow("AI自動分類") }
                        }
                    }
                    settingsSection("友だち") {
                        settingsGroup {
                            Toggle("活動を共有", isOn: $social.sharePresence)
                                .padding(.horizontal, 20).padding(.vertical, 14)
                                .accessibilityIdentifier("sharePresenceSetting")
                        }
                    }
                    settingsSection("FoLogについて") {
                        settingsGroup {
                            Button { showingWelcome = true } label: { settingsRow("使い方を見る") }
                            rowDivider
                            NavigationLink { PrivacyDetailsView() } label: { settingsRow("プライバシー") }
                            rowDivider
                            NavigationLink { LicenseView() } label: { settingsRow("ライセンス") }
                        }
                        Text("FoLog 0.1 · 開発版").font(.footnote).foregroundStyle(Palette.secondary)
                            .padding(.horizontal, 4)
                    }
                    if social.userID != nil {
                        settingsGroup {
                            Button { signingOut = true } label: { settingsRow("ログアウト", chevron: false) }
                            rowDivider
                            Button(role: .destructive) { deleting = true } label: {
                                settingsRow("アカウントを削除", chevron: false).foregroundStyle(.red)
                            }
                        }
                    }
                }.padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 28).readableContent()
            }
            .background(Palette.background)
            .toolbar(.hidden, for: .navigationBar)
        }.tint(Palette.interactive)
        .onAppear { loadProfile() }
        .sheet(isPresented: $editingProfile, onDismiss: { loadProfile() }) { ProfileEditorView().fologSheet() }
        .fullScreenCover(isPresented: $showingWelcome) { WelcomeView { showingWelcome = false } }
        .confirmationDialog("ログアウトしますか？", isPresented: $signingOut, titleVisibility: .visible) {
            Button("ログアウト") { Task { await social.signOut(context: context) } }
        } message: { Text("このiPhoneのログは残ります。") }
        .sheet(isPresented: $deleting) { AccountDeletionView().fologSheet() }
        .alert("お知らせ", isPresented: Binding(get: { social.errorMessage != nil && !editingProfile && !deleting }, set: { if !$0 { social.errorMessage = nil } })) {
            Button("OK") { social.errorMessage = nil }
        } message: { Text(social.errorMessage ?? "") }
    }

    private func settingsSection<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.subheadline).foregroundStyle(Palette.secondary)
                .padding(.horizontal, 4).accessibilityAddTraits(.isHeader)
            content()
        }
    }
    private func settingsGroup<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(spacing: 0, content: content)
            .buttonStyle(.plain)
            .background(Palette.surface, in: .rect(cornerRadius: Radius.lg))
    }
    private var rowDivider: some View { Divider().padding(.horizontal, 20) }
    private var chevron: some View {
        Image(systemName: "chevron.right").font(.footnote.weight(.semibold))
            .foregroundStyle(Palette.secondary).accessibilityHidden(true)
    }
    private func settingsRow(_ title: String, chevron: Bool = true) -> some View {
        HStack(spacing: 12) {
            Text(title).font(.body.weight(.medium))
            Spacer(minLength: 4)
            if chevron { self.chevron }
        }.padding(.horizontal, 20).padding(.vertical, 17)
            .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
            .contentShape(Rectangle())
    }
}

private struct SettingsGoalEditor: View {
    @Environment(\.colorScheme) private var colorScheme
    @Binding var dailyGoal: Int
    @Binding var weeklyGoal: Int
    @State private var period = GoalPeriod.daily
    @State private var dailyDraft: Int
    @State private var weeklyDraft: Int

    init(dailyGoal: Binding<Int>, weeklyGoal: Binding<Int>) {
        _dailyGoal = dailyGoal
        _weeklyGoal = weeklyGoal
        _dailyDraft = State(initialValue: dailyGoal.wrappedValue)
        _weeklyDraft = State(initialValue: weeklyGoal.wrappedValue)
    }

    private var draft: Int { period == .daily ? dailyDraft : weeklyDraft }
    private var hasChanges: Bool { dailyDraft != dailyGoal || weeklyDraft != weeklyGoal }
    private var minuteChoices: [Int] { period.minuteChoices(hour: draft / 60, preserving: draft % 60) }
    private var hours: Binding<Int> {
        Binding(get: { draft / 60 }, set: { hour in
            let choices = period.minuteChoices(hour: hour, preserving: draft % 60)
            let minute = choices.min(by: { abs($0 - draft % 60) < abs($1 - draft % 60) }) ?? 0
            setDraft(hour * 60 + minute)
        })
    }
    private var minutes: Binding<Int> {
        Binding(get: { draft % 60 }, set: { setDraft(draft / 60 * 60 + $0) })
    }

    var body: some View {
        VStack(spacing: 10) {
            Picker("目標の期間", selection: $period) {
                Text("1日").tag(GoalPeriod.daily)
                Text("1週間").tag(GoalPeriod.weekly)
            }.pickerStyle(.segmented).accessibilityIdentifier("goalPeriod")
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { goalSummary }
                VStack(spacing: 6) { goalSummary }
            }.font(.footnote).foregroundStyle(Palette.secondary)
                .frame(maxWidth: .infinity)
            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    Picker("目標の時間", selection: hours) {
                        ForEach(0...period.maximumHours, id: \.self) { Text("\($0)").font(.system(.title2, design: .rounded, weight: .bold)).tag($0) }
                    }.accessibilityIdentifier("goalHours")
                    Picker("目標の分", selection: minutes) {
                        ForEach(minuteChoices, id: \.self) { Text(String(format: "%02d", $0)).font(.system(.title2, design: .rounded, weight: .bold)).tag($0) }
                    }.accessibilityIdentifier("goalMinutes")
                }
                .pickerStyle(.wheel).labelsHidden()
                .frame(height: 144).clipped()
                .background {
                    Capsule().fill(Palette.yellow.opacity(colorScheme == .dark ? 0.23 : 0.7)).frame(height: 44).padding(.horizontal, Space.sm)
                        .accessibilityHidden(true)
                }
                .id(period)
                HStack {
                    Text("時間").frame(maxWidth: .infinity)
                    Text("分").frame(maxWidth: .infinity)
                }.font(.footnote).foregroundStyle(Palette.secondary).accessibilityHidden(true)
            }
            // A wheel stays usable at large text sizes; surrounding labels still scale fully.
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            HStack {
                Spacer()
                Button("完了") {
                    // Commit both drafts so switching periods never silently drops an edit.
                    dailyGoal = dailyDraft
                    weeklyGoal = weeklyDraft
                }.buttonStyle(PrimaryButton(compact: true))
                    .disabled(!hasChanges).accessibilityIdentifier("saveGoals")
            }
        }.padding(16).background(Palette.surface, in: .rect(cornerRadius: Radius.lg))
            .sensoryFeedback(.selection, trigger: draft)
    }

    @ViewBuilder private var goalSummary: some View {
        HStack(spacing: 4) {
            Text("1日")
            Text(duration(dailyGoal)).accessibilityIdentifier("dailyGoalValue")
        }.accessibilityElement(children: .combine)
        HStack(spacing: 4) {
            Text("1週間")
            Text(duration(weeklyGoal)).accessibilityIdentifier("weeklyGoalValue")
        }.accessibilityElement(children: .combine)
    }
    private func setDraft(_ value: Int) {
        let bounded = min(period.bounds.upperBound, max(period.bounds.lowerBound, value))
        if period == .daily { dailyDraft = bounded } else { weeklyDraft = bounded }
    }
    private func duration(_ value: Int) -> String {
        if value < 60 { return "\(value)分" }
        return value % 60 == 0 ? "\(value / 60)時間" : "\(value / 60)時間\(value % 60)分"
    }
}

// Bounds and increments match the existing stored goals; opening settings never rewrites them.
enum GoalPeriod: Hashable {
    case daily, weekly
    var bounds: ClosedRange<Int> { self == .daily ? 10...600 : 30...4200 }
    var maximumHours: Int { bounds.upperBound / 60 }
    var step: Int { self == .daily ? 10 : 30 }
    func minuteChoices(hour: Int, preserving minute: Int) -> [Int] {
        var choices = Array(stride(from: 0, to: 60, by: step))
        // Retain legacy values until the user chooses a new value.
        if (0..<60).contains(minute) { choices.append(minute) }
        return Array(Set(choices)).filter { bounds.contains(hour * 60 + $0) }.sorted()
    }
}
struct PrivacyDetailsView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                Text("プライバシー").font(.largeTitle.bold())
                Text("FoLogにおける情報の取り扱いについて説明します。利用する機能によって、端末内で扱う情報と、外部サービスに送信する情報が異なります。")
                privacySection("動画とカメラ", text: "「動画を残す」をオンにすると、手元の動画と表紙をこのiPhoneに保存します。撮影中の画像は、iPhone内で教科や活動を推定するためにも使います。判定用の画像自体は保存しません。動画は共有を選ぶまで送信しません。動画だけの削除は、動画画面のメニューからできます。")
                privacySection("端末に保存する情報", text: "集中の開始・終了日時、取り組んだ時間、予定、活動や教科の判定、集中・停滞の推定、自己評価、手動で修正した内容をアプリ内に保存します。目標時間やアプリの設定も端末に保存します。個人の記録をアプリから自動で外部に送信することはありません。ただし、iOSのバックアップ設定によってはアプリのデータがバックアップに含まれる場合があります。")
                privacySection("AIによる推定", text: "カメラの確認は10秒ごとを目標に行いますが、処理速度や端末の発熱などによって間隔が長くなる場合があります。動きが少ない状態が30秒以上続くと停滞と推定するため、考え中や読書中の時間も停滞と判定されることがあります。判定できなかった時間は未判定として扱います。判定は集中力や理解度を測定するものではなく、記録から修正できます。アプリを離れたときは記録を一時停止します。")
                privacySection("Apple Music", text: "曲を選んで聴く場合に、許可を得てApple Musicへ接続します。曲の情報と選んだ再生範囲をこのiPhoneに保存します。音楽のファイルを保存したり、動画に書き込んだりしません。再生にはApple Musicの利用状況と、その地域での曲の提供状況が適用されます。")
                privacySection("アカウントとプロフィール", text: "友だち機能を利用する場合、アカウントの識別子、本人確認用メールアドレス、パスキーの公開鍵、プロフィール名、プロフィールの色、友だち関係、グループの情報をSupabaseで扱います。メールアドレスは友だちには表示しません。ログインに必要な認証情報は端末のKeychainに保存します。FoLogが顔や指紋の情報、パスキーの秘密鍵を取得することはありません。")
                privacySection("共有", text: "記録をFoLogの友だちに共有すると、時間・教科・終了日時が相手に表示されます。動画画面の「共有」では、iPhoneの共有画面で選んだ相手やアプリに動画とメモを渡します。動画を保存しただけで公開することはありません。自己評価やAIの詳しい判定は共有しません。")
                privacySection("交流に関する情報", text: "友だち機能では、招待、リアクション、ブロック、問題の報告に必要な情報をSupabaseで扱います。プロフィールの一般公開や匿名での閲覧は行いません。招待は受け取った人が追加・参加を選んだときに成立します。友だちをブロックすると、お互いの共有表示を停止します。")
                privacySection("外部サービスとの通信", text: "ログイン画面の提供にはVercel、認証と友だち機能にはSupabase、AIモデルのダウンロードにはHugging Faceを利用します。通信時には、接続先にIPアドレスなど通常の通信情報が渡ります。AIモデルの取得時にカメラ画像や個人のログを送信することはなく、取得後の画像の判定は端末内で実行します。FoLogには広告やトラッキングのためのSDKを組み込んでいません。")
                privacySection("ログアウトと削除", text: "ログアウトすると、この端末の認証情報と未送信の共有データを削除します。端末内の個人のログは残ります。設定の「アカウントを削除」から本人確認を行うと、クラウド上のアカウントと関連するプロフィール、友だち関係、共有データを削除します。この操作は取り消せません。アカウントを削除した場合も、この端末内の個人のログは残ります。")
                privacySection("集中サポート", text: "集中中にFoLogを離れると、記録とカメラを一時停止します。戻る通知を有効にした場合、控えめでは30・90・180秒後、こまめでは10・30・60・120・180・300秒後に端末内の通知を予約します。画面ロック中も対象となり、利用中の他アプリや表示内容は取得しません。FoLogに戻ると通知を取り消します。休憩中や自分で一時停止した場合は戻る通知を送りません。集中中は、残り時間と記録の状態をロック画面や対応機種のDynamic Islandに表示します。教科、カメラ画像、AI判定、自己評価は表示しません。通知やLive Activityを開くだけで記録やカメラを再開することはありません。iOSの通知設定や集中モードによって、通知の時刻や表示は変わります。")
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
                VStack(alignment: .leading, spacing: 20) {
                    Text("プロフィール").font(.largeTitle.bold())
                    ProfileAvatar(name: name.isEmpty ? "自分" : name, style: avatar, size: 96).frame(maxWidth: .infinity).padding(.vertical, 12)
                    VStack(alignment: .leading, spacing: 12) {
                        Text("名前").font(.headline)
                        TextField("名前", text: $name).textContentType(.nickname).autocorrectionDisabled().padding(Space.lg).background(Palette.surface, in: .rect(cornerRadius: Radius.md))
                    }
                    VStack(alignment: .leading, spacing: 12) {
                        Text("色").font(.headline)
                        HStack(spacing: 16) {
                            ForEach(0..<4, id: \.self) { index in
                                Button { avatar = index } label: {
                                    Circle().fill(Palette.avatar(index)).frame(width: 44, height: 44)
                                        .overlay { if avatar == index { Image(systemName: "checkmark").font(.headline).foregroundStyle(Palette.onTint) } }
                                        .padding(5).overlay(Circle().stroke(avatar == index ? Palette.ink : .clear, lineWidth: 2))
                                }.buttonStyle(.plain).accessibilityLabel(colors[index]).accessibilityAddTraits(avatar == index ? .isSelected : [])
                            }
                        }.frame(maxWidth: .infinity).padding(.vertical, 16).background(Palette.surface, in: Capsule())
                    }
                    Button(saving ? "保存しています…" : "保存") {
                        saving = true; social.errorMessage = nil
                        Task {
                            let trimmed = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(30))
                            if social.userID != nil { await social.updateProfile(name: trimmed, avatar: avatar) }
                            saving = false
                            if social.errorMessage == nil { UserDefaults.standard.set(trimmed, forKey: profileKey + ".name"); UserDefaults.standard.set(avatar, forKey: profileKey + ".avatar"); dismiss() }
                        }
                    }.buttonStyle(PrimaryButton()).disabled(saving || name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }.padding(Space.xl).readableContent()
            }.toolbar { ToolbarItem(placement: .topBarTrailing) { SheetCloseButton() } }
        }.onAppear { name = UserDefaults.standard.string(forKey: profileKey + ".name") ?? UserDefaults.standard.string(forKey: "folog.profile.local.name") ?? ""; avatar = UserDefaults.standard.integer(forKey: profileKey + ".avatar") }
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
                }.padding(Space.xl).readableContent()
            }.toolbar { ToolbarItem(placement: .topBarTrailing) { SheetCloseButton() } }
        }.interactiveDismissDisabled(deleting)
        .alert("削除できませんでした", isPresented: Binding(get: { social.errorMessage != nil }, set: { if !$0 { social.errorMessage = nil } })) { Button("OK") { social.errorMessage = nil } } message: { Text(social.errorMessage ?? "") }
    }
}
struct LicenseView: View {
    var body: some View { ScrollView { VStack(alignment: .leading, spacing: 24) { Text("LFM3-VL-2B").font(.headline); Text(text("LFM-LICENSE")); Text("llama.cpp (MIT)").font(.headline); Text(text("LLAMA-LICENSE")); Text("MLX Swift / MLX Swift LM (MIT)").font(.headline); Text(text("ThirdParty-LICENSES")) }.font(.caption).textSelection(.enabled).padding(Space.xl).readableContent() }.background(Palette.background).navigationTitle("ライセンス").navigationBarTitleDisplayMode(.inline) }
    private func text(_ name: String) -> String { Bundle.main.url(forResource: name, withExtension: "txt").flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? "ライセンスの本文を表示できませんでした。" }
}
