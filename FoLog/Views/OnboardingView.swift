import SwiftUI

enum OnboardingStep: Int, CaseIterable {
    case intro, focus, name, model, support, goal, ready

    var setupIndex: Int? {
        switch self {
        case .name: 0
        case .model: 1
        case .support: 2
        case .goal, .ready: 3
        case .intro, .focus: nil
        }
    }

    #if DEBUG
    // Design review can open one step directly: `--ui-test --onboarding-step goal`.
    static var requested: OnboardingStep? {
        let arguments = ProcessInfo.processInfo.arguments
        guard let flag = arguments.firstIndex(of: "--onboarding-step"), arguments.indices.contains(flag + 1) else { return nil }
        return ["focus": .focus, "name": .name, "model": .model, "support": .support, "goal": .goal, "ready": .ready][arguments[flag + 1]]
    }
    #endif
}

// First launch in one take on the stage: intro slides, a first focus try, four small setup choices, then out through the shutter.
// The yellow button never moves; only what it says changes.
struct OnboardingView: View {
    var includesSetup = false
    var shutter: Namespace.ID? = nil
    var prepareHome: () -> Void = {}
    let done: () -> Void
    @Environment(FocusCoordinator.self) private var focus
    @Environment(AIModelInstaller.self) private var installer
    @Environment(SocialService.self) private var social
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.dynamicTypeSize) private var typeSize
    @AppStorage("preferredFocusMinutes") private var focusMinutes = 25
    @AppStorage("preferredBreakMinutes") private var breakMinutes = 5
    @AppStorage("preferredCameraEnabled") private var cameraEnabled = true
    @AppStorage("dailyGoal") private var dailyGoal = 60
    @AppStorage("weeklyGoal") private var weeklyGoal = 300
    @State private var step = OnboardingStep.intro
    @State private var direction = StageDirection()
    @State private var draft = LocalProfile()
    @State private var saved = LocalProfile()
    @State private var goal = 60
    @State private var saving = false
    @State private var startingFocus = false
    @State private var focusSessionStarted = false
    @State private var completedFirstFocus = false
    @State private var typing = false
    @State private var loadingPhoto = false
    @State private var paused = false
    @State private var launching = false
    @State private var arrived = false
    @State private var stageSize = CGSize.zero
    @Namespace private var corner

    private var isWideLandscape: Bool {
        verticalSizeClass == .compact || (stageSize.width >= 860 && stageSize.width > stageSize.height && !typeSize.isAccessibilitySize)
    }
    private var width: CGFloat { isWideLandscape ? 1040 : 640 }
    // A step with nothing entered yet offers to leave it for later instead.
    private var skipping: Bool {
        switch step {
        case .name: !draft.sanitized.canSave(comparedTo: saved)
        case .model: !installer.installed && !installer.downloading
        default: false
        }
    }
    private var dockTitle: String {
        switch step {
        case .intro: includesSetup ? String(localized: "Next") : String(localized: "Close")
        case .focus: cameraEnabled ? String(localized: "Record") : String(localized: "Start")
        case .ready: String(localized: "Get Started")
        default: skipping ? String(localized: "Later") : String(localized: "Next")
        }
    }
    private var dockIdentifier: String {
        switch step {
        case .intro: "finishOnboarding"
        case .focus: "onboardingFocusStart"
        case .ready: "onboardingStart"
        default: skipping ? "onboardingSkip" : "onboardingNext"
        }
    }

    var body: some View {
        ZStack {
            Group {
                switch step {
                case .intro: OnboardingIntro(paused: paused)
                case .focus: OnboardingFocusStep(minutes: $focusMinutes, cameraEnabled: $cameraEnabled)
                case .name: OnboardingNameStep(profile: $draft, typing: $typing, loadingPhoto: $loadingPhoto, saving: saving)
                case .model: OnboardingModelStep()
                case .support: OnboardingSupportStep()
                case .goal: OnboardingGoalStep(minutes: $goal)
                case .ready: OnboardingReadyStep(profile: saved, goal: goal)
                }
            }
            .id(step)
            .transition(StageShift(direction: direction, reduceMotion: reduceMotion))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onGeometryChange(for: CGSize.self) { $0.size } action: { stageSize = $0 }
        .safeAreaInset(edge: .top, spacing: 0) { topBar }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !typing {
                dock.transition(.identity)
            }
        }
        .background {
            // Starts as the launch colour, then the light comes up.
            ZStack {
                Palette.cobalt
                StageField(animated: !paused).opacity(arrived ? 1 : 0)
            }
            .ignoresSafeArea()
            .animation(.easeOut(duration: 0.7), value: arrived)
        }
        .overlay(alignment: .bottom) { flood }
        .fontDesign(.rounded)
        .foregroundStyle(.white)
        .tint(Palette.yellow)
        // Dark only inside this screen: a preferred scheme would leak into the sheet that opened it.
        .environment(\.colorScheme, .dark)
        .statusBarHidden()
        .onAppear {
            guard !arrived else { return }
            saved = .load(userID: social.userID)
            draft = saved
            goal = dailyGoal
            #if DEBUG
            if includesSetup, let requested = OnboardingStep.requested { step = requested }
            #endif
            arrived = true
        }
        .onChange(of: step, initial: true) { _, step in
            if step == .ready { prepareHome() }
        }
        .onChange(of: focus.active != nil) { _, active in
            if active && step == .focus {
                focusSessionStarted = true
            }
        }
        .onChange(of: focus.active == nil && focus.completed == nil) { _, finished in
            if finished && focusSessionStarted && step == .focus {
                focusSessionStarted = false
                completedFirstFocus = true
                go(.name)
            }
        }
        .socialAlert("Couldn't save", when: step == .name)
    }

    // MARK: Bars

    // The brand gives way to the way back; the round glass slides across to become it.
    private var topBar: some View {
        GlassEffectContainer {
            HStack(spacing: Space.md) {
                if step == .intro {
                    HStack(spacing: 10) {
                        Image("BrandIcon").resizable().frame(width: 36, height: 36)
                            .clipShape(.rect(cornerRadius: 10))
                            .accessibilityHidden(true)
                        Text("FoLog").font(.system(.title2, design: .rounded, weight: .black)).tracking(-0.8)
                            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                    }.transition(.opacity)
                    Spacer(minLength: 0)
                    Button { paused.toggle() } label: {
                        Image(systemName: paused ? "play.fill" : "pause.fill").font(.footnote.bold())
                            .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
                            .frame(width: 44, height: 44)
                            .glass(interactive: true, in: Circle()).glassEffectID("corner", in: corner)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(paused ? String(localized: "Play animation") : String(localized: "Pause animation"))
                    .accessibilityIdentifier("welcomeMotion")
                } else {
                    Button { go(OnboardingStep(rawValue: step.rawValue - 1) ?? .intro) } label: {
                        Image(systemName: "chevron.left").font(.body.bold())
                            .frame(width: 44, height: 44)
                            .glass(interactive: true, in: Circle()).glassEffectID("corner", in: corner)
                    }
                    .buttonStyle(.plain).disabled(saving || startingFocus || launching)
                    .accessibilityLabel("Back").accessibilityIdentifier("onboardingBack")
                    if let index = step.setupIndex {
                        StepBars(count: 4, index: index, fill: Palette.yellow, track: .white.opacity(0.26))
                            .transition(.opacity)
                    } else if step == .focus {
                        Spacer(minLength: 0)
                        Button(completedFirstFocus ? String(localized: "Next") : String(localized: "Later")) { go(.name) }
                            .buttonStyle(.glass)
                            .disabled(startingFocus)
                            .accessibilityIdentifier("onboardingFocusSkip")
                            .transition(.opacity)
                    }
                    if installer.downloading && (step == .name || step == .support || step == .goal) {
                        ModelProgressChip().transition(.scale(scale: 0.6).combined(with: .opacity))
                    }
                }
            }
        }
        .frame(minHeight: 44)
        .padding(.horizontal, Space.xl).padding(.top, Space.xs).padding(.bottom, Space.sm)
        .readableContent(maxWidth: width)
        // The round buttons keep their size; their symbols stop growing before they outgrow them.
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .opacity(arrived ? 1 : 0)
        .animation(.easeOut(duration: 0.4), value: arrived)
        .animation(reduceMotion ? nil : .smooth(duration: 0.4), value: installer.downloading)
    }

    private var dock: some View {
        GlassEffectContainer {
            Button(action: advance) {
                HStack(spacing: Space.xs) {
                    if saving || startingFocus {
                        ProgressView().tint(Palette.onYellow)
                    } else if step == .focus {
                        Image(systemName: cameraEnabled ? "video.fill" : "timer")
                            .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
                    }
                    Text(dockTitle).contentTransition(.numericText())
                    if step == .intro && includesSetup {
                        Image(systemName: "arrow.right").font(.body.bold()).transition(.opacity)
                    }
                }
            }
            .buttonStyle(OnboardingDockButton(prominent: !skipping))
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            .modifier(OnboardingShutterSource(active: step == .focus, shutter: shutter))
            .disabled(saving || startingFocus || launching || (step == .name && loadingPhoto))
            .accessibilityLabel(step == .focus ? String(localized: "\(dockTitle) · \(DurationCopy.minutes(focusMinutes))") : dockTitle)
            .accessibilityIdentifier(dockIdentifier)
        }
        .animation(reduceMotion ? nil : .snappy(duration: 0.3), value: dockTitle)
        .padding(.horizontal, Space.xl).padding(.top, Space.xs).padding(.bottom, Space.sm)
        .readableContent(maxWidth: isWideLandscape ? 520 : 640)
        .offset(y: arrived || reduceMotion ? 0 : 110)
        .opacity(arrived ? 1 : 0)
        .animation(reduceMotion ? .easeOut(duration: 0.2) : .spring(response: 0.6, dampingFraction: 0.8).delay(0.2), value: arrived)
    }

    // The shutter fires: yellow opens from the button until it is the whole screen.
    private var flood: some View {
        ZStack {
            if launching {
                Circle().fill(Palette.yellow)
                    .frame(width: 60, height: 60)
                    .scaleEffect(56)
                    .transition(.scale(scale: 0.02))
            }
        }
        .frame(width: 60, height: 60)
        .padding(.bottom, Space.sm)
        .allowsHitTesting(false).accessibilityHidden(true)
    }

    // MARK: Moving on

    private func go(_ next: OnboardingStep) {
        direction.forward = next.rawValue > step.rawValue
        withAnimation(reduceMotion ? .easeOut(duration: 0.2) : .smooth(duration: 0.5)) { step = next }
    }

    private func advance() {
        switch step {
        case .intro:
            if includesSetup { go(.focus) } else { done() }
        case .focus:
            startFirstFocus()
        case .name:
            saveName()
        case .model:
            go(.support)
        case .support:
            go(.goal)
        case .goal:
            // Untouched, the goals stay as they were. A new daily goal keeps the same five-day week.
            if goal != dailyGoal {
                dailyGoal = goal
                weeklyGoal = min(GoalPeriod.weekly.bounds.upperBound, max(GoalPeriod.weekly.bounds.lowerBound, goal * 5))
            }
            go(.ready)
        case .ready:
            launch()
        }
    }

    private func startFirstFocus() {
        guard !startingFocus else { return }
        startingFocus = true
        let selectedMinutes = focusMinutes
        let recordVideo = cameraEnabled
        Task {
            // Before Focus Support is configured, avoid prompting for screen sharing or reminders.
            await focus.start(minutes: selectedMinutes, rest: breakMinutes, subject: .unknown,
                              cameraEnabled: recordVideo, reminderMode: .off, support: .off)
            startingFocus = false
        }
    }

    private func saveName() {
        let entered = draft.sanitized
        guard entered.canSave(comparedTo: saved), entered != saved else { go(.model); return }
        saving = true
        Task {
            let stored = await social.saveProfile(entered)
            saving = false
            if stored {
                saved = .load(userID: social.userID)
                draft = saved
                go(.model)
            }
        }
    }

    private func launch() {
        guard !launching else { return }
        guard !reduceMotion else { done(); return }
        withAnimation(.easeIn(duration: 0.3)) { launching = true } completion: { done() }
    }
}

