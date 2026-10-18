import SwiftUI
import SwiftData

struct TodayView: View {
    @Environment(FocusCoordinator.self) private var focus
    @Environment(SocialService.self) private var social
    @Query(sort: \FocusSession.startedAt, order: .reverse) private var sessions: [FocusSession]
    @AppStorage("dailyGoal") private var dailyGoal = 60
    @AppStorage("preferredFocusMinutes") private var minutes = 25
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Binding var selectedTab: Int
    let scheduleService: ScheduleService
    @State private var showSettings = false
    @State private var showSchedules = false
    @Namespace private var durationSelection
    @ScaledMetric(relativeTo: .largeTitle) private var titleSize: CGFloat = 34
    private var todaySessions: [FocusSession] { sessions.filter { Calendar.current.isDateInToday($0.startedAt) && $0.endedAt != nil } }
    private var today: Double { todaySessions.reduce(0) { $0 + $1.activeSeconds } }
    private var focusingCount: Int { social.friends.filter { $0.currentActivity != nil && $0.currentActivity != .resting }.count }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 32) {
                GlassControls {
                    HStack {
                        Text("FoLog").font(.system(.largeTitle, design: .rounded, weight: .black)).tracking(-1.5).foregroundStyle(Palette.coral)
                        Spacer(minLength: 12)
                        Button { showSchedules = true } label: {
                            Image(systemName: "calendar").font(.system(size: 21)).frame(width: 48, height: 48).controlSurface()
                        }.accessibilityLabel("予定")
                        Button { showSettings = true } label: {
                            Image(systemName: "person.crop.circle").font(.system(size: 23)).frame(width: 48, height: 48).controlSurface()
                        }.accessibilityLabel("設定")
                    }
                }
                VStack(alignment: .leading, spacing: 20) {
                    HStack(alignment: .top, spacing: 16) {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("集中").font(.subheadline).foregroundStyle(Palette.secondary)
                            Text("\(minutes)分").font(.system(size: titleSize, weight: .bold, design: .rounded)).tracking(-1).fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 0)
                        if !typeSize.isAccessibilitySize { FocusEmblem().frame(width: 58, height: 64).rotationEffect(.degrees(10)).padding(.top, 8) }
                    }
                    GlassControls {
                        Group {
                            if typeSize.isAccessibilitySize { VStack(spacing: 8) { durationChoices } }
                            else { HStack(spacing: 8) { durationChoices } }
                        }
                    }
                    Button { focus.setupMinutes = minutes; focus.setupSubject = .unknown; focus.showSetup = true } label: {
                        Label("集中する", systemImage: "play.fill")
                    }.buttonStyle(PrimaryButton()).accessibilityIdentifier("startFocus")
                }.padding(24).background(Palette.surface, in: RoundedRectangle(cornerRadius: 32))
                Button { selectedTab = 2 } label: {
                    HStack(spacing: 14) {
                        if social.friends.isEmpty {
                            Image(systemName: "person.2").font(.title2).frame(width: 48, height: 48).background(Palette.surface, in: Circle())
                        } else {
                            HStack(spacing: -12) { ForEach(social.friends.prefix(2)) { friend in ProfileAvatar(name: friend.display_name, style: friend.avatar, activity: friend.currentActivity).overlay(Circle().stroke(Palette.background, lineWidth: 3)) } }
                        }
                        VStack(alignment: .leading, spacing: 5) {
                            Text(focusingCount > 0 ? "\(focusingCount)人が集中中" : "友だち").font(.headline)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right").font(.body.weight(.medium))
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityLabel("友だちを見る")
                VStack(alignment: .leading, spacing: 16) {
                    HStack {
                        Text("今日のログ").font(.title2.bold())
                        Spacer()
                        Text(Date.now, format: .dateTime.month().day()).font(.subheadline).foregroundStyle(Palette.secondary)
                    }
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text("\(Int(today / 60))").font(.system(.largeTitle, design: .rounded, weight: .bold)).monospacedDigit()
                        Text("分").font(.headline)
                        Spacer()
                        Text(today >= Double(dailyGoal * 60) ? "目標達成" : "目標 \(dailyGoal)分").font(.subheadline).foregroundStyle(Palette.secondary)
                    }
                    if todaySessions.isEmpty {
                        Text("まだログはありません").font(.subheadline).foregroundStyle(Palette.secondary).lineSpacing(4).padding(.vertical, 12)
                    } else {
                        ForEach(todaySessions.prefix(2)) { session in
                            NavigationLink { SessionDetailView(session: session) } label: { SessionRow(session: session) }.buttonStyle(.plain)
                        }
                        Button { selectedTab = 1 } label: { HStack { Text("すべてのログ"); Spacer(); Image(systemName: "arrow.right") }.font(.subheadline.weight(.semibold)).padding(.vertical, 8) }.buttonStyle(.plain)
                    }
                }
            }.padding(.horizontal, 24).padding(.top, 12).padding(.bottom, 32)
        }.background(Palette.background).toolbar(.hidden, for: .navigationBar)
        .sheet(isPresented: $showSettings) { SettingsView().fologSheet() }
        .sheet(isPresented: $showSchedules) { SchedulesView(service: scheduleService) }
    }
    private var durationChoices: some View {
        ForEach([15, 25, 50], id: \.self) { value in
            Button {
                withAnimation(reduceMotion ? nil : .snappy(duration: 0.25)) { minutes = value }
            } label: {
                Text("\(value)分").font(.body.weight(.semibold)).frame(maxWidth: .infinity).padding(.vertical, 15)
                    .background {
                        if minutes == value { Capsule().fill(Palette.background).matchedGeometryEffect(id: "duration", in: durationSelection) }
                    }.controlSurface(minutes == value ? Palette.peach : .clear).foregroundStyle(minutes == value ? Palette.interactive : Palette.ink).contentShape(Capsule())
            }.buttonStyle(.plain).accessibilityAddTraits(minutes == value ? .isSelected : [])
        }
    }
}

