import SwiftUI

// A setup step: one question, then one thing to touch. Side by side when the screen is short.
struct OnboardingStepLayout<Hero: View, Note: View>: View {
    let title: String
    let detail: String
    // The last step shows its result first and speaks after it.
    var finale = false
    @ViewBuilder let hero: Hero
    @ViewBuilder let note: Note
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .largeTitle) private var titleSize: CGFloat = 36
    @State private var shown = false

    private var side: Bool { verticalSizeClass == .compact && !typeSize.isAccessibilitySize }
    private var centered: Bool { finale && !side }

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                let layout = side
                    ? AnyLayout(HStackLayout(alignment: .center, spacing: Space.xl))
                    : AnyLayout(VStackLayout(alignment: centered ? .center : .leading, spacing: Space.xl))
                layout {
                    if centered { stage }
                    words
                    if !centered { stage }
                }
                .padding(.horizontal, Space.xl).padding(.vertical, Space.md)
                .frame(maxWidth: .infinity, minHeight: proxy.size.height, alignment: side ? .center : .top)
                .readableContent(maxWidth: side ? 1080 : 640)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.interactively)
        }
        // A long step scrolls between the bars and fades out as it reaches them, instead of running underneath.
        .mask {
            VStack(spacing: 0) {
                LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: Space.sm)
                Color.black
                LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: Space.sm)
            }
        }
        .padding(.vertical, 1)
        .onAppear { shown = true }
    }

    private var words: some View {
        VStack(alignment: centered ? .center : .leading, spacing: Space.xs) {
            Text(title).font(.system(size: titleSize, weight: .black, design: .rounded)).tracking(-1)
                .lineLimit(1).minimumScaleFactor(0.6)
                .dynamicTypeSize(...DynamicTypeSize.accessibility2)
                .accessibilityAddTraits(.isHeader)
            Text(detail).font(.body.weight(.medium)).foregroundStyle(.white.opacity(0.8)).lineSpacing(4)
            note.padding(.top, Space.xs)
        }
        .multilineTextAlignment(centered ? .center : .leading)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: centered ? .center : .leading)
        .rise(shown, finale ? 1 : 0)
    }

    private var stage: some View {
        hero.frame(maxWidth: .infinity, maxHeight: side ? nil : .infinity)
            .rise(shown, finale ? 0 : 1)
    }
}

extension OnboardingStepLayout where Note == EmptyView {
    init(title: String, detail: String, @ViewBuilder hero: () -> Hero) {
        self.init(title: title, detail: detail, hero: hero, note: { EmptyView() })
    }
}

// MARK: - Name

// The avatar is the answer: it changes while you type and when you pick a colour.
struct OnboardingNameStep: View {
    @Binding var profile: LocalProfile
    // While the keyboard is up, the screen around this step makes room for it.
    @Binding var typing: Bool
    @SwiftUI.FocusState private var focused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    private let colors = ["コーラル", "みどり", "イエロー", "あお"]
    private var initial: String { String(profile.name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(1)) }

    var body: some View {
        let short = verticalSizeClass == .compact
        OnboardingStepLayout(title: "名前をおしえて", detail: "友だちに表示される名前です。あとで変えられます。") {
            GlassEffectContainer(spacing: Space.md) {
                VStack(spacing: Space.md) {
                    // On a short screen the avatar sits beside the field instead of above it.
                    let layout = short
                        ? AnyLayout(HStackLayout(spacing: Space.md)) : AnyLayout(VStackLayout(spacing: Space.lg))
                    layout {
                        avatar
                        field
                    }
                    swatches
                }
            }
            .frame(maxWidth: 420)
            .animation(reduceMotion ? nil : .snappy(duration: 0.3), value: focused)
        }
        // A tap anywhere else puts the keyboard away.
        .contentShape(.rect)
        .onTapGesture { focused = false }
        .onChange(of: focused) { _, focused in typing = focused }
        .onDisappear { typing = false }
    }

