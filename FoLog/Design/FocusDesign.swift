import SwiftUI
import SwiftData
import UIKit

// MARK: - Tokens

enum Palette {
    static let ink = Color.primary
    static let secondary = Color.secondary
    static let supportingText = Color.primary.opacity(0.65)
    static let interactive = Color("InteractiveAccent")
    static let background = Color(.systemBackground)
    static let surface = Color(.secondarySystemBackground)
    static let line = Color.primary.opacity(0.08)

    // The stage is cobalt in both appearances and always carries white ink.
    static let cobalt = Color(red: 0.15, green: 0.27, blue: 0.94)
    static let azure = Color(red: 0.24, green: 0.43, blue: 1)
    static let deepCobalt = Color(red: 0.04, green: 0.11, blue: 0.53)
    static let night = Color(red: 0.02, green: 0.05, blue: 0.27)
    // Yellow marks recording: the shutter, resume, and what was captured.
    static let yellow = Color(red: 1, green: 0.9, blue: 0.30)
    static let onYellow = Color.black.opacity(0.9)

    // Fixed light tints always carry dark ink.
    static let peach = Color(red: 1, green: 0.84, blue: 0.77)
    static let butter = Color(red: 1, green: 0.94, blue: 0.76)
    static let sky = Color(red: 0.79, green: 0.89, blue: 0.94)
    static let mint = Color(red: 0.83, green: 0.91, blue: 0.83)
    static let onTint = Color.black.opacity(0.85)
    static let amber = Color(UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 1, green: 0.54, blue: 0.36, alpha: 1)
            : UIColor(red: 0.80, green: 0.29, blue: 0.08, alpha: 1)
    })

    static func subject(_ subject: Subject) -> Color {
        switch subject { case .english: peach; case .math: sky; case .science: mint; default: butter }
    }
    static func avatar(_ index: Int) -> Color { [peach, mint, butter, sky][Int(index.magnitude % 4)] }
}

enum Space {
    static let xs: CGFloat = 8
    static let sm: CGFloat = 12
    static let md: CGFloat = 16
    static let lg: CGFloat = 20
    static let xl: CGFloat = 24
}

enum Radius {
    static let sm: CGFloat = 12
    static let md: CGFloat = 18
    static let lg: CGFloat = 24
    static let xl: CGFloat = 32
    static let stage: CGFloat = 40
}

extension Font {
    static func display(_ size: CGFloat) -> Font { .system(size: size, weight: .black, design: .rounded) }
}

// One colour and one symbol per state, shared by the timeline, legend and rows.
extension FocusState {
    var color: Color {
        switch self {
        case .focused: Palette.interactive
        case .still: Palette.secondary
        case .distracted, .away: Palette.amber
        case .unknown: Palette.secondary.opacity(0.35)
        }
    }
}

extension Subject {
    var symbol: String {
        switch self {
        case .study: "pencil.and.outline"
        case .math: "x.squareroot"
        case .english: "bubble.left.and.bubble.right"
        case .japanese: "character.book.closed.ja"
        case .science: "flask"
        case .social: "globe.asia.australia"
        case .programming: "chevron.left.forwardslash.chevron.right"
        case .creative: "paintbrush.pointed"
        case .other, .unknown: "book.closed"
        }
    }
}

// MARK: - Stage

// The cobalt wall behind hero numbers. Light drifts slowly across it.
struct StageField: View {
    var animated = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var phase

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 20, paused: !animated || reduceMotion || phase != .active)) { timeline in
            let time = animated && !reduceMotion ? timeline.date.timeIntervalSinceReferenceDate : 0
            MeshGradient(width: 3, height: 3, points: [
                [0, 0], [0.5, 0], [1, 0],
                [0, 0.5], [Float(0.5 + 0.2 * sin(time / 5)), Float(0.42 + 0.12 * cos(time / 7))], [1, 0.5],
                [0, 1], [0.5, 1], [1, 1]
            ], colors: [
                Palette.cobalt, Palette.cobalt, Palette.azure,
                Palette.cobalt, Palette.azure, Palette.deepCobalt,
                Palette.deepCobalt, Palette.night, Palette.night
            ])
        }
        .accessibilityHidden(true)
    }
}

struct StageCard<Content: View>: View {
    var radius = Radius.xl
    var padding = Space.xl
    @ViewBuilder let content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: Space.sm) { content }
            .padding(padding).frame(maxWidth: .infinity, alignment: .leading)
            .foregroundStyle(.white)
            .background { StageField(animated: false) }
            .clipShape(.rect(cornerRadius: radius))
            .environment(\.colorScheme, .dark)
    }
}

