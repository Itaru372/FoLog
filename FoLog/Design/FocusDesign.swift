import SwiftUI
import UIKit

enum Palette {
    static let ink = Color.primary
    static let coral = Color(red: 0.17, green: 0.30, blue: 1)
    static let secondary = Color.secondary
    static let interactive = Color("InteractiveAccent")
    static let accent = Color(red: 0.15, green: 0.27, blue: 0.94)
    static let peach = Color(red: 1, green: 0.84, blue: 0.77)
    static let yellow = Color(red: 1, green: 0.9, blue: 0.30)
    static let butter = Color(red: 1, green: 0.94, blue: 0.76)
    static let sky = Color(red: 0.79, green: 0.89, blue: 0.94)
    static let mint = Color(red: 0.83, green: 0.91, blue: 0.83)
    static let background = Color(.systemBackground)
    static let surface = Color(.secondarySystemBackground)
    static let line = Color.primary.opacity(0.07)
    static func subject(_ subject: Subject) -> Color {
        switch subject { case .english: peach; case .math: sky; case .science: mint; default: butter }
    }
    static func avatar(_ index: Int) -> Color { [peach, mint, butter, sky][Int(index.magnitude % 4)] }
}

// Native glass floats over content; reading surfaces use quiet, solid fills.
struct ControlSurface: ViewModifier {
    var color: Color = .clear
    var prominent = false
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    func body(content: Content) -> some View {
        if #available(iOS 26, *), !reduceTransparency {
            content.glassEffect(.regular.tint(color.opacity(prominent ? 0.95 : 0.22)).interactive(), in: .capsule)
        } else {
            content.background(prominent ? color : Palette.surface, in: Capsule())
        }
    }
}
struct GlassControls<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        if #available(iOS 26, *) { GlassEffectContainer(spacing: 6) { content } }
        else { content }
    }
}

// Use the space offered by the window, including while it is being resized.
// AnyLayout keeps view identity (and local selections) when the columns change.
struct AdaptiveColumns<Content: View>: View {
    let width: CGFloat
    var spacing: CGFloat = 28
    @ViewBuilder let content: Content
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    var body: some View {
        let minimumWidth: CGFloat = horizontalSizeClass == .regular ? 600 : 700
        let layout = width >= minimumWidth && !typeSize.isAccessibilitySize
            ? AnyLayout(HStackLayout(alignment: .top, spacing: spacing))
            : AnyLayout(VStackLayout(alignment: .leading, spacing: spacing))
        layout { content }
    }
}

extension View {
    func readableContent(maxWidth: CGFloat = 640) -> some View {
        frame(maxWidth: maxWidth)
            .frame(maxWidth: .infinity, alignment: .top)
    }

