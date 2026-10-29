import SwiftUI
import SwiftData

struct TodayView: View {
    @Environment(FocusCoordinator.self) private var focus
    @Environment(SocialService.self) private var social
    @Query(sort: \FocusSession.startedAt, order: .reverse) private var sessions: [FocusSession]
    @AppStorage("preferredFocusMinutes") private var minutes = 25
    @Environment(\.dynamicTypeSize) private var typeSize
    @Binding var selectedTab: Int
    let scheduleService: ScheduleService
    @State private var showSettings = false
    @State private var showSchedules = false
    @Environment(AIModelInstaller.self) private var installer
    @AppStorage("preferredBreakMinutes") private var breakMinutes = 5
    @AppStorage("preferredCameraEnabled") private var cameraEnabled = true
    @AppStorage("focusReminderMode") private var reminderMode = FocusReminderMode.frequent
    @State private var starting = false
    @State private var showAIInstall = false
    @State private var startAfterInstall = false
    private var todaySessions: [FocusSession] { sessions.filter { Calendar.current.isDateInToday($0.startedAt) && $0.endedAt != nil } }
    private var clips: [FocusSession] { todaySessions.filter { $0.videoURL != nil } }
    private var today: Double { todaySessions.reduce(0) { $0 + $1.activeSeconds } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                HStack {
                    Text("今日").font(.system(.largeTitle, design: .rounded, weight: .black))
                    Spacer()
                    Text(Date.now, format: .dateTime.month().day().weekday(.abbreviated)).font(.subheadline).foregroundStyle(Palette.secondary)
                }
                if !clips.isEmpty {
                    NavigationLink { ClipDetailView(sessions: todaySessions, isDay: true) } label: {
                        ZStack(alignment: .bottomLeading) {
                            ClipThumbnail(url: clips.first?.thumbnailURL).frame(height: typeSize.isAccessibilitySize ? 220 : 340)
                            Image(systemName: "play.fill").font(.title.bold()).foregroundStyle(.white)
                                .padding(22).background(.black.opacity(0.4), in: Circle())
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                            VStack(alignment: .leading, spacing: 5) {
                                Text(clipDuration(today)).font(.system(.title, design: .rounded, weight: .black))
                                Text("\(clips.count)本").font(.caption.bold())
                            }.foregroundStyle(.black).padding(16).background(Palette.yellow, in: .rect(cornerRadius: 20))
                                .rotationEffect(.degrees(-3)).padding(18)
                        }.clipShape(.rect(cornerRadius: 32))
                    }.buttonStyle(.plain).accessibilityLabel("今日の動画、\(clipDuration(today))").accessibilityIdentifier("dailyClip")
                } else {
                    VStack(spacing: 14) {
                        Image(systemName: "video.badge.plus").font(.system(size: 46, weight: .light)).foregroundStyle(Palette.interactive)
                        Text("動画なし").font(.subheadline).foregroundStyle(Palette.secondary)
                    }.frame(maxWidth: .infinity).frame(height: 180).background(Palette.surface, in: .rect(cornerRadius: 30))
                }
                if !todaySessions.isEmpty {
                    ScrollView(.horizontal) {
                        HStack(spacing: 12) {
                            ForEach(todaySessions) { session in
                                NavigationLink {
                                    if session.videoURL != nil || session.clipState != nil { ClipDetailView(sessions: [session]) }
                                    else { SessionDetailView(session: session) }
                                } label: {
                                    VStack(alignment: .leading, spacing: 8) {
                                        if session.videoURL != nil { ClipThumbnail(url: session.thumbnailURL).frame(width: 146, height: 94).clipShape(.rect(cornerRadius: 16)) }
                                        Text(session.clipSubject == .unknown ? "記録" : session.clipSubject.label).font(.subheadline.bold())
                                        Text(session.durationLabel).font(.title3.bold())
                                    }.padding(12).frame(width: 170, alignment: .leading)
                                        .background(Palette.subject(session.clipSubject), in: .rect(cornerRadius: 24)).foregroundStyle(.black)
                                }.buttonStyle(.plain).accessibilityLabel("\(session.title)、\(session.durationLabel)")
                            }
                        }
                    }.scrollIndicators(.hidden)
                }
                HStack {
                    Button { selectedTab = 1 } label: { Label("すべての記録", systemImage: "square.stack").font(.subheadline.bold()) }
                    Spacer()
                    Button { selectedTab = 2 } label: { Label("友だち", systemImage: "person.2").font(.subheadline.bold()) }
                }.buttonStyle(.plain).padding(.vertical, 6)
            }.padding(22).readableContent(maxWidth: 640)
        }
        .background(Palette.background).navigationTitle("FoLog").navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            GlassControls { VStack(spacing: 12) {
                FocusDurationPicker(minutes: $minutes)
                Button {
                    if installer.readyForFocus { startSession() } else { showAIInstall = true }
                } label: {
                    Label(typeSize.isAccessibilitySize ? "撮る" : "撮る · \(minutes)分", systemImage: "video.fill")
                        .font(.system(.title3, design: .rounded, weight: .black)).lineLimit(1)
                        .frame(maxWidth: .infinity).padding(.vertical, 20).foregroundStyle(.black)
                }.buttonStyle(ClipStartButton()).disabled(starting).accessibilityLabel("撮る · \(minutes)分").accessibilityIdentifier("startFocus")
            } }.padding(.horizontal, 22).padding(.top, 10).padding(.bottom, 12).readableContent()
        }
        .toolbar {
            ToolbarItem(placement: .principal) {
                Text("FoLog").font(.system(.title2, design: .rounded, weight: .black)).tracking(-1).foregroundStyle(Palette.interactive)
            }
            ToolbarItemGroup(placement: .primaryAction) {
                Button("予定", systemImage: "calendar") { showSchedules = true }
                Button("設定", systemImage: "person.crop.circle") { showSettings = true }
            }
        }
        .sheet(isPresented: $showAIInstall, onDismiss: {
            if startAfterInstall {
                startAfterInstall = false
                if installer.readyForFocus { startSession() }
            }
        }) {
            AIInstallRequiredView { startAfterInstall = true; showAIInstall = false }
        }
        .sheet(isPresented: $showSettings) { SettingsView().fologSheet() }
        .sheet(isPresented: $showSchedules) { SchedulesView(service: scheduleService) }
    }
    private func startSession() {
        guard !starting else { return }
        starting = true
        Task {
            if !AIModelInstaller.allowsTestSession { await focus.reminders.prepare(mode: reminderMode) }
            await focus.start(minutes: minutes, rest: breakMinutes, subject: .unknown,
                              cameraEnabled: cameraEnabled, reminderMode: reminderMode)
            starting = false
        }
    }

}

