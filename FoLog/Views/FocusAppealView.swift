import SwiftUI

// A short talk with the on-device AI about why a stopped app is needed.
// Nothing here is stored: the conversation ends with the sheet.
struct FocusAppealView: View {
    @Environment(FocusCoordinator.self) private var focus
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var turns = [AppealTurn(role: .advisor, text: "何に使いたい？")]
    @State private var draft = ""
    @State private var thinking = false
    @State private var minutes = 10
    @State private var unlimited = false
    @State private var granted = false
    @SwiftUI.FocusState private var typing: Bool

    private var offered: Bool { turns.last?.offersTime == true }
    private var message: String { draft.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("理由を伝える").font(.title2.bold()).accessibilityAddTraits(.isHeader)
                Spacer()
                SheetCloseButton(floating: true)
            }
            .padding(.horizontal, Space.lg).padding(.top, Space.lg).padding(.bottom, Space.xs)
            ScrollViewReader { reader in
                ScrollView {
                    VStack(spacing: Space.xs) {
                        ForEach(turns) { turn in
                            AppealBubble(turn: turn).id(turn.id)
                                .transition(reduceMotion ? .opacity : .scale(scale: 0.9, anchor: turn.role == .user ? .bottomTrailing : .bottomLeading).combined(with: .opacity))
                        }
                        if thinking {
                            AppealThinking().id("thinking").transition(.opacity)
                        }
                        if offered {
                            offer.id("offer").padding(.top, Space.xs)
                                .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                        }
                    }
                    .padding(.horizontal, Space.lg).padding(.vertical, Space.sm)
                    .readableContent()
                }
                .scrollDismissesKeyboard(.interactively)
                .defaultScrollAnchor(.bottom)
                .onChange(of: turns.count) { scroll(reader) }
                .onChange(of: thinking) { scroll(reader) }
            }
            if !offered { composer }
        }
        .background(Palette.background)
        .animation(reduceMotion ? nil : .snappy(duration: 0.3), value: turns)
        .animation(reduceMotion ? nil : .snappy(duration: 0.3), value: thinking)
        .sensoryFeedback(.success, trigger: granted) { _, granted in granted }
        .sensoryFeedback(.impact(weight: .light), trigger: turns.count)
        .presentationDetents([.large]).presentationDragIndicator(.visible)
        .presentationBackground(Palette.background)
        .onAppear { typing = true }
    }

    // The time control the AI hands over once it agrees.
    private var offer: some View {
        Card {
            MinuteSlider(title: "使う時間", minutes: $minutes, bounds: 5...30, identifier: "grantMinutes")
                .disabled(unlimited).opacity(unlimited ? 0.4 : 1)
            Divider().padding(.vertical, 4)
            Toggle("制限なし", isOn: $unlimited).font(.headline).tint(Palette.interactive)
                .accessibilityIdentifier("grantUnlimited")
            Button(unlimited ? "制限なしで使う" : "\(minutes)分使う") {
                granted = true
                focus.grant(minutes: unlimited ? nil : minutes)
                dismiss()
            }
            .buttonStyle(SolidButton()).padding(.top, 4)
            .accessibilityIdentifier("grantUse")
            Text("脱線が続くと、もう一度止めます").font(.footnote).foregroundStyle(Palette.secondary)
                .frame(maxWidth: .infinity)
        }
        .animation(reduceMotion ? nil : .snappy(duration: 0.25), value: unlimited)
    }

    private var composer: some View {
        let canSend = !message.isEmpty && !thinking
        return GlassEffectContainer(spacing: Space.xs) {
            HStack(alignment: .bottom, spacing: Space.xs) {
                TextField("理由", text: $draft, prompt: Text("例：英単語を調べたい"), axis: .vertical)
                    .lineLimit(1...4).focused($typing)
                    .padding(.leading, Space.md).padding(.vertical, 11).frame(minHeight: 44)
                    .accessibilityIdentifier("appealField")
                Button(action: send) {
                    Image(systemName: "arrow.up").font(.title3.bold())
                        .foregroundStyle(canSend ? .white : Palette.ink.opacity(0.65))
                        .frame(width: 44, height: 44)
                        .background(canSend ? Palette.cobalt : Palette.line, in: Circle())
                }
                .buttonStyle(.plain).disabled(!canSend)
                .accessibilityLabel("送る").accessibilityIdentifier("appealSend")
            }
            .padding(5).glass(in: RoundedRectangle(cornerRadius: 27))
        }
        .padding(.horizontal, Space.lg).padding(.vertical, Space.sm)
        .readableContent()
    }

    private func send() {
        let text = message
        guard !text.isEmpty, !thinking else { return }
        draft = ""
        turns.append(AppealTurn(role: .user, text: text))
        thinking = true
        Task {
            let reply = await focus.advise(turns)
            thinking = false
            if reply.offersTime { typing = false }
            turns.append(AppealTurn(role: .advisor, text: reply.text, offersTime: reply.offersTime))
        }
    }

    private func scroll(_ reader: ScrollViewProxy) {
        withAnimation(reduceMotion ? nil : .snappy(duration: 0.3)) {
            let target = offered ? AnyHashable("offer") : thinking ? AnyHashable("thinking") : (turns.last.map { AnyHashable($0.id) } ?? AnyHashable("offer"))
            reader.scrollTo(target, anchor: .bottom)
        }
    }
}

private struct AppealBubble: View {
    let turn: AppealTurn
    var body: some View {
        let mine = turn.role == .user
        Text(turn.text).font(.body)
            .foregroundStyle(mine ? .white : Palette.ink)
            .padding(.horizontal, mine ? Space.md : 0).padding(.vertical, 10)
            .background(mine ? Palette.cobalt : .clear, in: .rect(cornerRadius: 20))
            .frame(maxWidth: 300, alignment: mine ? .trailing : .leading)
            .frame(maxWidth: .infinity, alignment: mine ? .trailing : .leading)
            .accessibilityLabel((mine ? "自分：" : "AI：") + turn.text)
    }
}

private struct AppealThinking: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        Image(systemName: "ellipsis").font(.title3.bold()).foregroundStyle(Palette.secondary)
            .symbolEffect(.variableColor.iterative, isActive: !reduceMotion)
            .frame(minHeight: 40)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityLabel("AIが考えています")
    }
}
