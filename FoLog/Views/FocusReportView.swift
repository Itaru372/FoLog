import SwiftUI

struct FocusReportView: View {
    let session: FocusSession
    let rating: Int?
    @Environment(AIModelInstaller.self) private var installer
    var downloadedHere = false
    var compact = false
    // Count the score up once, the first time it is shown after a session.
    var reveal = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .largeTitle) private var scoreSize: CGFloat = 104
    @State private var counted: Int?
    @State private var beat = 0
    var body: some View {
        let summary = session.focusSummary
        let availability = summary.scoreAvailability(rating: rating, modelInstalled: installer.installed)
        VStack(alignment: .leading, spacing: Space.xl) {
            scoreCard(summary: summary, availability: availability)
            if !compact && summary.judged > 0 { details(summary: summary) }
        }
    }

    private func details(summary: FocusSummary) -> some View {
        VStack(alignment: .leading, spacing: Space.xl) {
            VStack(alignment: .leading, spacing: Space.md) {
                HStack {
                    Text("集中のながれ").font(.headline)
                    Spacer()
                    Text("AI判定 \(summary.coveragePercent)%").font(.caption).foregroundStyle(Palette.secondary)
                }
                FocusTimeline(session: session, precomputedSummary: summary).frame(height: 24)
                HStack {
                    Text("0:00"); Spacer(); Text(timeLabel(session.activeSeconds))
                }.font(.caption2).monospacedDigit().foregroundStyle(Palette.secondary)
            }
            VStack(spacing: 14) {
                durationRow("集中（推定）", seconds: summary.focused, symbol: "circle.fill", color: FocusState.focused.color)
                durationRow("停滞（推定）", seconds: summary.still, symbol: "pause.circle.fill", color: FocusState.still.color)
                durationRow("別のこと・離席", seconds: summary.distracted + summary.away, symbol: "arrow.turn.up.right.circle.fill", color: FocusState.away.color)
                durationRow("未判定", seconds: summary.unknown, symbol: "circle.dotted", color: Palette.secondary)
            }
            Text("停滞は動きの少なさから推定しています。下の記録をタップすると直せます。")
                .font(.caption).foregroundStyle(Palette.secondary).lineSpacing(3)
        }
    }
    private func scoreCard(summary: FocusSummary, availability: FocusScoreAvailability) -> some View {
        let score: Int? = if case .available(let value) = availability { value } else { nil }
        return StageCard(padding: Space.lg) {
            HStack {
                Text(session.title.isEmpty ? "集中スコア" : "\(session.title) · 集中スコア")
                    .font(.headline).foregroundStyle(.white.opacity(0.8))
                Spacer()
                if let label = RatingScale.label(rating) {
                    Label(label, systemImage: RatingScale.symbol(rating)).font(.caption.bold()).foregroundStyle(Palette.onYellow)
                        .lineLimit(1).fixedSize().dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                        .padding(.horizontal, 10).padding(.vertical, 6).background(Palette.yellow, in: Capsule())
                        .accessibilityLabel("実感 \(label)")
                }
            }
            if availability == .needsModel || (downloadedHere && summary.judged == 0) {
                Text("スコアなし").font(.headline)
                    .accessibilityIdentifier("focusScore")
                Rectangle().fill(.white.opacity(0.22)).frame(height: 1).padding(.vertical, 4)
                Text(session.durationLabel).font(.display(60)).monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.5).accessibilityIdentifier("focusDuration")
                Text("記録した時間").font(.subheadline.bold()).foregroundStyle(.white.opacity(0.85))
                if !installer.installed {
                    Text("AIをダウンロードすると\n次回から集中スコアが出ます")
                        .font(.headline).fixedSize(horizontal: false, vertical: true).padding(.top, Space.md)
                }
                ModelDownloadControl(readyNote: "次の集中からスコアが出ます")
                    .padding(.top, Space.sm)
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text((counted ?? score).map(String.init) ?? "—")
                        .font(.display(compact ? 96 : min(scoreSize, 132))).tracking(-3).monospacedDigit()
                        .contentTransition(.numericText()).minimumScaleFactor(0.5).lineLimit(1)
                        .accessibilityLabel(score.map(String.init) ?? "スコアなし")
                        .accessibilityIdentifier("focusScore")
                    Text("/ 100").font(.title3.bold()).foregroundStyle(.white.opacity(0.7))
                }.accessibilityElement(children: .combine).accessibilityIdentifier("focusScoreGroup")
                FocusMeter(progress: Double(counted ?? score ?? 0) / 100)
                if availability == .insufficientData {
                    Text("判定が足りないためスコアは出せません")
                        .font(.subheadline).foregroundStyle(.white.opacity(0.75))
                } else if availability == .needsRating {
                    Text("実感を選ぶとスコアが出ます")
                        .font(.subheadline).foregroundStyle(.white.opacity(0.75))
                }
                Rectangle().fill(.white.opacity(0.22)).frame(height: 1).padding(.vertical, 4)
                HStack(alignment: .top, spacing: Space.md) {
                    stat(summary.judged > 0 ? shortFocusDuration(summary.focused) : "—", "集中した時間", id: "focusPercent")
                    stat(session.durationLabel, "記録した時間", id: "focusDuration")
                }
                if !compact {
                    Text(summary.judged == 0 ? "AIの判定はありません"
                         : "判定できた時間の集中率 \(summary.assessedPercent ?? 0)% · 集中 \(duration(summary.focused))")
                        .font(.caption).foregroundStyle(.white.opacity(0.75))
                }
            }
        }
        .sensoryFeedback(.impact(weight: .light, intensity: 0.7), trigger: beat)
        .task(id: score) {
            guard reveal, !reduceMotion, let score, score > 0 else { counted = nil; return }
            counted = 0
            let beats = 6
            for step in 1...beats {
                guard (try? await Task.sleep(for: .milliseconds(step == 1 ? 250 : 80))) != nil else { return }
                withAnimation(.easeOut(duration: 0.14)) { counted = score * step / beats }
                beat += 1
            }
            counted = nil
        }
    }
    private func stat(_ value: String, _ label: String, id: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.system(.title, design: .rounded, weight: .black)).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.6).accessibilityIdentifier(id)
            Text(label).font(.caption.weight(.semibold)).foregroundStyle(.white.opacity(0.75))
        }.frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
    }
    private func durationRow(_ title: String, seconds: Double, symbol: String, color: Color) -> some View {
        HStack(spacing: Space.sm) {
            Image(systemName: symbol).foregroundStyle(color).frame(width: 24)
            Text(title).font(.subheadline)
            Spacer(minLength: 8)
            Text(duration(seconds)).font(.subheadline.bold()).monospacedDigit()
        }.accessibilityElement(children: .combine)
    }
    private func duration(_ seconds: Double) -> String {
        let value = max(0, Int(seconds.rounded(.down)))
        return value < 60 ? "\(value)秒" : "\(value / 60)分\(value % 60)秒"
    }
}

