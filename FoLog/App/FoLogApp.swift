import SwiftUI
import SwiftData

@main struct FoLogApp: App {
    @State private var focus = FocusCoordinator()
    @State private var social = SocialService()
    @State private var modelInstaller = AIModelInstaller()
    private let container = FoLogStore.container
    init() { FoLogShortcuts.updateAppShortcutParameters() }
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
    @State private var systemRouter = FoLogSystemRouter.shared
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
        .sheet(isPresented: $focus.showSetup) { SessionSetupView(scheduledMinutes: focus.setupMinutes, scheduledSubject: focus.setupSubject) }
        .fullScreenCover(isPresented: Binding(get: { focus.active != nil }, set: { _ in })) { FocusRoomView() }
        .sheet(item: $focus.completed) { session in ReflectionView(session: session) }
        .sheet(item: $incomingSchedule) { schedule in SessionSetupView(scheduledMinutes: schedule.durationMinutes, scheduledSubject: Subject(rawValue: schedule.subject) ?? .unknown) }
        .alert("お知らせ", isPresented: Binding(get: { focus.errorMessage != nil }, set: { if !$0 { focus.errorMessage = nil } })) { Button("OK") { focus.errorMessage = nil } } message: { Text(focus.errorMessage ?? "") }
        .task {
            focus.attach(context)
            #if DEBUG
            // Exercise the real intent handoff against an isolated UI-test store.
            if ProcessInfo.processInfo.arguments.contains("--ui-test") {
                if ProcessInfo.processInfo.arguments.contains("--intent-prepare") {
                    let intent = PrepareFocusIntent()
                    intent.minutes = 40; intent.subject = .math
                    _ = try? await intent.perform()
                }
                if ProcessInfo.processInfo.arguments.contains("--intent-records") {
                    _ = try? await OpenFocusRecordsIntent().perform()
                }
            }
            #endif
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("--design-preview") {
                social.friends = [
                    FriendProfile(id: UUID(), display_name: "あお", avatar: 0, focusing: true, activity: .study),
                    FriendProfile(id: UUID(), display_name: "はる", avatar: 3, focusing: true, activity: .reading),
                    FriendProfile(id: UUID(), display_name: "りく", avatar: 2, focusing: false)
                ]
                social.groups = [FriendGroup(id: UUID(), name: "放課後のいつメン", emoji: "🌱", owner_id: UUID(), member_count: 3)]
                if ProcessInfo.processInfo.arguments.contains("--design-reflection") {
                    focus.completed = (try? context.fetch(FetchDescriptor<FocusSession>(sortBy: [SortDescriptor(\.startedAt)])))?.first
                }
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
        .onChange(of: systemRouter.pending, initial: true) { _, _ in handleSystemRequest() }
        .onChange(of: onboarded) { _, _ in handleSystemRequest() }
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
    private func handleSystemRequest() {
        guard onboarded, let request = systemRouter.pending else { return }
        systemRouter.pending = nil
        guard focus.active == nil, focus.completed == nil, incomingSchedule == nil, !focus.showSetup,
              social.incomingInvite == nil else {
            focus.errorMessage = "いま開いている集中や画面を終えてから、もう一度試してください。"
            return
        }
        switch request {
        case .prepare(let minutes, let subject):
            tab = 0
            focus.setupMinutes = minutes
            focus.setupSubject = subject
            focus.showSetup = true
        case .records:
            tab = 1
        }
    }

}
struct WelcomeView: View {
    let done: () -> Void
    var body: some View {
        GeometryReader { proxy in ScrollView { VStack(alignment: .leading, spacing: 24) {
            Spacer(minLength: 0); Image("BrandIcon").resizable().frame(width: 120, height: 120).clipShape(RoundedRectangle(cornerRadius: 30)).frame(maxWidth: .infinity)
            Text("FoLog").font(.title.bold()).tracking(-1)
            Spacer(); Button("はじめる", action: done).buttonStyle(PrimaryButton())
        }.padding(28).frame(minHeight: proxy.size.height) }.background(Palette.background) }
    }
}