    func controlSurface(_ color: Color = .clear, prominent: Bool = false) -> some View {
        modifier(ControlSurface(color: color, prominent: prominent))
    }
    func fologSheet() -> some View {
        presentationDetents([.large]).presentationDragIndicator(.visible).presentationCornerRadius(36)
    }
}
struct PrimaryButton: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(.title3, design: .rounded, weight: .bold))
            .frame(maxWidth: .infinity).padding(.vertical, 20)
            .foregroundStyle(.white).controlSurface(enabled ? Palette.accent : .gray, prominent: true)
            .opacity(enabled ? (configuration.isPressed ? 0.75 : 1) : 0.45)
            .scaleEffect(!reduceMotion && configuration.isPressed ? 0.97 : 1)
            .animation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.65), value: configuration.isPressed)
    }
}
struct SecondaryButton: ButtonStyle {
    var color: Color = .clear
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(.body, design: .rounded, weight: .semibold))
            .frame(maxWidth: .infinity).padding(.vertical, 19)
            .foregroundStyle(Palette.ink).controlSurface(color)
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}
struct SheetCloseButton: View {
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        Button { dismiss() } label: {
            Image(systemName: "xmark").font(.system(size: 18, weight: .semibold))
                .frame(width: 44, height: 44).foregroundStyle(Palette.ink)
        }.accessibilityLabel("閉じる")
    }
}
struct FocusEmblem: View {
    var color = Palette.yellow
    var resting = false
    var body: some View {
        Group {
            if resting { Image(systemName: "cup.and.saucer.fill").resizable().scaledToFit().foregroundStyle(color) }
            else { Image("SunMark").resizable().scaledToFit() }
        }.accessibilityHidden(true)
    }
}
struct ProfileAvatar: View {
    let name: String
    var style = 0
    var focusing = false
    var activity: SharedActivity? = nil
    var body: some View {
        Text(String(name.prefix(1))).font(.system(size: 20, weight: .bold, design: .rounded)).foregroundStyle(.black.opacity(0.85))
            .frame(width: 48, height: 48).background(Palette.avatar(style), in: Circle())
            .overlay(alignment: .bottomTrailing) {
                if let activity {
                    Text(activity.emoji).font(.system(size: 17)).frame(width: 28, height: 28)
                        .background(Palette.background, in: Circle()).offset(x: 7, y: 5)
                } else if focusing { Circle().fill(Color.green).frame(width: 13, height: 13).overlay(Circle().stroke(Palette.background, lineWidth: 2)) }
            }.accessibilityElement(children: .ignore)
            .accessibilityLabel(name + (activity.map { "、" + $0.label } ?? (focusing ? "、集中中" : "")))
    }
}
struct Card<Content: View>: View {
    var color: Color = Palette.surface
    @ViewBuilder let content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 12) { content }.padding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(color, in: RoundedRectangle(cornerRadius: 30))
    }
}
struct EmptyCard: View {
    let title: String
    var message: String = ""
    var body: some View {
        Card {
            FocusEmblem().frame(width: 48, height: 48).padding(.bottom, 8)
            Text(title).font(.title3.bold())
            if !message.isEmpty { Text(message).font(.subheadline).foregroundStyle(Palette.secondary).fixedSize(horizontal: false, vertical: true).lineSpacing(3) }
        }
    }
}
struct SessionRow: View {
    let session: FocusSession
    var showsDisclosure = true
    private var subject: Subject { Subject(rawValue: session.plannedSubject) ?? .unknown }
    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 16) {
                symbol
                labels
                Spacer(minLength: 4)
                Text(session.durationLabel).font(.title3.bold()).fixedSize()
                if showsDisclosure {
                    Image(systemName: "chevron.right").font(.body.weight(.medium)).accessibilityHidden(true)
                }
            }
            VStack(alignment: .leading, spacing: 12) {
                HStack { symbol; Spacer(); Text(session.durationLabel).font(.title2.bold()) }
                labels
            }
        }.padding(20).frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.surface, in: RoundedRectangle(cornerRadius: 28)).contentShape(RoundedRectangle(cornerRadius: 28))
    }
    private var symbol: some View {
        Group {
            if session.videoURL != nil { ClipThumbnail(url: session.thumbnailURL).frame(width: 58, height: 72).clipShape(.rect(cornerRadius: 16)) }
            else {
                Image(systemName: "book.closed").font(.system(size: 24, weight: .medium))
                    .foregroundStyle(.black.opacity(0.8)).frame(width: 52, height: 56)
                    .background(Palette.subject(subject), in: RoundedRectangle(cornerRadius: 18))
            }
        }
    }
    private var labels: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(session.title).font(.headline).fixedSize(horizontal: false, vertical: true)
            Text(session.startedAt, format: .dateTime.month().day().hour().minute()).font(.caption).foregroundStyle(Palette.secondary)
            if let score = session.focusSummary.score(rating: session.selfRating) { Text("集中スコア \(score) · \(session.focusSummary.focusPercent ?? 0)%").font(.caption.bold()).foregroundStyle(Palette.interactive) }
            if let rating = session.selfRating { Text("実感 \(rating)/5").font(.caption).foregroundStyle(Palette.secondary) }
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

