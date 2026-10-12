import SwiftUI
import SwiftData
import AuthenticationServices

struct SettingsView: View {
    @Environment(\.modelContext) private var context
    @Environment(SocialService.self) private var social
    @AppStorage("dailyGoal") private var dailyGoal = 60
    @AppStorage("weeklyGoal") private var weeklyGoal = 300
    @State private var editingProfile = false
    @State private var deleting = false
    @State private var signingOut = false
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 32) {
                    Text("設定").font(.largeTitle.bold()).tracking(-1)
                    if social.userID != nil {
                        VStack(alignment: .leading, spacing: 12) {
                            sectionTitle("プロフィール")
                            Button { editingProfile = true } label: {
                                HStack(spacing: 16) {
                                    Image(systemName: "person.crop.circle").font(.largeTitle)
                                    Text("名前と色を変える").font(.headline)
                                    Spacer(); Image(systemName: "chevron.right")
                                }.padding(24).background(Palette.surface, in: Capsule())
                            }.buttonStyle(.plain)
                        }
                    }
                    VStack(alignment: .leading, spacing: 12) {
                        sectionTitle("目標の時間")
                        Card {
                            Stepper("1日 \(dailyGoal)分", value: $dailyGoal, in: 5...600, step: 5).font(.headline)
                            Divider().padding(.vertical, 8)
                            Stepper("1週間 \(weeklyGoal)分", value: $weeklyGoal, in: 5...4200, step: 25).font(.headline)
                        }
                        Text("自分のペースに合わせて、いつでも変えられます。").font(.footnote).foregroundStyle(Palette.secondary).padding(.horizontal, 8)
                    }
                    VStack(alignment: .leading, spacing: 12) {
                        sectionTitle("端末内AI")
                        NavigationLink { AIModelView() } label: { settingsRow("AIを準備・確認する") }.buttonStyle(.plain)
                    }
                    VStack(alignment: .leading, spacing: 12) {
                        sectionTitle("画像と記録")
                        NavigationLink { PrivacyDetailsView() } label: {
                            HStack(spacing: 16) {
                                Image(systemName: "lock.shield").font(.title2)
                                VStack(alignment: .leading, spacing: 5) {
                                    Text("画像は保存・共有しません").font(.headline)
                                    Text("記録のしくみを見る").font(.subheadline).foregroundStyle(Palette.secondary)
                                }
                                Spacer(); Image(systemName: "chevron.right")
                            }.padding(24).background(Palette.surface, in: RoundedRectangle(cornerRadius: 30))
                        }.buttonStyle(.plain)
                    }
                    VStack(alignment: .leading, spacing: 12) {
                        sectionTitle("FoLogについて")
                        NavigationLink { LicenseView() } label: { settingsRow("ライセンス") }.buttonStyle(.plain)
                        Text("FoLog 0.1 · 開発版").font(.footnote).foregroundStyle(Palette.secondary).padding(.horizontal, 8)
                    }
                    if social.userID != nil {
                        VStack(spacing: 12) {
                            Button { signingOut = true } label: { settingsRow("ログアウト", chevron: false) }.buttonStyle(.plain)
                            Button(role: .destructive) { deleting = true } label: {
                                settingsRow("アカウントを削除", chevron: false).foregroundStyle(.red)
                            }.buttonStyle(.plain)
                        }
                    }
                }.padding(24)
            }.toolbar { ToolbarItem(placement: .topBarTrailing) { SheetCloseButton() } }
        }.tint(Palette.interactive)
        .sheet(isPresented: $editingProfile) { ProfileEditorView().fologSheet() }
        .confirmationDialog("ログアウトしますか？", isPresented: $signingOut, titleVisibility: .visible) {
            Button("ログアウト") { Task { await social.signOut(context: context) } }
        } message: { Text("このiPhoneのログは残ります。") }
        .sheet(isPresented: $deleting) { AccountDeletionView().fologSheet() }
        .alert("お知らせ", isPresented: Binding(get: { social.errorMessage != nil && !editingProfile && !deleting }, set: { if !$0 { social.errorMessage = nil } })) {
            Button("OK") { social.errorMessage = nil }
        } message: { Text(social.errorMessage ?? "") }
    }
    private func sectionTitle(_ title: String) -> some View { Text(title).font(.subheadline).foregroundStyle(Palette.secondary).padding(.horizontal, 8) }
    private func settingsRow(_ title: String, chevron: Bool = true) -> some View {
        HStack { Text(title).font(.body.weight(.medium)); Spacer(); if chevron { Image(systemName: "chevron.right") } }
            .padding(.horizontal, 24).padding(.vertical, 24).frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.surface, in: Capsule()).contentShape(Capsule())
    }
}
struct PrivacyDetailsView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                Text("自分の記録は、\n自分のもの。").font(.largeTitle.bold()).tracking(-1)
                Card { Label("画像はiPhoneの中だけで判定", systemImage: "iphone").font(.headline); Text("カメラを使うと、1分ごとに机の活動を判定します。画像はすぐに破棄し、保存も共有もしません。").foregroundStyle(Palette.secondary) }
                Card { Label("残るのは時間と活動", systemImage: "book.closed").font(.headline); Text("時間・活動・教科を記録します。AIの判定は目安です。集中力や理解度を測るものではありません。気になる記録はあとから直せます。").foregroundStyle(Palette.secondary) }
                Card { Label("共有は、自分で選んだときだけ", systemImage: "person.2").font(.headline); Text("友だちとグループに共有するのは、自分で選んだログの時間と予定の教科だけ。活動の絵文字も、自分でオンにしたときだけです。画像・AIの判定全文・自己評価は共有しません。").foregroundStyle(Palette.secondary) }
                Text("アプリを離れると、記録は一時停止します。カメラをオフにして、タイマーだけでも使えます。").font(.subheadline).foregroundStyle(Palette.secondary)
            }.lineSpacing(4).padding(24)
        }.navigationTitle("画像と記録").navigationBarTitleDisplayMode(.inline)
    }
}
struct ProfileEditorView: View {
    @Environment(SocialService.self) private var social
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var avatar = 0
    @State private var saving = false
    private var profileKey: String { "folog.profile." + (social.userID?.uuidString ?? "local") }
    private let colors = ["コーラル", "みどり", "イエロー", "あお"]
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    Text("プロフィール").font(.largeTitle.bold())
                    Text("友だちに表示する名前と色です。").foregroundStyle(Palette.secondary)
                    ProfileAvatar(name: name.isEmpty ? "自分" : name, style: avatar).frame(maxWidth: .infinity).padding(.vertical, 12)
                    VStack(alignment: .leading, spacing: 12) {
                        Text("名前").font(.headline)
                        TextField("名前", text: $name).textContentType(.nickname).autocorrectionDisabled().padding(22).background(Palette.surface, in: RoundedRectangle(cornerRadius: 24))
                    }
                    VStack(alignment: .leading, spacing: 12) {
                        Text("色").font(.headline)
                        HStack(spacing: 16) {
                            ForEach(0..<4, id: \.self) { index in
                                Button { avatar = index } label: {
                                    Circle().fill(Palette.avatar(index)).frame(width: 44, height: 44)
                                        .overlay { if avatar == index { Image(systemName: "checkmark").font(.headline).foregroundStyle(.black) } }
                                        .padding(5).overlay(Circle().stroke(avatar == index ? Palette.ink : .clear, lineWidth: 2))
                                }.buttonStyle(.plain).accessibilityLabel(colors[index]).accessibilityAddTraits(avatar == index ? .isSelected : [])
                            }
                        }.frame(maxWidth: .infinity).padding(.vertical, 16).background(Palette.surface, in: Capsule())
                    }
                    Button(saving ? "保存しています…" : "保存") {
                        saving = true; social.errorMessage = nil
                        Task {
                            let trimmed = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(30))
                            await social.updateProfile(name: trimmed, avatar: avatar)
                            saving = false
                            if social.errorMessage == nil { UserDefaults.standard.set(trimmed, forKey: profileKey + ".name"); UserDefaults.standard.set(avatar, forKey: profileKey + ".avatar"); dismiss() }
                        }
                    }.buttonStyle(PrimaryButton()).disabled(saving || name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }.padding(24)
            }.toolbar { ToolbarItem(placement: .topBarTrailing) { SheetCloseButton() } }
        }.onAppear { name = UserDefaults.standard.string(forKey: profileKey + ".name") ?? ""; avatar = UserDefaults.standard.integer(forKey: profileKey + ".avatar") }
        .alert("保存できませんでした", isPresented: Binding(get: { social.errorMessage != nil }, set: { if !$0 { social.errorMessage = nil } })) { Button("OK") { social.errorMessage = nil } } message: { Text(social.errorMessage ?? "") }
    }
}
struct AccountDeletionView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(SocialService.self) private var social
    @State private var deleting = false
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    Text("アカウントを削除").font(.largeTitle.bold())
                    Text("友だち関係と共有したログを削除します。この操作は取り消せません。このiPhoneの個人のログは残ります。").foregroundStyle(Palette.secondary)
                    Text("本人確認のあと、アカウントを削除します。").font(.headline)
                    Button(deleting ? "本人確認中…" : "本人確認して削除") {
                        deleting = true
                        Task {
                            let deleted = await social.deleteAccount(context: context)
                            deleting = false
                            if deleted { dismiss() }
                        }
                    }.buttonStyle(PrimaryButton()).disabled(deleting || social.busy)
                }.padding(24)
            }.toolbar { ToolbarItem(placement: .topBarTrailing) { SheetCloseButton() } }
        }.interactiveDismissDisabled(deleting)
        .alert("削除できませんでした", isPresented: Binding(get: { social.errorMessage != nil }, set: { if !$0 { social.errorMessage = nil } })) { Button("OK") { social.errorMessage = nil } } message: { Text(social.errorMessage ?? "") }
    }
}
struct LicenseView: View {
    var body: some View { ScrollView { VStack(alignment: .leading, spacing: 24) { Text("LFM2.5-VL").font(.headline); Text(text("LFM-LICENSE")); Text("MLX Swift / MLX Swift LM (MIT)").font(.headline); Text(text("ThirdParty-LICENSES")); Link("MLX Swiftのライセンス", destination: URL(string: "https://github.com/ml-explore/mlx-swift/blob/main/LICENSE")!); Link("MLX Swift LMのライセンス", destination: URL(string: "https://github.com/ml-explore/mlx-swift-lm/blob/main/LICENSE")!) }.font(.caption).textSelection(.enabled).padding(24) }.navigationTitle("ライセンス") }
    private func text(_ name: String) -> String { Bundle.main.url(forResource: name, withExtension: "txt").flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? "ライセンスはプロジェクトのdocsフォルダーにも同梱しています。" }
}
