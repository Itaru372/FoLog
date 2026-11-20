import SwiftUI

private enum WelcomeFeature: Int, CaseIterable {
    case timer, records, friends

    var label: String {
        switch self { case .timer: "撮る"; case .records: "見返す"; case .friends: "友だち" }
    }
    var title: String {
        switch self { case .timer: "手元を撮る"; case .records: "あとで見返す"; case .friends: "友だちといっしょに" }
    }
    var detail: String {
        switch self {
        case .timer: "時間をえらんで、机の上を撮るだけ。"
        case .records: "1回ぶんも、1日ぶんも動画に。"
        case .friends: "集中してる友だちが見える。動画は自分で送るときだけ。"
        }
    }
    var accessibleDetail: String {
        switch self {
        case .timer: "時間をえらんで撮るだけ。"
        case .records: "1回ぶんも、1日ぶんも。"
        case .friends: "集中してる友だちが見える。"
        }
    }
}

struct WelcomeView: View {
    var includesSetup = false
    let done: () -> Void
    @Environment(AIModelInstaller.self) private var installer
    @Environment(SocialService.self) private var social
    @State private var setupStep = 0
    @State private var editingProfile = false
    @State private var profile = LocalProfile()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var feature = WelcomeFeature.timer
    @State private var paused = false
    @Namespace private var selection

    private var animating: Bool { !reduceMotion && !paused && scenePhase == .active }

    var body: some View {
        Group {
            if setupStep == 0 { introduction }
            else { setupPage }
        }
        .sheet(isPresented: $editingProfile, onDismiss: { profile = .load(userID: social.userID) }) { ProfileEditorView().fologSheet() }
        .onAppear { profile = .load(userID: social.userID) }
    }

    // The first screen is the stage itself: the same cobalt, glass and yellow as the home screen.
    private var introduction: some View {
        GeometryReader { geometry in
            let minimumWidth: CGFloat = horizontalSizeClass == .regular ? 600 : 700
            ViewThatFits(in: .vertical) {
                if geometry.size.width >= minimumWidth && !typeSize.isAccessibilitySize {
                    wideLayout
                }
                layout(showcaseHeight: typeSize.isAccessibilitySize ? 180 : 360)
                layout(showcaseHeight: 240)
                layout(showcaseHeight: nil)
                compactLayout
            }
            .padding(.horizontal, Space.xl)
            .padding(.top, Space.xs)
            .padding(.bottom, Space.sm)
            .readableContent(maxWidth: geometry.size.width >= minimumWidth && !typeSize.isAccessibilitySize ? 1080 : 640)
            .frame(maxHeight: .infinity)
        }
        .background { StageField(animated: animating).ignoresSafeArea() }
        .fontDesign(.rounded)
        .foregroundStyle(.white)
        // Dark only inside this screen: a preferred scheme would leak into the sheet that opened it.
        .environment(\.colorScheme, .dark)
        .statusBarHidden()
    }

    private func advanceFromIntroduction() {
        if includesSetup { setupStep = 1 } else { done() }
    }

    private var setupPage: some View {
        VStack(alignment: .leading, spacing: Space.lg) {
            HStack(spacing: Space.md) {
                Button { setupStep -= 1 } label: {
                    Image(systemName: "chevron.left").font(.body.bold()).frame(width: 44, height: 44).glass(interactive: true, in: Circle())
                }.buttonStyle(.plain).accessibilityLabel("戻る")
                StepBars(count: 3, index: setupStep)
            }
            StepContent {
                VStack(alignment: .leading, spacing: Space.lg) {
                    if setupStep == 1 { modelStep } else { profileStep }
                }
            }
            // One way forward per step: continue once ready, or leave it for later.
            if setupStep == 1 && !installer.installed {
                Button("あとで") { setupStep = 2 }
                    .frame(maxWidth: .infinity, minHeight: 52).contentShape(.rect)
                    .accessibilityIdentifier("onboardingSkip")
            } else {
                Button(setupStep == 1 ? "次へ" : "はじめる") {
                    if setupStep == 1 { setupStep = 2 } else { done() }
                }.buttonStyle(setupStep == 1 ? AnyButtonStyle(PrimaryButton()) : AnyButtonStyle(ShutterButton()))
                    .accessibilityIdentifier("onboardingNext")
            }
        }.padding(.horizontal, Space.xl).padding(.top, Space.xs).padding(.bottom, Space.sm).readableContent().background(Palette.background)
            .tint(Palette.interactive)
    }

