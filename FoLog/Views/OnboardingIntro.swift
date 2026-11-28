import SwiftUI

enum IntroBeat: Int, CaseIterable {
    case shoot, keep, friends

    static let length = 5.6
    // When a beat's small story moves on, in seconds from its start.
    static let cues = [0.55, 2.1]

    var headline: String {
        switch self {
        case .shoot: "置いて、\n撮るだけ。"
        case .keep: "25分が、\n10秒の動画に。"
        case .friends: "友だちの「いま」が\n見える。"
        }
    }
    var detail: String {
        switch self {
        case .shoot: "時間をえらんで、スマホを手元に向ける。"
        case .keep: "1回ぶんも、1日ぶんも、あとで見返せる。"
        case .friends: "伝わるのは「勉強してる」まで。動画は自分で送るときだけ。"
        }
    }
    // What the sample shows, for VoiceOver.
    var sample: String {
        switch self {
        case .shoot: "サンプル。机の上を撮りながら25分を数えている。"
        case .keep: "サンプル。撮った動画が、1回ぶんと1日ぶんで残っている。"
        case .friends: "サンプル。あおは勉強してる。はるは読書してる。"
        }
    }
    var next: IntroBeat { IntroBeat(rawValue: (rawValue + 1) % Self.allCases.count) ?? .shoot }
    var previous: IntroBeat { IntroBeat(rawValue: (rawValue + Self.allCases.count - 1) % Self.allCases.count) ?? .shoot }
}

// A clock that can be held. The beat's bar, its timer and its cues all read the same time.
struct Playhead: Equatable {
    private var banked = 0.0
    private var since: Date?

    func time(at date: Date = .now) -> Double {
        banked + (since.map { max(0, date.timeIntervalSince($0)) } ?? 0)
    }
    mutating func hold() { banked = time(); since = nil }
    mutating func run() { if since == nil { since = .now } }
    // A beat opened while nothing moves is shown finished.
    mutating func restart(running: Bool) {
        banked = running ? 0 : IntroBeat.length
        since = running ? .now : nil
    }
}

// Three beats that play by themselves like a story: tap the sample to move, or just watch.
struct OnboardingIntro: View {
    let paused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @ScaledMetric(relativeTo: .largeTitle) private var headlineSize: CGFloat = 38
    @State private var beat = IntroBeat.shoot
    @State private var cue = 0
    @State private var playhead = Playhead()
    @State private var touches = 0
    @State private var shown = false

    private struct Playback: Hashable {
        let beat: IntroBeat
        let playing: Bool
        let moving: Bool
    }
    // The beats keep taking turns unless held. With Reduce Motion they still do, but nothing inside them moves.
    private var playing: Bool { !paused && scenePhase == .active }
    private var moving: Bool { playing && !reduceMotion }

    var body: some View {
        let side = verticalSizeClass == .compact && !typeSize.isAccessibilitySize
        ViewThatFits(in: .vertical) {
            if side { sideLayout }
            stack(hero: 440)
            stack(hero: 350)
            stack(hero: 260)
            stack(hero: 180)
            stack(hero: nil)
            VStack(alignment: .leading, spacing: Space.sm) {
                bars
                HStack(spacing: Space.sm) { headline; Spacer(minLength: 0); nextBeatButton }
            }
        }
        .padding(.horizontal, Space.xl)
        .readableContent(maxWidth: side ? 1080 : 640)
        .frame(maxHeight: .infinity)
        .sensoryFeedback(.selection, trigger: touches)
        .task(id: Playback(beat: beat, playing: playing, moving: moving)) { await play() }
        .onAppear { shown = true }
    }

    // MARK: Layouts

