import SwiftUI

struct WelcomeClipDemo: View {
    var day: Bool
    var animating: Bool
    var body: some View {
        ZStack(alignment: .bottomLeading) {
            Image("ClipPreview").resizable().scaledToFill().frame(width: 270, height: 290).clipped()
            Image(systemName: "play.fill").font(.system(size: 28, weight: .bold)).foregroundStyle(.white)
                .padding(22).background(.black.opacity(0.35), in: Circle()).frame(maxWidth: .infinity, maxHeight: .infinity)
            VStack(alignment: .leading, spacing: 6) {
                Text(day ? "1時間15分" : "数学 25分").font(.title3.bold())
                Text(day ? "動画 00:30" : "動画 00:10").font(.caption.bold())
            }.foregroundStyle(.black).padding(15).background(Palette.yellow, in: .rect(cornerRadius: 18))
                .rotationEffect(.degrees(day ? 3 : -3)).padding(15)
        }.frame(width: 270, height: 290).clipShape(.rect(cornerRadius: 30))
            .rotationEffect(.degrees(day ? 3 : -3))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(day ? "一日の動画のサンプル" : "一回の動画のサンプル")
    }
}