    private var field: some View {
        TextField("名前", text: $profile.name, prompt: Text("ニックネーム").foregroundStyle(.white.opacity(0.55)))
            .font(.title3.weight(.bold)).multilineTextAlignment(.center)
            .textContentType(.nickname).autocorrectionDisabled().submitLabel(.done)
            .focused($focused).onSubmit { focused = false }
            .padding(.horizontal, Space.lg).frame(minHeight: 60)
            // The whole capsule takes the tap, not only the line of text inside it.
            .contentShape(.capsule)
            .onTapGesture { focused = true }
            .glass(interactive: true)
            .accessibilityIdentifier("onboardingName")
    }

    private var swatches: some View {
        HStack(spacing: Space.sm) {
            ForEach(0..<4, id: \.self) { index in
                Button { profile.avatar = index } label: {
                    Circle().fill(Palette.avatar(index)).frame(width: 44, height: 44)
                        .overlay {
                            if profile.avatar == index {
                                Image(systemName: "checkmark").font(.headline.bold()).foregroundStyle(Palette.onTint)
                                    .transition(.scale.combined(with: .opacity))
                            }
                        }
                        .padding(4)
                        .overlay { Circle().strokeBorder(.white, lineWidth: profile.avatar == index ? 3 : 0) }
                }
                .buttonStyle(TactileSelection())
                .accessibilityLabel(colors[index])
                .accessibilityAddTraits(profile.avatar == index ? .isSelected : [])
            }
        }
        .padding(Space.xs)
        .glass()
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .animation(reduceMotion ? nil : .snappy(duration: 0.25), value: profile.avatar)
    }

    private var avatar: some View {
        let still = reduceMotion
        // Smaller while typing or on a short screen, so the field and the colours stay in view.
        let size: CGFloat = verticalSizeClass == .compact ? 60 : focused ? 104 : 136
        return ZStack {
            Circle().fill(Palette.avatar(profile.avatar))
            if initial.isEmpty {
                Image(systemName: "person.fill").font(.system(size: size * 0.42, weight: .bold))
                    .foregroundStyle(Palette.onTint.opacity(0.28))
                    .transition(.scale(scale: 0.5).combined(with: .opacity))
            } else {
                Text(initial).font(.system(size: size * 0.46, weight: .bold, design: .rounded)).foregroundStyle(Palette.onTint)
                    .id(initial)
                    .transition(.scale(scale: 0.5).combined(with: .opacity))
            }
        }
        .frame(width: size, height: size)
        .overlay { Circle().strokeBorder(.white, lineWidth: 5) }
        .shadow(color: .black.opacity(0.22), radius: 18, y: 10)
        // A small squeeze each time the colour changes.
        .keyframeAnimator(initialValue: 1.0, trigger: profile.avatar) { circle, scale in
            circle.scaleEffect(still ? 1 : scale)
        } keyframes: { _ in
            SpringKeyframe(0.9, duration: 0.12)
            SpringKeyframe(1.0, duration: 0.45, spring: .bouncy)
        }
        .animation(reduceMotion ? nil : .spring(response: 0.36, dampingFraction: 0.62), value: initial)
        .animation(reduceMotion ? nil : .snappy(duration: 0.25), value: profile.avatar)
        .accessibilityHidden(true)
    }
}

// MARK: - AI

struct OnboardingModelStep: View {
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    var body: some View {
        OnboardingStepLayout(title: "教科はAIがメモする", detail: "撮っているあいだの教科や作業を自動で記録します。判定はこのiPhoneの中で行います。") {
            VStack(spacing: verticalSizeClass == .compact ? Space.sm : Space.lg) {
                ModelViewfinder()
                ModelDownloadControl()
            }
            .frame(maxWidth: 420)
        }
    }
}