// MARK: - Glass

// Glass floats over content as the control layer; reading surfaces stay solid.
extension View {
    func glass<S: Shape>(tint: Color? = nil, interactive: Bool = false, in shape: S = Capsule()) -> some View {
        var glass = Glass.regular
        if let tint { glass = glass.tint(tint) }
        return glassEffect(glass.interactive(interactive), in: shape)
    }

    func readableContent(maxWidth: CGFloat = 640) -> some View {
        frame(maxWidth: maxWidth)
            .frame(maxWidth: .infinity, alignment: .top)
    }

    func fologSheet() -> some View {
        presentationDetents([.large]).presentationDragIndicator(.visible).presentationSizing(.page)
    }

    func tapTarget() -> some View {
        frame(minWidth: 44, minHeight: 44).contentShape(.rect)
    }

    func messageAlert(_ title: LocalizedStringKey, message: Binding<String?>, buttonTitle: LocalizedStringKey = "OK", onDismiss: (() -> Void)? = nil) -> some View {
        alert(title, isPresented: Binding(get: { message.wrappedValue != nil }, set: { if !$0 { message.wrappedValue = nil } })) {
            Button(buttonTitle) { onDismiss?() }
        } message: {
            Text(message.wrappedValue ?? "")
        }
    }
}

// Use the space offered by the window, including while it is being resized.
// AnyLayout keeps view identity (and local selections) when the columns change.
struct AdaptiveColumns<Content: View>: View {
    let width: CGFloat
    var minimumWidth: CGFloat? = nil
    var spacing: CGFloat = 28
    @ViewBuilder let content: Content
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    var body: some View {
        let threshold = minimumWidth ?? (horizontalSizeClass == .regular ? 680 : 700)
        let layout = width >= threshold && !typeSize.isAccessibilitySize
            ? AnyLayout(HStackLayout(alignment: .top, spacing: spacing))
            : AnyLayout(VStackLayout(alignment: .leading, spacing: spacing))
        layout { content }
    }
}

// MARK: - Buttons

// The one yellow action: start recording, or come back to it.
struct ShutterButton: ButtonStyle {
    var compact = false
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(compact ? .headline : .title3, design: .rounded, weight: .black))
            .foregroundStyle(Palette.onYellow)
            .frame(maxWidth: compact ? nil : .infinity, minHeight: compact ? 44 : 60)
            .padding(.horizontal, compact ? 18 : 20)
            .contentShape(.capsule)
            .glass(tint: Palette.yellow, interactive: true)
            .opacity(enabled ? 1 : 0.5)
            .sensoryFeedback(.impact(weight: .medium, intensity: 0.8), trigger: configuration.isPressed) { _, pressed in pressed }
    }
}

struct PrimaryButton: ButtonStyle {
    var compact = false
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(compact ? .headline : .title3, design: .rounded, weight: .bold))
            .foregroundStyle(enabled ? .white : Palette.ink.opacity(0.68))
            .frame(maxWidth: compact ? nil : .infinity, minHeight: compact ? 44 : 56)
            .padding(.horizontal, compact ? 18 : 20)
            .contentShape(.capsule)
            .glass(tint: enabled ? Palette.cobalt : nil, interactive: enabled)
            .sensoryFeedback(.impact(weight: .light), trigger: configuration.isPressed) { _, pressed in pressed }
    }
}

struct SecondaryButton: ButtonStyle {
    var compact = false
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(.body, design: .rounded, weight: .semibold))
            .foregroundStyle(Palette.ink.opacity(enabled ? 1 : 0.68))
            .frame(maxWidth: compact ? nil : .infinity, minHeight: compact ? 44 : 52)
            .padding(.horizontal, compact ? 18 : 20)
            .contentShape(.capsule)
            .glass(interactive: enabled)
    }
}

// Solid fill for actions that already sit on a glass surface.
struct SolidButton: ButtonStyle {
    var tint = Palette.cobalt
    var ink = Color.white
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func makeBody(configuration: Configuration) -> some View {
        let pressed = enabled && configuration.isPressed
        configuration.label.font(.body.bold())
            .frame(maxWidth: .infinity, minHeight: 24).padding(.vertical, 14).padding(.horizontal, 12)
            .foregroundStyle(enabled ? ink : Palette.secondary)
            .background(enabled ? tint : Palette.surface, in: Capsule())
            .contentShape(.capsule)
            .scaleEffect(pressed && !reduceMotion ? 0.97 : 1)
            .opacity(pressed ? 0.85 : 1)
            .animation(reduceMotion ? nil : .snappy(duration: 0.18), value: pressed)
            .sensoryFeedback(.impact(weight: .light), trigger: pressed) { _, isPressed in isPressed }
    }
}

