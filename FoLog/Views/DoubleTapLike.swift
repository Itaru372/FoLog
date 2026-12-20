import SwiftUI

struct DoubleTapLike: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let action: () async -> Bool
    @State private var pulse = false
    @State private var feedback = 0
    func body(content: Content) -> some View {
        content.contentShape(Rectangle())
            .onTapGesture(count: 2) { send() }
            .accessibilityAction(named: "Like") { send() }
            .overlay {
                if pulse {
                    Image(systemName: "heart.fill").font(.system(size: 76, weight: .black)).foregroundStyle(Palette.yellow)
                        .shadow(color: .black.opacity(0.15), radius: 10).allowsHitTesting(false)
                        .transition(reduceMotion ? .opacity : .scale.combined(with: .opacity))
                }
            }.sensoryFeedback(.impact(weight: .light), trigger: feedback)
    }
    private func send() {
        Task {
            guard await action() else { return }
            feedback += 1
            withAnimation(reduceMotion ? .linear(duration: 0.1) : .spring(response: 0.28, dampingFraction: 0.6)) { pulse = true }
            try? await Task.sleep(for: .milliseconds(650))
            withAnimation(.easeOut(duration: 0.18)) { pulse = false }
        }
    }
}
