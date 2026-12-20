import ActivityKit
import SwiftUI
import WidgetKit

@main struct FoLogWidgetBundle: WidgetBundle {
    var body: some Widget { FoLogFocusWidget() }
}

// The same yellow and cobalt as the app: yellow marks the recording, cobalt is the stage.
private let islandAccent = Color(red: 1, green: 0.9, blue: 0.30)
private let islandCobalt = Color(red: 0.15, green: 0.27, blue: 0.94)
private let islandNight = Color(red: 0.02, green: 0.05, blue: 0.27)

struct FoLogFocusWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: FoLogFocusAttributes.self) { context in
            FocusLockScreenView(state: context.state, expired: context.isStale,
                url: FocusReturnLink.url(sessionID: context.attributes.sessionID))
                .activityBackgroundTint(islandNight)
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            let state = context.state, expired = context.isStale
            let url = FocusReturnLink.url(sessionID: context.attributes.sessionID)
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading, priority: 1) {
                    HStack(spacing: 10) {
                        FocusBadge(state: state, size: 40)
                        Text(activityLabel(state, expired: expired)).font(.system(.headline, design: .rounded, weight: .heavy))
                            .lineLimit(1).fixedSize()
                    }.padding(.leading, 4).frame(maxHeight: .infinity)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    FocusActivityTime(state: state, expired: expired)
                        .font(.system(size: 34, weight: .black, design: .rounded))
                        .foregroundStyle(state.phase == .away ? islandAccent : .white)
                        .frame(maxHeight: .infinity, alignment: .trailing).padding(.trailing, 4)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 10) {
                        HStack(spacing: 10) {
                            FocusTicks(state: state, expired: expired)
                            Text(state.phase == .resting ? String(localized: "Break") : DurationCopy.compactMinutes(context.attributes.targetMinutes))
                                .font(.caption.bold()).foregroundStyle(.white.opacity(0.7)).fixedSize()
                        }
                        if state.phase == .away || expired { ReturnLink(url: url) }
                    }.padding(.horizontal, 4).padding(.top, 6).padding(.bottom, 2)
                }
            } compactLeading: {
                // Away is the one state that asks for something, so it gets the solid badge.
                Group {
                    if state.phase == .away || expired { FocusBadge(state: state, size: 23) }
                    else {
                        FocusRing(state: state, expired: expired, lineWidth: 3) {
                            if state.phase == .paused {
                                Image(systemName: state.symbol).font(.system(size: 8, weight: .black)).foregroundStyle(islandAccent)
                            }
                        }.frame(width: 23, height: 23)
                    }
                }.padding(.leading, 2)
                    .accessibilityLabel(activityLabel(state, expired: expired))
            } compactTrailing: {
                FocusActivityTime(state: state, expired: expired)
                    .font(.system(.callout, design: .rounded, weight: .heavy))
                    .foregroundStyle(state.phase == .away ? islandAccent : .white)
                    .frame(width: 54)
            } minimal: {
                Group {
                    if state.phase == .away || expired { FocusBadge(state: state, size: 23) }
                    else {
                        FocusRing(state: state, expired: expired, lineWidth: 3) {
                            Image(systemName: state.symbol).font(.system(size: 8, weight: .black)).foregroundStyle(islandAccent)
                        }.frame(width: 23, height: 23)
                    }
                }.accessibilityLabel(activityLabel(state, expired: expired))
            }
            .widgetURL(url)
            .keylineTint(islandAccent)
        }
    }
}

private func activityLabel(_ state: FoLogFocusAttributes.ContentState, expired: Bool) -> String {
    if !expired, state.phase == .focusing, state.remainingSeconds == 0 { return String(localized: "Goal Hit") }
    if expired, state.countdownEnd != nil { return state.phase == .resting ? String(localized: "Break Over") : String(localized: "Time's Up") }
    if expired { return String(localized: "Open FoLog") }
    return state.label
}

// The running interval: the whole target while focusing, the rest of a break otherwise.
private func interval(_ state: FoLogFocusAttributes.ContentState, expired: Bool) -> ClosedRange<Date>? {
    guard !expired, let end = state.countdownEnd else { return nil }
    let length = state.phase == .focusing ? state.targetSeconds : state.remainingSeconds
    return end.addingTimeInterval(-Double(max(1, length)))...end
}

private func fraction(_ state: FoLogFocusAttributes.ContentState, expired: Bool) -> Double {
    if expired, state.countdownEnd != nil { return 1 }
    return min(1, max(0, 1 - Double(state.remainingSeconds) / Double(max(1, state.targetSeconds))))
}

private struct FocusActivityTime: View {
    let state: FoLogFocusAttributes.ContentState
    let expired: Bool
    var body: some View {
        Group {
            if expired, state.countdownEnd != nil { Text("0:00") }
            else if let end = state.countdownEnd {
                Text(timerInterval: end.addingTimeInterval(-Double(max(1, state.remainingSeconds)))...end, countsDown: true)
            } else { Text(state.timeLabel) }
        }.monospacedDigit().lineLimit(1).minimumScaleFactor(0.6).multilineTextAlignment(.trailing)
    }
}