struct TactileSelection: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        let pressed = enabled && configuration.isPressed
        configuration.label
            .opacity(enabled ? (pressed ? 0.8 : 1) : 0.45)
            .scaleEffect(pressed && !reduceMotion ? 0.95 : 1)
            .animation(reduceMotion ? nil : .snappy(duration: 0.18), value: pressed)
            .sensoryFeedback(.selection, trigger: pressed) { _, isPressed in isPressed }
    }
}

struct SheetCloseButton: View {
    var floating = false
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        Button { dismiss() } label: {
            if floating {
                Image(systemName: "xmark").font(.body.weight(.semibold))
                    .frame(width: 44, height: 44).foregroundStyle(Palette.ink)
                    .glass(interactive: true, in: Circle())
            } else {
                Image(systemName: "xmark")
            }
        }.accessibilityLabel("Close")
    }
}

// MARK: - Display parts

// A ruler of ticks, like an exposure scale. Filled ticks are recorded time.
struct FocusMeter: View {
    let progress: Double
    var count = 30
    var track = Color.white.opacity(0.26)
    var fill = Palette.yellow
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let clamped = min(1, max(0, progress.isFinite ? progress : 0))
        let filled = clamped > 0 ? max(1, Int((clamped * Double(count)).rounded())) : 0
        HStack(spacing: 3) {
            ForEach(0..<count, id: \.self) { index in
                Capsule().fill(index < filled ? fill : track)
            }
        }
        .frame(height: 20)
        .animation(reduceMotion ? nil : .snappy(duration: 0.3), value: filled)
        .accessibilityHidden(true)
    }
}

// Where you are in a short flow: one bar per step.
struct StepBars: View {
    let count: Int
    let index: Int
    var fill = Palette.interactive
    var track = Palette.line
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        HStack(spacing: 6) {
            ForEach(0..<count, id: \.self) { step in
                Capsule().fill(step <= index ? fill : track).frame(height: 4)
            }
        }
        .animation(reduceMotion ? nil : .snappy(duration: 0.25), value: index)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Step \(index + 1) of \(count)")
    }
}

// The name and color can be shared with friends. The photo is kept on this device.
struct LocalProfile: Equatable {
    var name = ""
    var avatar = 0
    var photo: Data?

    var sanitized: LocalProfile {
        LocalProfile(name: String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(30)),
                     avatar: max(0, min(3, avatar)), photo: photo)
    }
    func canSave(comparedTo previous: LocalProfile) -> Bool {
        !name.isEmpty || (previous.name.isEmpty && photo != previous.photo)
    }
    static func key(_ userID: UUID?) -> String { "folog.profile." + (userID?.uuidString ?? "local") }
    static func hasSavedProfile(userID: UUID, defaults: UserDefaults) -> Bool {
        defaults.string(forKey: key(userID) + ".name") != nil
    }
    static func load(userID: UUID?, defaults: UserDefaults = .standard) -> LocalProfile {
        let key = userID.flatMap { hasSavedProfile(userID: $0, defaults: defaults) ? Self.key($0) : nil } ?? Self.key(nil)
        return LocalProfile(name: defaults.string(forKey: key + ".name") ?? "",
                            avatar: defaults.integer(forKey: key + ".avatar"),
                            photo: defaults.data(forKey: Self.key(userID) + ".photo"))
    }
    func save(userID: UUID?, defaults: UserDefaults = .standard) {
        let key = Self.key(userID)
        defaults.set(name, forKey: key + ".name"); defaults.set(avatar, forKey: key + ".avatar")
        savePhoto(userID: userID, defaults: defaults)
    }
    func savePhoto(userID: UUID?, defaults: UserDefaults) {
        defaults.set(photo, forKey: Self.key(userID) + ".photo")
    }
}

