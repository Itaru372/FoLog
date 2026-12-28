import SwiftUI

enum IntroBeat: Int, CaseIterable {
    case shoot, keep, friends

    static let length = 5.6
    // When a beat's small story moves on, in seconds from its start.
    static let cues = [0.55, 2.1]

    var headline: String {
        switch self {
        case .shoot: String(localized: "Film your\nstudy desk")
        case .keep: String(localized: "25 min becomes\na 10-sec clip")
        case .friends: String(localized: "See who's\nstudying now")
        }
    }
    var detail: String {
        switch self {
        case .shoot: String(localized: "Set a timer and point your device at your desk.")
        case .keep: String(localized: "Watch each session or your whole day back.")
        case .friends: String(localized: "Friends only see \"Studying.\" Videos stay private unless you share them.")
        }
    }
    // What the sample shows, for VoiceOver.
    var sample: String {
        switch self {
        case .shoot: String(localized: "Sample. Timing 25 minutes while filming a desk.")
        case .keep: String(localized: "Sample. Saved clips for a session and a full day.")
        case .friends: String(localized: "Sample. Ao is studying. Haru is reading. Yui is working.")
        }
    }
    var next: IntroBeat { IntroBeat(rawValue: (rawValue + 1) % Self.allCases.count) ?? .shoot }
    var previous: IntroBeat { IntroBeat(rawValue: (rawValue + Self.allCases.count - 1) % Self.allCases.count) ?? .shoot }
}

// A clock that can be held. The beat's mark, its timer and its cues all read the same time.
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

