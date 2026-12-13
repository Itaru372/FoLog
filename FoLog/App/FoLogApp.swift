import SwiftUI
import SwiftData

@main struct FoLogApp: App {
    @State private var focus = FocusCoordinator()
    @State private var social = SocialService()
    @State private var modelInstaller = AIModelInstaller()
    private let container: Result<ModelContainer, Error>
    private let scheduleService = ScheduleService()

    init() {
        self.init(clearStaleShield: ScreenTimeShield.clearStaleBlock, openStore: { FoLogStore.container })
    }

    init(clearStaleShield: () -> Void, openStore: () -> Result<ModelContainer, Error>) {
        clearStaleShield()
        container = openStore()
        FocusSupportLevel.migrate()
    }
    var body: some Scene {
        WindowGroup {
            switch container {
            case .success(let container):
                RootView(scheduleService: scheduleService).environment(focus).environment(social).environment(modelInstaller).modelContainer(container).environment(\.locale, Locale(identifier: "ja_JP")).fontDesign(.rounded).tint(Palette.interactive).foregroundStyle(Palette.ink)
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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("onboarded") private var onboarded = false
    let scheduleService: ScheduleService
    @State private var systemRouter = FoLogSystemRouter.shared
    @State private var tab = 0
    @State private var incomingSchedule: FocusSchedule?
    @State private var homeProgressSessionID: UUID?
    @State private var homeProgressReady = false
    @State private var roomPresented = false
    @State private var shutterFrame = CGRect.zero
    @State private var homePrepared = false
    @State private var folding = false
    @Namespace private var shutter
    var body: some View {
        @Bindable var focus = focus
        ZStack {
            if onboarded || homePrepared {
                TabView(selection: $tab) {
                    Tab("ホーム", systemImage: "house.fill", value: 0) {
                        NavigationStack {
                            TodayView(scheduleService: scheduleService,
                                      pendingSessionID: focus.completed?.id ?? homeProgressSessionID,
                                      revealProgress: tab == 0 && homeProgressReady,
                                      shutter: shutter, shutterFrame: $shutterFrame) { id in
                                if homeProgressSessionID == id { homeProgressSessionID = nil }
                            }
                        }
                    }
                    Tab("ログ", systemImage: "film.stack", value: 1) {
                        RecordsView()
                    }
                    Tab("友だち", systemImage: "person.2.fill", value: 2) {
                        NavigationStack { FriendsView() }
                    }
                }
                .tabBarMinimizeBehavior(.onScrollDown)
                .tint(Palette.interactive)
                .foregroundStyle(Palette.ink)
                .accessibilityHidden(!onboarded)
            } else {
                Color.clear
            }
        }
        .overlay {
            ZStack {
                if !onboarded {
                    OnboardingView(includesSetup: true, prepareHome: prepareHome, done: finishOnboarding)
                        .transition(.opacity)
                }
            }
            // Under the curtain the swap is instant; without it the first launch fades away.
            .animation(folding ? nil : .easeOut(duration: 0.3), value: onboarded)
        }
        .overlay {
            if folding { ShutterCurtain(target: shutterFrame) { folding = false } }
        }
        .sheet(isPresented: $focus.showSetup) { SessionSetupView(scheduledMinutes: focus.setupMinutes, scheduledSubject: focus.setupSubject) }
        // The room opens out of the shutter. It closes only when the session ends.
        .fullScreenCover(isPresented: $roomPresented, onDismiss: { if focus.active != nil { roomPresented = true } }) {
            FocusRoomView().navigationTransition(.zoom(sourceID: "shutter", in: shutter)).interactiveDismissDisabled()
        }
        .onChange(of: focus.active != nil, initial: true) { _, active in roomPresented = active }
        .sheet(item: $focus.completed, onDismiss: { homeProgressReady = true }) { session in
            ReflectionView(session: session)
        }
        .onChange(of: focus.completed?.id) { _, id in
            // Keep the previous total underneath the sheet until it has fully closed.
            if let id {
                homeProgressSessionID = id
                homeProgressReady = false
            }
        }
        .sheet(item: $incomingSchedule) { schedule in SessionSetupView(scheduledMinutes: schedule.durationMinutes, scheduledSubject: Subject(rawValue: schedule.subject) ?? .unknown) }
        // While the room covers this view, the room presents the same message itself.
        .alert("お知らせ", isPresented: Binding(get: { focus.errorMessage != nil && !roomPresented }, set: { if !$0 { focus.errorMessage = nil } })) { Button("OK") { focus.errorMessage = nil } } message: { Text(focus.errorMessage ?? "") }
        .task(priority: .utility) {
            // Defer non-critical App Intents metadata sync until after the first frame appears.
            await Task.yield()
            FoLogShortcuts.updateAppShortcutParameters()
        }
        .task {
            let testingOrPreviewing: Bool = {
                #if DEBUG
                let args = ProcessInfo.processInfo.arguments
                return args.contains("--ui-test") || args.contains("--design-preview")
                #else
                return false
                #endif
            }()
            if !testingOrPreviewing { await Task.yield() }
            ClipFiles.removeLeftovers(in: context)
            await focus.attach(context)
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
                let reviewSessions = (try? context.fetch(FetchDescriptor<FocusSession>())) ?? []
                await ClipPreviewFixture.prepare(reviewSessions)
                try? context.save()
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
                if ProcessInfo.processInfo.arguments.contains("--design-invite") {
                    social.incomingInvite = SocialInvite(kind: .friend, code: "A123456789BC")
                }
                if ProcessInfo.processInfo.arguments.contains("--design-group-invitation") {
                    social.groupInvitations = [GroupInvitation(group_id: UUID(), name: "朝活クラブ", emoji: "☀️", invited_by: social.friends[0].id, inviter_name: "あお", inviter_avatar: 0, member_count: 2)]
                }
                if ProcessInfo.processInfo.arguments.contains("--design-cards") {
                    social.cards = [
                        FriendCard(id: UUID(), user_id: social.friends[0].id, display_name: "あお", avatar: 0, duration_seconds: 1500, subject: "english", completed_at: .now.addingTimeInterval(-900), reactions: 3),
                        FriendCard(id: UUID(), user_id: social.friends[1].id, display_name: "はる", avatar: 3, duration_seconds: 3000, subject: "math", completed_at: .now.addingTimeInterval(-7200), reactions: 0)
                    ]
                }
                if ProcessInfo.processInfo.arguments.contains("--design-focus") {
                    await focus.start(minutes: 25, subject: .english, cameraEnabled: false)
                    // The stopped and allowed states, without Screen Time or a shared screen.
                    if ProcessInfo.processInfo.arguments.contains("--design-blocked") { focus.previewBlock(.blocked) }
                    if ProcessInfo.processInfo.arguments.contains("--design-granted") {
                        focus.previewBlock(.granted(until: .now.addingTimeInterval(12 * 60)))
                    }
                }
            }
            #endif
            scheduleService.onOpen = { id in
                var descriptor = FetchDescriptor<FocusSchedule>(predicate: #Predicate { $0.id == id })
                descriptor.fetchLimit = 1
                incomingSchedule = (try? context.fetch(descriptor))?.first
            }
            scheduleService.onOpenFocus = { id in tab = 0; focus.openFocus(sessionID: id) }
            while !Task.isCancelled {
                await social.refreshProfile()
                await social.presence(activity: focus.sharedActivity)
                await social.flush(context)
                try? await Task.sleep(for: .seconds(60))
            }
        }
        .onChange(of: systemRouter.pending, initial: true) { _, _ in handleSystemRequest() }
        .onChange(of: onboarded) { _, _ in handleSystemRequest() }
        .onOpenURL { url in
            if let id = FocusReturnLink.sessionID(from: url) { tab = 0; focus.openFocus(sessionID: id); return }
            if social.handleAuthenticationURL(url) { return }
            guard let invite = SocialInvite.parse(url.absoluteString) else { return }
            tab = 2; social.incomingInvite = invite
        }
        .sheet(item: Binding(get: { onboarded && focus.active == nil && focus.completed == nil && incomingSchedule == nil && !focus.showSetup ? social.incomingInvite : nil }, set: { social.incomingInvite = $0 })) { invite in InviteAcceptView(invite: invite).presentationDetents([.medium, .large]).presentationDragIndicator(.visible).presentationBackground(Palette.background) }
        .onChange(of: focus.sharedActivity) { _, activity in Task { await social.presence(activity: activity) } }
        .onChange(of: social.sharePresence) { _, _ in Task { await social.presence(activity: focus.sharedActivity) } }
        .onChange(of: phase) { _, phase in
            if phase == .background { focus.backgrounded(); Task { await social.presence(focusing: false) } }
            if phase == .active { focus.foregrounded() }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.protectedDataWillBecomeUnavailableNotification)) { _ in
            focus.deviceLocked()
        }
    }
    private func prepareHome() {
        guard !homePrepared else { return }
        // Lay out the shutter while the last onboarding step still covers it.
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) { homePrepared = true }
    }
    // The last step has already filled the screen with yellow, so the swap underneath is not seen.
    private func finishOnboarding() {
        tab = 0
        // A request waiting from Siri opens something else, so there is no shutter to fold into.
        folding = !reduceMotion && !shutterFrame.isEmpty && systemRouter.pending == nil
        onboarded = true
    }
    private func handleSystemRequest() {
        guard onboarded, let request = systemRouter.pending else { return }
        systemRouter.pending = nil
        guard focus.active == nil, focus.completed == nil, incomingSchedule == nil, !focus.showSetup,
              social.incomingInvite == nil else {
            focus.errorMessage = "いまの集中や開いている画面を終えてからもう一度試してください。"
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

// The yellow that fills the last onboarding step folds into the shutter on the home screen.
private struct ShutterCurtain: View {
    let target: CGRect
    let finished: () -> Void
    @State private var fold = 0.0
    @State private var landed = false

    var body: some View {
        CurtainShape(fold: fold, target: target)
            .fill(Palette.yellow)
            .opacity(landed ? 0 : 1)
            .ignoresSafeArea()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .sensoryFeedback(.impact(weight: .medium, intensity: 0.9), trigger: landed)
            .onAppear {
                // Quick through the middle, soft onto the button. Then the real one shows through.
                withAnimation(.timingCurve(0.4, 0, 0.2, 1, duration: 0.52)) { fold = 1 } completion: {
                    withAnimation(.easeOut(duration: 0.16)) { landed = true } completion: { finished() }
                }
            }
    }
}

// From the whole screen (0) to the shutter's own frame (1). The screen and the frame share one space.
private struct CurtainShape: Shape {
    var fold: Double
    let target: CGRect

    var animatableData: Double {
        get { fold }
        set { fold = newValue }
    }

    func path(in rect: CGRect) -> Path {
        func blend(_ from: CGFloat, _ to: CGFloat) -> CGFloat { from + (to - from) * fold }
        let frame = CGRect(x: blend(rect.minX, target.minX), y: blend(rect.minY, target.minY),
                           width: max(0, blend(rect.width, target.width)), height: max(0, blend(rect.height, target.height)))
        return Path(roundedRect: frame, cornerRadius: min(blend(56, target.height / 2), frame.height / 2), style: .continuous)
    }
}