struct MinuteSlider: View {
    let title: String
    @Binding var minutes: Int
    var bounds: ClosedRange<Int> = 5...180
    var step = 5
    var identifier = "minuteSlider"

    var body: some View {
        GoalTimeControl(title: title, minutes: $minutes, bounds: bounds, step: step,
                        presets: (bounds.upperBound <= 30 ? [5, 10, 15, 30] : [15, 25, 50]).filter { bounds.contains($0) },
                        identifier: identifier, sliderIdentifier: identifier, isGoal: false)
    }
}

enum DurationDragPosition {
    static func offset(start: Int, translation: CGFloat, segmentWidth: CGFloat) -> CGFloat {
        min(segmentWidth * 2, max(0, CGFloat(start) * segmentWidth + translation))
    }
    static func index(offset: CGFloat, segmentWidth: CGFloat) -> Int {
        min(2, max(0, Int((offset / max(1, segmentWidth)).rounded())))
    }
}

struct FocusDurationPicker: View {
    @Binding var minutes: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @GestureState private var dragOffset: CGFloat? = nil
    private let choices = [15, 25, 50]

    var body: some View {
        GeometryReader { geometry in
            let width = max(1, (geometry.size.width - 8) / 3)
            let selected = choices.firstIndex(of: minutes) ?? 1
            // Keep an absolute position until GestureState resets. Committing minutes
            // must not apply the final translation again from the newly selected stop.
            let offset = dragOffset ?? CGFloat(selected) * width
            let preview = DurationDragPosition.index(offset: offset, segmentWidth: width)
            ZStack(alignment: .leading) {
                selection(width: width)
                    .offset(x: offset).accessibilityHidden(true)
                HStack(spacing: 0) {
                    ForEach(choices, id: \.self) { value in
                        Button {
                            withAnimation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.85)) { minutes = value }
                        } label: {
                            durationLabel(value, width: width)
                                .foregroundStyle(Palette.secondary)
                                .contentShape(Capsule())
                        }.buttonStyle(.plain)
                            .accessibilityLabel("\(value)分").accessibilityIdentifier("focusDuration\(value)")
                            .accessibilityAddTraits(minutes == value ? .isSelected : [])
                    }
                }
                // Labels stay in their own segments, like a tab bar. The moving lens
                // only changes the portion highlighted underneath, never the text itself.
                HStack(spacing: 0) {
                    ForEach(choices, id: \.self) { value in
                        durationLabel(value, width: width).foregroundStyle(.black)
                    }
                }
                .mask(alignment: .leading) {
                    Capsule().frame(width: width, height: 50).offset(x: offset)
                }
                .allowsHitTesting(false).accessibilityHidden(true)
            }.padding(4).modifier(HomeGlassSurface())
                .contentShape(Capsule())
                .highPriorityGesture(DragGesture(minimumDistance: 8)
                    .updating($dragOffset) { gesture, state, transaction in
                        guard abs(gesture.translation.width) > abs(gesture.translation.height) else { return }
                        transaction.animation = nil
                        state = DurationDragPosition.offset(start: selected,
                            translation: gesture.translation.width, segmentWidth: width)
                    }
                    .onEnded { gesture in
                        guard abs(gesture.translation.width) > abs(gesture.translation.height) else { return }
                        let finalOffset = DurationDragPosition.offset(start: selected,
                            translation: gesture.translation.width, segmentWidth: width)
                        withAnimation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.85)) {
                            minutes = choices[DurationDragPosition.index(offset: finalOffset, segmentWidth: width)]
                        }
                    })
                .animation(dragOffset == nil && !reduceMotion ? .spring(response: 0.28, dampingFraction: 0.85) : nil, value: offset)
                .sensoryFeedback(.selection, trigger: preview)
        }.frame(height: 58)
    }
    private func durationLabel(_ value: Int, width: CGFloat) -> some View {
        Text("\(value)分").font(.system(.body, design: .rounded, weight: .bold))
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge).lineLimit(1).minimumScaleFactor(0.7)
            .frame(width: width, height: 50)
    }
    private func selection(width: CGFloat) -> some View {
        Capsule().fill(Palette.yellow.opacity(reduceTransparency ? 1 : 0.65))
            .frame(width: width, height: 50)
    }
}

