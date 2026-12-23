import SwiftUI
import SwiftData

enum HomeRoute: Hashable { case todayClips(Date) }

struct TodayView: View {
    @Environment(FocusCoordinator.self) private var focus
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("preferredFocusMinutes") private var minutes = 25
    @AppStorage("dailyGoal") private var dailyGoal = 60
    @AppStorage("preferredBreakMinutes") private var breakMinutes = 5
    @AppStorage("preferredCameraEnabled") private var cameraEnabled = true
    @AppStorage(FocusSupportLevel.key) private var supportLevel = FocusSupportLevel.firm
    @State private var showSettings = false
    @State private var showSchedules = false
    @State private var starting = false
    @State private var day = Calendar.current.startOfDay(for: .now)
    @State private var stageSize = CGSize.zero
    @Namespace private var zoom

    let scheduleService: ScheduleService
    let pendingSessionID: UUID?
    let revealProgress: Bool
    let shutter: Namespace.ID
    // Where the shutter sits on screen, for what folds into it.
    @Binding var shutterFrame: CGRect
    @Binding var path: [HomeRoute]
    let onProgressRevealed: (UUID) -> Void

    private var verb: String { cameraEnabled ? String(localized: "Record") : String(localized: "Start") }
    private var isWideLandscape: Bool {
        verticalSizeClass == .compact || (horizontalSizeClass == .regular && stageSize.width >= 820 && stageSize.width > stageSize.height && !typeSize.isAccessibilitySize)
    }
    private var stageMaxWidth: CGFloat {
        isWideLandscape ? 980 : (horizontalSizeClass == .regular ? 680 : 640)
    }

    var body: some View {
        TodayStage(day: day, goalMinutes: max(1, dailyGoal), pendingSessionID: pendingSessionID,
                   animationID: revealProgress && scenePhase == .active ? pendingSessionID : nil,
                   zoom: zoom, onRevealed: onProgressRevealed)
            .onGeometryChange(for: CGSize.self) { $0.size } action: { stageSize = $0 }
            .safeAreaInset(edge: .bottom, spacing: 0) { dock }
            .background {
                StageField(animated: focus.active == nil)
                    .clipShape(.rect(topLeadingRadius: Radius.stage, topTrailingRadius: Radius.stage))
                    .ignoresSafeArea(edges: [.bottom, .horizontal])
            }
            // The stage keeps white ink and dark glass in both appearances.
            .environment(\.colorScheme, .dark)
            .background(Palette.background)
            .navigationDestination(for: HomeRoute.self) { route in
                switch route {
                case .todayClips(let date):
                    DayClipView(day: date).navigationTransition(.zoom(sourceID: route, in: zoom))
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Text("FoLog").font(.system(.title2, design: .rounded, weight: .black)).tracking(-1)
                        .foregroundStyle(Palette.interactive).fixedSize()
                        .accessibilityAddTraits(.isHeader)
                }.sharedBackgroundVisibility(.hidden)
                ToolbarItemGroup(placement: .primaryAction) {
                    Button("Schedules", systemImage: "calendar") { showSchedules = true }
                    Button("Settings", systemImage: "person.crop.circle") { showSettings = true }
                }
            }
            .toolbarTitleDisplayMode(.inline)
            .toolbarColorScheme(horizontalSizeClass == .compact ? .dark : nil, for: .tabBar)
            .toolbarVisibility(path.isEmpty ? .visible : .hidden, for: .tabBar)
            .sheet(isPresented: $showSettings) { SettingsView().fologSheet() }
            .sheet(isPresented: $showSchedules) { SchedulesView(service: scheduleService) }
            .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in
                day = Calendar.current.startOfDay(for: .now)
            }
            .onChange(of: scenePhase, initial: true) { _, phase in
                if phase == .active { day = Calendar.current.startOfDay(for: .now) }
            }
    }

    // The lens and the shutter float over the stage as one glass group.
    private var dock: some View {
        GlassEffectContainer {
            let layout = isWideLandscape
                ? AnyLayout(HStackLayout(spacing: horizontalSizeClass == .regular ? Space.md : Space.sm))
                : AnyLayout(VStackLayout(spacing: Space.sm))
            layout {
                FocusDurationPicker(minutes: $minutes, height: isWideLandscape ? 60 : 56)
                Button {
                    startSession()
                } label: {
                    HStack(spacing: 10) {
                        if starting { ProgressView().tint(Palette.onYellow) }
                        else { Image(systemName: cameraEnabled ? "video.fill" : "timer") }
                        Text(typeSize.isAccessibilitySize ? verb : String(localized: "\(verb) · \(DurationCopy.minutes(minutes))"))
                            .lineLimit(1).contentTransition(.numericText())
                    }
                }.buttonStyle(ShutterButton())
                    .matchedTransitionSource(id: "shutter", in: shutter)
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { shutterFrame = $0 }
                    .disabled(starting)
                    .accessibilityLabel(String(localized: "\(verb) · \(DurationCopy.minutes(minutes))")).accessibilityIdentifier("startFocus")
            }
        }
        .padding(.horizontal, horizontalSizeClass == .regular ? Space.xl : Space.lg)
        .padding(.top, Space.xs)
        .padding(.bottom, horizontalSizeClass == .regular ? Space.lg : Space.sm)
        .readableContent(maxWidth: stageMaxWidth)
    }

    private func startSession() {
        guard !starting else { return }
        starting = true
        let selectedMinutes = minutes
        Task {
            if !AIModelInstaller.allowsTestSession { await focus.reminders.prepare(mode: supportLevel.reminderMode) }
            await focus.start(minutes: selectedMinutes, rest: breakMinutes, subject: .unknown,
                              cameraEnabled: cameraEnabled, reminderMode: supportLevel.reminderMode, support: supportLevel)
            starting = false
        }
    }
}