    private func stack(hero height: CGFloat?) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            bars.rise(shown, 0)
            Spacer(minLength: Space.sm)
            if let height {
                hero.frame(height: height).frame(maxWidth: .infinity)
                Spacer(minLength: Space.md)
                words.rise(shown, 2)
            } else {
                HStack(spacing: Space.sm) {
                    words.rise(shown, 2)
                    nextBeatButton
                }
            }
            Spacer(minLength: Space.xs)
        }
    }

    private var sideLayout: some View {
        HStack(spacing: Space.xl) {
            hero.frame(maxWidth: .infinity, maxHeight: .infinity)
            VStack(alignment: .leading, spacing: Space.md) {
                bars
                Spacer(minLength: 0)
                words
                Spacer(minLength: 0)
            }.frame(maxWidth: .infinity)
        }
    }

    // MARK: Parts

    // Stories-style progress: the bar of the beat on screen fills as it plays.
    private var bars: some View {
        HStack(spacing: 6) {
            ForEach(IntroBeat.allCases, id: \.self) { item in
                Capsule().fill(.white.opacity(0.26))
                    .overlay(alignment: .leading) {
                        if item.rawValue < beat.rawValue { Capsule().fill(Palette.yellow) }
                        else if item == beat { BeatFill(playhead: playhead, running: playing) }
                    }
                    .frame(height: 4)
            }
        }
        .accessibilityHidden(true)
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            headline
            detail
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .id(beat)
        .transition(.blurReplace)
    }

    private var headline: some View {
        Text(beat.headline)
            .font(.system(size: headlineSize, weight: .black, design: .rounded)).tracking(-1)
            .lineLimit(2, reservesSpace: true).minimumScaleFactor(0.5)
            .dynamicTypeSize(...DynamicTypeSize.accessibility2)
            .accessibilityLabel(beat.headline.replacingOccurrences(of: "\n", with: ""))
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("introHeadline")
    }

    private var nextBeatButton: some View {
        Button { show(beat.next, touched: true) } label: {
            Image(systemName: "chevron.right")
                .font(.system(size: 17, weight: .semibold))
                .frame(width: 44, height: 44)
                .glass(interactive: true, in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("次の紹介へ")
        .accessibilityValue("\(beat.rawValue + 1) / \(IntroBeat.allCases.count)")
        .accessibilityAdjustableAction { show($0 == .increment ? beat.next : beat.previous, touched: true) }
        .accessibilityIdentifier("introNextBeat")
    }

    @ViewBuilder private var detail: some View {
        let text = Text(beat.detail).font(.body.weight(.medium)).foregroundStyle(.white.opacity(0.8)).lineSpacing(4)
        // Two lines are held so the sample above does not jump between beats.
        if typeSize.isAccessibilitySize { text.fixedSize(horizontal: false, vertical: true) }
        else { text.lineLimit(2, reservesSpace: true) }
    }

    private var hero: some View {
        GeometryReader { proxy in
            // Drawn at one size and scaled about its centre to whatever room there is.
            IntroHero(beat: beat, cue: cue, playhead: playhead, moving: moving)
                .scaleEffect(min(proxy.size.width / IntroHero.size.width, proxy.size.height / IntroHero.size.height))
                .frame(width: proxy.size.width, height: proxy.size.height)
            // The left edge goes back, like a story.
            .contentShape(.rect)
            .gesture(SpatialTapGesture().onEnded { tap in
                show(tap.location.x < proxy.size.width * 0.28 ? beat.previous : beat.next, touched: true)
            })
            .simultaneousGesture(DragGesture(minimumDistance: 24).onEnded { drag in
                guard abs(drag.translation.width) > abs(drag.translation.height) else { return }
                show(drag.translation.width < 0 ? beat.next : beat.previous, touched: true)
            })
        }
        .opacity(shown ? 1 : 0)
        .scaleEffect(shown || reduceMotion ? 1 : 0.86)
        .animation(reduceMotion ? .easeOut(duration: 0.2) : .spring(response: 0.7, dampingFraction: 0.78).delay(0.12), value: shown)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(beat.sample)
        .accessibilityValue("\(beat.rawValue + 1) / \(IntroBeat.allCases.count)")
        .accessibilityHint("次の紹介へ")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { show(beat.next, touched: true) }
        .accessibilityAdjustableAction { show($0 == .increment ? beat.next : beat.previous, touched: true) }
        .accessibilityIdentifier("introHero")
    }

    // MARK: Playing

    private func play() async {
        guard playing else { playhead.hold(); return }
        // A beat that was finished while held starts its turn again instead of leaving at once.
        if playhead.time() >= IntroBeat.length { playhead.restart(running: true) }
        playhead.run()
        if !moving { cue = IntroBeat.cues.count }
        for (index, time) in (IntroBeat.cues + [IntroBeat.length]).enumerated() {
            let wait = time - playhead.time()
            if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
            guard !Task.isCancelled else { return }
            if index < IntroBeat.cues.count {
                if cue <= index { withAnimation(.spring(response: 0.5, dampingFraction: 0.72)) { cue = index + 1 } }
            } else if !voiceOver {
                // With VoiceOver the beat waits to be moved by hand.
                show(beat.next, touched: false)
            }
        }
    }

    private func show(_ next: IntroBeat, touched: Bool) {
        withAnimation(reduceMotion ? nil : .spring(response: 0.62, dampingFraction: 0.84)) {
            beat = next
            cue = moving ? 0 : IntroBeat.cues.count
        }
        playhead.restart(running: playing)
        if touched { touches += 1 }
    }
}

private struct BeatFill: View {
    let playhead: Playhead
    let running: Bool

    var body: some View {
        TimelineView(.animation(paused: !running)) { context in
            let fraction = min(1, playhead.time(at: context.date) / IntroBeat.length)
            GeometryReader { proxy in
                Capsule().fill(Palette.yellow).frame(width: max(4, proxy.size.width * fraction))
            }
        }
    }
}

// MARK: - The sample

// One card plays every part: the viewfinder, the print it leaves behind, then it steps aside for friends.
// These are local demonstrations. They never start a session, use the camera or publish presence.
private struct IntroHero: View {
    static let size = CGSize(width: 340, height: 430)
    let beat: IntroBeat
    let cue: Int
    let playhead: Playhead
    let moving: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var printed: Bool { beat != .shoot }

    var body: some View {
        ZStack {
            friends
            backPrint(angle: -11, x: -30, y: 2, shade: 0.5)
            backPrint(angle: -4, x: -4, y: -4, shade: 0.26)
            card
            sticker
        }
        .frame(width: Self.size.width, height: Self.size.height)
        // An illustration keeps its proportions; the words under it scale instead.
        .dynamicTypeSize(.large)
    }

    private var photo: some View {
        Image("ClipPreview").resizable().scaledToFill().frame(width: 286, height: 390)
    }

    private var card: some View {
        photo
            .overlay {
                if !printed {
                    viewfinder.transition(.identity)
                }
            }
            .clipShape(.rect(cornerRadius: printed ? 24 : 40))
            .overlay { RoundedRectangle(cornerRadius: printed ? 24 : 40).strokeBorder(.white, lineWidth: printed ? 8 : 0) }
            .overlay {
                Image(systemName: "play.fill").font(.title.bold()).foregroundStyle(Palette.onYellow)
                    .frame(width: 80, height: 80).background(Palette.yellow, in: Circle())
                    .scaleEffect(beat == .keep ? 1 : 0.2).opacity(beat == .keep ? 1 : 0)
            }
            .shadow(color: .black.opacity(0.3), radius: 20, y: 12)
            .scaleEffect(beat == .shoot ? 1 : beat == .keep ? 0.84 : 0.36)
            .rotationEffect(.degrees(beat == .shoot ? 0 : beat == .keep ? 4 : -16))
            .offset(x: beat == .shoot ? 0 : beat == .keep ? 22 : -170, y: beat == .shoot ? 0 : beat == .keep ? -8 : 190)
            .opacity(beat == .friends ? 0 : 1)
    }

    // The same marks as the focus room: what is being recorded, and for how long.
    private var viewfinder: some View {
        ZStack {
            LinearGradient(stops: [
                .init(color: .black.opacity(0.42), location: 0), .init(color: .clear, location: 0.28),
                .init(color: .clear, location: 0.48), .init(color: .black.opacity(0.68), location: 1)
            ], startPoint: .top, endPoint: .bottom)
            ViewfinderCorners(length: 26, radius: 12)
                .stroke(.white.opacity(0.92), style: StrokeStyle(lineWidth: 3.5, lineCap: .round, lineJoin: .round))
                .padding(18)
            VStack(alignment: .leading, spacing: Space.xs) {
                HStack(spacing: Space.xs) {
                    Circle().fill(.red).frame(width: 8, height: 8)
                        .modifier(Blink(active: moving && beat == .shoot))
                    Text("記録中").font(.subheadline.bold())
                }
                .padding(.horizontal, 14).frame(height: 38)
                .glass()
                Spacer(minLength: 0)
                // Without motion the clock is shown at the end of its count.
                IntroTimer(playhead: playhead, running: moving && beat == .shoot, finished: printed || reduceMotion)
            }
            .padding(34)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var sticker: some View {
        let stuck = beat == .keep && cue >= 1
        let day = beat == .keep && cue >= 2
        return VStack(alignment: .leading, spacing: 2) {
            Text(day ? "1時間15分" : "数学 25分").font(.system(.title3, design: .rounded, weight: .black))
            Text(day ? "今日の動画 3本" : "動画 0:10").font(.caption.bold())
        }
        .contentTransition(.numericText())
        .foregroundStyle(Palette.onYellow)
        .padding(.horizontal, 14).padding(.vertical, 10)
        .background(Palette.yellow, in: .rect(cornerRadius: 14))
        .overlay { RoundedRectangle(cornerRadius: 14).stroke(.white, lineWidth: 3) }
        .rotationEffect(.degrees(stuck ? -5 : -30))
        .scaleEffect(stuck ? 1 : 0.2).opacity(stuck ? 1 : 0)
        .offset(x: -80, y: 142)
    }

    // The rest of the day fans out from behind the print. Each one further back sits deeper in shade.
    private func backPrint(angle: Double, x: CGFloat, y: CGFloat, shade: Double) -> some View {
        let fanned = beat == .keep && cue >= 2
        return photo
            .overlay { Palette.night.opacity(shade) }
            .clipShape(.rect(cornerRadius: 24))
            .overlay { RoundedRectangle(cornerRadius: 24).strokeBorder(.white.mix(with: Palette.night, by: shade * 0.7), lineWidth: 8) }
            .shadow(color: .black.opacity(0.2), radius: 12, y: 8)
            .scaleEffect(0.84)
            .rotationEffect(.degrees(fanned ? angle : 4))
            .offset(x: fanned ? x : 22, y: fanned ? y : -8)
            .opacity(fanned ? 1 : 0)
    }

    private var friends: some View {
        ZStack {
            IntroFriend(name: "あお", color: Palette.peach, activity: .study, size: 124,
                        shown: beat == .friends, speaking: beat == .friends && cue >= 1, live: moving)
                .offset(x: -64, y: -70)
            IntroFriend(name: "はる", color: Palette.sky, activity: .reading, size: 104,
                        shown: beat == .friends && cue >= 1, speaking: beat == .friends && cue >= 2, live: moving)
                .offset(x: 76, y: 74)
        }
    }
}

// Twenty-five minutes at fast-forward. The clock and the ticks read the same playhead.
private struct IntroTimer: View {
    let playhead: Playhead
    let running: Bool
    let finished: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !running)) { context in
            let passed = finished ? 1 : min(1, playhead.time(at: context.date) / 3.8)
            let progress = 1 - pow(1 - passed, 2.4)
            VStack(alignment: .leading, spacing: Space.xs) {
                Text(timeLabel(progress * 1500)).font(.display(66)).tracking(-2).monospacedDigit()
                    .shadow(color: .black.opacity(0.3), radius: 12, y: 4)
                FocusMeter(progress: progress, count: 22)
            }
        }
    }
}

