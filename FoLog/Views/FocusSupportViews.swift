import FamilyControls
import SwiftUI

// The four levels as one choice. Glass rows on the stage, a plain group in settings.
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
                        .foregroundStyle(onStage ? (selected ? Palette.onYellow.opacity(0.75) : .white.opacity(0.75)) : Palette.secondary)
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
            .padding(.horizontal, Space.md).padding(.vertical, 12)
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

// Opens Screen Time's own picker. Asks for access the first time.
struct BlockAppsControl: View {
    var onStage = false
    @State private var shield = ScreenTimeShield.shared
    @State private var picking = false
    @State private var asking = false

    var body: some View {
        @Bindable var shield = shield
        VStack(alignment: .leading, spacing: Space.xs) {
            Button {
                guard !asking else { return }
                asking = true
                Task {
                    if shield.authorized { picking = true } else { picking = await shield.requestAuthorization() }
                    asking = false
                }
            } label: {
                HStack(spacing: Space.sm) {
                    Image(systemName: "square.grid.2x2.fill").font(.footnote.bold())
                        .foregroundStyle(onStage ? .white : Palette.interactive)
                        .frame(width: 32, height: 32)
                        .background(onStage ? Color.white.opacity(0.14) : Palette.background, in: .rect(cornerRadius: 10))
                        .accessibilityHidden(true)
                    Text("止めるアプリ").font(.body.weight(onStage ? .bold : .medium))
                    Spacer(minLength: 4)
                    if asking { ProgressView() }
                    else {
                        Text(shield.selectedCount > 0 ? "\(shield.selectedCount)件" : "えらぶ").font(.subheadline)
                            .foregroundStyle(onStage ? .white.opacity(0.75) : Palette.secondary)
                    }
                    Image(systemName: "chevron.right").font(.footnote.weight(.semibold))
                        .foregroundStyle(onStage ? .white.opacity(0.6) : Palette.secondary).accessibilityHidden(true)
                }
                .foregroundStyle(onStage ? .white : Palette.ink)
                .padding(.horizontal, Space.md).padding(.vertical, 12)
                .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
                .contentShape(.rect(cornerRadius: Radius.lg))
                .modifier(BlockRowSurface(onStage: onStage))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("止めるアプリ")
            .accessibilityValue(shield.selectedCount > 0 ? "\(shield.selectedCount)件" : "未選択")
            .accessibilityIdentifier("blockApps")
            if let notice = shield.notice {
                Text(notice).font(.footnote).foregroundStyle(onStage ? .white.opacity(0.75) : Palette.secondary)
                    .padding(.horizontal, 4).fixedSize(horizontal: false, vertical: true)
            }
        }
        .familyActivityPicker(isPresented: $picking, selection: $shield.selection)
        .onAppear { shield.refresh() }
    }
}

private struct BlockRowSurface: ViewModifier {
    let onStage: Bool
    func body(content: Content) -> some View {
        if onStage { content.glass(interactive: true, in: RoundedRectangle(cornerRadius: Radius.lg)) }
        else { content.background(Palette.surface, in: .rect(cornerRadius: Radius.lg)) }
    }
}

struct FocusSupportView: View {
    @Environment(FocusCoordinator.self) private var focus
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(FocusSupportLevel.key) private var level = FocusSupportLevel.firm

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.xl) {
                VStack(alignment: .leading, spacing: Space.xs) {
                    SupportLevelList(level: $level)
                    Text(focus.screenCheckSupported
                         ? "集中中にほかのアプリを使うと、その画面をこのiPhoneの中でAIが確認します。画像は保存も送信もしません。"
                         : "このiPhoneでは画面の確認を使えません。FoLogを離れると記録を止めて通知します。")
                        .font(.footnote).foregroundStyle(Palette.secondary)
                        .padding(.horizontal, 4).fixedSize(horizontal: false, vertical: true)
                }
                if level == .strict {
                    VStack(alignment: .leading, spacing: Space.xs) {
                        BlockAppsControl()
                        Text("集中が終わるまで止めます。勉強に必要なときは、理由を伝えると使えます。")
                            .font(.footnote).foregroundStyle(Palette.secondary)
                            .padding(.horizontal, 4).fixedSize(horizontal: false, vertical: true)
                    }
                    .transition(.opacity)
                }
                if level != .off {
                    Button("iPhoneの通知設定を開く") {
                        if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
                    }.buttonStyle(SecondaryButton())
                }
                if let notice = focus.reminders.notice {
                    Text(notice).font(.footnote).foregroundStyle(Palette.secondary)
                }
            }
            .padding(Space.xl).readableContent()
            .animation(reduceMotion ? nil : .snappy(duration: 0.3), value: level)
        }
        .background(Palette.background).navigationTitle("集中サポート").navigationBarTitleDisplayMode(.inline)
        .onChange(of: level) { Task { await focus.updateReminderPreference(level.reminderMode) } }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await focus.updateReminderPreference(level.reminderMode) } }
        }
    }
}

// MARK: - First launch

struct OnboardingSupportStep: View {
    @AppStorage(FocusSupportLevel.key) private var level = FocusSupportLevel.firm
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        OnboardingStepLayout(title: "集中をどう守る？", detail: "ほかのアプリで脱線が続いたときの動きです。あとで変えられます。") {
            VStack(spacing: Space.md) {
                SupportLevelList(level: $level, onStage: true)
                if level == .strict {
                    BlockAppsControl(onStage: true).transition(.scale(scale: 0.9).combined(with: .opacity))
                }
            }
            .frame(maxWidth: 420)
            .animation(reduceMotion ? nil : .snappy(duration: 0.3), value: level)
        }
    }
}

// MARK: - In the focus room

// Shown over the camera while the chosen apps are stopped.
struct FocusBlockCard: View {
    let ask: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            HStack(alignment: .top, spacing: 14) {
                Image(systemName: "lock.fill").font(.title3.bold()).foregroundStyle(Palette.onYellow)
                    .frame(width: 44, height: 44).background(Palette.yellow, in: Circle())
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text("アプリを止めています").font(.headline)
                    Text("勉強に必要なら、理由を伝えると使えます")
                        .font(.subheadline).foregroundStyle(.white.opacity(0.75))
                }.fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("focusBlockCard")
            Button(action: ask) {
                Label("理由を伝える", systemImage: "bubble.left.fill").font(.subheadline.bold())
                    .foregroundStyle(Palette.cobalt)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(.white, in: Capsule()).contentShape(.capsule)
            }
            .buttonStyle(TactileSelection())
            .accessibilityIdentifier("openAppeal")
        }
        .padding(Space.md).frame(maxWidth: .infinity, alignment: .leading)
        .glass(in: RoundedRectangle(cornerRadius: Radius.lg))
    }
}

// The time left on an allowed use. The system counts it down without redrawing the room.
struct FocusGrantNotice: View {
    let until: Date?
    var body: some View {
        HStack(spacing: Space.xs) {
            Image(systemName: "lock.open.fill").font(.footnote.bold()).foregroundStyle(Palette.yellow)
                .accessibilityHidden(true)
            if let until {
                Text("あと \(Text(timerInterval: Date.now...max(Date.now, until), countsDown: true).monospacedDigit()) 使えます")
            } else {
                Text("制限なしで使えます")
            }
            Spacer(minLength: 0)
        }
        .font(.footnote.weight(.semibold))
        .padding(.horizontal, Space.md).padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glass(in: RoundedRectangle(cornerRadius: Radius.md))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("focusGrantNotice")
    }
}