// Only today's finished sessions feed the stage, so an older log never redraws it.
private struct TodayStage: View {
    let day: Date
    let goalMinutes: Int
    let pendingSessionID: UUID?
    let animationID: UUID?
    let zoom: Namespace.ID
    let onRevealed: (UUID) -> Void
    @Query private var started: [FocusSession]
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.dynamicTypeSize) private var typeSize

    init(day: Date, goalMinutes: Int, pendingSessionID: UUID?, animationID: UUID?, zoom: Namespace.ID,
         onRevealed: @escaping (UUID) -> Void) {
        self.day = day; self.goalMinutes = goalMinutes; self.pendingSessionID = pendingSessionID
        self.animationID = animationID; self.zoom = zoom; self.onRevealed = onRevealed
        let end = Calendar.current.date(byAdding: .day, value: 1, to: day) ?? day.addingTimeInterval(86_400)
        _started = Query(filter: #Predicate<FocusSession> { $0.startedAt >= day && $0.startedAt < end },
                         sort: \FocusSession.startedAt, order: .reverse)
    }

    var body: some View {
        let sessions = started.filter { $0.endedAt != nil }
        let existingFiles = ClipFiles.existingFileNames()
        let clips = sessions.filter { $0.videoFile.map(existingFiles.contains) == true }
        let totalSeconds = sessions.reduce(0) { $0 + $1.activeSeconds }
        let pendingSeconds = sessions.first { $0.id == pendingSessionID }?.activeSeconds ?? 0
        let compact = verticalSizeClass == .compact
        let regular = horizontalSizeClass == .regular
        GeometryReader { proxy in
            let wideLandscape = !compact && regular && proxy.size.width >= 820 && proxy.size.width > proxy.size.height && !typeSize.isAccessibilitySize
            let stageWidth: CGFloat = wideLandscape ? 980 : (regular ? 680 : .infinity)
            ScrollView {
                let layout = (compact || wideLandscape)
                    ? AnyLayout(HStackLayout(alignment: .bottom, spacing: wideLandscape ? 40 : Space.xl))
                    : AnyLayout(VStackLayout(alignment: .leading, spacing: regular ? Space.xl : Space.md))
                layout {
                    TodayCounter(day: day, totalSeconds: totalSeconds, goalMinutes: goalMinutes,
                                 pendingSeconds: pendingSeconds, animationID: animationID, compact: compact,
                                 maxWidth: wideLandscape ? 500 : nil,
                                 onRevealed: onRevealed)
                    if !compact { Spacer(minLength: 0) }
                    clipArea(clips: clips, state: sessions.first?.clipState, compact: compact, regular: regular, wideLandscape: wideLandscape)
                }
                .padding(.horizontal, Space.xl)
                .padding(.top, compact ? Space.sm : (regular ? 36 : Space.xl))
                .padding(.bottom, regular ? Space.lg : Space.sm)
                .frame(maxWidth: stageWidth, minHeight: proxy.size.height, alignment: wideLandscape ? .center : .topLeading)
                .frame(maxWidth: .infinity, alignment: .top)
            }
            .scrollBounceBehavior(.basedOnSize).scrollIndicators(.hidden)
        }
    }

    @ViewBuilder private func clipArea(clips: [FocusSession], state: String?, compact: Bool, regular: Bool, wideLandscape: Bool) -> some View {
        if let clip = clips.first {
            NavigationLink(value: HomeRoute.todayClips(day)) {
                let printHeight: CGFloat = (compact || typeSize.isAccessibilitySize) ? 104 : (regular ? 216 : 176)
                let clipTitle = VStack(alignment: .leading, spacing: 0) {
                    Text("Today's Clips").font(.headline).foregroundStyle(.white.opacity(0.75))
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("\(clips.count) clips").font(.display(34))
                        Image(systemName: "chevron.right").font(.headline.weight(.heavy)).foregroundStyle(.white.opacity(0.6))
                    }
                }
                let printView = ClipPrint(url: clip.thumbnailURL, height: printHeight, stacked: clips.count > 1)
                    .matchedTransitionSource(id: HomeRoute.todayClips(day), in: zoom)
                    .padding(.trailing, 6).padding(.bottom, 4)
                Group {
                    if wideLandscape {
                        VStack(alignment: .trailing, spacing: Space.lg) {
                            printView
                            clipTitle
                        }
                    } else {
                        HStack(alignment: .bottom, spacing: Space.md) {
                            if !compact {
                                clipTitle
                                Spacer(minLength: 0)
                            }
                            printView
                        }
                    }
                }.contentShape(.rect)
            }.buttonStyle(TactileSelection())
                .accessibilityLabel("Today's clips, \(clips.count) clips")
                .accessibilityIdentifier("dailyClip")
        } else if state == "creating" {
            HStack(spacing: 10) {
                ProgressView().tint(.white)
                Text("Creating video")
            }.font(.subheadline.weight(.semibold)).foregroundStyle(.white.opacity(0.85))
        } else if state == "failed" {
            Label("Couldn't save the video", systemImage: "exclamationmark.triangle")
                .font(.subheadline.weight(.semibold)).foregroundStyle(.white.opacity(0.85))
        }
    }
}

