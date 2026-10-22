import SwiftUI

enum Palette {
    static let ink = Color.primary
    static let coral = Color(red: 0.91, green: 0.35, blue: 0.24)
    static let secondary = Color.secondary
    static let interactive = Color("InteractiveAccent")
    static let accent = Color(red: 0.72, green: 0.25, blue: 0.17)
    static let peach = Color(red: 1, green: 0.84, blue: 0.77)
    static let yellow = Color(red: 1, green: 0.87, blue: 0.48)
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
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(.title3, design: .rounded, weight: .bold))
            .frame(maxWidth: .infinity).padding(.vertical, 20)
            .foregroundStyle(.white).controlSurface(enabled ? Palette.accent : .gray, prominent: true)
            .opacity(enabled ? (configuration.isPressed ? 0.75 : 1) : 0.45)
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
        Image(systemName: "book.closed").font(.system(size: 24, weight: .medium))
            .foregroundStyle(.black.opacity(0.8)).frame(width: 52, height: 56)
            .background(Palette.subject(subject), in: RoundedRectangle(cornerRadius: 18))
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