// MARK: - Shared parts

// Shared by every step, so the one leaving also follows the newest direction of travel.
final class StageDirection {
    var forward = true
}

// Steps trade places along the direction of travel. With Reduce Motion they cross-fade.
struct StageShift: Transition {
    let direction: StageDirection
    let reduceMotion: Bool

    func body(content: Content, phase: TransitionPhase) -> some View {
        let travel: CGFloat = reduceMotion ? 0 : (direction.forward ? 56 : -56)
        content
            .opacity(phase.isIdentity ? 1 : 0)
            .scaleEffect(phase.isIdentity || reduceMotion ? 1 : 0.96)
            .offset(x: phase == .willAppear ? travel : phase == .didDisappear ? -travel : 0)
    }
}

// The one button at the bottom. Yellow when it moves things forward, clear glass when it puts them off.
struct OnboardingDockButton: ButtonStyle {
    var prominent = true
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(.title3, design: .rounded, weight: .black))
            .foregroundStyle(prominent ? Palette.onYellow : .white)
            .frame(maxWidth: .infinity, minHeight: 60)
            .padding(.horizontal, 20)
            .contentShape(.capsule)
            .glass(tint: prominent ? Palette.yellow : nil, interactive: true)
            .opacity(enabled ? 1 : 0.5)
            .sensoryFeedback(.impact(weight: prominent ? .medium : .light, intensity: 0.8), trigger: configuration.isPressed) { _, pressed in pressed }
    }
}