// A ring that keeps filling while the app is suspended.
private struct FocusRing<Glyph: View>: View {
    let state: FoLogFocusAttributes.ContentState
    let expired: Bool
    var lineWidth: CGFloat = 3
    @ViewBuilder let glyph: Glyph
    var body: some View {
        ZStack {
            Circle().stroke(islandAccent.opacity(0.28), lineWidth: lineWidth)
            if let interval = interval(state, expired: expired) {
                ProgressView(timerInterval: interval, countsDown: false) { EmptyView() } currentValueLabel: { EmptyView() }
                    .progressViewStyle(.circular).tint(islandAccent)
            } else {
                Circle().trim(from: 0, to: fraction(state, expired: expired))
                    .stroke(islandAccent, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)).rotationEffect(.degrees(-90))
            }
            glyph
        }.padding(lineWidth / 2)
    }
}

private struct FocusBadge: View {
    let state: FoLogFocusAttributes.ContentState
    var size: CGFloat = 40
    var body: some View {
        Image(systemName: state.symbol).font(.system(size: size * 0.42, weight: .black)).foregroundStyle(.black)
            .frame(width: size, height: size).background(islandAccent, in: Circle())
            .accessibilityHidden(true)
    }
}

// The app's tick meter. Ticks light up one by one as the time runs.
private struct FocusTicks: View {
    let state: FoLogFocusAttributes.ContentState
    let expired: Bool
    var count = 28
    var body: some View {
        ticks.foregroundStyle(.white.opacity(0.24))
            .overlay {
                Group {
                    if let interval = interval(state, expired: expired) {
                        ProgressView(timerInterval: interval, countsDown: false) { EmptyView() } currentValueLabel: { EmptyView() }
                            .progressViewStyle(.linear).tint(islandAccent).scaleEffect(x: 1, y: 8)
                    } else {
                        GeometryReader { proxy in
                            Rectangle().fill(islandAccent).frame(width: proxy.size.width * fraction(state, expired: expired))
                        }
                    }
                }.mask { ticks }
            }
            .frame(height: 16)
            .accessibilityHidden(true)
    }
    private var ticks: some View {
        HStack(spacing: 3) { ForEach(0..<count, id: \.self) { _ in Capsule() } }
    }
}

private struct ReturnLink: View {
    let url: URL
    var body: some View {
        Link(destination: url) {
            HStack { Text("Back to Session"); Spacer(); Image(systemName: "arrow.up.right") }
                .font(.subheadline.weight(.heavy)).padding(.horizontal, 18).frame(minHeight: 44)
                .foregroundStyle(.black).background(islandAccent, in: Capsule())
        }
    }
}

private struct FocusLockScreenView: View {
    let state: FoLogFocusAttributes.ContentState
    let expired: Bool
    let url: URL
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                FocusBadge(state: state, size: 44)
                VStack(alignment: .leading, spacing: 2) {
                    Text(activityLabel(state, expired: expired)).font(.headline)
                    Text("FoLog").font(.caption.weight(.black)).foregroundStyle(islandAccent)
                }
                Spacer(minLength: 8)
                FocusActivityTime(state: state, expired: expired)
                    .font(.system(size: 44, weight: .black, design: .rounded))
                    .foregroundStyle(state.phase == .away ? islandAccent : .white)
                    .frame(maxWidth: 150, alignment: .trailing)
            }
            FocusTicks(state: state, expired: expired, count: 34)
            if state.phase == .away || expired { ReturnLink(url: url) }
        }.padding(18).foregroundStyle(.white).fontDesign(.rounded)
            .background(LinearGradient(colors: [islandCobalt, islandNight], startPoint: .topLeading, endPoint: .bottomTrailing))
            .widgetURL(url)
    }
}

#Preview("Focusing", as: .dynamicIsland(.compact), using: FoLogFocusAttributes(sessionID: UUID(), targetMinutes: 25)) {
    FoLogFocusWidget()
} contentStates: {
    FoLogFocusAttributes.ContentState(phase: .focusing, remainingSeconds: 1450, targetSeconds: 1500, countdownEnd: .now.addingTimeInterval(1450))
}

#Preview("Back to Session", as: .dynamicIsland(.expanded), using: FoLogFocusAttributes(sessionID: UUID(), targetMinutes: 25)) {
    FoLogFocusWidget()
} contentStates: {
    FoLogFocusAttributes.ContentState(phase: .away, remainingSeconds: 745, targetSeconds: 1500, awaySince: .now)
}

#Preview("Minimal", as: .dynamicIsland(.minimal), using: FoLogFocusAttributes(sessionID: UUID(), targetMinutes: 25)) {
    FoLogFocusWidget()
} contentStates: {
    FoLogFocusAttributes.ContentState(phase: .away, remainingSeconds: 745, targetSeconds: 1500, awaySince: .now)
}

#Preview("Lock Screen", as: .content, using: FoLogFocusAttributes(sessionID: UUID(), targetMinutes: 25)) {
    FoLogFocusWidget()
} contentStates: {
    FoLogFocusAttributes.ContentState(phase: .away, remainingSeconds: 745, targetSeconds: 1500, awaySince: .now)
}