private struct TodayCounter: View {
    let day: Date
    let totalSeconds: Double
    let goalMinutes: Int
    let pendingSeconds: Double
    let animationID: UUID?
    let compact: Bool
    var maxWidth: CGFloat? = nil
    let onRevealed: (UUID) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var animatedSeconds: Double?
    @State private var tick = 0

    private var goalSeconds: Double { Double(goalMinutes) * 60 }
    private var startingSeconds: Double { max(0, totalSeconds - pendingSeconds) }
    private var seconds: Double { animatedSeconds ?? startingSeconds }
    private var reachedGoal: Bool { seconds >= goalSeconds }
    private var counterValue: Int { seconds >= 60 ? Int(seconds / 60) : Int(seconds) }
    private var counterUnit: String { seconds < 60 && counterValue > 0 ? String(localized: "sec") : String(localized: "min") }

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 4 : Space.xs) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: Space.xs) { title; Spacer(minLength: Space.xs); goal }
                VStack(alignment: .leading, spacing: 4) { title; goal }
            }
            // The number below is the message; its captions stop growing before they crowd it out.
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("\(counterValue)")
                    .font(.display(compact ? 84 : 164)).tracking(compact ? -2 : -5)
                    .monospacedDigit().contentTransition(.numericText(countsDown: false))
                    .lineLimit(1).minimumScaleFactor(0.3)
                Text(counterUnit).font(.display(compact ? 24 : 36)).foregroundStyle(.white.opacity(0.7))
                    .lineLimit(1).fixedSize()
            }
            FocusMeter(progress: seconds / goalSeconds)
        }
        .foregroundStyle(.white)
        .frame(maxWidth: maxWidth ?? (compact ? 420 : .infinity), alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Today's focus")
        .accessibilityValue(reachedGoal ? String(localized: "\(counterValue) \(counterUnit), goal met") : String(localized: "\(counterValue) \(counterUnit), goal \(DurationCopy.minutes(goalMinutes))"))
        .accessibilityIdentifier("todayFocusProgress")
        .sensoryFeedback(.impact(weight: .light, intensity: 0.75), trigger: tick)
        .task(id: animationID) {
            animatedSeconds = nil
            guard let animationID else { return }
            if pendingSeconds > 0 {
                if reduceMotion {
                    tick += 1
                } else {
                    guard await playProgress() else { return }
                }
            }
            onRevealed(animationID)
        }
    }

    private var title: some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.xs) {
            Text("Today").font(.system(.title2, design: .rounded, weight: .black))
            Text(day, format: .dateTime.month().day().weekday()).font(.subheadline.weight(.semibold))
                .foregroundStyle(.white.opacity(0.7))
        }
    }

    @ViewBuilder private var goal: some View {
        if reachedGoal {
            Label("Goal met", systemImage: "checkmark").font(.subheadline.bold()).foregroundStyle(Palette.yellow)
        } else {
            Text(DurationCopy.goalStatus(minutes: goalMinutes, elapsed: seconds)).font(.subheadline.bold()).foregroundStyle(.white.opacity(0.7))
        }
    }

    private func playProgress() async -> Bool {
        let start = startingSeconds
        let increase = totalSeconds - start
        // Cap the beat count so even a long session settles in under half a second.
        let beats = max(1, Int(min(5, ceil(increase / 300))))
        for beat in 1...beats {
            guard (try? await Task.sleep(for: .milliseconds(beat == 1 ? 45 : 75))) != nil,
                  !Task.isCancelled else { return false }
            withAnimation(.easeOut(duration: 0.13)) {
                animatedSeconds = start + increase * Double(beat) / Double(beats)
            }
            tick += 1
        }
        return (try? await Task.sleep(for: .milliseconds(130))) != nil && !Task.isCancelled
    }
}

