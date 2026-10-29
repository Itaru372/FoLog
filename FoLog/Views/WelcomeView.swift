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
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.colorScheme) private var colorScheme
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
                layout(showcaseHeight: typeSize.isAccessibilitySize ? 180 : 300)
                layout(showcaseHeight: 220)
                layout(showcaseHeight: nil)
                compactLayout
            }
            .padding(.horizontal, 28)
            .padding(.top, 8)
            .padding(.bottom, 12)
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
        VStack(alignment: .leading, spacing: 20) {
            HStack {
                Button("戻る", systemImage: "chevron.left") { setupStep -= 1 }
                Spacer()
                Text("\(setupStep + 1) / 3").monospacedDigit().foregroundStyle(Palette.secondary)
            }.frame(minHeight: 44)
            StepContent {
                VStack(alignment: .leading, spacing: 20) {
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
                                ProgressView(value: installer.progress).padding(.top, 12)
                                Text(installer.status).font(.caption)
                                Button("中断する") { installer.cancel() }.frame(minHeight: 44)
                            } else if !installer.installed {
                                Button(installer.errorMessage == nil ? "ダウンロード" : "もう一度試す") { installer.install() }
                                    .buttonStyle(PrimaryButton()).padding(.top, 12)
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
            VStack(spacing: 8) {
                Button(setupStep == 1 ? "次へ" : "はじめる") {
                    if setupStep == 1 { setupStep = 2 } else { done() }
                }.buttonStyle(PrimaryButton()).accessibilityIdentifier("onboardingNext")
                Button("あとで") {
                    if setupStep == 1 {
                        setupStep = 2
                    } else { done() }
                }.frame(maxWidth: .infinity, minHeight: 44).accessibilityIdentifier("onboardingSkip")
            }
        }.padding(24).readableContent().background(Palette.background)
            .tint(Palette.interactive)
    }

    private var compactLayout: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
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
        VStack(spacing: 16) {
            header
            HStack(spacing: 28) {
                showcase.frame(maxWidth: .infinity, maxHeight: .infinity)
                VStack(alignment: .leading, spacing: 20) {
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
            Spacer(minLength: 12)
            if let height = showcaseHeight {
                showcase
                    .frame(height: height)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, -12)
                Spacer(minLength: 16)
            }
            featureDescription.padding(.bottom, 24)
            featurePicker
            Spacer(minLength: 20)
            startButton
        }
    }

    private var featureDescription: some View {
        VStack(alignment: .leading, spacing: 12) {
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

    @ViewBuilder private var startButton: some View {
        if #available(iOS 26, *), !reduceTransparency {
            Button(action: advanceFromIntroduction) { startLabel }
                .buttonStyle(.glassProminent)
                .buttonBorderShape(.capsule)
                .tint(Palette.coral)
                .accessibilityIdentifier("finishOnboarding")
        } else {
            Button(action: advanceFromIntroduction) { startLabel }
                .buttonStyle(PrimaryButton())
                .accessibilityIdentifier("finishOnboarding")
        }
    }

    private var startLabel: some View {
        HStack(spacing: 8) {
            Text(includesSetup ? "次へ" : "はじめる")
            Image(systemName: "arrow.right").font(.body.bold())
        }
        .font(.title3.bold())
        .frame(maxWidth: .infinity, minHeight: 52)
    }

    private var header: some View {
        HStack(spacing: 10) {
            Image("BrandIcon").resizable().frame(width: 36, height: 36)
                .clipShape(RoundedRectangle(cornerRadius: 11))
                .accessibilityHidden(true)
            Text("FoLog").font(.system(size: 24, weight: .heavy, design: .rounded)).tracking(-0.8)
            Spacer()
            Text("使い方").font(.caption).foregroundStyle(Palette.secondary).dynamicTypeSize(...DynamicTypeSize.xxLarge)
            motionButton
        }
    }

    private var motionButton: some View {
        Button { paused.toggle() } label: {
            Image(systemName: paused ? "play.fill" : "pause.fill")
                .font(.system(size: 13, weight: .bold))
                .frame(width: 44, height: 44)
                .modifier(WelcomeGlass(interactive: true))
                .contentTransition(reduceMotion ? .opacity : .symbolEffect(.replace))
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
                .padding(.horizontal, 20).padding(.vertical, 12)
                .modifier(WelcomeGlass(interactive: true))
            }
            .foregroundStyle(Palette.ink)
            .accessibilityLabel("紹介する機能")
            .accessibilityValue(feature.label)
        } else { GlassControls {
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
        } }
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
            if #available(iOS 26, *), !reduceTransparency {
                label.glassEffect(.regular.tint(Palette.peach.opacity(0.35)).interactive())
                    .glassEffectID("welcomeSelection", in: selection)
                    .foregroundStyle(Palette.ink)
            } else {
                label.background(Palette.background, in: Capsule())
                    .matchedGeometryEffect(id: "welcomeSelection", in: selection)
                    .foregroundStyle(Palette.ink)
            }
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
            Circle().fill(Palette.butter.opacity(colorScheme == .dark ? 0.13 : 0.55))
                .frame(width: 280, height: 280)
                .offset(x: 30, y: -12)
                .modifier(WelcomeFloat(active: animating, distance: 7))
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

private struct WelcomeGlass: ViewModifier {
    var tint: Color = .clear
    var interactive = false
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        if #available(iOS 26, *), !reduceTransparency {
            content.glassEffect(.regular.tint(tint).interactive(interactive), in: .capsule)
        } else {
            content.background(Palette.surface, in: Capsule())
                .overlay(Capsule().strokeBorder(Palette.line))
        }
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

private struct WelcomeTimerDemo: View {
    let animating: Bool
    @State private var seconds = 0
    @State private var appeared = false

    var body: some View {
        GlassControls {
            ZStack {
                Image("SunMark").resizable().scaledToFit()
                    .frame(width: 68, height: 68)
                    .rotationEffect(.degrees(-12))
                    .offset(x: -122, y: -102)
                    .modifier(WelcomeFloat(active: animating, distance: 9))
                ZStack {
                    Circle().fill(Palette.background)
                        .shadow(color: Palette.coral.opacity(0.1), radius: 24, y: 12)
                    Circle().stroke(Palette.coral.opacity(0.12), lineWidth: 11)
                    Circle().trim(from: 0, to: appeared ? 0.82 - Double(seconds) / 1500 : 0.02)
                        .stroke(Palette.coral, style: StrokeStyle(lineWidth: 11, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    VStack(spacing: 12) {
                        HStack(spacing: 5) {
                            Circle().fill(Palette.coral).frame(width: 6, height: 6)
                            Text("記録中").font(.caption.bold()).foregroundStyle(Palette.secondary)
                        }
                        Text(timeLabel(Double(1500 - seconds)))
                            .font(.system(size: 56, weight: .bold, design: .rounded))
                            .tracking(-2).monospacedDigit()
                            .contentTransition(.numericText(countsDown: true))
                        Text("英語 · 25分").font(.subheadline.weight(.medium)).foregroundStyle(Palette.secondary)
                    }
                }
                .frame(width: 250, height: 250)
                .rotationEffect(.degrees(-6))
                Label("カメラなしでも使える", systemImage: "timer")
                    .font(.subheadline.bold())
                    .padding(.horizontal, 18).padding(.vertical, 15)
                    .modifier(WelcomeGlass(tint: Palette.peach.opacity(0.4)))
                    .rotationEffect(.degrees(-4))
                    .offset(x: 26, y: 125)
                    .modifier(WelcomeFloat(active: animating))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("タイマーの操作イメージ。英語、25分。カメラなしでも時間を記録できます。")
        .onAppear { withAnimation(animating ? .spring(duration: 1.2, bounce: 0.12) : nil) { appeared = true } }
        .task(id: animating) {
            guard animating else { return }
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(1)) } catch { return }
                withAnimation(.easeInOut(duration: 0.3)) { seconds = (seconds + 1) % 20 }
            }
        }
    }
}

private struct WelcomeRecordDemo: View {
    let animating: Bool
    @State private var appeared = false
    private let bars: [CGFloat] = [0.3, 0.58, 0.44, 0.8, 0.63, 0.94, 0.72]

    var body: some View {
        GlassControls {
            ZStack {
                RoundedRectangle(cornerRadius: 32).fill(Palette.peach)
                    .frame(width: 268, height: 275).rotationEffect(.degrees(8)).offset(x: 9, y: -7)
                VStack(alignment: .leading, spacing: 17) {
                    HStack {
                        Image(systemName: "book.closed.fill").foregroundStyle(Palette.interactive)
                        Text("英語").font(.headline)
                        Spacer()
                        Text("記録のサンプル").font(.caption2).foregroundStyle(Palette.secondary)
                    }
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text("25").font(.system(size: 48, weight: .bold, design: .rounded)).tracking(-2)
                        Text("分").font(.headline)
                        Spacer()
                        VStack(alignment: .trailing, spacing: 4) {
                            Text("集中の推定").font(.caption).foregroundStyle(Palette.secondary)
                            Text("76%").font(.title3.bold()).foregroundStyle(Palette.interactive)
                        }
                    }
                    HStack(alignment: .bottom, spacing: 8) {
                        ForEach(bars.indices, id: \.self) { index in
                            Capsule().fill(index == 5 ? Palette.coral : Palette.peach)
                                .frame(height: appeared ? 60 * bars[index] : 4)
                                .frame(maxWidth: .infinity)
                                .animation(animating ? .spring(duration: 0.8, bounce: 0.2).delay(Double(index) * 0.07) : nil, value: appeared)
                        }
                    }.frame(height: 60, alignment: .bottom)
                    HStack {
                        Text("集中の実感").font(.caption).foregroundStyle(Palette.secondary)
                        Spacer()
                        Text("4 / 5").font(.subheadline.bold())
                    }
                }
                .padding(24).frame(width: 284)
                .background(Palette.background, in: RoundedRectangle(cornerRadius: 32))
                .overlay(RoundedRectangle(cornerRadius: 32).strokeBorder(Palette.line))
                .shadow(color: Palette.coral.opacity(0.08), radius: 22, y: 12)
                .rotationEffect(.degrees(-4))
                Label("記録しました", systemImage: "checkmark.circle.fill")
                    .font(.subheadline.bold()).foregroundStyle(Palette.interactive)
                    .padding(.horizontal, 20).padding(.vertical, 15)
                    .modifier(WelcomeGlass(tint: Palette.butter.opacity(0.45)))
                    .offset(x: 44, y: 138)
                    .modifier(WelcomeFloat(active: animating))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("記録のサンプル。英語25分、集中の推定76パーセント、自分の集中の実感4、5段階中。")
        .onAppear { appeared = true }
    }
}

private struct WelcomeFriendsDemo: View {
    let animating: Bool

    var body: some View {
        GlassControls {
            ZStack {
                Text("表示のサンプル").font(.caption2).foregroundStyle(Palette.secondary).offset(y: -148)
                Circle().stroke(Palette.coral.opacity(0.16), style: StrokeStyle(lineWidth: 1.5, dash: [4, 7]))
                    .frame(width: 238, height: 238)
                Image("SunMark").resizable().scaledToFit().frame(width: 56, height: 56)
                    .offset(x: 126, y: -114)
                    .modifier(WelcomeFloat(active: animating, distance: 8))
                friend(name: "あお", initial: "あ", color: Palette.peach, activity: "勉強中", symbol: "pencil", delay: 0)
                    .offset(x: -77, y: -58)
                friend(name: "はる", initial: "は", color: Palette.sky, activity: "読書中", symbol: "book.closed", delay: 1)
                    .offset(x: 80, y: 28)
                Label("友だちの活動がわかる", systemImage: "person.2.fill")
                    .font(.subheadline.bold())
                    .padding(.horizontal, 20).padding(.vertical, 15)
                    .modifier(WelcomeGlass(tint: Palette.mint.opacity(0.35)))
                    .rotationEffect(.degrees(-4))
                    .offset(x: -6, y: 133)
                    .modifier(WelcomeFloat(active: animating, distance: 4))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("友だちの画面のサンプル。あお、勉強中。はる、読書中。共有する記録は自分で選べます。")
    }

    private func friend(name: String, initial: String, color: Color, activity: String, symbol: String, delay: Double) -> some View {
        VStack(spacing: 10) {
            Text(initial).font(.system(size: 35, weight: .bold, design: .rounded))
                .foregroundStyle(.black.opacity(0.8))
                .frame(width: 90, height: 90)
                .background(color, in: Circle())
                .overlay(alignment: .bottomTrailing) {
                    Circle().fill(.green).frame(width: 17, height: 17)
                        .overlay(Circle().stroke(Palette.background, lineWidth: 3))
                }
            Text(name).font(.headline)
            Label(activity, systemImage: symbol).font(.caption.bold())
                .padding(.horizontal, 14).padding(.vertical, 10)
                .modifier(WelcomeGlass())
        }
        .modifier(WelcomeFloat(active: animating, distance: delay == 0 ? 6 : -6))
    }
}

#Preview {
    WelcomeView {}
}