// One strip of film under the finger. The whole screen is the viewfinder; pulled sideways it becomes
// the print it leaves behind, then steps aside for friends. Left alone, it plays by itself.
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
    // Where the film is: 0 is the first beat, 2 the last, anything between is mid-pull.
    @State private var position = 0.0
    @State private var grab: Double?
    @State private var containerSize = CGSize(width: 1, height: 1)
    // The room left for the sample above the words.
    @State private var zone = CGRect.zero
    @State private var touches = 0
    @State private var shown = false

    private static let space = "intro"
    private var width: CGFloat { max(1, containerSize.width) }

    private struct Playback: Hashable {
        let beat: IntroBeat
        let playing: Bool
        let moving: Bool
    }
    // The beats keep taking turns unless held. With Reduce Motion they still do, but nothing inside them moves.
    private var playing: Bool { !paused && scenePhase == .active && grab == nil }
    private var moving: Bool { playing && !reduceMotion }
    private var side: Bool {
        !typeSize.isAccessibilitySize && (verticalSizeClass == .compact || (containerSize.width >= 860 && containerSize.width > containerSize.height))
    }

    var body: some View {
        ViewThatFits(in: .vertical) {
            if side { sideLayout } else {
                column(room: 260, detail: true)
                column(room: 150, detail: true)
            }
            column(room: 0, detail: false)
        }
        .padding(.horizontal, Space.xl)
        .readableContent(maxWidth: side ? 1040 : 640)
        .frame(maxHeight: .infinity)
        .background { film }
        .coordinateSpace(.named(Self.space))
        .onGeometryChange(for: CGSize.self) { $0.size } action: { containerSize = $0 }
        .contentShape(.rect)
        // The left edge goes back, like a story.
        .gesture(SpatialTapGesture().onEnded { tap in
            show(tap.location.x < width * 0.2 ? beat.previous : beat.next, touched: true)
        })
        .simultaneousGesture(pull)
        .sensoryFeedback(.selection, trigger: touches)
        .task(id: Playback(beat: beat, playing: playing, moving: moving)) { await play() }
        .onAppear { shown = true }
    }

    // MARK: Layouts

    private func column(room: CGFloat, detail: Bool) -> some View {
        VStack(alignment: .leading, spacing: Space.md) {
            if room > 0 {
                sample.frame(minHeight: room, maxHeight: .infinity)
            } else {
                Spacer(minLength: 0)
            }
            HStack(spacing: Space.sm) {
                words(detail: detail).rise(shown, 3)
                if room == 0 { nextBeatButton }
            }
        }
        .padding(.bottom, Space.xs)
    }

    private var sideLayout: some View {
        HStack(spacing: Space.xl) {
            sample.frame(maxWidth: .infinity, maxHeight: .infinity)
            words(detail: true).rise(shown, 3).frame(maxWidth: .infinity)
        }
    }

    // MARK: Parts

    // The film is drawn behind everything, edge to edge. This keeps its place in the layout and speaks for it.
    private var sample: some View {
        Color.clear
            .frame(maxWidth: .infinity)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(Self.space)) } action: { zone = $0 }
            .accessibilityElement()
            .accessibilityLabel(beat.sample)
            .accessibilityValue("\(beat.rawValue + 1) / \(IntroBeat.allCases.count)")
            .accessibilityHint("Next slide")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { show(beat.next, touched: true) }
            .accessibilityAdjustableAction { show($0 == .increment ? beat.next : beat.previous, touched: true) }
            .accessibilityIdentifier("introHero")
    }

    private var film: some View {
        GeometryReader { proxy in
            let origin = proxy.frame(in: .named(Self.space)).origin
            Scrub(position: position) { position in
                IntroFilm(position: position, beat: beat, cue: cue, playhead: playhead, moving: moving, opened: shown,
                          side: side, size: proxy.size, zone: zone.offsetBy(dx: -origin.x, dy: -origin.y))
            }
            // Without motion the beats cross-fade instead of turning into each other.
            .id(reduceMotion ? beat.rawValue : 0)
            .transition(.opacity)
        }
        .ignoresSafeArea()
    }

    // The words follow the film: they leave with the beat that is pulled away and arrive with the next.
    private func words(detail: Bool) -> some View {
        Scrub(position: position) { position in
            let near = IntroBeat(rawValue: min(2, max(0, Int(position.rounded())))) ?? beat
            let away = position - Double(near.rawValue)
            VStack(alignment: .leading, spacing: Space.sm) {
                marks(position)
                VStack(alignment: .leading, spacing: Space.xs) {
                    headline(near)
                    if detail { self.detail(near) }
                }
                .opacity(1 - min(1, abs(away) * 2.4))
                .offset(x: reduceMotion ? 0 : -away * 90)
                .blur(radius: reduceMotion ? 0 : abs(away) * 10)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // Which beat is on: its mark is longer, and fills as the beat plays.
    private func marks(_ position: Double) -> some View {
        HStack(spacing: 6) {
            ForEach(IntroBeat.allCases, id: \.self) { item in
                Capsule().fill(.white.opacity(0.32))
                    .overlay(alignment: .leading) {
                        if item == beat { BeatFill(playhead: playhead, running: playing) }
                    }
                    .clipShape(.capsule)
                    .frame(width: 6 + 30 * max(0, 1 - abs(position - Double(item.rawValue))), height: 6)
            }
        }
        .accessibilityHidden(true)
    }

    private func headline(_ beat: IntroBeat) -> some View {
        Text(beat.headline)
            .font(.system(size: headlineSize, weight: .black, design: .rounded)).tracking(-1)
            .lineLimit(2, reservesSpace: true).minimumScaleFactor(0.5)
            .dynamicTypeSize(...DynamicTypeSize.accessibility2)
            .shadow(color: .black.opacity(0.25), radius: 10, y: 2)
            .accessibilityLabel(beat.headline.replacingOccurrences(of: "\n", with: AppLanguage.isJapanese ? "" : " "))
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
        .accessibilityLabel("Next slide")
        .accessibilityValue("\(beat.rawValue + 1) / \(IntroBeat.allCases.count)")
        .accessibilityAdjustableAction { show($0 == .increment ? beat.next : beat.previous, touched: true) }
        .accessibilityIdentifier("introNextBeat")
    }

    @ViewBuilder private func detail(_ beat: IntroBeat) -> some View {
        let text = Text(beat.detail).font(.body.weight(.medium)).foregroundStyle(.white.opacity(0.84)).lineSpacing(4)
            .accessibilityLabel(self.beat.detail)
        // Two lines are held so the sample above does not jump between beats.
        if typeSize.isAccessibilitySize { text.fixedSize(horizontal: false, vertical: true) }
        else { text.lineLimit(2, reservesSpace: true) }
    }

    // MARK: Pulling

    private var pull: some Gesture {
        DragGesture(minimumDistance: 14)
            .onChanged { drag in
                guard !reduceMotion else { return }
                if grab == nil {
                    guard abs(drag.translation.width) > abs(drag.translation.height) else { return }
                    grab = Double(beat.rawValue)
                }
                let pulled = (grab ?? 0) - drag.translation.width / width
                // Past either end the film gives a little and no more.
                position = pulled < 0 ? pulled * 0.2 : pulled > 2 ? 2 + (pulled - 2) * 0.2 : pulled
            }
            .onEnded { drag in
                defer { grab = nil }
                guard grab != nil || (reduceMotion && abs(drag.translation.width) > abs(drag.translation.height)) else { return }
                // A flick carries to the next beat, never past it.
                let thrown = Double(beat.rawValue) - drag.predictedEndTranslation.width / width
                let landing = min(Double(beat.rawValue) + 1, max(Double(beat.rawValue) - 1, thrown.rounded()))
                let next = IntroBeat(rawValue: Int(min(2, max(0, landing)))) ?? beat
                show(next, touched: next != beat)
            }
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
        let changed = next != beat
        if reduceMotion { position = Double(next.rawValue) }
        withAnimation(reduceMotion ? .easeOut(duration: 0.2) : .spring(response: 0.6, dampingFraction: 0.86)) {
            position = Double(next.rawValue)
            if changed {
                beat = next
                cue = moving ? 0 : IntroBeat.cues.count
            }
        }
        if changed || playhead.time() >= IntroBeat.length { playhead.restart(running: playing) }
        if touched { touches += 1 }
    }
}

// Redraws its content for every position on the way, so a spring or a finger can stop anywhere between two beats.
private struct Scrub<Content: View>: View, Animatable {
    var position: Double
    @ViewBuilder let content: (Double) -> Content

    var animatableData: Double {
        get { position }
        set { position = newValue }
    }
    var body: some View { content(position) }
}

// How far `value` is between two points, held at the ends.
private func ramp(_ value: Double, _ from: Double, _ to: Double) -> Double {
    min(1, max(0, (value - from) / (to - from)))
}

private func blend(_ from: CGFloat, _ to: CGFloat, _ amount: Double) -> CGFloat {
    from + (to - from) * amount
}

private struct BeatFill: View {
    let playhead: Playhead
    let running: Bool

    var body: some View {
        TimelineView(.animation(paused: !running)) { context in
            let fraction = min(1, playhead.time(at: context.date) / IntroBeat.length)
            GeometryReader { proxy in
                Capsule().fill(Palette.yellow).frame(width: max(6, proxy.size.width * fraction))
            }
        }
    }
}

// MARK: - The film

// Everything the introduction shows, as one picture of where the film is.
// These are local demonstrations. They never start a session, use the camera or publish presence.
private struct IntroFilm: View {
    let position: Double
    let beat: IntroBeat
    let cue: Int
    let playhead: Playhead
    let moving: Bool
    let opened: Bool
    let side: Bool
    let size: CGSize
    let zone: CGRect
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    // From viewfinder to print, then from print to friends.
    private var printing: Double { ramp(position, 0, 1) }
    private var leaving: Double { ramp(position, 1, 2) }
    // Very large text leaves no room for a sample; the words stand alone over the picture or the stage.
    private var roomy: Bool { zone.height >= 130 }
    private var print: CGSize {
        let height = min(zone.height * 0.92, 430, zone.width * 0.8 / 0.733)
        return CGSize(width: max(0, height * 0.733), height: max(0, height))
    }
    private var home: CGPoint { CGPoint(x: zone.midX + print.width * 0.04, y: zone.midY) }
    private var day: Bool { beat == .keep && cue >= 2 }

    var body: some View {
        let anchor = UnitPoint(x: home.x / max(1, size.width), y: home.y / max(1, size.height))
        ZStack {
            friends
            Group {
                backPrint(angle: -11, x: -0.2, y: 0.03, shade: 0.5)
                backPrint(angle: -4, x: -0.1, y: 0.01, shade: 0.26)
                card
                sticker
            }
            // The day's prints are put down, out of the way: a video stays with whoever made it.
            .scaleEffect(1 - 0.6 * leaving, anchor: anchor)
            .rotationEffect(.degrees(-16 * leaving), anchor: anchor)
            .offset(x: -size.width * 0.46 * leaving, y: zone.height * 0.42 * leaving)
            .opacity(1 - ramp(leaving, 0.1, 0.8))
            marksOfRecording
        }
        .frame(width: size.width, height: size.height)
        // An illustration keeps its proportions; the words under it scale instead.
        .dynamicTypeSize(.large)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var photo: some View {
        Image("ClipPreview").resizable().scaledToFill()
    }

    // The picture fills the screen while it is being taken, and draws in to a print once it is kept.
    private var card: some View {
        // Square while it is the whole screen, whatever the corners of the device.
        let radius = blend(0, 26, ramp(printing, 0, 0.35))
        return Color.clear
            .overlay {
                photo
                if !reduceMotion && leaving < 1 { DeskLoop(playing: moving && opened) }
            }
            .frame(width: blend(size.width, print.width, printing), height: blend(size.height, print.height, printing))
            .overlay { shade.opacity(1 - ramp(printing, 0, 0.5)) }
            .clipShape(.rect(cornerRadius: radius))
            .overlay { RoundedRectangle(cornerRadius: radius).strokeBorder(.white, lineWidth: 8 * ramp(printing, 0.25, 0.9)) }
            .overlay {
                let played = ramp(printing, 0.6, 1)
                Image(systemName: "play.fill").font(.title2.bold()).foregroundStyle(Palette.onYellow)
                    .frame(width: 72, height: 72).background(Palette.yellow, in: Circle())
                    .scaleEffect(0.2 + 0.8 * played).opacity(played)
            }
            .shadow(color: .black.opacity(0.3 * printing), radius: 20, y: 12)
            .rotationEffect(.degrees(4 * printing))
            .position(x: blend(size.width / 2, home.x, printing), y: blend(size.height / 2, home.y, printing))
            .opacity(roomy ? 1 : 1 - ramp(printing, 0, 0.4))
            // The launch colour opens like a window onto the desk.
            .mask {
                RoundedRectangle(cornerRadius: 64)
                    .scaleEffect(opened || reduceMotion ? 1.25 : 0.24)
                    .opacity(opened ? 1 : 0)
            }
            .animation(reduceMotion ? .easeOut(duration: 0.3) : .spring(response: 0.8, dampingFraction: 0.86).delay(0.08), value: opened)
    }

    // Darkens the picture where the brand, the clock and the words sit on it.
    private var shade: some View {
        ZStack {
            // The picture sinks into the stage's own night, so the button sits on the same colour in every beat.
            LinearGradient(stops: [
                .init(color: Palette.night.opacity(0.66), location: 0), .init(color: Palette.night.opacity(0.4), location: 0.3),
                .init(color: .clear, location: 0.46), .init(color: Palette.night.opacity(0.6), location: 0.64),
                .init(color: Palette.night.opacity(0.96), location: 0.86), .init(color: Palette.night, location: 1)
            ], startPoint: .top, endPoint: .bottom)
            if side {
                LinearGradient(colors: [.clear, Palette.night.opacity(0.8)], startPoint: UnitPoint(x: 0.3, y: 0.5), endPoint: .trailing)
            }
        }
    }

    // The same marks as the focus room: what is being recorded, and for how long.
    private var marksOfRecording: some View {
        let live = opened && roomy && printing < 0.25
        return ZStack {
            // The corners close in on the picture as it becomes a print.
            ViewfinderCorners(length: 28, radius: 14)
                .stroke(.white.opacity(0.92), style: StrokeStyle(lineWidth: 3.5, lineCap: .round, lineJoin: .round))
                .frame(width: blend(zone.width, print.width, printing), height: blend(zone.height, print.height, printing))
                .rotationEffect(.degrees(4 * printing))
                .position(x: blend(zone.midX, home.x, printing), y: blend(zone.midY, home.y, printing))
                .opacity(roomy ? 1 - ramp(printing, 0.15, 0.7) : 0)
            VStack(alignment: .leading, spacing: Space.xs) {
                // Glass is put in and taken out rather than faded: its label does not follow an opacity of zero.
                ZStack {
                    if live {
                        HStack(spacing: Space.xs) {
                            Circle().fill(.red).frame(width: 8, height: 8)
                                .modifier(Blink(active: moving && beat == .shoot))
                            Text("Recording").font(.subheadline.bold())
                        }
                        .padding(.horizontal, 14).frame(height: 38)
                        .glass()
                        .transition(.scale(scale: 0.6, anchor: .leading).combined(with: .opacity))
                    }
                }
                .frame(height: 38)
                // Without motion the clock is shown at the end of its count.
                IntroTimer(playhead: playhead, running: moving && beat == .shoot, finished: beat != .shoot || reduceMotion,
                           size: zone.height >= 300 ? 84 : 52)
                    .opacity(roomy ? 1 - ramp(printing, 0, 0.3) : 0)
                    .scaleEffect(1 - 0.08 * printing, anchor: .topLeading)
                Spacer(minLength: 0)
            }
            .padding(Space.xl)
            .frame(width: max(0, zone.width), height: max(0, zone.height), alignment: .leading)
            .position(x: zone.midX, y: zone.midY)
            .animation(reduceMotion ? nil : .spring(response: 0.4, dampingFraction: 0.8), value: live)
        }
        .opacity(opened ? 1 : 0)
        .animation(.easeOut(duration: 0.4).delay(reduceMotion ? 0 : 0.5), value: opened)
    }

    private var sticker: some View {
        let stuck = ramp(printing, 0.7, 1)
        return VStack(alignment: .leading, spacing: 2) {
            Text(day ? String(localized: "1h 15m") : String(localized: "Math 25 min")).font(.system(.title3, design: .rounded, weight: .black))
            Text(day ? String(localized: "3 clips today") : String(localized: "Clip 0:10")).font(.caption.bold())
        }
        .contentTransition(.numericText())
        .foregroundStyle(Palette.onYellow)
        .padding(.horizontal, 14).padding(.vertical, 10)
        .background(Palette.yellow, in: .rect(cornerRadius: 14))
        .overlay { RoundedRectangle(cornerRadius: 14).stroke(.white, lineWidth: 3) }
        .rotationEffect(.degrees(-30 + 25 * stuck))
        .scaleEffect(0.2 + 0.8 * stuck).opacity(roomy ? stuck : 0)
        .position(x: home.x - print.width * 0.36, y: home.y + print.height * 0.36)
    }

    // The rest of the day fans out from behind the print. Each one further back sits deeper in shade.
    private func backPrint(angle: Double, x: CGFloat, y: CGFloat, shade: Double) -> some View {
        photo
            .frame(width: print.width, height: print.height)
            .overlay { Palette.night.opacity(shade) }
            .clipShape(.rect(cornerRadius: 26))
            .overlay { RoundedRectangle(cornerRadius: 26).strokeBorder(.white.mix(with: Palette.night, by: shade * 0.7), lineWidth: 8) }
            .shadow(color: .black.opacity(0.2), radius: 12, y: 8)
            .rotationEffect(.degrees(day ? angle : 4))
            .position(x: home.x + (day ? x * print.width : 0), y: home.y + (day ? y * print.height : 0))
            .opacity(day && roomy ? ramp(printing, 0.9, 1) : 0)
    }

    private var friends: some View {
        let unit = min(zone.width, zone.height * 0.85, 460)
        let speaking = beat == .friends && leaving > 0.85
        // Scattered where there is height for it, side by side where there is not.
        let spots: [UnitPoint] = side
            ? [UnitPoint(x: 0.2, y: 0.46), UnitPoint(x: 0.53, y: 0.56), UnitPoint(x: 0.83, y: 0.5)]
            : [UnitPoint(x: 0.3, y: 0.3), UnitPoint(x: 0.74, y: 0.5), UnitPoint(x: 0.34, y: 0.78)]
        func spot(_ index: Int) -> CGPoint {
            CGPoint(x: zone.minX + zone.width * spots[index].x, y: zone.minY + zone.height * spots[index].y)
        }
        return ZStack {
            IntroFriend(name: String(localized: "Ao"), color: Palette.peach, activity: .study, size: unit * 0.36,
                        shown: ramp(leaving, 0.25, 0.75), speaking: speaking && cue >= 1, live: moving)
                .position(spot(0))
            IntroFriend(name: String(localized: "Haru"), color: Palette.sky, activity: .reading, size: unit * 0.3,
                        shown: ramp(leaving, 0.4, 0.9), speaking: speaking && cue >= 2, live: moving)
                .position(spot(1))
            IntroFriend(name: String(localized: "Yui"), color: Palette.mint, activity: .work, size: unit * 0.24,
                        shown: ramp(leaving, 0.55, 1), speaking: speaking && cue >= 2, live: moving)
                .position(spot(2))
        }
        .opacity(roomy ? 1 : 0)
    }
}

// Twenty-five minutes at fast-forward. The clock and the ticks read the same playhead.
private struct IntroTimer: View {
    let playhead: Playhead
    let running: Bool
    let finished: Bool
    let size: CGFloat

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !running)) { context in
            let passed = finished ? 1 : min(1, playhead.time(at: context.date) / 3.8)
            let progress = 1 - pow(1 - passed, 2.4)
            VStack(alignment: .leading, spacing: Space.xs) {
                Text(timeLabel(progress * 1500)).font(.display(size)).tracking(-2).monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.5)
                    .shadow(color: .black.opacity(0.3), radius: 12, y: 4)
                FocusMeter(progress: progress, count: 30)
            }
        }
    }
}