    @ViewBuilder private var modelStep: some View {
        Text("AIが教科をメモ").font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
        StageCard(padding: Space.lg) {
            HStack {
                Image(systemName: installer.installed ? "checkmark" : "sparkles").font(.title2.bold()).foregroundStyle(Palette.onYellow)
                    .frame(width: 56, height: 56).background(Palette.yellow, in: Circle()).accessibilityHidden(true)
                Spacer()
                Text(installer.installed ? "準備OK" : "約" + ByteCountFormatter.string(fromByteCount: installer.choice.bytes, countStyle: .file))
                    .font(.caption.bold()).padding(.horizontal, Space.sm).padding(.vertical, Space.xs)
                    .background(.white.opacity(0.18), in: Capsule())
            }
            Text("撮っているあいだ、教科や作業を自動で記録します。").font(.headline).padding(.top, Space.xs)
                .fixedSize(horizontal: false, vertical: true)
            Text("判定はこのiPhoneの中で行います。").font(.subheadline).foregroundStyle(.white.opacity(0.75))
            if installer.downloading {
                ProgressView(value: installer.progress).tint(Palette.yellow).padding(.top, Space.xs)
                HStack {
                    Text(installer.status).font(.caption)
                    Spacer()
                    Button("中断") { installer.cancel() }.font(.caption.bold()).tapTarget()
                }
            } else if !installer.installed {
                Button(installer.errorMessage == nil ? "ダウンロード" : "もう一度") { installer.install() }
                    .buttonStyle(SolidButton(tint: .white, ink: Palette.cobalt)).padding(.top, Space.xs)
                    .accessibilityIdentifier("onboardingDownload")
            }
            if let error = installer.errorMessage {
                Text(error).font(.caption).foregroundStyle(.white.opacity(0.8))
            }
        }
        if !installer.installed {
            Text("撮りはじめる前に必要です。Wi-Fiがおすすめ。")
                .font(.footnote).foregroundStyle(Palette.secondary)
        }
    }

    @ViewBuilder private var profileStep: some View {
        Text("名前とカラー").font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
        StageCard(padding: Space.lg) {
            VStack(spacing: Space.sm) {
                ProfileAvatar(name: profile.name.isEmpty ? "?" : profile.name, style: profile.avatar, size: 104)
                    .environment(\.colorScheme, .light)
                    .overlay(Circle().strokeBorder(.white, lineWidth: 4))
                Text(profile.name.isEmpty ? "まだ名前なし" : profile.name).font(.title2.bold()).lineLimit(1).minimumScaleFactor(0.6)
                    .foregroundStyle(.white.opacity(profile.name.isEmpty ? 0.6 : 1))
            }.frame(maxWidth: .infinity).accessibilityElement(children: .ignore)
                .accessibilityLabel(profile.name.isEmpty ? "まだ名前なし" : profile.name)
            Button { editingProfile = true } label: {
                Label(profile.name.isEmpty ? "プロフィールをつくる" : "変える", systemImage: "pencil")
            }.buttonStyle(SolidButton(tint: .white, ink: Palette.cobalt)).padding(.top, Space.xs)
                .accessibilityIdentifier("onboardingProfile")
        }
        Text("友だちに見える名前です。あとで変えられます。")
            .font(.footnote).foregroundStyle(Palette.secondary)
    }

