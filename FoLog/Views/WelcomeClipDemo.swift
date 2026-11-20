import SwiftUI

// A sample print on the stage, in the same shape as the real ones on the home screen.
struct WelcomeClipDemo: View {
    var day: Bool
    var animating: Bool
    var body: some View {
        ZStack {
            if day {
                print.rotationEffect(.degrees(-9)).offset(x: -34, y: 6).opacity(0.55)
                print.rotationEffect(.degrees(-2)).offset(x: -14, y: 2).opacity(0.8)
            }
            print
                .overlay(alignment: .bottomLeading) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(day ? "1時間15分" : "数学 25分").font(.system(.title3, design: .rounded, weight: .black))
                        Text(day ? "今日の動画 3本" : "動画 0:10").font(.caption.bold())
                    }.foregroundStyle(Palette.onYellow).padding(.horizontal, 14).padding(.vertical, 10)
                        .background(Palette.yellow, in: .rect(cornerRadius: 14))
                        .overlay(RoundedRectangle(cornerRadius: 14).stroke(.white, lineWidth: 3))
                        .rotationEffect(.degrees(-4)).offset(x: -18, y: 14)
                }
                .overlay {
                    Image(systemName: "play.fill").font(.title2.bold()).foregroundStyle(Palette.onYellow)
                        .frame(width: 64, height: 64).background(Palette.yellow, in: Circle())
                }
                .rotationEffect(.degrees(4))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(day ? "一日の動画のサンプル" : "一回の動画のサンプル")
    }
    private var print: some View {
        Image("ClipPreview").resizable().scaledToFill().frame(width: 216, height: 288)
            .clipShape(.rect(cornerRadius: 18))
            .overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(.white, lineWidth: 6) }
            .shadow(color: .black.opacity(0.3), radius: 18, y: 10)
    }
}