// Schedules and Siri still allow a one-time duration/subject adjustment.
struct SessionSetupView: View {
    @Environment(FocusCoordinator.self) private var focus
    @Environment(\.dismiss) private var dismiss
    var scheduledMinutes: Int = 25
    var scheduledSubject: Subject = .unknown
    @State private var minutes = 25
    @AppStorage("preferredBreakMinutes") private var breakMinutes = 5
    @AppStorage("preferredCameraEnabled") private var cameraEnabled = true
    @State private var subject = Subject.unknown
    @State private var starting = false
    @AppStorage(FocusSupportLevel.key) private var supportLevel = FocusSupportLevel.firm
    var body: some View {
        NavigationStack {
            StepContent {
                Card {
                    MinuteSlider(title: "Focus duration", minutes: $minutes, identifier: "focusMinutesSlider")
                    Divider()
                    SubjectMenu(subject: $subject)
                }
            }.padding(Space.lg).readableContent().background(Palette.background)
            .navigationTitle("Recording Settings").navigationBarTitleDisplayMode(.inline)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                Button {
                    begin()
                } label: {
                    HStack(spacing: 10) {
                        if starting { ProgressView().tint(Palette.onYellow) }
                        Text(starting ? String(localized: "Getting ready…") : String(localized: "Start Session"))
                    }
                }.buttonStyle(ShutterButton()).disabled(starting)
                    .padding(.horizontal, Space.xl).padding(.vertical, Space.sm).readableContent()
            }
            .toolbar { ToolbarItem(placement: .cancellationAction) { SheetCloseButton() } }
        }.tint(Palette.interactive).onAppear { minutes = scheduledMinutes; subject = scheduledSubject }.fologSheet()
    }
    private func begin() {
        guard !starting else { return }
        starting = true
        Task {
            if !AIModelInstaller.allowsTestSession { await focus.reminders.prepare(mode: supportLevel.reminderMode) }
            focus.showSetup = false; dismiss()
            await focus.start(minutes: minutes, rest: breakMinutes, subject: subject, cameraEnabled: cameraEnabled,
                              reminderMode: supportLevel.reminderMode, support: supportLevel)
        }
    }
}