struct ClipStartButton: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.modifier(HomeGlassSurface(prominent: true))
            .scaleEffect(!reduceMotion && configuration.isPressed ? 0.96 : 1)
            .animation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.62), value: configuration.isPressed)
    }
}
// Schedules and Siri still allow a one-time duration/subject adjustment.
struct SessionSetupView: View {
    @Environment(FocusCoordinator.self) private var focus
    @Environment(AIModelInstaller.self) private var installer
    @Environment(\.dismiss) private var dismiss
    var scheduledMinutes: Int = 25
    var scheduledSubject: Subject = .unknown
    @State private var minutes = 25
    @AppStorage("preferredBreakMinutes") private var breakMinutes = 5
    @AppStorage("preferredCameraEnabled") private var cameraEnabled = true
    @State private var subject = Subject.unknown
    @State private var starting = false
    @State private var showAIInstall = false
    @State private var startAfterInstall = false
    @AppStorage("focusReminderMode") private var reminderMode = FocusReminderMode.frequent
    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 20) {
                Text("撮影の設定").font(.title.bold())
                StepContent {
                    Card {
                        MinuteSlider(title: "集中する時間", minutes: $minutes, identifier: "focusMinutesSlider")
                        Picker("教科・作業", selection: $subject) {
                            ForEach(Subject.allCases, id: \.self) { Text($0.label).tag($0) }
                        }.tint(Palette.ink)
                    }
                }
            }.padding(24).readableContent().background(Palette.background)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                Button(starting ? "準備しています…" : "開始") {
                    if installer.readyForFocus { begin() } else { showAIInstall = true }
                }.buttonStyle(PrimaryButton()).disabled(starting)
                    .padding(.horizontal, 24).padding(.vertical, 12).readableContent().background(Palette.background)
            }
            .toolbar { ToolbarItem(placement: .topBarTrailing) { SheetCloseButton() } }
        }.tint(Palette.interactive).onAppear { minutes = scheduledMinutes; subject = scheduledSubject }.fologSheet()
        .sheet(isPresented: $showAIInstall, onDismiss: {
            if startAfterInstall { startAfterInstall = false; if installer.readyForFocus { begin() } }
        }) { AIInstallRequiredView { startAfterInstall = true; showAIInstall = false } }
    }
    private func begin() {
        guard !starting else { return }
        starting = true
        Task {
            if !AIModelInstaller.allowsTestSession { await focus.reminders.prepare(mode: reminderMode) }
            focus.showSetup = false; dismiss()
            await focus.start(minutes: minutes, rest: breakMinutes, subject: subject, cameraEnabled: cameraEnabled,
                              reminderMode: reminderMode)
        }
    }
}

