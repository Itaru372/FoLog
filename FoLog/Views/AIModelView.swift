import SwiftUI

struct AIModelView: View {
    @Environment(AIModelInstaller.self) private var installer
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Text("端末内AI").font(.largeTitle.bold()).tracking(-1)
                Card(color: Palette.butter) {
                    HStack {
                        Text("🌱").font(.system(size: 40)); Spacer()
                        Text(installer.installed ? "インストール済み" : "未インストール").font(.caption.bold()).padding(10).background(.white.opacity(0.7), in: Capsule())
                    }
                    Text(installer.choice.name).font(.title2.bold())
                    Text("MLX · 4bit · 約\(ByteCountFormatter.string(fromByteCount: installer.choice.bytes, countStyle: .file))").font(.subheadline).foregroundStyle(Palette.secondary)
                }
                if installer.downloading {
                    ProgressView(value: installer.progress).tint(Palette.interactive)
                    Text(installer.status).font(.subheadline)
                    Text("アプリを開いたままお待ちください").font(.footnote).foregroundStyle(Palette.secondary)
                    Button("中断する") { installer.cancel() }.buttonStyle(SecondaryButton())
                } else if installer.installed {
                    Label("準備完了", systemImage: "checkmark.circle.fill").font(.headline).foregroundStyle(Palette.interactive)
                } else {
                    Button(installer.errorMessage == nil ? "AIをインストール" : "もう一度試す") { installer.install() }.buttonStyle(PrimaryButton())
                    Text("Hugging Faceからダウンロードします").font(.footnote).foregroundStyle(Palette.secondary)
                    if let error = installer.errorMessage { Text(error).font(.subheadline).foregroundStyle(Palette.secondary) }
                }
                Link("モデルの配布元を見る", destination: URL(string: "https://huggingface.co/" + installer.choice.repository)!).font(.subheadline).frame(minHeight: 44)
            }.padding(24).readableContent()
        }.background(Palette.background).navigationTitle("端末内AI").navigationBarTitleDisplayMode(.inline)
    }
}
