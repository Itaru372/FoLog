import SwiftUI
import SwiftData
import UIKit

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
        VStack(spacing: 0) {
            TodayStage(minutes: $minutes, cameraEnabled: cameraEnabled, day: day, goalMinutes: max(1, dailyGoal),
                       pendingSessionID: pendingSessionID, animationID: revealProgress && scenePhase == .active ? pendingSessionID : nil,
                       zoom: zoom, onRevealed: onProgressRevealed)
            dock
        }
        .onGeometryChange(for: CGSize.self) { $0.size } action: { stageSize = $0 }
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
                VStack(spacing: 10) {
                    recordingMode
                    FocusDurationPicker(minutes: $minutes, height: isWideLandscape ? 48 : 56)
                        .frame(maxWidth: .infinity)
                }.frame(maxWidth: .infinity)
                Button {
                    startSession()
                } label: {
                    HStack(spacing: 10) {
                        if starting { ProgressView().tint(Palette.onYellow) }
                        else { Image(systemName: cameraEnabled ? "video.fill" : "timer") }
                        Text(verb)
                            .lineLimit(1).contentTransition(.numericText())
                    }
                }.buttonStyle(ShutterButton())
                    .dynamicTypeSize(...DynamicTypeSize.accessibility1)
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

    private var recordingMode: some View {
        HStack(spacing: 0) {
            ForEach([true, false], id: \.self) { video in
                let selected = cameraEnabled == video
                let name = video ? String(localized: "With video") : String(localized: "Timer only")
                Button { cameraEnabled = video } label: {
                    HStack(spacing: 6) {
                        if !typeSize.isAccessibilitySize { Image(systemName: video ? "video.fill" : "timer") }
                        Text(name).lineLimit(2).minimumScaleFactor(0.75)
                    }
                    .font(.subheadline.bold())
                    .foregroundStyle(selected ? Palette.night : Color.white)
                    .padding(.horizontal, 6).frame(maxWidth: .infinity, minHeight: 44)
                    .background { if selected { Capsule().fill(.white) } }
                    .contentShape(.capsule)
                }
                .buttonStyle(.plain).accessibilityLabel(name)
                .accessibilityIdentifier(video ? "modeVideo" : "modeTimer")
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }.dynamicTypeSize(...DynamicTypeSize.accessibility1)
            .padding(3).background(.black.opacity(0.22), in: Capsule())
            .sensoryFeedback(.selection, trigger: cameraEnabled)
            .disabled(starting)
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
    @Binding var minutes: Int
    let cameraEnabled: Bool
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

    init(minutes: Binding<Int>, cameraEnabled: Bool, day: Date, goalMinutes: Int, pendingSessionID: UUID?, animationID: UUID?, zoom: Namespace.ID,
         onRevealed: @escaping (UUID) -> Void) {
        self._minutes = minutes; self.cameraEnabled = cameraEnabled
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
        let summary = HStack(spacing: Space.lg) {
            TodayCounter(totalSeconds: totalSeconds, goalMinutes: goalMinutes,
                         pendingSeconds: pendingSeconds, animationID: animationID,
                         onRevealed: onRevealed)
            clipArea(clips: clips, state: sessions.first?.clipState)
        }.dynamicTypeSize(...DynamicTypeSize.accessibility1)
        let dial = SessionDial(minutes: $minutes, cameraEnabled: cameraEnabled)
        GeometryReader { proxy in
            let side = compact || (regular && proxy.size.width > proxy.size.height)
            Group {
                if side {
                    HStack(spacing: Space.xl) {
                        summary.frame(maxWidth: 420)
                        dial
                    }
                } else {
                    VStack(spacing: Space.md) {
                        summary
                        dial
                    }
                }
            }
            .padding(.horizontal, Space.xl)
            .padding(.vertical, side ? Space.xs : Space.md)
            .frame(maxWidth: side ? 980 : 680, maxHeight: .infinity)
            .frame(maxWidth: .infinity)
        }
    }

    @ViewBuilder private func clipArea(clips: [FocusSession], state: String?) -> some View {
        if let clip = clips.first {
            NavigationLink(value: HomeRoute.todayClips(day)) {
                ClipPrint(url: clip.thumbnailURL, height: 82, stacked: clips.count > 1)
                    .matchedTransitionSource(id: HomeRoute.todayClips(day), in: zoom)
                    .padding(.horizontal, 5).contentShape(.rect)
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

// A one-hour dial. Beyond an hour the number remains authoritative.
struct MinuteDialMotion {
    private var previous: Double?
    private var remainder = 0.0

    mutating func move(to angle: Double?, minutes: Int) -> Int {
        defer { previous = angle }
        guard let angle, let previous else {
            remainder = 0
            return minutes
        }
        // Unwrap the seam and retain sub-tick travel between samples.
        let delta = angle - previous
        remainder += atan2(sin(delta), cos(delta)) * 30 / .pi
        let steps = Int(remainder)
        remainder -= Double(steps)
        let result = min(180, max(5, minutes + steps))
        if result == 180 && remainder > 0 || result == 5 && remainder < 0 {
            remainder = 0
        }
        return result
    }
}

// Pre-warmed generators avoid the frame delay of SwiftUI's sensoryFeedback while turning fast.
@MainActor
private final class SessionDialHaptics {
    private let minor = UIImpactFeedbackGenerator(style: .rigid)
    private let major = UIImpactFeedbackGenerator(style: .heavy)

    func prepare() {
        minor.prepare()
        major.prepare()
    }

    func tick(for minutes: Int) {
        if minutes.isMultiple(of: 5) {
            major.impactOccurred(intensity: 1.0)
        } else {
            minor.impactOccurred(intensity: 0.9)
        }
        prepare()
    }
}

struct SessionDial: View {
    @State private var motion: MinuteDialMotion?
    @GestureState private var turning = false
    @State private var haptics: SessionDialHaptics?

    private func dialHaptics() -> SessionDialHaptics {
        if let haptics { return haptics }
        let created = SessionDialHaptics()
        haptics = created
        return created
    }

    private func turn(side: CGFloat) -> some Gesture {
        let center = side / 2
        func angle(_ point: CGPoint) -> Double? {
            let x = point.x - center, y = point.y - center
            guard hypot(x, y) > side * 0.14 else { return nil }
            return atan2(Double(y), Double(x))
        }
        return DragGesture(minimumDistance: 3)
            .updating($turning) { _, active, _ in active = true }
            .onChanged { value in
                let feedback = dialHaptics()
                var dial = motion ?? MinuteDialMotion()
                if motion == nil {
                    feedback.prepare()
                    _ = dial.move(to: angle(value.startLocation), minutes: minutes)
                }
                let next = dial.move(to: angle(value.location), minutes: minutes)
                motion = dial
                guard next != minutes else { return }
                minutes = next
                feedback.tick(for: next)
            }
            .onEnded { _ in motion = nil }
    }

    @Binding var minutes: Int
    let cameraEnabled: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { proxy in
            let side = max(0, min(proxy.size.width, proxy.size.height, 400))
            ZStack {
                DialMarks(progress: Double((minutes - 1) % 60 + 1) / 60)
                    .transaction { $0.animation = nil }
                VStack(spacing: 0) {
                    Image(systemName: cameraEnabled ? "video.fill" : "timer")
                        .font(.system(size: side * 0.088, weight: .bold))
                        .foregroundStyle(Palette.yellow)
                        .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
                    Text("\(minutes)").font(.display(side * 0.41)).tracking(-side * 0.022)
                        .monospacedDigit().lineLimit(1).minimumScaleFactor(0.5)
                        .contentTransition(.numericText())
                        .frame(width: side * 0.72)
                    Text("min").font(.display(side * 0.09))
                }
            }
            .foregroundStyle(.white)
            .frame(width: side, height: side)
            .contentShape(Circle())
            .gesture(turn(side: side))
            .onChange(of: turning) {
                if turning {
                    dialHaptics().prepare()
                } else {
                    motion = nil
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }.animation(reduceMotion ? nil : .snappy(duration: 0.26), value: minutes)
            .accessibilityElement(children: .ignore).accessibilityLabel("Focus duration")
            .accessibilityValue(DurationCopy.minutes(minutes))
            .accessibilityIdentifier("sessionDial")
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: minutes = min(180, minutes + 1)
                case .decrement: minutes = max(5, minutes - 1)
                @unknown default: break
                }
            }
    }
}

struct DialMarks: View, Animatable {
    var progress: Double
    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }
    var body: some View {
        Canvas { context, size in
            let radius = min(size.width, size.height) / 2
            context.translateBy(x: size.width / 2, y: size.height / 2)
            for index in 0..<60 {
                let major = index.isMultiple(of: 5)
                let length = radius * (major ? 0.125 : 0.065)
                let line = radius * (major ? 0.035 : 0.022)
                let rect = CGRect(x: -line / 2, y: -radius, width: line, height: length)
                let active = index < Int((min(1, max(0, progress)) * 60).rounded())
                context.fill(Path(roundedRect: rect, cornerRadius: line / 2),
                             with: .color(active ? Palette.yellow : .white.opacity(major ? 0.75 : 0.35)))
                context.rotate(by: .degrees(6))
            }
        }.accessibilityHidden(true)
    }
}

private struct TodayCounter: View {
    let totalSeconds: Double
    let goalMinutes: Int
    let pendingSeconds: Double
    let animationID: UUID?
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
        VStack(alignment: .leading, spacing: 8) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline) { title; Spacer(minLength: 4); goal.fixedSize() }
                VStack(alignment: .leading, spacing: 4) { title; goal }
            }
            ProgressView(value: min(1, seconds / goalSeconds)).tint(Palette.yellow)
                .background(.white.opacity(0.18), in: Capsule())
        }
        .foregroundStyle(.white).frame(maxWidth: .infinity, alignment: .leading)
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
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text("Today").font(.headline).fixedSize()
            if counterValue > 0 {
                Text(DurationCopy.short(seconds)).font(.title2.bold()).monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.6)
                    .contentTransition(.numericText(countsDown: false))
            }
        }.fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private var goal: some View {
        if reachedGoal {
            Label("Goal met", systemImage: "checkmark").font(.subheadline.bold()).foregroundStyle(Palette.yellow)
        } else {
            Text(DurationCopy.goalStatus(minutes: goalMinutes, elapsed: seconds)).font(.subheadline.bold()).foregroundStyle(.white.opacity(0.92))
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
    @State private var dimmed = false
    @State private var showCamera = true
    private var livePreview: Bool { focus.cameraReady && showCamera && !dimmed }
    @State private var confirmFinish = false
    @State private var roomSize = CGSize.zero
    @State private var cameraFlipTick = 0

    private var paused: Bool { focus.isPaused || focus.isResting }
    private var isRegular: Bool { horizontalSizeClass == .regular }
    private var isWideLandscape: Bool {
        verticalSizeClass == .compact || (isRegular && roomSize.width >= 780 && roomSize.width > roomSize.height && !typeSize.isAccessibilitySize)
    }
    private var status: String { focus.isResting ? String(localized: "On Break") : focus.isPaused ? String(localized: "Paused") : focus.active?.clipState == nil ? String(localized: "Timer only") : String(localized: "Recording") }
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
                if isWideLandscape {
                    Spacer(minLength: 0)
                    HStack(alignment: .bottom, spacing: Space.xl) {
                        FocusClockFace(size: isRegular ? 116 : 72)
                            .frame(maxWidth: isRegular ? 520 : .infinity, alignment: .leading)
                        if isRegular { Spacer(minLength: 0) }
                        controls.frame(maxWidth: isRegular ? 420 : 380)
                    }
                } else {
                    VStack(spacing: Space.md) {
                        if livePreview {
                            Spacer(minLength: 0)
                            FocusClockFace(size: isRegular ? 128 : 108)
                        } else {
                            FocusClockFace(size: isRegular ? 128 : 108, dial: true)
                                .frame(maxHeight: .infinity)
                        }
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
            if dimmed { Palette.night.opacity(0.32).background(.black) }
            else if livePreview, let camera = focus.camera { CameraPreview(camera: camera, deviceID: focus.cameraDeviceID) }
            else { StageField(animated: false) }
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
                Button { dimmed.toggle() } label: {
                    Image(systemName: dimmed ? "sun.max.fill" : "moon.fill")
                        .frame(width: 44, height: 44).glass(interactive: true, in: Circle())
                }.buttonStyle(.plain).accessibilityLabel("Dim display")
                    .accessibilityIdentifier("dimDisplay").accessibilityAddTraits(dimmed ? .isSelected : [])
                if focus.cameraReady && !dimmed {
                    if focus.canSwitchCamera {
                        Button {
                            cameraFlipTick += 1
                            Task { await focus.switchCamera() }
                        } label: {
                            Image(systemName: "camera.rotate").font(.body.weight(.semibold))
                                .symbolEffect(.rotate, options: .speed(1.4), value: reduceMotion ? 0 : cameraFlipTick)
                                .frame(width: 44, height: 44).glass(interactive: true, in: Circle())
                        }.buttonStyle(.plain)
                            .disabled(focus.switchingCamera)
                            .sensoryFeedback(.impact(weight: .light), trigger: cameraFlipTick)
                            .accessibilityLabel("Switch camera")
                            .accessibilityValue(focus.cameraFacing == .front ? String(localized: "Front camera") : String(localized: "Back camera"))
                            .accessibilityIdentifier("switchCamera")
                    }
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
        } else if !focus.aiStatus.isEmpty && focus.aiStatus != status {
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
        VStack(spacing: Space.sm) {
            if paused {
                if focus.isPaused {
                    Button { focus.takeBreak() } label: {
                        Label(String(localized: "Break \(DurationCopy.minutes(focus.active?.breakMinutes ?? 5))"),
                              systemImage: "cup.and.saucer.fill")
                            .font(.headline).padding(.horizontal, Space.lg)
                            .frame(minHeight: 46).glass(interactive: true)
                    }.buttonStyle(.plain).accessibilityLabel("Take a break").accessibilityIdentifier("startBreak")
                        .accessibilityValue(DurationCopy.minutes(focus.active?.breakMinutes ?? 5))
                }
                Text(focus.isResting ? String(localized: "Breaks don’t count toward study time.") :
                        String(localized: "Time saved. The timer stops until you resume."))
                    .font(.footnote.weight(.medium)).multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            GlassEffectContainer {
                HStack(spacing: Space.sm) {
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
    var dial = false

    var body: some View {
        let resting = focus.isResting
        let seconds = resting ? Double(focus.restRemaining) : focus.elapsed
        let minutes = resting ? focus.active?.breakMinutes ?? 5 : focus.active?.targetMinutes ?? 25
        let fraction = seconds / (Double(max(1, minutes)) * 60)
        let reached = !resting && focus.targetReached
        let timer = Text(timeLabel(seconds)).font(.display(size)).tracking(-2).monospacedDigit()
            .contentTransition(reduceMotion ? .identity : .numericText(countsDown: resting))
            .animation(reduceMotion ? nil : .snappy(duration: 0.25), value: Int(seconds))
            .lineLimit(1).minimumScaleFactor(0.2)
            .shadow(color: .black.opacity(0.28), radius: 14, y: 4)
            .accessibilityIdentifier("focusTimer")
        let goal = Group {
            if reached {
                Label("Reached \(DurationCopy.minutes(minutes)) goal", systemImage: "checkmark")
                    .foregroundStyle(Palette.yellow).accessibilityIdentifier("focusTargetReached")
            } else {
                Text(resting ? String(localized: "Break \(DurationCopy.minutes(minutes))") : DurationCopy.minutes(minutes))
            }
        }.font(.subheadline.bold()).monospacedDigit()
        Group {
            if dial {
                GeometryReader { proxy in
                    let side = min(proxy.size.width, proxy.size.height, 510)
                    ZStack {
                        DialMarks(progress: resting ? 1 - fraction : fraction)
                        VStack(spacing: 0) {
                            timer
                            goal.multilineTextAlignment(.center)
                        }.frame(width: side * 0.76)
                    }
                    .frame(width: side, height: side)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            } else {
                VStack(alignment: .leading, spacing: Space.xs) {
                    timer
                    HStack(spacing: Space.sm) {
                        FocusMeter(progress: resting ? 1 - fraction : fraction)
                        goal
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .sensoryFeedback(.success, trigger: focus.targetReached) { _, now in now }
        .onChange(of: focus.targetReached) { _, now in
            if now { AccessibilityNotification.Announcement(String(localized: "Goal reached. Still recording.")).post() }
        }
    }
}