// What the AI writes down, shown the way a camera finds focus. A sample, not a live reading.
private struct ModelViewfinder: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @State private var locked = false
    private var animating: Bool { !reduceMotion && scenePhase == .active }

    var body: some View {
        Color.clear.frame(height: verticalSizeClass == .compact ? 92 : 220)
            .overlay { Image("ClipPreview").resizable().scaledToFill() }
            .overlay {
                LinearGradient(colors: [.clear, .black.opacity(0.5)], startPoint: .center, endPoint: .bottom)
            }
            .overlay {
                ViewfinderCorners(length: 20, radius: 9)
                    .stroke(locked ? Palette.yellow : .white.opacity(0.7), style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                    .frame(width: 150, height: 112)
                    .scaleEffect((locked ? 1 : 1.22) * (verticalSizeClass == .compact ? 0.56 : 1))
                    .offset(x: 74, y: -4)
            }
            .overlay(alignment: .bottomLeading) {
                if locked {
                    GlassEffectContainer(spacing: Space.xs) {
                        HStack(spacing: Space.xs) {
                            chip(Subject.math.label, symbol: Subject.math.symbol)
                            chip(Activity.study.label, symbol: Activity.study.symbol)
                        }
                    }
                    .padding(Space.sm)
                    .transition(reduceMotion ? .identity : .scale(scale: 0.7, anchor: .bottomLeading))
                }
            }
            .clipShape(.rect(cornerRadius: Radius.xl))
            .dynamicTypeSize(.large)
            .task(id: animating) {
                guard animating else { locked = true; return }
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(locked ? 3.4 : 0.7))
                    guard !Task.isCancelled else { return }
                    withAnimation(locked ? .easeOut(duration: 0.3) : .spring(response: 0.34, dampingFraction: 0.58)) { locked.toggle() }
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("サンプル。手元の映像に「数学」「勉強」のメモが付いている。")
    }

    private func chip(_ text: String, symbol: String) -> some View {
        Label(text, systemImage: symbol).font(.subheadline.bold()).lineLimit(1).fixedSize()
            .padding(.horizontal, Space.sm).frame(height: 36)
            .glass()
    }
}

// One piece of glass: the download button splits into progress and stop, then settles as a check.
private struct ModelDownloadControl: View {
    @Environment(AIModelInstaller.self) private var installer
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var glass

    private enum Phase { case idle, loading, ready }
    private var phase: Phase { installer.installed ? .ready : installer.downloading ? .loading : .idle }
    private var percent: Int { Int((installer.progress * 100).rounded(.down)) }
    private var note: String {
        switch phase {
        case .ready: "オフラインでも使えます"
        case .loading: installer.progress >= 0.999 ? "仕上げ中…" : "アプリを開いたままにしてください"
        case .idle: installer.errorMessage ?? (installer.progress > 0 ? "中断したところから再開できます" : "最初に撮るまでに必要です。Wi-Fiがおすすめです。")
        }
    }