struct GoalTimeControl: View {
    let title: String
    @Binding var minutes: Int
    let bounds: ClosedRange<Int>
    let step: Int
    let presets: [Int]
    let identifier: String
    var sliderIdentifier: String? = nil
    var isGoal = true
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 8) {
                    Text(title).font(.headline)
                    valueLabel
                }
            } else {
                HStack {
                    Text(title).font(.headline)
                    Spacer()
                    valueLabel
                }
            }
            HStack(spacing: 12) {
                adjustmentButton("減らす", systemImage: "minus", delta: -step)
                Slider(value: Binding(get: { Double(minutes) }, set: { minutes = Int($0.rounded()) }),
                       in: Double(bounds.lowerBound)...Double(bounds.upperBound), step: Double(step)) {
                    Text(isGoal ? title + "の目標" : title)
                }.tint(Palette.interactive)
                    .accessibilityValue(durationLabel(minutes))
                    .accessibilityIdentifier(sliderIdentifier ?? identifier + "Slider")
                adjustmentButton("増やす", systemImage: "plus", delta: step)
            }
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
            .accessibilityIdentifier(identifier + "Value")
    }
    private var presetButtons: some View {
        ForEach(presets, id: \.self) { value in
            Button { minutes = value } label: {
                Text(durationLabel(value)).font(.subheadline.bold()).lineLimit(1)
                    .frame(maxWidth: .infinity, minHeight: 44).padding(.horizontal, 8)
                    .foregroundStyle(minutes == value ? Color.black : Palette.ink)
                    .background(minutes == value ? Palette.butter : Palette.background, in: Capsule())
            }.buttonStyle(.plain).accessibilityLabel((isGoal ? title + "の目標 " : title + " ") + durationLabel(value))
                .accessibilityAddTraits(minutes == value ? .isSelected : [])
        }
    }
    private func adjustmentButton(_ label: String, systemImage: String, delta: Int) -> some View {
        Button {
            // Existing goals are preserved until edited; then land on the next tick.
            let ticks = Double(minutes - bounds.lowerBound) / Double(step)
            let next = delta > 0 ? Int(floor(ticks)) + 1 : Int(ceil(ticks)) - 1
            minutes = min(bounds.upperBound, max(bounds.lowerBound, bounds.lowerBound + next * step))
        } label: {
            Image(systemName: systemImage).font(.system(size: 18, weight: .bold)).frame(width: 44, height: 44)
                .background(Palette.background, in: Circle())
        }.buttonStyle(.plain).accessibilityLabel((isGoal ? title + "の目標を" : title + "を") + String(step) + "分" + label)
            .accessibilityIdentifier(identifier + (delta > 0 ? "Increase" : "Decrease"))
            .disabled(delta > 0 ? minutes >= bounds.upperBound : minutes <= bounds.lowerBound)
    }
    private func durationLabel(_ value: Int) -> String {
        let hours = value / 60, remainder = value % 60
        if hours == 0 { return "\(remainder)分" }
        return remainder == 0 ? "\(hours)時間" : "\(hours)時間\(remainder)分"
    }
}

// One native glass surface per control, keeping reading content above the material.
struct HomeGlassSurface: ViewModifier {
    var prominent = false
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    func body(content: Content) -> some View {
        if #available(iOS 26, *), !reduceTransparency {
            content.background(prominent ? Palette.yellow : Palette.surface, in: Capsule())
                .glassEffect(.regular.tint(prominent ? Palette.yellow : .clear)
                .interactive(prominent), in: .capsule)
        } else {
            content.background(prominent ? Palette.yellow : Palette.surface, in: Capsule())
        }
    }
}