private struct IntroFriend: View {
    let name: String
    let color: Color
    let activity: SharedActivity
    let size: CGFloat
    let shown: Double
    let speaking: Bool
    let live: Bool

    var body: some View {
        VStack(spacing: 8) {
            Text(String(name.prefix(1))).font(.system(size: size * 0.4, weight: .bold, design: .rounded))
                .foregroundStyle(Palette.onTint)
                .frame(width: max(0, size), height: max(0, size))
                .background(color, in: Circle())
                .padding(5).overlay { Circle().strokeBorder(Palette.yellow, lineWidth: 4) }
                .background { if live && shown >= 1 { PresenceRipple() } }
            Text(name).font(.headline)
            // Glass is put in and taken out rather than faded: its label does not follow an opacity of zero.
            ZStack {
                if speaking {
                    HStack(spacing: 4) {
                        Text(activity.emoji).accessibilityHidden(true)
                        Text(activity.label)
                    }.font(.caption.bold())
                        .padding(.horizontal, 10).padding(.vertical, 8)
                        .glass()
                        .transition(.scale(scale: 0.5).combined(with: .opacity))
                }
            }
            .frame(height: 34)
            .animation(.spring(response: 0.4, dampingFraction: 0.72), value: speaking)
        }
        .scaleEffect(0.4 + 0.6 * shown).opacity(shown)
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
