import SwiftUI

struct AIModelView: View {
    @Environment(AIModelInstaller.self) private var installer
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Text("このiPhoneに、\nぴったりのAIを。").font(.largeTitle.bold()).tracking(-1)
                Text("机の活動を、画像を送らずに見守ります。").foregroundStyle(Palette.secondary)
                Card(color: Palette.butter) {
                    HStack {
                        Text("🌱").font(.system(size: 40)); Spacer()
                        Text(installer.installed ? "インストール済み" : "このiPhoneにおすすめ").font(.caption.bold()).padding(10).background(.white.opacity(0.7), in: Capsule())
                    }
                    Text(installer.choice.name).font(.title2.bold())
                    Text("MLX · 4bit · 約\(ByteCountFormatter.string(fromByteCount: installer.choice.bytes, countStyle: .file))").font(.subheadline).foregroundStyle(Palette.secondary)
                    Text("RAMに合わせて自動で選びます。4GB以下は450M、6GBは1.6B、8GB以上は3B。").font(.footnote).foregroundStyle(Palette.secondary)
                }
                if installer.downloading {
                    ProgressView(value: installer.progress).tint(Palette.interactive)
                    Text(installer.status).font(.subheadline)
                    Text("アプリを開いたまま待ってね。ファイルの確認が終わると進みます。").font(.footnote).foregroundStyle(Palette.secondary)
                    Button("中断する") { installer.cancel() }.buttonStyle(SecondaryButton())
                } else if installer.installed {
                    Label("準備できたよ", systemImage: "checkmark.circle.fill").font(.headline).foregroundStyle(Palette.interactive)
                    Text("インストール後は、ネットがなくても画像AIが使えます。").foregroundStyle(Palette.secondary)
                } else {
                    Button(installer.errorMessage == nil ? "AIをインストール" : "もう一度試す") { installer.install() }.buttonStyle(PrimaryButton())
                    Text("Hugging Faceからダウンロードします。Wi-Fiでの準備がおすすめです。アカウントやAPIキーは不要です。").font(.footnote).foregroundStyle(Palette.secondary)
                    if let error = installer.errorMessage { Text(error).font(.subheadline).foregroundStyle(Palette.secondary) }
                }
                Card {
                    Label("画像は、このiPhoneの中だけ", systemImage: "lock.shield").font(.headline)
                    Text("Hugging Faceへの接続はモデルのダウンロードだけ。カメラ画像・活動の判定・個人のログをAIの提供元に送ることはありません。").font(.subheadline).foregroundStyle(Palette.secondary)
                }
                Link("モデルの配布元を見る", destination: URL(string: "https://huggingface.co/" + installer.choice.repository)!).font(.subheadline).frame(minHeight: 44)
            }.padding(24)
        }.background(Palette.background).navigationTitle("端末内AI").navigationBarTitleDisplayMode(.inline)
    }
}
