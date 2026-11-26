import SwiftUI

enum OnboardingStep: Int, CaseIterable {
    case intro, name, model, goal, ready

    #if DEBUG
    // Design review can open one step directly: `--ui-test --onboarding-step goal`.
    static var requested: OnboardingStep? {
        let arguments = ProcessInfo.processInfo.arguments
        guard let flag = arguments.firstIndex(of: "--onboarding-step"), arguments.indices.contains(flag + 1) else { return nil }
        return ["name": .name, "model": .model, "goal": .goal, "ready": .ready][arguments[flag + 1]]
    }
    #endif
}

// First launch in one take on the stage: what FoLog does, three small choices, then out through the shutter.
// The yellow button never moves; only what it says changes.
struct OnboardingView: View {
    var includesSetup = false
    let done: () -> Void
    @Environment(AIModelInstaller.self) private var installer
    @Environment(SocialService.self) private var social
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @AppStorage("dailyGoal") private var dailyGoal = 60
    @AppStorage("weeklyGoal") private var weeklyGoal = 300
    @State private var step = OnboardingStep.intro
    @State private var direction = StageDirection()
    @State private var draft = LocalProfile()
    @State private var saved = LocalProfile()
    @State private var goal = 60
    @State private var saving = false
    @State private var typing = false
    @State private var paused = false
    @State private var launching = false
    @State private var arrived = false
    @Namespace private var corner

    private var width: CGFloat { verticalSizeClass == .compact ? 1080 : 640 }
    // A step with nothing entered yet offers to leave it for later instead.
    private var skipping: Bool {
        switch step {
        case .name: LocalProfile.sanitized(name: draft.name, avatar: draft.avatar).name.isEmpty
        case .model: !installer.installed && !installer.downloading
        default: false
        }
    }
    private var dockTitle: String {
        switch step {
        case .intro: includesSetup ? "次へ" : "閉じる"
        case .ready: "はじめる"
        default: skipping ? "あとで" : "次へ"
        }
    }
    private var dockIdentifier: String {
        switch step {
        case .intro: "finishOnboarding"
        case .ready: "onboardingStart"
        default: skipping ? "onboardingSkip" : "onboardingNext"
        }
    }

    var body: some View {
        ZStack {
            Group {
                switch step {
                case .intro: OnboardingIntro(paused: paused)
                case .name: OnboardingNameStep(profile: $draft, typing: $typing)
                case .model: OnboardingModelStep()
                case .goal: OnboardingGoalStep(minutes: $goal)
                case .ready: OnboardingReadyStep(profile: saved, goal: goal)
                }
            }
            .id(step)
            .transition(StageShift(direction: direction, reduceMotion: reduceMotion))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .safeAreaInset(edge: .top, spacing: 0) { topBar }
        // The button keeps its place while the keyboard comes up over it; only its room is given back.
        // The keyboard is glass too, so the button steps out instead of showing through.
        .safeAreaInset(edge: .bottom, spacing: 0) { if !typing { dock.hidden() } }
        .overlay {
            VStack(spacing: 0) {
                Spacer(minLength: 0)
                dock.opacity(typing ? 0 : 1)
                    .animation(.easeOut(duration: typing ? 0.12 : 0.3).delay(typing ? 0 : 0.12), value: typing)
            }
            .ignoresSafeArea(.keyboard, edges: .bottom)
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
            saved = .load(userID: social.userID)
            draft = saved
            goal = dailyGoal
            #if DEBUG
            if includesSetup, let requested = OnboardingStep.requested { step = requested }
            #endif
            arrived = true
        }
        .alert("保存できませんでした", isPresented: Binding(get: { social.errorMessage != nil && step == .name }, set: { if !$0 { social.errorMessage = nil } })) {
            Button("OK") { social.errorMessage = nil }
        } message: { Text(social.errorMessage ?? "") }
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
                    .accessibilityLabel(paused ? "アニメーションを再生" : "アニメーションを停止")
                    .accessibilityIdentifier("welcomeMotion")
                } else {
                    Button { go(OnboardingStep(rawValue: step.rawValue - 1) ?? .intro) } label: {
                        Image(systemName: "chevron.left").font(.body.bold())
                            .frame(width: 44, height: 44)
                            .glass(interactive: true, in: Circle()).glassEffectID("corner", in: corner)
                    }
                    .buttonStyle(.plain).disabled(saving || launching)
                    .accessibilityLabel("戻る").accessibilityIdentifier("onboardingBack")
                    StepBars(count: 3, index: min(step.rawValue, 3) - 1, fill: Palette.yellow, track: .white.opacity(0.26))
                        .transition(.opacity)
                    if installer.downloading && (step == .name || step == .goal) {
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
                    if saving { ProgressView().tint(Palette.onYellow) }
                    Text(dockTitle).contentTransition(.numericText())
                    if step == .intro && includesSetup {
                        Image(systemName: "arrow.right").font(.body.bold()).transition(.opacity)
                    }
                }
            }
            .buttonStyle(OnboardingDockButton(prominent: !skipping))
            .disabled(saving || launching)
            .accessibilityIdentifier(dockIdentifier)
        }
        .animation(reduceMotion ? nil : .snappy(duration: 0.3), value: dockTitle)
        .padding(.horizontal, Space.xl).padding(.top, Space.xs).padding(.bottom, Space.sm)
        .readableContent(maxWidth: width)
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
                    .scaleEffect(40)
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
            if includesSetup { go(.name) } else { done() }
        case .name:
            saveName()
        case .model:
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

    private func saveName() {
        let entered = LocalProfile.sanitized(name: draft.name, avatar: draft.avatar)
        guard !entered.name.isEmpty, entered != saved else { go(.model); return }
        saving = true
        Task {
            let stored = await social.saveProfile(entered)
            saving = false
            if stored {
                saved = entered
                draft = entered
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
        let percent = Int((installer.progress * 100).rounded(.down))
        HStack(spacing: 6) {
            Circle().trim(from: 0, to: max(0.04, installer.progress))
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
        .accessibilityLabel("AIをダウンロード中").accessibilityValue("\(percent)パーセント")
    }
}

#Preview {
    OnboardingView(includesSetup: true) {}
        .environment(AIModelInstaller()).environment(SocialService())
}