struct SessionSetupView: View {
    @Environment(FocusCoordinator.self) private var focus
    @Environment(\.dismiss) private var dismiss
    var scheduledMinutes: Int = 25
    var scheduledSubject: Subject = .unknown
    @State private var minutes = 25
    @State private var breakMinutes = 5
    @State private var subject = Subject.unknown
    @State private var cameraEnabled = true
    @State private var starting = false
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("集中の設定").font(.largeTitle.bold()).tracking(-1)
                    }
                    Card {
                        Stepper("集中する時間：\(minutes)分", value: $minutes, in: 5...180, step: 5).font(.headline)
                        Divider().padding(.vertical, 4)
                        HStack {
                            Text("休憩"); Spacer()
                            Picker("休憩", selection: $breakMinutes) { ForEach([5, 10, 15], id: \.self) { Text("\($0)分").tag($0) } }.labelsHidden().tint(Palette.ink)
                        }
                        Divider().padding(.vertical, 4)
                        HStack {
                            Text("教科・作業"); Spacer()
                            Picker("教科・作業", selection: $subject) { ForEach(Subject.allCases, id: \.self) { Text($0.label).tag($0) } }.labelsHidden().tint(Palette.ink)
                        }
                    }
                    VStack(alignment: .leading, spacing: 12) {
                        if !AIModelChoice.current.installed {
                            NavigationLink { AIModelView() } label: { Label("画像AIを準備する", systemImage: "arrow.down.circle").font(.headline).frame(maxWidth: .infinity).padding(20).background(Palette.butter, in: RoundedRectangle(cornerRadius: 24)) }.buttonStyle(.plain)
                            Text("AIなしでもタイマーを使えます").font(.footnote).foregroundStyle(Palette.secondary)
                        }
                        Card { Toggle("カメラで記録", isOn: $cameraEnabled).font(.headline).tint(Palette.interactive) }
                        Text(cameraEnabled ? "机と手元を映してください" : "時間のみ記録")
                            .font(.subheadline).foregroundStyle(Palette.secondary).lineSpacing(4).padding(.horizontal, 8)
                    }
                    VStack(spacing: 14) {
                        Button(starting ? "準備しています…" : "開始") {
                            starting = true
                            Task { focus.showSetup = false; dismiss(); await focus.start(minutes: minutes, rest: breakMinutes, subject: subject, cameraEnabled: cameraEnabled) }
                        }.buttonStyle(PrimaryButton()).disabled(starting)
                        Label("アプリを離れると一時停止", systemImage: "iphone").font(.footnote).foregroundStyle(Palette.secondary)
                    }
                }.padding(24).padding(.top, 12)
            }.toolbar { ToolbarItem(placement: .topBarTrailing) { SheetCloseButton() } }
        }.tint(Palette.interactive).onAppear { minutes = scheduledMinutes; subject = scheduledSubject }.fologSheet()
    }
}