struct FocusRoomView: View {
    @Environment(FocusCoordinator.self) private var focus
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var showCamera = true
    @State private var confirmFinish = false
    @ScaledMetric(relativeTo: .largeTitle) private var timerSize: CGFloat = 76
    private var status: String { focus.isResting ? "休憩中" : focus.isPaused ? "一時停止" : "記録中" }
    var body: some View {
        NavigationStack {
            GeometryReader { geometry in
            ScrollView {
                AdaptiveColumns(width: geometry.size.width, spacing: 24) {
                    VStack(spacing: 12) {
                    ZStack(alignment: .bottomLeading) {
                        if focus.cameraReady && showCamera {
                            CameraPreview(session: focus.camera.session)
                        } else {
                            Palette.surface
                            Image(systemName: focus.isResting ? "cup.and.saucer" : "timer")
                                .font(.system(size: 48, weight: .light)).foregroundStyle(Palette.interactive)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                        HStack {
                            Circle().fill(focus.cameraReady ? Color.red : Palette.interactive).frame(width: 7, height: 7)
                            Text(status).font(.caption.bold())
                        }.padding(.horizontal, 14).padding(.vertical, 10).background(.regularMaterial, in: Capsule()).padding(18)
                    }.frame(height: typeSize.isAccessibilitySize ? 180 : max(140, min(290, geometry.size.height - 48))).clipShape(.rect(cornerRadius: 30))
                    if focus.active?.clipState == "unavailable" {
                        Text("カメラを使えません。時間は記録しています。").font(.footnote).foregroundStyle(Palette.secondary)
                    }
                    if focus.active?.clipState == "failed" {
                        Text("動画を保存できません。時間は記録しています。").font(.footnote).foregroundStyle(Palette.secondary)
                    }
                    }.frame(maxWidth: .infinity)
                    VStack(spacing: 24) {
                    if focus.awaySince != nil { FocusReturnCard() }
                    VStack(spacing: 8) {
                        Text(timeLabel(focus.isResting ? Double(focus.restRemaining) : focus.elapsed))
                            .font(.system(size: timerSize, weight: .black, design: .rounded)).monospacedDigit()
                            .minimumScaleFactor(0.4).lineLimit(1).accessibilityIdentifier("focusTimer")
                        Text("\(focus.active?.targetMinutes ?? 25)分").font(.subheadline).foregroundStyle(Palette.secondary)
                    }
                    Button {
                        if focus.isPaused || focus.isResting { Task { await focus.resume() } } else { focus.pause() }
                    } label: {
                        Label(focus.isPaused || focus.isResting ? "再開する" : "一時停止", systemImage: focus.isPaused || focus.isResting ? "play.fill" : "pause.fill")
                    }.buttonStyle(PrimaryButton()).accessibilityIdentifier("focusPauseResume")
                    HStack(spacing: 12) {
                        Button { focus.takeBreak() } label: { Label("休憩", systemImage: "cup.and.saucer") }
                            .buttonStyle(SecondaryButton()).disabled(focus.isResting).accessibilityLabel("休憩を始める")
                        Button { confirmFinish = true } label: { Label("終了", systemImage: "stop.fill") }
                            .buttonStyle(SecondaryButton()).accessibilityIdentifier("finishFocus")
                    }
                    if let notice = focus.reminders.notice ?? focus.liveActivity.notice {
                        Text(notice).font(.footnote).foregroundStyle(Palette.secondary)
                    }
                    }.frame(maxWidth: .infinity)
                }.padding(24).readableContent(maxWidth: 1080)
            }
            }
            .background(Palette.background).navigationTitle(focus.active?.clipSubject == .unknown ? "記録" : focus.active?.clipSubject.label ?? "記録")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("プレビュー", systemImage: showCamera ? "eye" : "eye.slash") { showCamera.toggle() }
                }
            }
        }
        .confirmationDialog("記録を終える？", isPresented: $confirmFinish, titleVisibility: .visible) {
            Button("記録して終える") { focus.finish() }
        }
    }
}
