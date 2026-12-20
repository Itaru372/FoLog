import SwiftUI

// The three levels as one choice. Glass rows on the stage, a plain group in settings.
struct SupportLevelList: View {
    @Binding var level: FocusSupportLevel
    var onStage = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            if onStage {
                GlassEffectContainer(spacing: Space.xs) {
                    VStack(spacing: Space.xs) { ForEach(FocusSupportLevel.allCases) { row($0) } }
                }
            } else {
                VStack(spacing: 0) {
                    ForEach(FocusSupportLevel.allCases) { option in
                        row(option)
                        if option != FocusSupportLevel.allCases.last {
                            Divider().padding(.leading, 60).padding(.trailing, Space.md)
                        }
                    }
                }
                .background(Palette.surface, in: .rect(cornerRadius: Radius.lg))
            }
        }
        .animation(reduceMotion ? nil : .snappy(duration: 0.25), value: level)
        .sensoryFeedback(.selection, trigger: level)
    }

    private func row(_ option: FocusSupportLevel) -> some View {
        let selected = option == level
        return Button { level = option } label: {
            HStack(spacing: Space.sm) {
                Image(systemName: option.symbol).font(.footnote.bold())
                    .foregroundStyle(onStage ? (selected ? Palette.onYellow : .white) : Palette.interactive)
                    .frame(width: 32, height: 32)
                    .background(onStage ? Color.white.opacity(selected ? 0.4 : 0.14) : Palette.background, in: .rect(cornerRadius: 10))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(option.label).font(.body.weight(.bold))
                    Text(option.summary).font(.footnote)
                        .foregroundStyle(onStage ? (selected ? Palette.onYellow.opacity(0.85) : .white.opacity(0.9)) : Palette.supportingText)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 4)
                if onStage {
                    if selected {
                        Image(systemName: "checkmark").font(.body.bold()).transition(.scale.combined(with: .opacity))
                    }
                } else {
                    Image(systemName: selected ? "checkmark.circle.fill" : "circle").font(.title3)
                        .foregroundStyle(selected ? Palette.interactive : Palette.secondary.opacity(0.5))
                        .contentTransition(.symbolEffect(.replace))
                }
            }
            .multilineTextAlignment(.leading)
            .foregroundStyle(onStage ? (selected ? Palette.onYellow : .white) : Palette.ink)
            .padding(.horizontal, Space.md).padding(.vertical, onStage ? Space.md : Space.sm)
            .frame(maxWidth: .infinity, minHeight: 64, alignment: .leading)
            .contentShape(.rect(cornerRadius: Radius.lg))
            .modifier(StageRowGlass(enabled: onStage, selected: selected))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(option.label).accessibilityValue(option.summary)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("supportLevel-" + option.rawValue)
    }
}

private struct StageRowGlass: ViewModifier {
    let enabled: Bool
    let selected: Bool
    func body(content: Content) -> some View {
        if enabled {
            content.glass(tint: selected ? Palette.yellow : nil, interactive: true, in: RoundedRectangle(cornerRadius: Radius.lg))
        } else { content }
    }
}

struct FocusSupportView: View {
    @Environment(FocusCoordinator.self) private var focus
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(FocusSupportLevel.key) private var level = FocusSupportLevel.firm

    private var explanation: String {
        if level == .off { return String(localized: "Leaving FoLog pauses your session.") }
        if focus.screenCheckSupported {
            return String(localized: "When you allow sharing, FoLog checks other apps' screens on your iPhone. Images are never saved or uploaded. You'll get reminders if non-study use continues.")
        }
        return String(localized: "Screen check isn't available here. Leaving FoLog pauses your session and sends reminders.")
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.xl) {
                VStack(alignment: .leading, spacing: Space.xs) {
                    SupportLevelList(level: $level)
                    Text(explanation)
                        .font(.footnote).foregroundStyle(Palette.supportingText)
                        .padding(.horizontal, 4).fixedSize(horizontal: false, vertical: true)
                }
                if level != .off {
                    VStack(alignment: .leading, spacing: Space.xs) {
                        if let notice = focus.reminders.notice {
                            Text(notice).font(.footnote).foregroundStyle(Palette.supportingText)
                        }
                        Button("Open iPhone Notification Settings") {
                            if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
                        }.buttonStyle(SecondaryButton())
                    }
                    .transition(.opacity)
                }
            }
            .padding(Space.xl).readableContent()
            .animation(reduceMotion ? nil : .snappy(duration: 0.3), value: level)
        }
        .background(Palette.background).navigationTitle("Focus Support").navigationBarTitleDisplayMode(.inline)
        .onChange(of: level) { Task { await focus.updateSupportPreference(level) } }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await focus.updateSupportPreference(level) } }
        }
    }
}

// MARK: - First launch

struct OnboardingSupportStep: View {
    @AppStorage(FocusSupportLevel.key) private var level = FocusSupportLevel.firm

    var body: some View {
        OnboardingStepLayout(title: "Focus Support", detail: "Get reminders to return to studying when using other apps? You can change this later.") {
            SupportLevelList(level: $level, onStage: true)
                .frame(maxWidth: 420)
        }
    }
}