    private var compactLayout: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            HStack(spacing: Space.sm) {
                featurePicker
                motionButton
            }
            Text(feature.title).font(.title2.bold())
                .accessibilityAddTraits(.isHeader)
                .fixedSize(horizontal: false, vertical: true)
            startButton
        }
    }

    private var wideLayout: some View {
        VStack(spacing: Space.md) {
            header
            HStack(spacing: 28) {
                showcase.frame(maxWidth: .infinity, maxHeight: .infinity)
                VStack(alignment: .leading, spacing: Space.lg) {
                    featureDescription
                    featurePicker
                    startButton
                }.frame(maxWidth: .infinity)
            }
        }
    }

    private func layout(showcaseHeight: CGFloat?) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Spacer(minLength: Space.sm)
            if let height = showcaseHeight {
                showcase
                    .frame(height: height)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, -12)
                Spacer(minLength: Space.md)
            }
            featureDescription.padding(.bottom, Space.lg)
            featurePicker
            Spacer(minLength: Space.lg)
            startButton
        }
    }

    private var featureDescription: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Text(feature.title)
                .font(.system(.largeTitle, design: .rounded, weight: .black))
                .tracking(-1)
                .accessibilityAddTraits(.isHeader)
            Text(typeSize.isAccessibilitySize ? feature.accessibleDetail : feature.detail)
                .font(.body.weight(.medium))
                .foregroundStyle(.white.opacity(0.8))
                .lineSpacing(4)
                .fixedSize(horizontal: false, vertical: true)
        }
        .id(feature)
        .transition(.opacity)
    }

    private var startButton: some View {
        Button(action: advanceFromIntroduction) {
            HStack(spacing: 8) {
                Text(includesSetup ? "次へ" : "はじめる")
                Image(systemName: "arrow.right").font(.body.bold())
            }
        }
        .buttonStyle(ShutterButton())
        .accessibilityIdentifier("finishOnboarding")
    }

    private var header: some View {
        HStack(spacing: 10) {
            Image("BrandIcon").resizable().frame(width: 36, height: 36)
                .clipShape(.rect(cornerRadius: 10))
                .accessibilityHidden(true)
            Text("FoLog").font(.system(.title2, design: .rounded, weight: .black)).tracking(-0.8)
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            Spacer()
            motionButton
        }
    }

    private var motionButton: some View {
        Button { paused.toggle() } label: {
            Image(systemName: paused ? "play.fill" : "pause.fill")
                .font(.footnote.bold())
                .contentTransition(reduceMotion ? .opacity : .symbolEffect(.replace))
                .frame(width: 44, height: 44)
                .glass(interactive: true, in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(paused ? "アニメーションを再生" : "アニメーションを停止")
        .accessibilityIdentifier("welcomeMotion")
    }

    @ViewBuilder private var featurePicker: some View {
        if typeSize.isAccessibilitySize {
            Menu {
                ForEach(WelcomeFeature.allCases, id: \.self) { item in
                    Button(item.label) { select(item) }
                }
            } label: {
                HStack {
                    Text(feature.label).font(.headline)
                    Spacer()
                    Image(systemName: "chevron.up.chevron.down").font(.body.bold())
                }
                .padding(.horizontal, Space.lg).padding(.vertical, Space.sm)
                .glass(interactive: true)
            }
            .foregroundStyle(.white)
            .accessibilityLabel("紹介する機能")
            .accessibilityValue(feature.label)
        } else {
            // The same lens as the duration picker on the home screen.
            HStack(spacing: 0) {
                ForEach(WelcomeFeature.allCases, id: \.self) { item in
                    Button {
                        select(item)
                    } label: {
                        Text(item.label)
                            .font(.subheadline.bold())
                            .foregroundStyle(feature == item ? Palette.onYellow : .white.opacity(0.82))
                            .frame(maxWidth: .infinity, minHeight: 48)
                            .background {
                                if feature == item {
                                    Capsule().fill(Palette.yellow).matchedGeometryEffect(id: "welcomeSelection", in: selection)
                                }
                            }
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("welcomeFeature\(item.rawValue)")
                    .accessibilityAddTraits(feature == item ? .isSelected : [])
                }
            }
            .padding(4)
            .glass()
            .sensoryFeedback(.selection, trigger: feature)
        }
    }

    private func select(_ item: WelcomeFeature) {
        withAnimation(reduceMotion ? nil : .spring(response: 0.4, dampingFraction: 0.82)) {
            feature = item
        }
    }

    private var showcase: some View {
        GeometryReader { geometry in
            showcaseCanvas
                .scaleEffect(min(geometry.size.width / 350, geometry.size.height / 340))
                .position(x: geometry.size.width / 2, y: geometry.size.height / 2)
        }
        // Swipe across the sample to move between the three.
        .contentShape(.rect)
        .gesture(DragGesture(minimumDistance: 24).onEnded { gesture in
            guard abs(gesture.translation.width) > abs(gesture.translation.height) else { return }
            let next = feature.rawValue + (gesture.translation.width < 0 ? 1 : -1)
            if let item = WelcomeFeature(rawValue: next) { select(item) }
        })
        .accessibilityIdentifier("welcomeShowcase")
    }

    private var showcaseCanvas: some View {
        // These are local demonstrations. They never start a session, use the camera,
        // download a model, or publish presence.
        Group {
            switch feature {
            case .timer: WelcomeClipDemo(day: false, animating: animating)
            case .records: WelcomeClipDemo(day: true, animating: animating)
            case .friends: WelcomeFriendsDemo(animating: animating)
            }
        }
        .modifier(WelcomeFloat(active: animating, distance: 6))
        .id(feature)
        .transition(reduceMotion ? .opacity : .asymmetric(insertion: .scale(scale: 0.86).combined(with: .opacity), removal: .opacity))
        .frame(width: 350, height: 340)
    }
}

// Lets one call site choose between two button styles.
struct AnyButtonStyle: ButtonStyle {
    private let body: (Configuration) -> AnyView
    init<S: ButtonStyle>(_ style: S) { body = { AnyView(style.makeBody(configuration: $0)) } }
    func makeBody(configuration: Configuration) -> some View { body(configuration) }
}

private struct WelcomeFloat: ViewModifier {
    let active: Bool
    var distance: CGFloat = 5

    func body(content: Content) -> some View {
        if active {
            content.phaseAnimator([false, true]) { view, up in
                view.offset(y: up ? -distance : distance)
            } animation: { _ in .easeInOut(duration: 2.8) }
        } else { content }
    }
}

private struct WelcomeFriendsDemo: View {
    let animating: Bool

    var body: some View {
        GlassEffectContainer {
            ZStack {
                friend(name: "あお", initial: "あ", color: Palette.peach, activity: "勉強してる", emoji: "✏️", size: 124)
                    .offset(x: -64, y: -52)
                friend(name: "はる", initial: "は", color: Palette.sky, activity: "読書してる", emoji: "📖", size: 104)
                    .offset(x: 72, y: 56)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("友だちの画面のサンプル。あお、勉強してる。はる、読書してる。")
    }

    private func friend(name: String, initial: String, color: Color, activity: String, emoji: String, size: CGFloat) -> some View {
        VStack(spacing: 8) {
            Text(initial).font(.system(size: size * 0.4, weight: .bold, design: .rounded))
                .foregroundStyle(Palette.onTint)
                .frame(width: size, height: size)
                .background(color, in: Circle())
                .padding(5).overlay(Circle().strokeBorder(Palette.yellow, lineWidth: 4))
                .overlay(alignment: .bottomTrailing) {
                    Text(emoji).font(.system(size: size * 0.26)).frame(width: size * 0.42, height: size * 0.42)
                        .background(.white, in: Circle())
                }
            Text(name).font(.headline).foregroundStyle(.white)
            Text(activity).font(.caption.bold()).foregroundStyle(.white)
                .padding(.horizontal, 14).padding(.vertical, 8)
                .glass()
        }
    }
}

#Preview {
    WelcomeView {}
}
