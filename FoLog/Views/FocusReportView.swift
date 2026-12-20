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
                    Text("Focus timeline").font(.headline)
                    Spacer()
                    Text("AI check \(summary.coveragePercent)%").font(.caption).foregroundStyle(Palette.secondary)
                }
                FocusTimeline(session: session, precomputedSummary: summary).frame(height: 24)
                HStack {
                    Text("0:00"); Spacer(); Text(timeLabel(session.activeSeconds))
                }.font(.caption2).monospacedDigit().foregroundStyle(Palette.secondary)
            }
            VStack(spacing: 14) {
                durationRow("Focused (est.)", seconds: summary.focused, symbol: "circle.fill", color: FocusState.focused.color)
                durationRow("Idle (est.)", seconds: summary.still, symbol: "pause.circle.fill", color: FocusState.still.color)
                durationRow("Off-task / Away", seconds: summary.distracted + summary.away, symbol: "arrow.turn.up.right.circle.fill", color: FocusState.away.color)
                durationRow("Unjudged", seconds: summary.unknown, symbol: "circle.dotted", color: Palette.secondary)
            }
            Text("Idle time is estimated from low movement. Tap any entry below to edit it.")
                .font(.caption).foregroundStyle(Palette.secondary).lineSpacing(3)
        }
    }
    private func scoreCard(summary: FocusSummary, availability: FocusScoreAvailability) -> some View {
        let score: Int? = if case .available(let value) = availability { value } else { nil }
        return StageCard(padding: Space.lg) {
            HStack {
                Text(session.title.isEmpty ? String(localized: "Focus Score") : String(localized: "\(session.title) · Focus Score"))
                    .font(.headline).foregroundStyle(.white.opacity(0.8))
                Spacer()
                if let label = RatingScale.label(rating) {
                    Label(label, systemImage: RatingScale.symbol(rating)).font(.caption.bold()).foregroundStyle(Palette.onYellow)
                        .lineLimit(1).fixedSize().dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                        .padding(.horizontal, 10).padding(.vertical, 6).background(Palette.yellow, in: Capsule())
                        .accessibilityLabel(String(localized: "Feeling: \(label)"))
                }
            }
            if availability == .needsModel || (downloadedHere && summary.judged == 0) {
                Text("No score").font(.headline)
                    .accessibilityIdentifier("focusScore")
                Rectangle().fill(.white.opacity(0.22)).frame(height: 1).padding(.vertical, 4)
                Text(session.durationLabel).font(.display(60)).monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.5).accessibilityIdentifier("focusDuration")
                Text("Recorded time").font(.subheadline.bold()).foregroundStyle(.white.opacity(0.85))
                if !installer.installed {
                    Text("Download AI to see\nyour score next time")
                        .font(.headline).fixedSize(horizontal: false, vertical: true).padding(.top, Space.md)
                }
                ModelDownloadControl(readyNote: "Scores appear starting next session")
                    .padding(.top, Space.sm)
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text((counted ?? score).map(String.init) ?? "—")
                        .font(.display(compact ? 96 : min(scoreSize, 132))).tracking(-3).monospacedDigit()
                        .contentTransition(.numericText()).minimumScaleFactor(0.5).lineLimit(1)
                        .accessibilityLabel(score.map(String.init) ?? String(localized: "No score"))
                        .accessibilityIdentifier("focusScore")
                    Text("/ 100").font(.title3.bold()).foregroundStyle(.white.opacity(0.7))
                }.accessibilityElement(children: .combine).accessibilityIdentifier("focusScoreGroup")
                FocusMeter(progress: Double(counted ?? score ?? 0) / 100)
                if availability == .insufficientData {
                    Text("Not enough data for a score")
                        .font(.subheadline).foregroundStyle(.white.opacity(0.75))
                } else if availability == .needsRating {
                    Text("Add how it felt to see your score")
                        .font(.subheadline).foregroundStyle(.white.opacity(0.75))
                }
                Rectangle().fill(.white.opacity(0.22)).frame(height: 1).padding(.vertical, 4)
                HStack(alignment: .top, spacing: Space.md) {
                    stat(summary.judged > 0 ? shortFocusDuration(summary.focused) : "—", "Focused time", id: "focusPercent")
                    stat(session.durationLabel, "Recorded time", id: "focusDuration")
                }
                if !compact {
                    Text(summary.judged == 0 ? String(localized: "No AI check yet")
                         : String(localized: "Checked focus rate \(summary.assessedPercent ?? 0)% · Focused \(duration(summary.focused))"))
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
    private func stat(_ value: String, _ label: LocalizedStringKey, id: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.system(.title, design: .rounded, weight: .black)).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.6).accessibilityIdentifier(id)
            Text(label).font(.caption.weight(.semibold)).foregroundStyle(.white.opacity(0.75))
        }.frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
    }
    private func durationRow(_ title: LocalizedStringKey, seconds: Double, symbol: String, color: Color) -> some View {
        HStack(spacing: Space.sm) {
            Image(systemName: symbol).foregroundStyle(color).frame(width: 24)
            Text(title).font(.subheadline)
            Spacer(minLength: 8)
            Text(duration(seconds)).font(.subheadline.bold()).monospacedDigit()
        }.accessibilityElement(children: .combine)
    }
    private func duration(_ seconds: Double) -> String {
        DurationCopy.minutesAndSeconds(seconds)
    }
}

private func shortFocusDuration(_ seconds: Double) -> String {
    DurationCopy.short(seconds)
}

// The colours of the timeline, showing only states present in this session with their durations.
struct FocusLegend: View {
    let summary: FocusSummary
    private var entries: [(label: String, color: Color, seconds: Double)] {
        [
            (String(localized: "Focused"), FocusState.focused.color, summary.focused),
            (String(localized: "Idle"), FocusState.still.color, summary.still),
            (String(localized: "Off-task / Away"), FocusState.away.color, summary.distracted + summary.away),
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
            .accessibilityLabel("Focus timeline. Focused \(Int(summary.focused)) sec, idle \(Int(summary.still)) sec, off-task or away \(Int(summary.distracted + summary.away)) sec, unjudged \(Int(summary.unknown)) sec")
    }
}