// Parts of a step arrive one after another instead of all at once.
private struct Rise: ViewModifier {
    let shown: Bool
    let order: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .offset(y: shown || reduceMotion ? 0 : 22)
            .animation(reduceMotion ? .easeOut(duration: 0.2) : .spring(response: 0.6, dampingFraction: 0.82).delay(0.08 + Double(order) * 0.09), value: shown)
    }
}

extension View {
    func rise(_ shown: Bool, _ order: Int = 0) -> some View { modifier(Rise(shown: shown, order: order)) }
}

// The four corners of a viewfinder.
struct ViewfinderCorners: Shape {
    var length: CGFloat = 24
    var radius: CGFloat = 10

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let corners: [(CGPoint, CGFloat, CGFloat)] = [
            (CGPoint(x: rect.minX, y: rect.minY), 1, 1), (CGPoint(x: rect.maxX, y: rect.minY), -1, 1),
            (CGPoint(x: rect.maxX, y: rect.maxY), -1, -1), (CGPoint(x: rect.minX, y: rect.maxY), 1, -1)
        ]
        for (corner, x, y) in corners {
            path.move(to: CGPoint(x: corner.x, y: corner.y + y * length))
            path.addArc(tangent1End: corner, tangent2End: CGPoint(x: corner.x + x * length, y: corner.y), radius: radius)
            path.addLine(to: CGPoint(x: corner.x + x * length, y: corner.y))
        }
        return path
    }
}