// The camera fills the screen; the timer and controls float over it as glass.
struct FocusRoomView: View {
    @Environment(FocusCoordinator.self) private var focus
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.openURL) private var openURL
    @State private var showCamera = true
    @State private var confirmFinish = false
    @State private var roomSize = CGSize.zero

    private var paused: Bool { focus.isPaused || focus.isResting }
    private var isRegular: Bool { horizontalSizeClass == .regular }
    private var isWideLandscape: Bool {
        verticalSizeClass == .compact || (isRegular && roomSize.width >= 780 && roomSize.width > roomSize.height && !typeSize.isAccessibilitySize)
    }
    private var status: String { focus.isResting ? String(localized: "On Break") : focus.isPaused ? String(localized: "Paused") : String(localized: "Recording") }
    private var subjectLabel: String? {
        guard let subject = focus.active?.clipSubject, subject != .unknown else { return nil }
        return subject.label
    }

    var body: some View {
        @Bindable var focus = focus
        ZStack {
            backdrop
            VStack(spacing: Space.md) {
                topBar
                notices.frame(maxWidth: isRegular ? 560 : .infinity)
                Spacer(minLength: 0)
                if isWideLandscape {
                    HStack(alignment: .bottom, spacing: Space.xl) {
                        FocusClockFace(size: isRegular ? 116 : 72)
                            .frame(maxWidth: isRegular ? 520 : .infinity, alignment: .leading)
                        if isRegular { Spacer(minLength: 0) }
                        controls.frame(maxWidth: isRegular ? 420 : 380)
                    }
                } else {
                    VStack(spacing: Space.md) {
                        FocusClockFace(size: isRegular ? 128 : 108)
                        controls
                    }
                    .frame(maxWidth: isRegular ? 640 : .infinity)
                }
            }
            .padding(.horizontal, isRegular ? Space.xl : Space.lg)
            .padding(.vertical, isRegular ? Space.md : Space.sm)
            .frame(maxWidth: 1080)
        }
        .onGeometryChange(for: CGSize.self) { $0.size } action: { roomSize = $0 }
        .foregroundStyle(.white)
        // Large content stays reachable: the timer is display type, and controls keep labels.
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .preferredColorScheme(.dark)
        .animation(reduceMotion ? nil : .snappy(duration: 0.3), value: paused)
        .animation(reduceMotion ? nil : .snappy(duration: 0.3), value: focus.awaySince != nil)
        .alert("Notice", isPresented: Binding(get: { focus.errorMessage != nil }, set: { if !$0 { focus.errorMessage = nil } })) {
            Button("OK") { focus.errorMessage = nil }
        } message: { Text(focus.errorMessage ?? "") }
    }

    private var backdrop: some View {
        ZStack {
            if focus.cameraReady && showCamera, let camera = focus.camera { CameraPreview(camera: camera) }
            else { StageField() }
            // Keeps white type readable over any desk, lamp or page.
            LinearGradient(stops: [
                .init(color: .black.opacity(0.45), location: 0), .init(color: .clear, location: 0.26),
                .init(color: .clear, location: 0.46), .init(color: .black.opacity(0.62), location: 1)
            ], startPoint: .top, endPoint: .bottom).allowsHitTesting(false)
        }.ignoresSafeArea().accessibilityHidden(true)
    }

    private var topBar: some View {
        GlassEffectContainer {
            HStack(spacing: 10) {
                HStack(spacing: Space.xs) {
                    Circle().fill(focus.cameraReady && focus.active?.clipState == "recording" ? Color.red : .white.opacity(0.55))
                        .frame(width: 8, height: 8)
                        .accessibilityHidden(true)
                    Text(status).font(.subheadline.bold())
                    if let subjectLabel { Text(subjectLabel).font(.subheadline).foregroundStyle(.white.opacity(0.7)) }
                }.padding(.horizontal, Space.md).frame(minHeight: 44).glass()
                Spacer(minLength: 0)
                if focus.cameraReady {
                    Button { showCamera.toggle() } label: {
                        Image(systemName: showCamera ? "eye" : "eye.slash").font(.body.weight(.semibold))
                            .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
                            .frame(width: 44, height: 44).glass(interactive: true, in: Circle())
                    }.buttonStyle(.plain)
                        .accessibilityLabel("Preview").accessibilityValue(showCamera ? String(localized: "Shown") : String(localized: "Hidden"))
                }
            }
        }
    }

    @ViewBuilder private var notices: some View {
        if focus.awaySince != nil { FocusReturnCard() }
        if focus.thermalPaused && !paused {
            RoomNotice(text: String(localized: "Device is warm, so camera and AI are paused. Your time is still recording.")) { EmptyView() }
        } else if focus.active?.clipState == "unavailable" && !paused {
            RoomNotice(text: String(localized: "Camera unavailable. Your time is still recording.")) {
                Button("Open Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }.font(.footnote.bold()).tapTarget()
            }
        } else if focus.active?.clipState == "failed" && !paused {
            RoomNotice(text: String(localized: "Couldn't save video. Your time is still recording.")) { EmptyView() }
        } else if !focus.aiStatus.isEmpty {
            RoomNotice(text: focus.aiStatus) { EmptyView() }
        }
        if focus.screenWatching {
            RoomNotice(text: String(localized: "Screen check active")) {
                Button("Stop Screen Sharing") { focus.stopScreenSharing() }.font(.footnote.bold()).tapTarget()
            }
        } else if let notice = focus.supportNotice ?? focus.reminders.notice ?? focus.liveActivity.notice {
            RoomNotice(text: notice) { EmptyView() }
        }
    }

    private var controls: some View {
        GlassEffectContainer {
            HStack(spacing: Space.sm) {
                Button { focus.takeBreak() } label: { RoomAction(title: "Break", symbol: "cup.and.saucer.fill") }
                    .buttonStyle(.plain).disabled(focus.isResting).opacity(focus.isResting ? 0.45 : 1)
                    .accessibilityLabel("Take a break")
                Button {
                    if paused { Task { await focus.resume() } } else { focus.pause() }
                } label: {
                    Label(paused ? String(localized: "Resume") : String(localized: "Pause"), systemImage: paused ? "play.fill" : "pause.fill")
                        .font(.system(.title3, design: .rounded, weight: .black))
                        .foregroundStyle(paused ? Palette.onYellow : .white)
                        .lineLimit(1).minimumScaleFactor(0.7)
                        .frame(maxWidth: .infinity, minHeight: 64).contentShape(.capsule)
                        .glass(tint: paused ? Palette.yellow : nil, interactive: true)
                }.buttonStyle(.plain).accessibilityIdentifier("focusPauseResume")
                    .sensoryFeedback(.impact(weight: .medium, intensity: 0.8), trigger: paused)
                Button { confirmFinish = true } label: { RoomAction(title: "End", symbol: "stop.fill") }
                    .buttonStyle(.plain).accessibilityIdentifier("finishFocus")
                    .confirmationDialog("End session?", isPresented: $confirmFinish, titleVisibility: .visible) {
                        Button("Save & End") { focus.finish() }
                    }
            }
        }
    }
}