struct ProfileAvatar: View {
    let name: String
    var style = 0
    var focusing = false
    var activity: SharedActivity? = nil
    var size: CGFloat = 48
    var photo: Data?
    var body: some View {
        Text(String(name.prefix(1))).font(.system(size: size * 0.42, weight: .bold, design: .rounded)).foregroundStyle(Palette.onTint)
            .frame(width: size, height: size).background(Palette.avatar(style), in: Circle())
            .overlay {
                if let photo, let image = UIImage(data: photo) {
                    Image(uiImage: image).resizable().scaledToFill()
                        .frame(width: size, height: size).clipShape(.circle)
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if let activity {
                    Text(activity.emoji).font(.system(size: size * 0.36)).frame(width: size * 0.58, height: size * 0.58)
                        .background(Palette.background, in: Circle()).offset(x: size * 0.14, y: size * 0.1)
                } else if focusing { Circle().fill(Color.green).frame(width: 13, height: 13).overlay(Circle().stroke(Palette.background, lineWidth: 2)) }
            }.accessibilityElement(children: .ignore)
            .accessibilityLabel(avatarAccessibilityLabel)
    }
    private var avatarAccessibilityLabel: String {
        if let activity { return String(localized: "\(name), \(activity.label)") }
        if focusing { return String(localized: "\(name), focusing") }
        return name
    }
}

struct Card<Content: View>: View {
    var color: Color = Palette.surface
    @ViewBuilder let content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: Space.sm) { content }.padding(Space.lg)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(color, in: .rect(cornerRadius: Radius.lg))
    }
}

struct EmptyCard: View {
    let title: LocalizedStringKey
    var message: LocalizedStringKey? = nil
    var symbol = "video"
    var body: some View {
        Card {
            Image(systemName: symbol).font(.title2).foregroundStyle(Palette.secondary).accessibilityHidden(true)
            Text(title).font(.headline)
            if let message { Text(message).font(.subheadline).foregroundStyle(Palette.secondary).fixedSize(horizontal: false, vertical: true).lineSpacing(3) }
        }
    }
}

struct SubjectTile: View {
    let subject: Subject
    var width: CGFloat = 56
    var height: CGFloat = 72
    var body: some View {
        Image(systemName: subject.symbol).font(.system(size: min(width, height) * 0.4, weight: .semibold))
            .foregroundStyle(Palette.onTint).frame(width: width, height: height)
            .background(Palette.subject(subject), in: .rect(cornerRadius: Radius.sm))
            .accessibilityHidden(true)
    }
}

struct SessionRow: View {
    let session: FocusSession
    private var subject: Subject { Subject(rawValue: session.plannedSubject) ?? .unknown }
    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 14) {
                symbol
                labels
                Spacer(minLength: 4)
                duration
            }
            VStack(alignment: .leading, spacing: 12) {
                HStack { symbol; Spacer(); duration }
                labels
            }
        }.padding(.vertical, 6).frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(.rect)
    }
    private var duration: some View {
        Text(session.durationLabel).font(.system(.title3, design: .rounded, weight: .black)).monospacedDigit().fixedSize()
    }
    private var symbol: some View {
        Group {
            if session.videoURL != nil {
                ClipThumbnail(url: session.thumbnailURL).frame(width: 56, height: 72).clipShape(.rect(cornerRadius: Radius.sm))
                    .accessibilityHidden(true)
            } else { SubjectTile(subject: subject) }
        }
    }
    private var labels: some View {
        let summary = session.focusSummary
        return VStack(alignment: .leading, spacing: 5) {
            Text(session.title).font(.headline).fixedSize(horizontal: false, vertical: true)
            Text(session.startedAt, format: .dateTime.month().day().hour().minute()).font(.caption).foregroundStyle(Palette.secondary)
            if let percent = summary.displayedFocusPercent {
                Text("Focused \(percent)% (est.)").font(.caption.bold()).foregroundStyle(Palette.interactive)
            }
            if let label = RatingScale.label(session.selfRating) {
                Label(label, systemImage: RatingScale.symbol(session.selfRating)).font(.caption).foregroundStyle(Palette.secondary)
            }
        }
    }
}

func timeLabel(_ seconds: Double) -> String {
    let total = max(0, Int(seconds)); return String(format: "%02d:%02d", total / 60, total % 60)
}

// Keep everyday steps on one screen; allow overflow only when the content needs it.
struct StepContent<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        ViewThatFits(in: .vertical) {
            content.fixedSize(horizontal: false, vertical: true)
            ScrollView { content }
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }
}

// MARK: - Time controls