private struct IntroFriend: View {
    let name: String
    let color: Color
    let activity: SharedActivity
    let size: CGFloat
    let shown: Bool
    let speaking: Bool
    let live: Bool

    var body: some View {
        VStack(spacing: 8) {
            Text(String(name.prefix(1))).font(.system(size: size * 0.4, weight: .bold, design: .rounded))
                .foregroundStyle(Palette.onTint)
                .frame(width: size, height: size)
                .background(color, in: Circle())
                .padding(5).overlay { Circle().strokeBorder(Palette.yellow, lineWidth: 4) }
                .background { if live && shown { PresenceRipple() } }
                .overlay(alignment: .bottomTrailing) {
                    Text(activity.emoji).font(.system(size: size * 0.26))
                        .frame(width: size * 0.42, height: size * 0.42)
                        .background(.white, in: Circle())
                }
            Text(name).font(.headline)
            // Glass is put in and taken out rather than faded: its label does not follow an opacity of zero.
            ZStack {
                if speaking {
                    Text(activity.label).font(.caption.bold())
                        .padding(.horizontal, 14).padding(.vertical, 8)
                        .glass()
                        .transition(.scale(scale: 0.5).combined(with: .opacity))
                }
            }
            .frame(height: 34)
        }
        .scaleEffect(shown ? 1 : 0.3).opacity(shown ? 1 : 0)
    }
}

// The ring around someone who is focusing right now keeps sending out a wave.
private struct PresenceRipple: View {
    var body: some View {
        Circle().stroke(Palette.yellow, lineWidth: 3)
            .phaseAnimator([false, true]) { ring, out in
                ring.scaleEffect(out ? 1.32 : 1).opacity(out ? 0 : 0.75)
            } animation: { out in
                out ? .easeOut(duration: 1.7) : .linear(duration: 0.01).delay(0.5)
            }
    }
}

private struct Blink: ViewModifier {
    let active: Bool

    func body(content: Content) -> some View {
        if active {
            content.phaseAnimator([1.0, 0.25]) { dot, opacity in
                dot.opacity(opacity)
            } animation: { _ in .easeInOut(duration: 0.7) }
        } else { content }
    }
}