struct FocusRoomView: View {
    @Environment(FocusCoordinator.self) private var focus
    @Environment(SocialService.self) private var social
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var showCamera = false
    @State private var confirmFinish = false
    @ScaledMetric(relativeTo: .largeTitle) private var timerSize: CGFloat = 80
    private var progress: Double { min(max(focus.elapsed / Double(max(1, focus.active?.targetMinutes ?? 25) * 60), 0), 1) }
    private var status: String { focus.isResting ? "休憩中" : focus.isPaused ? "一時停止中" : "記録中" }
    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(spacing: 24) {
                    HStack {
                        Text(focus.active?.title == "集中の記録" ? "自分の時間" : (focus.active?.title ?? "自分の時間")).font(.title2.bold())
                        Spacer()
                        Button { showCamera.toggle() } label: { Image(systemName: "viewfinder").font(.system(size: 20)).frame(width: 48, height: 48).controlSurface() }.accessibilityLabel("机の映り方を確認").accessibilityValue(showCamera ? "表示中" : "非表示")
                    }
                    if showCamera {
                        VStack(spacing: 8) {
                            if focus.cameraReady {
                                CameraPreview(session: focus.camera.session).frame(height: 150).clipShape(RoundedRectangle(cornerRadius: 24))
                                Text("プレビュー").font(.caption)
                            } else { Label("カメラオフ", systemImage: "video.slash").font(.subheadline).frame(maxWidth: .infinity).padding(24).background(Palette.surface, in: RoundedRectangle(cornerRadius: 24)) }
                        }
                    }
                    if let activity = focus.sharedActivity {
                        HStack(spacing: 8) { Text(activity.emoji).font(.title); Text(activity.label).font(.subheadline.bold()) }
                            .padding(.horizontal, 18).padding(.vertical, 10).background(Palette.butter, in: Capsule())
                            .accessibilityElement(children: .combine)
                    }
                    if typeSize.isAccessibilitySize { timerContent.padding(.vertical, 24) }
                    else { timerRing(size: min(proxy.size.width * 0.73, 310)) }
                    liveFocus
                    VStack(spacing: 12) {
                        Button {
                            if focus.isPaused || focus.isResting { Task { await focus.resume() } }
                            else { focus.pause() }
                        } label: { Label(focus.isPaused || focus.isResting ? "再開する" : "一時停止", systemImage: focus.isPaused || focus.isResting ? "play.fill" : "pause.fill") }.buttonStyle(PrimaryButton())
                        if #available(iOS 26, *) { GlassEffectContainer(spacing: 16) { secondaryActions } }
                        else { secondaryActions }
                    }
                    VStack(spacing: 12) {
                        if social.friends.contains(where: { $0.currentActivity != nil }) {
                            HStack(spacing: 8) {
                                HStack(spacing: -4) { ForEach(social.friends.filter { $0.currentActivity != nil && $0.currentActivity != .resting }.prefix(3)) { friend in ProfileAvatar(name: friend.display_name, style: friend.avatar, activity: friend.currentActivity) } }
                                Spacer(); Text("友だちも集中中").font(.subheadline)
                            }
                        }
                        Text(focus.isResting ? "休憩中は集中時間に含めません" : focus.aiStatus).font(.caption).foregroundStyle(Palette.secondary).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                    }.padding(.top, 16).overlay(alignment: .top) { Rectangle().fill(Palette.line).frame(height: 1) }
                    Spacer(minLength: 0)
                }.padding(.horizontal, 28).padding(.vertical, 16).frame(minHeight: proxy.size.height)
            }.background(Palette.background.ignoresSafeArea())
        }.foregroundStyle(Palette.ink)
            .confirmationDialog("今回の記録を残して終えますか？", isPresented: $confirmFinish, titleVisibility: .visible) {
                Button("記録して終える") { focus.finish() }
            }
    }
    private var liveFocus: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: focus.isAnalyzing ? "sparkle" : "waveform.path").foregroundStyle(Palette.interactive)
                Text(focus.isAnalyzing ? "手元を確認中" : "集中のながれ").font(.subheadline.bold())
                Spacer(minLength: 0)
                if let percent = focus.active?.focusSummary.focusPercent {
                    Text("\(percent)%").font(.title3.bold()).monospacedDigit()
                }
            }
            if let session = focus.active { FocusTimeline(session: session).frame(height: 12) }
            Text(focus.cameraReady ? "AI判定中" : "時間のみ記録")
                .font(.caption).foregroundStyle(Palette.secondary)
            if let seconds = focus.lastInferenceSeconds {
                Text(String(format: "直近のAI処理 %.1f秒", seconds) + (seconds >= 10 ? " · 処理が終わり次第、次を確認" : ""))
                    .font(.caption2).foregroundStyle(Palette.secondary)
            }
        }.padding(20).background(Palette.surface, in: RoundedRectangle(cornerRadius: 24))
    }
    @ViewBuilder private var secondaryActions: some View {
        if typeSize.isAccessibilitySize { VStack(spacing: 12) { secondaryButtons } }
        else { HStack(spacing: 12) { secondaryButtons } }
    }
    @ViewBuilder private var secondaryButtons: some View {
        Button { focus.takeBreak() } label: { Label("休憩", systemImage: "cup.and.saucer.fill") }.buttonStyle(SecondaryButton()).disabled(focus.isResting).accessibilityLabel("休憩を始める")
        Button { confirmFinish = true } label: { Label("終了", systemImage: "stop.fill") }.buttonStyle(SecondaryButton()).accessibilityIdentifier("finishFocus")
    }
    private var timerContent: some View {
        VStack(spacing: 12) {
            Text(timeLabel(focus.isResting ? Double(focus.restRemaining) : focus.elapsed))
                .font(.system(size: timerSize, weight: .heavy, design: .rounded)).monospacedDigit().minimumScaleFactor(0.3).lineLimit(1).accessibilityIdentifier("focusTimer")
            Text(focus.isResting ? "休憩" : "目標 \(focus.active?.targetMinutes ?? 25)分").font(.subheadline)
            Text(status).font(.subheadline).foregroundStyle(Palette.secondary)
        }
    }
    private func timerRing(size: CGFloat) -> some View {
        ZStack {
            Circle().stroke(Palette.surface, lineWidth: 12)
            Circle().trim(from: 0, to: progress).stroke(Palette.coral, style: StrokeStyle(lineWidth: 12, lineCap: .round)).rotationEffect(.degrees(-90))
            Circle().fill(Palette.yellow).frame(width: 25, height: 25).overlay(Circle().stroke(Palette.background, lineWidth: 3)).offset(y: -size / 2)
            timerContent.padding(24)
            FocusEmblem().frame(width: 60, height: 60).rotationEffect(.degrees(12)).offset(x: size * 0.40, y: size * 0.34)
        }.frame(width: size, height: size).padding(.vertical, 12)
            .accessibilityElement(children: .contain).accessibilityValue("目標の\(Int(progress * 100))パーセント")
    }
}