struct MenuPickerRow<Selection: Hashable, Options: View>: View {
    let title: LocalizedStringKey
    @Binding var selection: Selection
    @ViewBuilder let options: () -> Options

    var body: some View {
        HStack {
            Text(title).font(.headline).accessibilityHidden(true)
            Spacer()
            Picker(title, selection: $selection, content: options)
                .pickerStyle(.menu).tint(Palette.interactive)
        }.frame(minHeight: 44)
    }
}

struct SubjectMenu: View {
    @Environment(\.modelContext) private var context
    @Binding var subject: Subject
    var allowsAllSubjects = false
    @State private var discovered: [Subject] = []

    private var choices: [Subject] {
        allowsAllSubjects
            ? Subject.allCases
            : Subject.menuChoices(discovered: discovered, including: subject)
    }

    var body: some View {
        MenuPickerRow(title: "Subject or Activity", selection: $subject) {
            ForEach(choices, id: \.self) { Text($0.label).tag($0) }
        }
        .onAppear { refreshDiscovered() }
        .onChange(of: subject) { refreshDiscovered() }
    }

    private func refreshDiscovered() {
        guard !allowsAllSubjects else { return }
        discovered = Subject.discovered(in: context)
    }
}

struct SettingsBadge: View {
    let symbol: String
    var body: some View {
        Image(systemName: symbol).font(.body.weight(.semibold)).foregroundStyle(Palette.interactive)
            .frame(width: 32, height: 32).background(Palette.background, in: .rect(cornerRadius: 10))
            .accessibilityHidden(true)
    }
}

struct MinuteSlider: View {
    let title: LocalizedStringResource
    @Binding var minutes: Int
    var bounds: ClosedRange<Int> = 5...180
    var step = 5
    var identifier = "minuteSlider"
    var symbol: String?

    var body: some View {
        GoalTimeControl(title: title, minutes: $minutes, bounds: bounds, step: step,
                        presets: (bounds.upperBound <= 30 ? [5, 10, 15, 30] : [15, 25, 50]).filter { bounds.contains($0) },
                        identifier: identifier, symbol: symbol)
    }
}

enum DurationDragPosition {
    static func offset(start: Int, translation: CGFloat, segmentWidth: CGFloat, count: Int = 3) -> CGFloat {
        min(segmentWidth * CGFloat(count - 1), max(0, CGFloat(start) * segmentWidth + translation))
    }
    static func index(offset: CGFloat, segmentWidth: CGFloat, count: Int = 3) -> Int {
        min(count - 1, max(0, Int((offset / max(1, segmentWidth)).rounded())))
    }
}

// A glass track on the stage with a yellow lens that follows the finger.
struct FocusDurationPicker: View {
    @Binding var minutes: Int
    var height: CGFloat = 56
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @GestureState private var dragOffset: CGFloat? = nil
    @State private var customMinutes: Int?
    @State private var tapTick = 0
    private let presets = [15, 25, 50]
    private var choices: [Int] {
        let custom = presets.contains(minutes) ? customMinutes : minutes
        return (presets + (custom.map { [$0] } ?? [])).sorted()
    }