private struct RoomAction: View {
    let title: LocalizedStringKey
    let symbol: String
    var body: some View {
        VStack(spacing: 4) {
            Image(systemName: symbol).font(.body.weight(.bold))
            Text(title).font(.caption.bold()).lineLimit(1)
        }
        .frame(minWidth: 72, minHeight: 64).contentShape(.rect(cornerRadius: Radius.lg))
        .glass(interactive: true, in: RoundedRectangle(cornerRadius: Radius.lg))
    }
}

private struct RoomNotice<Action: View>: View {
    let text: String
    @ViewBuilder let action: Action
    var body: some View {
        HStack(spacing: Space.sm) {
            Text(text).font(.footnote).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            action
        }
        .padding(.horizontal, Space.md).padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glass(in: RoundedRectangle(cornerRadius: Radius.md))
    }
}

// Reads the clock on its own, so the camera and controls are not redrawn every second.
private struct FocusClockFace: View {
    @Environment(FocusCoordinator.self) private var focus
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let size: CGFloat

    var body: some View {
        let resting = focus.isResting
        let seconds = resting ? Double(focus.restRemaining) : focus.elapsed
        let minutes = resting ? focus.active?.breakMinutes ?? 5 : focus.active?.targetMinutes ?? 25
        let fraction = seconds / (Double(max(1, minutes)) * 60)
        let reached = !resting && focus.targetReached
        VStack(alignment: .leading, spacing: Space.xs) {
            Text(timeLabel(seconds)).font(.display(size)).tracking(-2).monospacedDigit()
                .contentTransition(.numericText(countsDown: resting))
                .animation(reduceMotion ? nil : .snappy(duration: 0.25), value: Int(seconds))
                .lineLimit(1).minimumScaleFactor(0.4)
                .shadow(color: .black.opacity(0.28), radius: 14, y: 4)
                .accessibilityIdentifier("focusTimer")
            HStack(spacing: Space.sm) {
                FocusMeter(progress: resting ? 1 - fraction : fraction)
                Group {
                    if reached {
                        Label("Reached \(DurationCopy.minutes(minutes)) goal", systemImage: "checkmark").foregroundStyle(Palette.yellow)
                            .accessibilityIdentifier("focusTargetReached")
                    }
                    else { Text(resting ? String(localized: "Break \(DurationCopy.minutes(minutes))") : DurationCopy.minutes(minutes)) }
                }.font(.subheadline.bold()).monospacedDigit().fixedSize()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .sensoryFeedback(.success, trigger: focus.targetReached) { _, now in now }
        .onChange(of: focus.targetReached) { _, now in
            if now { AccessibilityNotification.Announcement(String(localized: "Goal reached. Still recording.")).post() }
        }
    }
}
