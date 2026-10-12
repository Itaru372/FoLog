import SwiftUI
import SwiftData

@main struct FoLogApp: App {
    @State private var focus = FocusCoordinator()
    @State private var social = SocialService()
    @State private var modelInstaller = AIModelInstaller()
    private let container: Result<ModelContainer, Error> = Result {
        #if DEBUG
        let testing = ProcessInfo.processInfo.arguments.contains("--ui-test")
        let previewing = ProcessInfo.processInfo.arguments.contains("--design-preview")
        if testing { UserDefaults.standard.set(false, forKey: "onboarded") }
        if previewing { UserDefaults.standard.set(true, forKey: "onboarded") }
        let container = try ModelContainer(for: FocusSession.self, DeskObservation.self, FocusSchedule.self, ShareJob.self, configurations: ModelConfiguration(isStoredInMemoryOnly: testing || previewing))
        if previewing {
            // Ephemeral review data. Never inserted into the user's persistent store.
            for (minutes, subject) in [(25, Subject.english), (20, Subject.math)] {
                let session = FocusSession(targetMinutes: minutes, subject: subject)
                session.startedAt = Calendar.current.startOfDay(for: .now).addingTimeInterval(Double(minutes * 60))
                session.activeSeconds = Double(minutes * 60); session.endedAt = session.startedAt.addingTimeInterval(session.activeSeconds)
                session.state = "finished"; container.mainContext.insert(session)
            }
            try container.mainContext.save()
        }
        return container
        #else
        return try ModelContainer(for: FocusSession.self, DeskObservation.self, FocusSchedule.self, ShareJob.self)
        #endif
    }
    var body: some Scene {
        WindowGroup {
            switch container {
            case .success(let container):
                RootView().environment(focus).environment(social).environment(modelInstaller).modelContainer(container).environment(\.locale, Locale(identifier: "ja_JP")).fontDesign(.rounded).tint(Palette.interactive).foregroundStyle(Palette.ink)
            case .failure:
                ContentUnavailableView("記録を開けませんでした", systemImage: "externaldrive.badge.exclamationmark", description: Text("空き容量を確認してアプリを開き直してください。記録は削除していません。"))
            }
        }
    }
}
struct RootView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var phase
    @Environment(FocusCoordinator.self) private var focus
    @Environment(SocialService.self) private var social
    @Query private var schedules: [FocusSchedule]
    @AppStorage("onboarded") private var onboarded = false
    @State private var scheduleService = ScheduleService()
    @State private var tab = 0
    @State private var incomingSchedule: FocusSchedule?
    var body: some View {
        @Bindable var focus = focus
        TabView(selection: $tab) {
            NavigationStack { TodayView(selectedTab: $tab, scheduleService: scheduleService) }.tabItem { Label("集中", systemImage: "timer") }.tag(0)
            NavigationStack { RecordsView() }.tabItem { Label("ログ", systemImage: "square.stack") }.tag(1)
            NavigationStack { FriendsView() }.tabItem { Label("友だち", systemImage: "person.2") }.tag(2)
        }
        .tint(Palette.interactive)
        .foregroundStyle(Palette.ink)
        .sheet(isPresented: Binding(get: { !onboarded }, set: { if !$0 { onboarded = true } })) { WelcomeView { tab = 0; onboarded = true }.interactiveDismissDisabled() }
        .sheet(isPresented: $focus.showSetup) { SessionSetupView(scheduledMinutes: focus.setupMinutes) }
        .fullScreenCover(isPresented: Binding(get: { focus.active != nil }, set: { _ in })) { FocusRoomView() }
        .sheet(item: $focus.completed) { session in ReflectionView(session: session) }
        .sheet(item: $incomingSchedule) { schedule in SessionSetupView(scheduledMinutes: schedule.durationMinutes, scheduledSubject: Subject(rawValue: schedule.subject) ?? .unknown) }
        .alert("お知らせ", isPresented: Binding(get: { focus.errorMessage != nil }, set: { if !$0 { focus.errorMessage = nil } })) { Button("OK") { focus.errorMessage = nil } } message: { Text(focus.errorMessage ?? "") }
        .task {
            focus.attach(context)
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("--design-preview") {
                social.friends = [
                    FriendProfile(id: UUID(), display_name: "あお", avatar: 0, focusing: true, activity: .study),
                    FriendProfile(id: UUID(), display_name: "はる", avatar: 3, focusing: true, activity: .reading),
                    FriendProfile(id: UUID(), display_name: "りく", avatar: 2, focusing: false)
                ]
                social.groups = [FriendGroup(id: UUID(), name: "放課後のいつメン", emoji: "🌱", owner_id: UUID(), member_count: 3)]
                if ProcessInfo.processInfo.arguments.contains("--design-friends") { tab = 2 }
                if ProcessInfo.processInfo.arguments.contains("--design-focus") {
                    await focus.start(minutes: 25, subject: .english, cameraEnabled: false)
                }
            }
            #endif
            scheduleService.onOpen = { id in incomingSchedule = schedules.first { $0.id == id } }
            while !Task.isCancelled {
                await social.presence(activity: focus.sharedActivity)
                await social.flush(context)
                try? await Task.sleep(for: .seconds(60))
            }
        }
        .onOpenURL { url in
            if social.handleAuthenticationURL(url) { return }
            guard let invite = SocialInvite.parse(url.absoluteString) else { return }
            tab = 2; social.incomingInvite = invite
        }
        .sheet(item: Binding(get: { onboarded && focus.active == nil && focus.completed == nil && incomingSchedule == nil && !focus.showSetup ? social.incomingInvite : nil }, set: { social.incomingInvite = $0 })) { invite in InviteAcceptView(invite: invite).fologSheet() }
        .onChange(of: focus.sharedActivity) { _, activity in Task { await social.presence(activity: activity) } }
        .onChange(of: social.sharePresence) { _, _ in Task { await social.presence(activity: focus.sharedActivity) } }
        .onChange(of: phase) { _, phase in if phase == .background { focus.backgrounded(); Task { await social.presence(focusing: false) } } }
    }
}
struct WelcomeView: View {
    let done: () -> Void
    var body: some View {
        GeometryReader { proxy in ScrollView { VStack(alignment: .leading, spacing: 24) {
            Spacer(minLength: 0); Image("BrandIcon").resizable().frame(width: 120, height: 120).clipShape(RoundedRectangle(cornerRadius: 30)).frame(maxWidth: .infinity)
            Text("集中した時間を、\n自分のログに。").font(.title.bold()).tracking(-1)
            Text("時間を選んで、机に向かう。\n今日やったことが、少しずつ残ります。").foregroundStyle(Palette.secondary)
            Label("カメラを使うと、1分ごとに活動を記録。画像は保存・共有しません。", systemImage: "lock.shield").font(.subheadline)
            Label("アプリを開いたまま使ってね。離れると一時停止します。", systemImage: "iphone").font(.subheadline)
            Text("カメラはオフでも使えます。AIの判定は目安です。").font(.footnote).foregroundStyle(Palette.secondary)
            Spacer(); Button("はじめよう", action: done).buttonStyle(PrimaryButton())
        }.padding(28).frame(minHeight: proxy.size.height) }.background(Palette.background) }
    }
}
