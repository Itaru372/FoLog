import SwiftUI

// A setup step: one question, then one thing to touch. Side by side when the screen is short.
struct OnboardingStepLayout<Hero: View, Note: View>: View {
    let title: LocalizedStringKey
    let detail: LocalizedStringKey
    // The last step shows its result first and speaks after it.
    var finale = false
    @ViewBuilder let hero: Hero
    @ViewBuilder let note: Note
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .largeTitle) private var titleSize: CGFloat = 36
    @State private var shown = false

    private func isSide(in size: CGSize) -> Bool {
        !typeSize.isAccessibilitySize && (verticalSizeClass == .compact || (size.width >= 860 && size.width > size.height))
    }

    var body: some View {
        GeometryReader { proxy in
            let side = isSide(in: proxy.size)
            let centered = finale && !side
            ScrollView {
                let layout = side
                    ? AnyLayout(HStackLayout(alignment: .center, spacing: Space.xl))
                    : AnyLayout(VStackLayout(alignment: centered ? .center : .leading, spacing: Space.xl))
                layout {
                    if centered { stage(side: side) }
                    words(centered: centered)
                    if !centered { stage(side: side) }
                }
                .padding(.horizontal, Space.xl).padding(.vertical, Space.md)
                .frame(maxWidth: .infinity, minHeight: proxy.size.height, alignment: side ? .center : .top)
                .readableContent(maxWidth: side ? 1040 : 640)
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

    private func words(centered: Bool) -> some View {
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

    private func stage(side: Bool) -> some View {
        hero.frame(maxWidth: .infinity, maxHeight: side ? nil : .infinity)
            .rise(shown, finale ? 0 : 1)
    }
}

extension OnboardingStepLayout where Note == EmptyView {
    init(title: LocalizedStringKey, detail: LocalizedStringKey, @ViewBuilder hero: () -> Hero) {
        self.init(title: title, detail: detail, hero: hero, note: { EmptyView() })
    }
}

// MARK: - First Focus

// Try one real focus session right after the intro, before walking through setup.
// Visual controls speak for themselves: no extra instructional paragraphs.
struct OnboardingFocusStep: View {
    @Binding var minutes: Int
    @Binding var cameraEnabled: Bool
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .largeTitle) private var titleSize: CGFloat = 34
    @State private var shown = false
    @State private var stageSize = CGSize.zero

    private var isSide: Bool {
        !typeSize.isAccessibilitySize && (verticalSizeClass == .compact || (stageSize.width >= 860 && stageSize.width > stageSize.height))
    }

    var body: some View {
        Group {
            if isSide {
                HStack(spacing: Space.xl) {
                    VStack(alignment: .leading, spacing: Space.lg) {
                        heading(centered: false)
                        controlStrip(height: 48)
                    }
                    .frame(maxWidth: 420, alignment: .leading)
                    dialStage
                }
            } else {
                VStack(spacing: Space.md) {
                    heading(centered: true)
                    dialStage
                    controlStrip(height: 56)
                }
            }
        }
        .padding(.horizontal, Space.xl)
        .padding(.top, Space.xs)
        .padding(.bottom, Space.sm)
        .readableContent(maxWidth: isSide ? 1040 : 640)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onGeometryChange(for: CGSize.self) { $0.size } action: { stageSize = $0 }
        .onAppear { shown = true }
    }

    private func heading(centered: Bool) -> some View {
        Text("Try focusing first")
            .font(.system(size: titleSize, weight: .black, design: .rounded)).tracking(-1)
            .lineLimit(2).minimumScaleFactor(0.6)
            .multilineTextAlignment(centered ? .center : .leading)
            .dynamicTypeSize(...DynamicTypeSize.accessibility2)
            .frame(maxWidth: .infinity, alignment: centered ? .center : .leading)
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("onboardingFocusTitle")
            .rise(shown, 0)
    }

    private var dialStage: some View {
        SessionDial(minutes: $minutes, cameraEnabled: cameraEnabled)
            .padding(Space.md)
            .overlay {
                GeometryReader { proxy in
                    let side = min(proxy.size.width, proxy.size.height, 420)
                    ViewfinderCorners(length: 22, radius: 12)
                        .stroke(.white.opacity(0.28), style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                        .frame(width: side, height: side)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .rise(shown, 1)
    }

    private func controlStrip(height: CGFloat) -> some View {
        GlassEffectContainer(spacing: Space.xs) {
            let stacked = typeSize.isAccessibilitySize
            let layout = stacked
                ? AnyLayout(VStackLayout(spacing: Space.xs))
                : AnyLayout(HStackLayout(spacing: Space.xs))
            layout {
                FocusDurationPicker(minutes: $minutes, height: height)
                    .frame(maxWidth: .infinity)
                FocusModeIconToggle(cameraEnabled: $cameraEnabled, height: height, fullWidth: stacked)
            }
        }
        .animation(reduceMotion ? nil : .snappy(duration: 0.25), value: cameraEnabled)
        .rise(shown, 2)
    }
}

// Icon-only switch between filming and timer-only: clear at a glance without extra text.
private struct FocusModeIconToggle: View {
    @Binding var cameraEnabled: Bool
    let height: CGFloat
    var fullWidth = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var pill

    var body: some View {
        let segmentWidth: CGFloat = fullWidth ? .infinity : 50
        HStack(spacing: 0) {
            segment(video: true, symbol: "video.fill", width: segmentWidth)
            segment(video: false, symbol: "timer", width: segmentWidth)
        }
        .padding(4)
        .frame(height: height)
        .glass()
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .sensoryFeedback(.selection, trigger: cameraEnabled)
        .animation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.85), value: cameraEnabled)
    }

    private func segment(video: Bool, symbol: String, width: CGFloat) -> some View {
        let selected = cameraEnabled == video
        return Button { cameraEnabled = video } label: {
            Image(systemName: symbol)
                .font(.system(.body, design: .rounded, weight: .bold))
                .foregroundStyle(selected ? Palette.night : Color.white.opacity(0.82))
                .frame(maxWidth: width == .infinity ? .infinity : nil)
                .frame(width: width == .infinity ? nil : width, height: max(40, height - 8))
                .background {
                    if selected {
                        Capsule().fill(.white)
                            .matchedGeometryEffect(id: "modePill", in: pill)
                    }
                }
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(video ? String(localized: "With video") : String(localized: "Timer only"))
        .accessibilityIdentifier(video ? "onboardingModeVideo" : "onboardingModeTimer")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

// MARK: - Name

// The avatar is the answer: it changes while you type and when you pick a colour.
struct OnboardingNameStep: View {
    @Binding var profile: LocalProfile
    // While the keyboard is up, the screen around this step makes room for it.
    @Binding var typing: Bool
    @Binding var loadingPhoto: Bool
    let saving: Bool
    @SwiftUI.FocusState private var focused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    private var initial: String { String(profile.name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(1)) }

    var body: some View {
        let short = verticalSizeClass == .compact
        let detail: LocalizedStringKey = profile.photo == nil ? "Shown to your friends. You can change it later." : "Only you can see your icon photo."
        OnboardingStepLayout(title: "What's your name?", detail: detail) {
            GlassEffectContainer(spacing: Space.md) {
                VStack(spacing: Space.md) {
                    // On a short screen the avatar sits beside the field instead of above it.
                    let layout = short
                        ? AnyLayout(HStackLayout(spacing: Space.md)) : AnyLayout(VStackLayout(spacing: Space.lg))
                    layout {
                        ProfilePhotoPicker(photo: $profile.photo, loading: $loadingPhoto) { avatar }
                        field
                    }
                    AvatarSwatches(avatar: $profile.avatar, photo: $profile.photo)
                        .disabled(loadingPhoto)
                }
            }
            .frame(maxWidth: 420)
            .disabled(saving)
            .animation(reduceMotion ? nil : .snappy(duration: 0.3), value: focused)
        }
        // A tap anywhere else puts the keyboard away.
        .contentShape(.rect)
        .onTapGesture { focused = false }
        .onChange(of: focused) { _, focused in typing = focused }
        .onDisappear { typing = false }
    }

    private var field: some View {
        TextField("Name", text: $profile.name, prompt: Text("Nickname").foregroundStyle(.white.opacity(0.55)))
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

    private var avatar: some View {
        let still = reduceMotion
        // Smaller while typing or on a short screen, so the field and the colours stay in view.
        let size: CGFloat = verticalSizeClass == .compact ? 60 : focused ? 104 : 136
        return ZStack {
            Circle().fill(Palette.avatar(profile.avatar))
            if let photo = profile.photo, let image = UIImage(data: photo) {
                Image(uiImage: image).resizable().scaledToFill()
                    .frame(width: size, height: size).clipShape(.circle)
            } else if initial.isEmpty {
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

struct AvatarSwatches: View {
    @Binding var avatar: Int
    @Binding var photo: Data?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var selection: Int? { photo == nil ? avatar : nil }
    private var colors: [String] {
        [String(localized: "Coral"), String(localized: "Green"), String(localized: "Yellow"), String(localized: "Blue")]
    }
    var body: some View {
        HStack(spacing: Space.sm) {
            ForEach(0..<4, id: \.self) { index in
                Button { avatar = index; photo = nil } label: {
                    Circle().fill(Palette.avatar(index)).frame(width: 44, height: 44)
                        .overlay {
                            if selection == index {
                                Image(systemName: "checkmark").font(.headline.bold()).foregroundStyle(Palette.onTint)
                                    .transition(.scale.combined(with: .opacity))
                            }
                        }
                        .padding(4)
                        .overlay { Circle().strokeBorder(Palette.ink, lineWidth: selection == index ? 3 : 0) }
                }
                .buttonStyle(TactileSelection())
                .accessibilityLabel(colors[index])
                .accessibilityAddTraits(selection == index ? .isSelected : [])
            }
        }
        .padding(Space.xs)
        .glass()
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .animation(reduceMotion ? nil : .snappy(duration: 0.25), value: selection)
        .sensoryFeedback(.selection, trigger: selection) { _, selection in selection != nil }
    }
}

// MARK: - AI

struct OnboardingModelStep: View {
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    var body: some View {
        OnboardingStepLayout(title: "AI Auto-Tag", detail: "AI tags your subject and activity as you film.") {
            VStack(spacing: verticalSizeClass == .compact ? Space.sm : Space.lg) {
                ModelViewfinder()
                ModelDownloadControl(identifier: "onboardingDownload",
                                     idleNote: "Wi-Fi recommended")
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
            .accessibilityLabel("Sample. A desk clip tagged Math and Study.")
    }

    private func chip(_ text: String, symbol: String) -> some View {
        Label(text, systemImage: symbol).font(.subheadline.bold()).lineLimit(1).fixedSize()
            .padding(.horizontal, Space.sm).frame(height: 36)
            .glass()
    }
}

// MARK: - Goal

enum OnboardingGoal {
    // Half-hour stops up to the same ceiling as the goal in settings.
    static func stops(including current: Int) -> [Int] {
        Array(Set(stride(from: 30, through: GoalPeriod.daily.bounds.upperBound, by: 30)).union([current])).sorted()
    }
    static func spoken(_ minutes: Int) -> String {
        DurationCopy.hoursAndMinutes(minutes)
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
        OnboardingStepLayout(title: "Set your daily goal", detail: "You can change it anytime") {
            VStack(spacing: Space.lg) {
                readout
                GoalDial(minutes: $minutes, stops: stops)
                let count = max(1, Int((Double(minutes) / Double(max(1, session))).rounded()))
                Text("About \(count) sessions of \(session) min")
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
        let hourUnit = Text("h unit").font(.display(24)).foregroundStyle(.white.opacity(0.7))
        let minuteUnit = Text("min unit").font(.display(24)).foregroundStyle(.white.opacity(0.7))
        let shortMinuteUnit = Text("m unit").font(.display(24)).foregroundStyle(.white.opacity(0.7))
        let text: Text = {
            if AppLanguage.isJapanese {
                return minutes < 60 ? Text("\(rest)\(minuteUnit)") : minutes % 60 == 0 ? Text("\(hours)\(hourUnit)") : Text("\(hours)\(hourUnit)\(rest)\(shortMinuteUnit)")
            }
            return minutes < 60 ? Text("\(rest) \(minuteUnit)") : minutes % 60 == 0 ? Text("\(hours)\(hourUnit)") : Text("\(hours)\(hourUnit) \(rest)\(shortMinuteUnit)")
        }()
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

    let settingsPeriod: GoalPeriod?

    init(minutes: Binding<Int>, stops: [Int], settingsPeriod: GoalPeriod? = nil) {
        self.settingsPeriod = settingsPeriod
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
        .background {
            if settingsPeriod != nil { Capsule().fill(Palette.night) }
        }
        .environment(\.colorScheme, .dark)
        .sensoryFeedback(.selection, trigger: minutes)
        .onChange(of: centered) { _, stop in
            if let stop, stop != minutes { minutes = stop }
        }
        .accessibilityElement(children: .ignore)
        .onChange(of: minutes) { _, value in
            if centered != value { centered = value }
        }
        .accessibilityLabel(settingsPeriod == .weekly ? Text("Weekly goal") : Text("Daily goal"))
        .accessibilityValue(OnboardingGoal.spoken(minutes))
        .accessibilityAdjustableAction { direction in
            guard let index = stops.firstIndex(of: minutes) else { return }
            let next = stops[min(stops.count - 1, max(0, index + (direction == .increment ? 1 : -1)))]
            withAnimation(reduceMotion ? nil : .snappy(duration: 0.25)) { centered = next }
            minutes = next
        }
        .accessibilityIdentifier(settingsPeriod == nil ? "onboardingGoal" : "settingsGoalDial")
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
        OnboardingStepLayout(title: "All Set", detail: "Let's film your first session", finale: true) {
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
            if profile.photo != nil {
                ProfileAvatar(name: profile.name, style: profile.avatar, size: 144, photo: profile.photo)
                    .overlay { Circle().strokeBorder(.white, lineWidth: 5) }
                    .accessibilityHidden(true)
            } else if initial.isEmpty {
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
        .accessibilityLabel(profile.name.isEmpty ? String(localized: "Daily goal: \(OnboardingGoal.spoken(goal))") : String(localized: "\(profile.name). Daily goal: \(OnboardingGoal.spoken(goal))"))
    }

    private var sticker: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("\(OnboardingGoal.spoken(goal)) / day").font(.system(.title3, design: .rounded, weight: .black))
            Text("Goal").font(.caption.bold())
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
        let percent = installer.progressPercent
        Group {
            if installer.installed {
                Label("AI is ready", systemImage: "checkmark.circle.fill")
            } else if installer.downloading {
                Label("Downloading AI \(percent)%", systemImage: "arrow.down.circle")
                    .monospacedDigit().contentTransition(.numericText(value: Double(percent)))
            } else {
                Label("You can download AI later too", systemImage: "arrow.down.circle")
            }
        }
        .font(.footnote.weight(.semibold)).foregroundStyle(.white.opacity(0.75))
        .multilineTextAlignment(.center)
        .animation(reduceMotion ? nil : .snappy(duration: 0.3), value: percent)
    }
}