private func shortFocusDuration(_ seconds: Double) -> String {
    let value = max(0, Int(seconds.rounded()))
    return value < 60 ? "\(value)秒" : "\(value / 60)分"
}

// The colours of the timeline, showing only states present in this session with their durations.
struct FocusLegend: View {
    let summary: FocusSummary
    private var entries: [(label: String, color: Color, seconds: Double)] {
        [
            ("集中", FocusState.focused.color, summary.focused),
            ("停滞", FocusState.still.color, summary.still),
            ("別のこと・離席", FocusState.away.color, summary.distracted + summary.away),
        ].filter { $0.seconds >= 1 }
    }
    var body: some View {
        if !entries.isEmpty {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Space.md) { items }
                VStack(alignment: .leading, spacing: 6) { items }
            }.font(.caption.weight(.semibold)).foregroundStyle(Palette.supportingText)
        }
    }
    @ViewBuilder private var items: some View {
        ForEach(entries, id: \.label) { entry in
            HStack(spacing: 5) {
                Circle().fill(entry.color).frame(width: 8, height: 8)
                Text("\(entry.label) \(shortFocusDuration(entry.seconds))").monospacedDigit().lineLimit(1)
            }
        }
    }
}

struct FocusTimeline: View {
    let session: FocusSession
    var precomputedSummary: FocusSummary? = nil
    var body: some View {
        let summary = precomputedSummary ?? session.focusSummary
        let segments = FocusTimelineLayout.segments(spans: session.focusSpans, elapsed: session.activeSeconds)
        Canvas { context, size in
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Palette.line))
            guard session.activeSeconds > 0 else { return }
            for segment in segments {
                let start = segment.start / session.activeSeconds
                let end = segment.end / session.activeSeconds
                // Short moments away stay visible instead of vanishing below a pixel.
                let width = max(segment.state == .focused ? 0 : 2, (end - start) * size.width)
                let rect = CGRect(x: start * size.width, y: 0, width: width, height: size.height)
                context.fill(Path(rect), with: .color(segment.state.color))
            }
        }.clipShape(Capsule()).accessibilityElement(children: .ignore)
            .accessibilityLabel("集中のながれ。集中\(Int(summary.focused))秒、停滞\(Int(summary.still))秒、別のこと・離席\(Int(summary.distracted + summary.away))秒、未判定\(Int(summary.unknown))秒")
    }
}