    var body: some View {
        GeometryReader { geometry in
            let choices = self.choices
            let width = max(1, (geometry.size.width - 8) / CGFloat(choices.count))
            let selected = choices.firstIndex(of: minutes) ?? 0
            // Keep an absolute position until GestureState resets. Committing minutes
            // must not apply the final translation again from the newly selected stop.
            let offset = dragOffset ?? CGFloat(selected) * width
            let preview = DurationDragPosition.index(offset: offset, segmentWidth: width, count: choices.count)
            let pillHeight = max(40, height - 8)
            ZStack(alignment: .leading) {
                Capsule().fill(Palette.yellow).frame(width: width, height: pillHeight)
                    .offset(x: offset).accessibilityHidden(true)
                HStack(spacing: 0) {
                    ForEach(choices, id: \.self) { value in
                        Button {
                            if minutes != value { tapTick += 1 }
                            withAnimation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.85)) { minutes = value }
                        } label: {
                            durationLabel(value, width: width, height: pillHeight)
                                .foregroundStyle(.white.opacity(0.82))
                                .contentShape(Capsule())
                        }.buttonStyle(.plain)
                            .accessibilityLabel(DurationCopy.minutes(value)).accessibilityIdentifier("focusDuration\(value)")
                            .accessibilityAddTraits(minutes == value ? .isSelected : [])
                    }
                }
                // Labels stay in their own segments, like a tab bar. The moving lens
                // only changes the portion highlighted underneath, never the text itself.
                HStack(spacing: 0) {
                    ForEach(choices, id: \.self) { value in
                        durationLabel(value, width: width, height: pillHeight).foregroundStyle(Palette.onYellow)
                    }
                }
                .mask(alignment: .leading) {
                    Capsule().frame(width: width, height: pillHeight).offset(x: offset)
                }
                .allowsHitTesting(false).accessibilityHidden(true)
            }.padding(4).glass()
                .contentShape(Capsule())
                .highPriorityGesture(DragGesture(minimumDistance: 8)
                    .updating($dragOffset) { gesture, state, transaction in
                        guard abs(gesture.translation.width) > abs(gesture.translation.height) else { return }
                        transaction.animation = nil
                        state = DurationDragPosition.offset(start: selected,
                            translation: gesture.translation.width, segmentWidth: width, count: choices.count)
                    }
                    .onEnded { gesture in
                        guard abs(gesture.translation.width) > abs(gesture.translation.height) else { return }
                        let finalOffset = DurationDragPosition.offset(start: selected,
                            translation: gesture.translation.width, segmentWidth: width, count: choices.count)
                        withAnimation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.85)) {
                            minutes = choices[DurationDragPosition.index(offset: finalOffset, segmentWidth: width, count: choices.count)]
                        }
                    })
                .animation(dragOffset == nil && !reduceMotion ? .spring(response: 0.28, dampingFraction: 0.85) : nil, value: offset)
                .sensoryFeedback(.selection, trigger: tapTick)
                .sensoryFeedback(.selection, trigger: preview) { _, _ in dragOffset != nil }
        }.frame(height: height)
            .onChange(of: minutes, initial: true) {
                if !presets.contains(minutes) { customMinutes = minutes }
            }
    }
    private func durationLabel(_ value: Int, width: CGFloat, height: CGFloat) -> some View {
        Text(DurationCopy.minutes(value)).font(.system(.body, design: .rounded, weight: .bold))
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge).lineLimit(1).minimumScaleFactor(0.7)
            .frame(width: width, height: height)
    }
}

struct GoalTimeControl: View {
    let title: LocalizedStringResource
    @Binding var minutes: Int
    let bounds: ClosedRange<Int>
    let step: Int
    let presets: [Int]
    let identifier: String
    var symbol: String?
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            let layout = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout())
            layout {
                HStack(spacing: Space.sm) {
                    if let symbol { SettingsBadge(symbol: symbol) }
                    Text(title).font(.headline)
                }
                if !typeSize.isAccessibilitySize { Spacer() }
                valueLabel
            }
            Slider(value: Binding(get: { Double(minutes) }, set: { minutes = Int($0.rounded()) }),
                   in: Double(bounds.lowerBound)...Double(bounds.upperBound), step: Double(step)) {
                Text(title)
            }.tint(Palette.interactive)
                .accessibilityValue(durationLabel(minutes))
                .accessibilityIdentifier(identifier)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { presetButtons }
                VStack(alignment: .leading, spacing: 8) { presetButtons }
            }
        }.sensoryFeedback(.selection, trigger: minutes)
    }
    private var valueLabel: some View {
        Text(durationLabel(minutes)).font(.system(.title2, design: .rounded, weight: .black))
            .monospacedDigit().contentTransition(.numericText())
            .lineLimit(1).minimumScaleFactor(0.5)
            .animation(reduceMotion ? nil : .snappy(duration: 0.16), value: minutes)
            .accessibilityIdentifier(identifier + "Value")
    }
    private var presetButtons: some View {
        ForEach(presets, id: \.self) { value in
            Button { withAnimation(reduceMotion ? nil : .snappy(duration: 0.2)) { minutes = value } } label: {
                Text(durationLabel(value)).font(.subheadline.bold()).lineLimit(1)
                    .frame(maxWidth: .infinity, minHeight: 44).padding(.horizontal, 8)
                    .foregroundStyle(minutes == value ? Palette.onYellow : Palette.ink)
                    .background(minutes == value ? Palette.yellow : Palette.background, in: Capsule())
            }.buttonStyle(.plain).accessibilityLabel(String(localized: title) + " " + durationLabel(value))
                .accessibilityAddTraits(minutes == value ? .isSelected : [])
        }
    }
    private func durationLabel(_ value: Int) -> String {
        DurationCopy.hoursAndMinutes(value)
    }
}