    var body: some View {
        VStack(spacing: Space.sm) {
            GlassEffectContainer(spacing: Space.sm) {
                HStack(spacing: Space.sm) {
                    switch phase {
                    case .idle:
                        Button { installer.install() } label: {
                            let title = Label(installer.errorMessage != nil ? "もう一度" : installer.progress > 0 ? "つづきから" : "ダウンロード", systemImage: "arrow.down")
                            let size = Text("約" + ByteCountFormatter.string(fromByteCount: installer.choice.bytes, countStyle: .file))
                                .font(.subheadline.weight(.semibold)).foregroundStyle(Palette.cobalt.opacity(0.7))
                            // One row; at large text sizes the size drops under the label instead of wrapping.
                            ViewThatFits(in: .horizontal) {
                                HStack(spacing: Space.xs) { title; Spacer(minLength: Space.md); size }
                                VStack(spacing: 2) { title; size }.minimumScaleFactor(0.6).padding(.vertical, Space.xs)
                            }
                            .lineLimit(1)
                            .font(.headline).foregroundStyle(Palette.cobalt)
                            .padding(.horizontal, Space.lg).frame(maxWidth: .infinity, minHeight: 56)
                            .contentShape(.capsule)
                            .glass(tint: .white, interactive: true).glassEffectID("model", in: glass)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("onboardingDownload")
                    case .loading:
                        HStack(spacing: Space.sm) {
                            FocusMeter(progress: installer.progress, count: 24)
                            Text("\(percent)%").font(.headline).monospacedDigit()
                                .contentTransition(.numericText(value: Double(percent)))
                                .frame(minWidth: 48, alignment: .trailing)
                        }
                        .padding(.horizontal, Space.lg).frame(maxWidth: .infinity, minHeight: 56)
                        .glass().glassEffectID("model", in: glass)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("AIをダウンロード中").accessibilityValue("\(percent)パーセント")
                        Button { installer.cancel() } label: {
                            Image(systemName: "xmark").font(.body.bold())
                                .frame(width: 56, height: 56).contentShape(.circle)
                                .glass(interactive: true, in: Circle()).glassEffectID("stop", in: glass)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("ダウンロードを中断")
                    case .ready:
                        Label("準備OK", systemImage: "checkmark").font(.headline).foregroundStyle(Palette.onYellow)
                            .padding(.horizontal, Space.lg).frame(minHeight: 56)
                            .glass(tint: Palette.yellow).glassEffectID("model", in: glass)
                    }
                }
            }
            Text(note).font(.footnote).foregroundStyle(.white.opacity(0.75))
                .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                .contentTransition(.opacity)
        }
        .animation(reduceMotion ? nil : .smooth(duration: 0.45), value: phase)
        .animation(.snappy(duration: 0.3), value: percent)
        .sensoryFeedback(trigger: phase) { _, phase in
            phase == .ready ? .success : phase == .loading ? .impact(weight: .light) : nil
        }
        .sensoryFeedback(.error, trigger: installer.errorMessage) { _, message in message != nil }
    }
}

// MARK: - Goal

enum OnboardingGoal {
    // Half-hour stops up to the same ceiling as the goal in settings.
    static func stops(including current: Int) -> [Int] {
        Array(Set(stride(from: 30, through: GoalPeriod.daily.bounds.upperBound, by: 30)).union([current])).sorted()
    }
    static func spoken(_ minutes: Int) -> String {
        if minutes < 60 { return "\(minutes)分" }
        return minutes % 60 == 0 ? "\(minutes / 60)時間" : "\(minutes / 60)時間\(minutes % 60)分"
    }
}

struct OnboardingGoalStep: View {
    @Binding var minutes: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("preferredFocusMinutes") private var session = 25
    @State private var stops: [Int]

    init(minutes: Binding<Int>) {
        _minutes = minutes
        _stops = State(initialValue: OnboardingGoal.stops(including: minutes.wrappedValue))
    }

    var body: some View {
        OnboardingStepLayout(title: "1日の目標を決めよう", detail: "あとで変えられます") {
            VStack(spacing: Space.lg) {
                readout
                GoalDial(minutes: $minutes, stops: stops)
                Text("\(session)分で約\(max(1, Int((Double(minutes) / Double(max(1, session))).rounded())))回ぶん")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(.white.opacity(0.75))
                    .monospacedDigit().contentTransition(.numericText(value: Double(minutes)))
            }
            .frame(maxWidth: 420)
            .animation(reduceMotion ? nil : .snappy(duration: 0.28), value: minutes)
        }
    }

    // The same heavy numerals as the home screen. One size for every value, so turning the dial only changes digits.
    private var readout: some View {
        let hours = Text("\(minutes / 60)").font(.display(80)).tracking(-3)
        let rest = Text("\(minutes % 60)").font(.display(80)).tracking(-3)
        let hourUnit = Text("時間").font(.display(24)).foregroundStyle(.white.opacity(0.7))
        let minuteUnit = Text("分").font(.display(24)).foregroundStyle(.white.opacity(0.7))
        let text = minutes < 60 ? Text("\(rest)\(minuteUnit)") : minutes % 60 == 0 ? Text("\(hours)\(hourUnit)") : Text("\(hours)\(hourUnit)\(rest)\(minuteUnit)")
        return text
            .monospacedDigit().lineLimit(1).minimumScaleFactor(0.5)
            .contentTransition(.numericText(value: Double(minutes)))
            // Narrow screens may shrink it; a crowded step scrolls instead.
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity)
            .dynamicTypeSize(.large)
            .accessibilityHidden(true)
    }
}

// A ruler under a fixed lens: drag it, and the ticks grow as they pass through.
struct GoalDial: View {
    @Binding var minutes: Int
    let stops: [Int]
    @State private var centered: Int?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let pitch: CGFloat = 24

