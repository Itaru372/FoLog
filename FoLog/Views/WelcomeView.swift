import SwiftUI

private enum WelcomeFeature: Int, CaseIterable {
    case timer, records, friends

    var label: String {
        switch self { case .timer: "記録"; case .records: "振り返り"; case .friends: "友だち" }
    }
    var title: String {
        switch self { case .timer: "動画を残す"; case .records: "まとめて見る"; case .friends: "共有する" }
    }
    var detail: String {
        switch self {
        case .timer: "時間を選んで、手元を撮影。"
        case .records: "1回の動画も、1日分も。"
        case .friends: "好きな動画を、送りたい相手へ。"
        }
    }
    var accessibleDetail: String {
        switch self {
        case .timer: "時間を選んで撮影。"
        case .records: "1回の動画も、1日分も。"
        case .friends: "好きな動画を共有。"
        }
    }
}

struct WelcomeView: View {
    var includesSetup = false
    let done: () -> Void
    @Environment(AIModelInstaller.self) private var installer
    @State private var setupStep = 0
    @State private var editingProfile = false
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
        .sheet(isPresented: $editingProfile) { ProfileEditorView().fologSheet() }
    }

    private var introduction: some View {
        GeometryReader { geometry in
            let minimumWidth: CGFloat = horizontalSizeClass == .regular ? 600 : 700
            ViewThatFits(in: .vertical) {
                if geometry.size.width >= minimumWidth && !typeSize.isAccessibilitySize {
                    wideLayout
                }
                layout(showcaseHeight: typeSize.isAccessibilitySize ? 180 : 320)
                layout(showcaseHeight: 220)
                layout(showcaseHeight: nil)
                compactLayout
            }
            .padding(.horizontal, Space.xl)
            .padding(.top, Space.xs)
            .padding(.bottom, Space.sm)
            .readableContent(maxWidth: geometry.size.width >= minimumWidth && !typeSize.isAccessibilitySize ? 1080 : 640)
            .frame(maxHeight: .infinity)
        }
        .background(Palette.background)
        .fontDesign(.rounded)
        .foregroundStyle(Palette.ink)
        .tint(Palette.interactive)
    }

    private func advanceFromIntroduction() {
        if includesSetup { setupStep = 1 } else { done() }
    }

    private var setupPage: some View {
        VStack(alignment: .leading, spacing: Space.lg) {
            HStack {
                Button("戻る", systemImage: "chevron.left") { setupStep -= 1 }
                Spacer()
                Text("\(setupStep + 1) / 3").font(.caption.bold()).monospacedDigit().foregroundStyle(Palette.secondary)
            }.frame(minHeight: 44)
            StepContent {
                VStack(alignment: .leading, spacing: Space.lg) {
                    Text(setupStep == 1 ? "AI自動分類" : "プロフィール")
                        .font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
                    if setupStep == 1 {
                        Text("撮影中の教科や活動を、自動で記録します。")
                            .foregroundStyle(Palette.secondary)
                        Card {
                            Label(installer.installed ? "準備完了" : "AI自動分類", systemImage: installer.installed ? "checkmark.circle.fill" : "sparkles")
                                .font(.title2.bold())
                            Text("約" + ByteCountFormatter.string(fromByteCount: installer.choice.bytes, countStyle: .file))
                                .font(.subheadline).foregroundStyle(Palette.secondary)
                            if installer.downloading {
                                ProgressView(value: installer.progress).padding(.top, Space.sm)
                                Text(installer.status).font(.caption)
                                Button("中断する") { installer.cancel() }.tapTarget()
                            } else if !installer.installed {
                                Button(installer.errorMessage == nil ? "ダウンロード" : "もう一度試す") { installer.install() }
                                    .buttonStyle(SolidButton()).padding(.top, Space.sm)
                                    .accessibilityIdentifier("onboardingDownload")
                            }
                            if let error = installer.errorMessage {
                                Text(error).font(.caption).foregroundStyle(Palette.secondary)
                            }
                        }
                        Text("開始する前にインストールが必要です。")
                            .font(.footnote).foregroundStyle(Palette.secondary)
                    } else {
                        Text("名前と色を選べます。あとから変更できます。")
                            .foregroundStyle(Palette.secondary)
                        Button { editingProfile = true } label: {
                            Label("プロフィールを設定", systemImage: "person.crop.circle")
                        }.buttonStyle(SecondaryButton()).accessibilityIdentifier("onboardingProfile")
                    }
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
                }.buttonStyle(PrimaryButton()).accessibilityIdentifier("onboardingNext")
            }
        }.padding(Space.xl).readableContent().background(Palette.background)
            .tint(Palette.interactive)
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
            featureDescription.padding(.bottom, Space.xl)
            featurePicker
            Spacer(minLength: Space.lg)
            startButton
        }
    }

    private var featureDescription: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            Text(feature.title)
                .font(.largeTitle.bold())
                .tracking(-1)
                .accessibilityAddTraits(.isHeader)
            Text(typeSize.isAccessibilitySize ? feature.accessibleDetail : feature.detail)
                .font(.body)
                .foregroundStyle(Palette.secondary)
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
        .buttonStyle(PrimaryButton())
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
            Text("使い方").font(.caption).foregroundStyle(Palette.secondary).dynamicTypeSize(...DynamicTypeSize.xxLarge)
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
            .foregroundStyle(Palette.ink)
            .accessibilityLabel("紹介する機能")
            .accessibilityValue(feature.label)
        } else {
            GlassEffectContainer {
                HStack(spacing: 4) {
                    ForEach(WelcomeFeature.allCases, id: \.self) { item in
                        Button {
                            select(item)
                        } label: {
                            featureLabel(item)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("welcomeFeature\(item.rawValue)")
                        .accessibilityAddTraits(feature == item ? .isSelected : [])
                    }
                }
                .padding(5)
                .background(Palette.surface, in: Capsule())
            }
        }
    }

    private func select(_ item: WelcomeFeature) {
        withAnimation(reduceMotion ? nil : .spring(response: 0.5, dampingFraction: 0.8)) {
            feature = item
        }
    }

    @ViewBuilder private func featureLabel(_ item: WelcomeFeature) -> some View {
        let label = Text(item.label)
            .font(.subheadline.bold())
            .frame(maxWidth: .infinity, minHeight: 48)
            .contentShape(Capsule())
        if feature == item {
            label.foregroundStyle(Palette.onYellow)
                .glass(tint: Palette.yellow, interactive: true)
                .glassEffectID("welcomeSelection", in: selection)
        } else { label.foregroundStyle(Palette.secondary) }
    }

    private var showcase: some View {
        GeometryReader { geometry in
            showcaseCanvas
                .scaleEffect(min(geometry.size.width / 350, geometry.size.height / 340))
                .position(x: geometry.size.width / 2, y: geometry.size.height / 2)
        }
        .accessibilityIdentifier("welcomeShowcase")
    }

    private var showcaseCanvas: some View {
        // These are local demonstrations. They never start a session, use the camera,
        // download a model, or publish presence.
        ZStack {
            StageField(animated: animating)
                .frame(width: 268, height: 300).clipShape(.rect(cornerRadius: 48))
                .rotationEffect(.degrees(-5))
                .modifier(WelcomeFloat(active: animating, distance: 6))
            Group {
                switch feature {
                case .timer: WelcomeClipDemo(day: false, animating: animating)
                case .records: WelcomeClipDemo(day: true, animating: animating)
                case .friends: WelcomeFriendsDemo(animating: animating)
                }
            }
            .id(feature)
            .transition(reduceMotion ? .opacity : .asymmetric(insertion: .scale(scale: 0.88).combined(with: .opacity), removal: .opacity))
        }
        .frame(width: 350, height: 340)
    }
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
                friend(name: "あお", initial: "あ", color: Palette.peach, activity: "勉強中", symbol: "pencil", up: true)
                    .offset(x: -62, y: -52)
                friend(name: "はる", initial: "は", color: Palette.sky, activity: "読書中", symbol: "book.closed", up: false)
                    .offset(x: 64, y: 44)
            }
        }
        .environment(\.colorScheme, .dark)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("友だちの画面のサンプル。あお、勉強中。はる、読書中。共有する記録は自分で選べます。")
    }

    private func friend(name: String, initial: String, color: Color, activity: String, symbol: String, up: Bool) -> some View {
        VStack(spacing: 10) {
            Text(initial).font(.system(size: 35, weight: .bold, design: .rounded))
                .foregroundStyle(Palette.onTint)
                .frame(width: 90, height: 90)
                .background(color, in: Circle())
                .overlay(Circle().strokeBorder(Palette.yellow, lineWidth: 4))
            Text(name).font(.headline).foregroundStyle(.white)
            Label(activity, systemImage: symbol).font(.caption.bold()).foregroundStyle(.white)
                .padding(.horizontal, 14).padding(.vertical, 10)
                .glass()
        }
        .modifier(WelcomeFloat(active: animating, distance: up ? 6 : -6))
    }
}

#Preview {
    WelcomeView {}
}
