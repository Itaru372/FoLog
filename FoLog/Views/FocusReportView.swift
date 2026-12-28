import SwiftUI

struct FocusReportView: View {
    let session: FocusSession
    @Environment(AIModelInstaller.self) private var installer
    var downloadedHere = false
    var compact = false
    var body: some View {
        let summary = session.focusSummary
        VStack(alignment: .leading, spacing: Space.xl) {
            estimateCard(summary: summary)
            if !compact && summary.judged > 0 { details(summary: summary) }
        }
    }

    private func details(summary: FocusSummary) -> some View {
        VStack(alignment: .leading, spacing: Space.xl) {
            VStack(alignment: .leading, spacing: Space.md) {
                HStack {
                    Text("Focus timeline").font(.headline)
                    Spacer()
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
    private func estimateCard(summary: FocusSummary) -> some View {
        StageCard(padding: Space.lg) {
            Label("AI Estimates", systemImage: "viewfinder").font(.headline)
            if let percent = summary.displayedFocusPercent {
                Text("Focused \(percent)% (est.)")
                    .font(.system(.title, design: .rounded, weight: .black))
                    .accessibilityIdentifier("focusScore")
            } else if summary.judged == 0 {
                Text("No AI check yet").font(.headline).accessibilityIdentifier("focusScore")
            }
            Divider().overlay(.white.opacity(0.35))
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout())
            layout {
                stat(session.durationLabel, "Recorded time", id: "focusDuration")
                if summary.judged > 0 {
                    stat(summary.judged.truncatingRemainder(dividingBy: 60) < 1 ? DurationCopy.short(summary.judged) : duration(summary.judged), "Checked time", id: "checkedDuration")
                }
            }
            if summary.judged == 0 && (!installer.installed || downloadedHere) {
                Text("AI tags your subject and activity as you film.").font(.subheadline)
                ModelDownloadControl().padding(.top, Space.xs)
            }
        }
    }

    @Environment(\.dynamicTypeSize) private var typeSize
    private func stat(_ value: String, _ label: LocalizedStringKey, id: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.system(.title, design: .rounded, weight: .black)).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.6)
            Text(label).font(.caption.weight(.semibold)).foregroundStyle(.white.opacity(0.94))
        }.frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .ignore).accessibilityLabel(Text(label))
            .accessibilityValue(value).accessibilityIdentifier(id)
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
            (String(localized: "Unjudged"), Palette.secondary, summary.unknown),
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