    init(minutes: Binding<Int>, stops: [Int]) {
        _minutes = minutes
        self.stops = stops
        _centered = State(initialValue: minutes.wrappedValue)
    }

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let pitch = pitch
            ScrollViewReader { reader in
                ScrollView(.horizontal) {
                    HStack(spacing: 0) {
                        ForEach(stops, id: \.self) { stop in
                            Capsule().fill(.white.opacity(stop % 60 == 0 ? 1 : 0.6))
                                .frame(width: 4, height: stop % 60 == 0 ? 22 : 13)
                                .frame(width: pitch, height: 64)
                                // Measured against the dial itself: the page around it scrolls too.
                                .visualEffect { tick, geometry in
                                    let offset = abs(geometry.frame(in: .named("goalDial")).midX - width / 2)
                                    let near = max(0, 1 - offset / (pitch * 2.6))
                                    return tick.scaleEffect(y: 1 + 0.8 * near * near).brightness(offset < 20 ? -0.9 : 0)
                                }
                        }
                    }
                    .scrollTargetLayout()
                }
                .coordinateSpace(.named("goalDial"))
                .contentMargins(.horizontal, max(0, (width - pitch) / 2), for: .scrollContent)
                .scrollTargetBehavior(.viewAligned)
                .scrollPosition(id: $centered, anchor: .center)
                .scrollIndicators(.hidden)
                .mask {
                    LinearGradient(stops: [
                        .init(color: .clear, location: 0), .init(color: .black, location: 0.2),
                        .init(color: .black, location: 0.8), .init(color: .clear, location: 1)
                    ], startPoint: .leading, endPoint: .trailing)
                }
                .background { Capsule().fill(Palette.yellow).frame(width: 40, height: 52) }
                .onAppear { reader.scrollTo(minutes, anchor: .center) }
            }
        }
        .frame(height: 64)
        .glass()
        .sensoryFeedback(.selection, trigger: minutes)
        .onChange(of: centered) { _, stop in
            if let stop, stop != minutes { minutes = stop }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("1日の目標")
        .accessibilityValue(OnboardingGoal.spoken(minutes))
        .accessibilityAdjustableAction { direction in
            guard let index = stops.firstIndex(of: minutes) else { return }
            let next = stops[min(stops.count - 1, max(0, index + (direction == .increment ? 1 : -1)))]
            withAnimation(reduceMotion ? nil : .snappy(duration: 0.25)) { centered = next }
            minutes = next
        }
        .accessibilityIdentifier("onboardingGoal")
    }
}

// MARK: - Ready

// Everything chosen so far, handed back as one print before the first shot.
struct OnboardingReadyStep: View {
    let profile: LocalProfile
    let goal: Int
    @Environment(AIModelInstaller.self) private var installer
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @State private var landed = false
    @State private var stuck = false
    @GestureState private var pull = CGSize.zero

    var body: some View {
        OnboardingStepLayout(title: "準備OK", detail: "まずは1本撮ってみよう", finale: true) {
            keepsake
        } note: {
            model
        }
        .task {
            guard !reduceMotion else { landed = true; stuck = true; return }
            withAnimation(.spring(response: 0.55, dampingFraction: 0.62)) { landed = true }
            try? await Task.sleep(for: .seconds(0.42))
            withAnimation(.spring(response: 0.3, dampingFraction: 0.5)) { stuck = true }
        }
        .sensoryFeedback(.impact(weight: .medium, intensity: 0.7), trigger: stuck) { _, stuck in stuck }
    }

