import SwiftUI
import SwiftData
import AuthenticationServices

struct SettingsView: View {
    @Environment(\.modelContext) private var context
    @Environment(SocialService.self) private var social
    @Environment(AIModelInstaller.self) private var installer
    @Query(filter: #Predicate<FocusSession> { $0.endedAt != nil }) private var sessions: [FocusSession]
    @AppStorage("dailyGoal") private var dailyGoal = 60
    @AppStorage("weeklyGoal") private var weeklyGoal = 300
    @AppStorage("preferredFocusMinutes") private var minutes = 25
    @AppStorage("preferredCameraEnabled") private var cameraEnabled = true
    @AppStorage(FocusSupportLevel.key) private var supportLevel = FocusSupportLevel.firm
    @State private var editingProfile = false
    @State private var deleting = false
    @State private var signingOut = false
    @State private var showingWelcome = false
    @State private var profile = LocalProfile()
    private var previewing: Bool { LaunchFlags.previewing }

    var body: some View {
        @Bindable var social = social
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.xl) {
                    HStack {
                        Text("設定").font(.largeTitle.bold()).tracking(-1)
                            .accessibilityAddTraits(.isHeader)
                        Spacer()
                        SheetCloseButton(floating: true)
                    }
                    profileCard
                    settingsSection("目標") {
                        SettingsGoalEditor(dailyGoal: $dailyGoal, weeklyGoal: $weeklyGoal)
                    }
                    settingsSection("記録") {
                        settingsGroup {
                            NavigationLink { RecordingPreferencesView() } label: {
                                settingsRow("撮影", symbol: "video.fill", value: "\(minutes)分 · " + (cameraEnabled ? "動画あり" : "時間だけ"))
                            }.accessibilityLabel("撮影").accessibilityIdentifier("recordingSettings")
                            rowDivider
                            NavigationLink { FocusSupportView() } label: {
                                settingsRow("集中サポート", symbol: "shield.lefthalf.filled", value: supportLevel.label)
                            }.accessibilityLabel("集中サポート").accessibilityValue(supportLevel.label).accessibilityIdentifier("focusSupportSettings")
                            rowDivider
                            NavigationLink { AIModelView() } label: {
                                settingsRow("AI自動分類", symbol: "sparkles", value: installer.installed ? "準備OK" : "未ダウンロード")
                            }.accessibilityLabel("AI自動分類").accessibilityValue(installer.installed ? "準備OK" : "未ダウンロード")
                        }
                    }
                    settingsSection("友だち") {
                        settingsGroup {
                            Toggle(isOn: $social.sharePresence) {
                                HStack(spacing: Space.sm) { rowIcon("dot.radiowaves.left.and.right"); Text("活動を共有").font(.body.weight(.medium)) }
                            }
                                .padding(.horizontal, Space.md).padding(.vertical, 12)
                                .accessibilityIdentifier("sharePresenceSetting")
                        }
                        Text("オンのときは集中しているあいだ「勉強してる」などが友だちに見えます。").font(.footnote).foregroundStyle(Palette.secondary)
                            .padding(.horizontal, 4).fixedSize(horizontal: false, vertical: true)
                        if social.userID != nil || previewing {
                            settingsGroup {
                                NavigationLink { SharedLogsView(account: social.userID, previewing: previewing) } label: {
                                    settingsRow("共有したログ", symbol: "person.2.fill")
                                }.accessibilityIdentifier("sharedLogs")
                                rowDivider
                                NavigationLink { BlockedUsersView() } label: { settingsRow("ブロックした人", symbol: "hand.raised.fill") }
                                    .accessibilityIdentifier("blockedUsers")
                            }
                        }
                    }
                    settingsSection("FoLogについて") {
                        settingsGroup {
                            Button { showingWelcome = true } label: { settingsRow("使い方を見る", symbol: "play.circle.fill") }
                            rowDivider
                            NavigationLink { PrivacyDetailsView() } label: { settingsRow("プライバシー", symbol: "hand.raised.fill") }
                            rowDivider
                            NavigationLink { LicenseView() } label: { settingsRow("ライセンス", symbol: "doc.text.fill") }
                        }
                        Text("FoLog \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")").font(.footnote).foregroundStyle(Palette.secondary)
                            .padding(.horizontal, 4)
                    }
                    if social.userID != nil {
                        settingsGroup {
                            Button { signingOut = true } label: { settingsRow("ログアウト", symbol: "rectangle.portrait.and.arrow.right", chevron: false) }
                            rowDivider
                            Button(role: .destructive) { deleting = true } label: {
                                settingsRow("アカウントを削除", symbol: "trash.fill", chevron: false, destructive: true)
                            }
                        }
                    }
                }.padding(.horizontal, Space.lg).padding(.top, Space.xs).padding(.bottom, 28).readableContent()
            }
            .background(Palette.background)
            .toolbar(.hidden, for: .navigationBar)
        }.tint(Palette.interactive)
        .onAppear { profile = .load(userID: social.userID) }
        .sheet(isPresented: $editingProfile, onDismiss: { profile = .load(userID: social.userID) }) { ProfileEditorView().fologSheet() }
        .fullScreenCover(isPresented: $showingWelcome) { OnboardingView { showingWelcome = false } }
        .confirmationDialog("ログアウトする？", isPresented: $signingOut, titleVisibility: .visible) {
            Button("ログアウト") { Task { await social.signOut(context: context) } }
        } message: { Text("このiPhoneのログは残ります。") }
        .sheet(isPresented: $deleting) { AccountDeletionView().fologSheet() }
        .socialAlert(when: !editingProfile && !deleting)
    }

    // Your own page: who you are here, and everything recorded so far.
    private var profileCard: some View {
        let finished = sessions
        let total = finished.reduce(0) { $0 + $1.activeSeconds }
        let existingFiles = ClipFiles.existingFileNames()
        let videoCount = finished.filter { $0.videoFile.map(existingFiles.contains) == true }.count
        return StageCard(padding: Space.lg) {
            Button { editingProfile = true } label: {
                HStack(spacing: Space.md) {
                    ProfileAvatar(name: profile.name.isEmpty ? "自分" : profile.name, style: profile.avatar, size: 64)
                        .environment(\.colorScheme, .light)
                        .overlay(Circle().strokeBorder(.white, lineWidth: 3))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(profile.name.isEmpty ? "名前をつける" : profile.name).font(.title2.bold()).lineLimit(1).minimumScaleFactor(0.7)
                        Text("プロフィールを編集").font(.subheadline.weight(.semibold)).foregroundStyle(.white.opacity(0.75))
                            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                    }
                    Spacer(minLength: 4)
                    Image(systemName: "pencil").font(.body.bold()).frame(width: 40, height: 40).background(.white.opacity(0.18), in: Circle())
                        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                }.contentShape(.rect)
            }.buttonStyle(TactileSelection()).accessibilityLabel("プロフィールを編集").accessibilityValue(profile.name)
            Rectangle().fill(.white.opacity(0.22)).frame(height: 1).padding(.vertical, 4)
            HStack(alignment: .top, spacing: Space.sm) {
                stat(clipDuration(total), "これまで")
                stat("\(finished.count)回", "記録")
                stat("\(videoCount)本", "動画")
            }
        }
    }
    private func stat(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.system(.title3, design: .rounded, weight: .black)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
            Text(label).font(.caption.weight(.semibold)).foregroundStyle(.white.opacity(0.75)).lineLimit(1).minimumScaleFactor(0.6)
        }.frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
    }

    private func settingsSection<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Text(title).font(.headline)
                .padding(.horizontal, 4).accessibilityAddTraits(.isHeader)
            content()
        }
    }
    private func settingsGroup<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(spacing: 0, content: content)
            .buttonStyle(.plain)
            .background(Palette.surface, in: .rect(cornerRadius: Radius.lg))
    }
    private var rowDivider: some View { Divider().padding(.leading, 60).padding(.trailing, Space.md) }
    private func rowIcon(_ symbol: String, destructive: Bool = false) -> some View {
        Image(systemName: symbol).font(.footnote.bold()).foregroundStyle(destructive ? Color.red : Palette.interactive)
            .frame(width: 32, height: 32).background(Palette.background, in: .rect(cornerRadius: 10))
            .accessibilityHidden(true)
    }
    private func settingsRow(_ title: String, symbol: String, value: String? = nil, chevron: Bool = true, destructive: Bool = false) -> some View {
        HStack(spacing: Space.sm) {
            rowIcon(symbol, destructive: destructive)
            Text(title).font(.body.weight(.medium)).foregroundStyle(destructive ? Color.red : Palette.ink)
            Spacer(minLength: 4)
            if let value { Text(value).font(.subheadline).foregroundStyle(Palette.secondary).lineLimit(1) }
            if chevron {
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold))
                    .foregroundStyle(Palette.secondary).accessibilityHidden(true)
            }
        }.padding(.horizontal, Space.md).padding(.vertical, 12)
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
                Button("保存") {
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
                Text("FoLogが扱う情報について説明します。使う機能によって、このiPhoneの中で扱う情報と外部サービスへ送る情報が変わります。")
                privacySection("動画とカメラ", text: "「動画を残す」をオンにすると、手元の動画と表紙をこのiPhoneに保存します。撮影中の画像は、iPhone内で教科や活動を推定するためにも使います。判定用の画像自体は保存しません。動画は共有を選ぶまで送信しません。動画だけの削除は、動画画面のメニューからできます。ログごと消すときは、ログの一覧で長押しして「ログを削除」を選びます。動画と記録が消え、友だちに共有していた分も取り消します。")
                privacySection("端末に保存する情報", text: "集中の開始・終了日時、取り組んだ時間、予定、活動や教科の判定、集中・停滞の推定、自己評価、手動で修正した内容をアプリ内に保存します。目標時間やアプリの設定も端末に保存します。個人の記録をアプリから自動で外部に送信することはありません。ただし、iOSのバックアップ設定によってはアプリのデータがバックアップに含まれる場合があります。")
                privacySection("AIによる推定", text: "カメラの確認は10秒ごとを目標に行いますが、処理速度や端末の発熱などによって間隔が長くなる場合があります。動きが少ない状態が30秒以上続くと停滞と推定するため、考え中や読書中の時間も停滞と判定されることがあります。判定できなかった時間は未判定として扱います。判定は集中力や理解度を測定するものではなく、記録から修正できます。")
                privacySection("Apple Music", text: "曲を選んで聴く場合に、許可を得てApple Musicへ接続します。曲の情報と選んだ再生範囲をこのiPhoneに保存します。音楽のファイルを保存したり、動画に書き込んだりしません。再生にはApple Musicの利用状況と、その地域での曲の提供状況が適用されます。")
                privacySection("アカウントとプロフィール", text: "友だち機能を利用する場合、アカウントの識別子、本人確認用メールアドレス、パスキーの公開鍵、プロフィール名、プロフィールの色、友だち関係、グループの情報をSupabaseで扱います。メールアドレスは友だちには表示しません。ログインに必要な認証情報は端末のKeychainに保存します。FoLogが顔や指紋の情報、パスキーの秘密鍵を取得することはありません。")
                privacySection("共有", text: "記録をFoLogの友だちに共有すると、時間・教科・終了日時が相手に表示されます。動画画面の「共有」では、iPhoneの共有画面で選んだ相手やアプリに動画とメモを渡します。動画を保存しただけで公開することはありません。自己評価やAIの詳しい判定は共有しません。")
                privacySection("交流に関する情報", text: "友だち機能では、招待、リアクション、ブロック、問題の報告に必要な情報をSupabaseで扱います。プロフィールの一般公開や匿名での閲覧は行いません。招待は受け取った人が追加・参加を選んだときに成立します。友だちをブロックすると、お互いの共有表示を停止します。ブロックは設定の「ブロックした人」から解除できます。解除しても友だちには戻らないため、もう一度招待が必要です。")
                privacySection("外部サービスとの通信", text: "ログイン画面の提供にはVercel、認証と友だち機能にはSupabase、AIモデルのダウンロードにはHugging Faceを利用します。通信時には、接続先にIPアドレスなど通常の通信情報が渡ります。AIモデルの取得時にカメラ画像や個人のログを送信することはなく、取得後の画像の判定は端末内で実行します。FoLogには広告やトラッキングのためのSDKを組み込んでいません。")
                privacySection("ログアウトと削除", text: "ログアウトすると、この端末の認証情報と未送信の共有データを削除します。端末内の個人のログは残ります。設定の「アカウントを削除」から本人確認を行うと、クラウド上のアカウントと関連するプロフィール、友だち関係、共有データを削除します。この操作は取り消せません。アカウントを削除した場合も、この端末内の個人のログは残ります。")
                privacySection("集中サポート", text: "集中サポートをオンにすると、対応するiPhoneでは集中を始めるときに画面の共有を確認します。許可すると、集中中にほかのアプリを使っているあいだ、その画面をiPhoneの中のAIが5〜10秒ごとを目標に確認し、学習の利用か勉強以外の利用かを推定します。処理に時間がかかると間隔は長くなります。画面の画像は判定のあとすぐに破棄し、保存も送信もしません。記録に残るのは判定の結果と時刻だけです。FoLogを開いているあいだは画面を確認しません。")
                privacySection("通知とアプリの停止", text: "勉強以外の利用が続くと、選んだ段階に応じて通知します。「徹底」では、スクリーンタイムを使って、あらかじめ選んだアプリを集中が終わるまで止めます。選んだアプリの名前はFoLogには見えません。止めたアプリは、FoLogで理由を伝えてAIが認めると、選んだ時間だけ、または制限なしで使えます。そのあとも勉強以外の利用が続いたときと、選んだ時間が過ぎたときは、もう一度止めます。この会話もiPhoneの中だけで処理し、保存しません。休憩中は止めません。集中を終えると制限はすべて解除します。")
                privacySection("画面を確認できないとき", text: "画面の共有を許可しない場合や対応していないiPhoneでは、FoLogを離れると記録とカメラを一時停止します。やさしいでは30・90・180秒後、しっかりと徹底では10・30・60・120・180・300秒後に端末内の通知を予約します。画面をロックしたときも同じです。FoLogに戻ると通知を取り消します。休憩中や自分で一時停止した場合は通知を送りません。集中中は、残り時間と記録の状態をロック画面や対応機種のDynamic Islandに表示します。教科、カメラ画像、AI判定、自己評価は表示しません。通知やLive Activityを開くだけで記録やカメラを再開することはありません。iOSの通知設定や集中モードによって、通知の時刻や表示は変わります。")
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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var name = ""
    @State private var avatar = 0
    @State private var saving = false
    private let colors = ["コーラル", "みどり", "イエロー", "あお"]
    private var trimmed: String { String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(30)) }
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.lg) {
                    // The avatar on the stage is what friends will see.
                    StageCard(padding: Space.lg) {
                        VStack(spacing: Space.sm) {
                            ProfileAvatar(name: trimmed.isEmpty ? "自分" : trimmed, style: avatar, size: 112)
                                .environment(\.colorScheme, .light)
                                .overlay(Circle().strokeBorder(.white, lineWidth: 4))
                                .animation(reduceMotion ? nil : .snappy(duration: 0.2), value: avatar)
                            Text(trimmed.isEmpty ? "名前" : trimmed).font(.title2.bold()).lineLimit(1).minimumScaleFactor(0.6)
                                .foregroundStyle(.white.opacity(trimmed.isEmpty ? 0.5 : 1))
                        }.frame(maxWidth: .infinity).accessibilityHidden(true)
                    }
                    TextField("名前", text: $name).font(.title3.weight(.semibold)).textContentType(.nickname).autocorrectionDisabled()
                        .submitLabel(.done)
                        .padding(Space.md).background(Palette.surface, in: .rect(cornerRadius: Radius.md))
                        .disabled(saving)
                    HStack(spacing: Space.sm) {
                        ForEach(0..<4, id: \.self) { index in
                            Button { avatar = index } label: {
                                Circle().fill(Palette.avatar(index)).frame(maxWidth: .infinity).frame(height: 56)
                                    .overlay { if avatar == index { Image(systemName: "checkmark").font(.headline.bold()).foregroundStyle(Palette.onTint) } }
                                    .padding(5).overlay(Circle().strokeBorder(avatar == index ? Palette.ink : .clear, lineWidth: 3))
                            }.buttonStyle(TactileSelection()).accessibilityLabel(colors[index]).accessibilityAddTraits(avatar == index ? .isSelected : [])
                        }
                    }.sensoryFeedback(.selection, trigger: avatar).disabled(saving)
                    Button(saving ? "保存しています…" : "保存") {
                        let submitted = LocalProfile(name: trimmed, avatar: avatar)
                        saving = true
                        Task {
                            let saved = await social.saveProfile(submitted)
                            saving = false
                            if saved { dismiss() }
                        }
                    }.buttonStyle(PrimaryButton()).disabled(saving || trimmed.isEmpty)
                }.padding(.horizontal, Space.lg).padding(.bottom, Space.lg).readableContent()
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("プロフィール").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { SheetCloseButton() } }
        }.onAppear { let profile = LocalProfile.load(userID: social.userID); name = profile.name; avatar = profile.avatar }
        .socialAlert("保存できませんでした")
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
                VStack(alignment: .leading, spacing: Space.lg) {
                    Text("アカウントを削除").font(.largeTitle.bold())
                    Card {
                        deletionPoint("person.2.slash", "友だちとグループのつながりが消えます")
                        deletionPoint("tray", "共有したログが消えます")
                        deletionPoint("iphone", "このiPhoneの自分のログは残ります")
                    }
                    Text("取り消せません。").font(.headline)
                    Button(deleting ? "本人確認中…" : "本人確認して削除") {
                        deleting = true
                        Task {
                            let deleted = await social.deleteAccount(context: context)
                            deleting = false
                            if deleted { dismiss() }
                        }
                    }.buttonStyle(SolidButton(tint: .red)).disabled(deleting || social.busy)
                }.padding(Space.xl).readableContent()
            }.toolbar { ToolbarItem(placement: .topBarTrailing) { SheetCloseButton() } }
        }.interactiveDismissDisabled(deleting)
        .socialAlert("削除できませんでした")
    }
    private func deletionPoint(_ symbol: String, _ text: String) -> some View {
        Label { Text(text).fixedSize(horizontal: false, vertical: true) } icon: { Image(systemName: symbol).foregroundStyle(Palette.secondary) }
            .font(.subheadline.weight(.medium))
    }
}
// Who you have blocked, and the way back.
struct BlockedUsersView: View {
    @Environment(SocialService.self) private var social
    @State private var users: [FriendProfile] = []
    @State private var loaded = false
    @State private var failed = false
    @State private var unblocking: FriendProfile?
    @State private var working = false
    private var previewing: Bool { LaunchFlags.previewing }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.md) {
                if failed {
                    Text("読み込めませんでした").font(.subheadline).foregroundStyle(Palette.secondary)
                    Button("もう一度") { Task { await load() } }.buttonStyle(SecondaryButton())
                } else if !loaded {
                    ProgressView().frame(maxWidth: .infinity).padding().accessibilityLabel("読み込み中")
                } else if users.isEmpty {
                    EmptyCard(title: "ブロックした人はいません", symbol: "hand.raised")
                } else {
                    VStack(spacing: 0) {
                        ForEach(users) { user in
                            HStack(spacing: Space.sm) {
                                ProfileAvatar(name: user.display_name, style: user.avatar, size: 44).accessibilityHidden(true)
                                Text(user.display_name).font(.headline).lineLimit(2)
                                Spacer(minLength: Space.xs)
                                Button("解除") { unblocking = user }.font(.subheadline.bold()).tapTarget().disabled(working || previewing)
                                    .accessibilityLabel("\(user.display_name)さんのブロックを解除")
                            }.padding(.leading, 14).padding(.trailing, Space.xs).padding(.vertical, 10)
                            if user.id != users.last?.id { Divider().padding(.leading, 70) }
                        }
                    }.background(Palette.surface, in: .rect(cornerRadius: Radius.lg))
                }
            }.padding(Space.lg).readableContent()
        }
        .background(Palette.background).navigationTitle("ブロックした人").navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .confirmationDialog("\(unblocking?.display_name ?? "")さんのブロックを解除する？", isPresented: Binding(get: { unblocking != nil }, set: { if !$0 { unblocking = nil } }), titleVisibility: .visible, presenting: unblocking) { user in
            Button("ブロックを解除") {
                working = true
                Task {
                    if await social.unblock(user) { users.removeAll { $0.id == user.id } }
                    working = false
                }
            }
        } message: { _ in Text("友だちに戻るには、もう一度招待が必要です。") }
        .socialAlert()
    }
    private func load() async {
        if previewing { users = [FriendProfile(id: UUID(), display_name: "ゆう", avatar: 1)]; loaded = true; return }
        do { users = try await social.blockedUsers(); loaded = true; failed = false }
        catch { if !Task.isCancelled { failed = true } }
    }
}
private struct SharedLogsView: View {
    @Environment(\.modelContext) private var context
    @Environment(SocialService.self) private var social
    let account: UUID?
    let previewing: Bool
    @State private var cards: [SharedCard] = []
    @State private var loading = true
    @State private var failed = false
    @State private var hasMore = false
    @State private var removing: SharedCard?
    @State private var working = false
    private let pageSize = 30

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.md) {
                if !cards.isEmpty {
                    VStack(spacing: 0) {
                        ForEach(cards) { card in
                            HStack(spacing: Space.sm) {
                                VStack(alignment: .leading, spacing: 4) {
                                    let subject = Subject(rawValue: card.subject) ?? .unknown
                                    Text(subject == .unknown ? "集中の記録" : subject.label).font(.headline)
                                    Text(card.completed_at, format: .dateTime.month().day().hour().minute())
                                        .font(.subheadline).foregroundStyle(Palette.secondary)
                                }
                                Spacer(minLength: Space.xs)
                                Button("共有をやめる") { removing = card }.tapTarget().disabled(working || loading)
                            }.padding(.horizontal, Space.md).padding(.vertical, 10)
                            if card.id != cards.last?.id { Divider().padding(.leading, Space.md) }
                        }
                    }.background(Palette.surface, in: .rect(cornerRadius: Radius.lg))
                }
                if loading {
                    ProgressView().frame(maxWidth: .infinity).padding().accessibilityLabel("読み込み中")
                } else if failed {
                    Text("読み込めませんでした").font(.subheadline).foregroundStyle(Palette.secondary)
                    Button("もう一度") { Task { await load() } }.buttonStyle(SecondaryButton())
                } else if cards.isEmpty {
                    EmptyCard(title: "共有したログはありません", symbol: "person.2")
                } else if hasMore {
                    Button("もっと見る") { Task { await load() } }.buttonStyle(SecondaryButton()).disabled(working)
                }
            }.padding(Space.lg).readableContent()
        }
        .background(Palette.background).navigationTitle("共有したログ").navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .confirmationDialog("このログの共有をやめる？", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
                            titleVisibility: .visible, presenting: removing) { card in
            Button("共有を取り消す", role: .destructive) {
                working = true
                social.errorMessage = nil
                Task {
                    defer { working = false }
                    if previewing { cards.removeAll { $0.id == card.id }; return }
                    if await social.removeSharedCard(card, context: context) {
                        cards = []
                        await load()
                    }
                }
            }
        }
        .socialAlert()
    }

    private func load() async {
        loading = true; failed = false
        defer { loading = false }
        if previewing {
            cards = [.init(id: UUID(), user_id: UUID(), duration_seconds: 1200, subject: "math", completed_at: .now)]
            return
        }
        guard let account else { return }
        do {
            let page = try await social.ownSharedCards(account: account, offset: cards.count, limit: pageSize + 1)
            guard social.userID == account, !Task.isCancelled else { return }
            cards.append(contentsOf: page.prefix(pageSize))
            hasMore = page.count > pageSize
        } catch {
            if !Task.isCancelled { failed = true }
        }
    }
}
struct LicenseView: View {
    private static let lfmLicense = loadText("LFM-LICENSE")
    private static let llamaLicense = loadText("LLAMA-LICENSE")
    private static let thirdPartyLicense = loadText("ThirdParty-LICENSES")
    var body: some View { ScrollView { VStack(alignment: .leading, spacing: 24) { Text("LFM3-VL-2B").font(.headline); Text(Self.lfmLicense); Text("llama.cpp (MIT)").font(.headline); Text(Self.llamaLicense); Text("MLX Swift / MLX Swift LM (MIT)").font(.headline); Text(Self.thirdPartyLicense) }.font(.caption).textSelection(.enabled).padding(Space.xl).readableContent() }.background(Palette.background).navigationTitle("ライセンス").navigationBarTitleDisplayMode(.inline) }
    private static func loadText(_ name: String) -> String { Bundle.main.url(forResource: name, withExtension: "txt").flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? "ライセンスの本文を表示できませんでした。" }
}