// A download that was started on the AI step keeps showing while the next steps are filled in.
private struct ModelProgressChip: View {
    @Environment(AIModelInstaller.self) private var installer

    var body: some View {
        let percent = installer.progressPercent
        HStack(spacing: 6) {
            Circle().trim(from: 0, to: min(1, max(0.04, installer.clampedProgress)))
                .stroke(Palette.yellow, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .background { Circle().stroke(.white.opacity(0.26), lineWidth: 3) }
                .frame(width: 16, height: 16)
            Text("AI \(percent)%").font(.footnote.bold()).monospacedDigit()
                .contentTransition(.numericText(value: Double(percent)))
        }
        .padding(.horizontal, Space.sm).frame(minHeight: 44)
        .glass()
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .animation(.snappy(duration: 0.3), value: percent)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Downloading AI").accessibilityValue("\(percent) percent")
    }
}

private struct OnboardingShutterSource: ViewModifier {
    let active: Bool
    let shutter: Namespace.ID?

    func body(content: Content) -> some View {
        if active, let shutter {
            content.matchedTransitionSource(id: "shutter", in: shutter)
        } else {
            content
        }
    }
}

#Preview {
    OnboardingView(includesSetup: true) {}
        .environment(FocusCoordinator()).environment(AIModelInstaller()).environment(SocialService())
}