    private var keepsake: some View {
        let initial = String(profile.name.prefix(1))
        // Drawn at one size; a short screen gets the same print, smaller.
        let unit: CGFloat = verticalSizeClass == .compact ? 0.66 : 1
        return ZStack {
            Palette.avatar(profile.avatar)
            if initial.isEmpty {
                // Without a name, the card carries the mark of the app instead.
                Image(systemName: "play.fill").font(.system(size: 40, weight: .bold)).foregroundStyle(Palette.onYellow)
                    .frame(width: 96, height: 96).background(Palette.yellow, in: Circle())
                    .overlay { Circle().strokeBorder(.white, lineWidth: 5) }
            } else {
                Text(initial).font(.system(size: 116, weight: .black, design: .rounded)).foregroundStyle(Palette.onTint)
                    .minimumScaleFactor(0.5)
            }
        }
        .frame(width: 208, height: 264)
        .overlay(alignment: .topLeading) {
            if !profile.name.isEmpty {
                Text(profile.name).font(.headline).foregroundStyle(Palette.onTint).lineLimit(1)
                    .padding(Space.lg)
            }
        }
        .clipShape(.rect(cornerRadius: 22))
        .overlay { RoundedRectangle(cornerRadius: 22).strokeBorder(.white, lineWidth: 7) }
        .shadow(color: .black.opacity(0.3), radius: 20, y: 12)
        .overlay(alignment: .bottomLeading) { sticker.offset(x: -26, y: 20) }
        .scaleEffect(unit)
        .frame(width: 208 * unit, height: 264 * unit)
        .rotation3DEffect(.degrees(Double(pull.width) / 8), axis: (x: 0, y: 1, z: 0))
        .rotation3DEffect(.degrees(Double(-pull.height) / 8), axis: (x: 1, y: 0, z: 0))
        .rotationEffect(.degrees(landed ? 3 : -14))
        .scaleEffect(landed ? 1 : 1.3)
        .offset(y: landed ? 0 : -60)
        .opacity(landed ? 1 : 0)
        .padding(.bottom, 20 * unit)
        // The print gives a little when it is pushed, and springs back.
        .gesture(DragGesture(minimumDistance: 6).updating($pull) { drag, pull, _ in
            pull = CGSize(width: max(-140, min(140, drag.translation.width)), height: max(-140, min(140, drag.translation.height)))
        })
        .animation(reduceMotion ? nil : .spring(response: 0.42, dampingFraction: 0.5), value: pull)
        .dynamicTypeSize(.large)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel((profile.name.isEmpty ? "" : profile.name + "。") + "目標は1日" + OnboardingGoal.spoken(goal))
    }

    private var sticker: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("1日 " + OnboardingGoal.spoken(goal)).font(.system(.title3, design: .rounded, weight: .black))
            Text("目標").font(.caption.bold())
        }
        .foregroundStyle(Palette.onYellow)
        .padding(.horizontal, 14).padding(.vertical, 10)
        .background(Palette.yellow, in: .rect(cornerRadius: 14))
        .overlay { RoundedRectangle(cornerRadius: 14).stroke(.white, lineWidth: 3) }
        .rotationEffect(.degrees(stuck ? -5 : -26))
        .scaleEffect(stuck ? 1 : 1.9).opacity(stuck ? 1 : 0)
    }

    // The AI is the one thing that can still be on its way.
    @ViewBuilder private var model: some View {
        let percent = Int((installer.progress * 100).rounded(.down))
        Group {
            if installer.installed {
                Label("AIも準備OK", systemImage: "checkmark.circle.fill")
            } else if installer.downloading {
                Label("AIをダウンロード中 \(percent)%", systemImage: "arrow.down.circle")
                    .monospacedDigit().contentTransition(.numericText(value: Double(percent)))
            } else {
                Label("AIは最初に撮る前にダウンロード", systemImage: "arrow.down.circle")
            }
        }
        .font(.footnote.weight(.semibold)).foregroundStyle(.white.opacity(0.75))
        .multilineTextAlignment(.center)
        .animation(.snappy(duration: 0.3), value: percent)
    }
}
