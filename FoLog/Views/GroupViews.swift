import SwiftUI

struct CreateGroupView: View {
    @Environment(SocialService.self) private var social
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var emoji = "🌱"
    @State private var selected = Set<UUID>()
    @State private var working = false
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    Text("いつものメンバーで。").font(.largeTitle.bold())
                    Text("放課後の勉強も、テスト前のひと頑張りも。").foregroundStyle(Palette.secondary)
                    TextField("グループ名", text: $name).padding(20).background(Palette.surface, in: RoundedRectangle(cornerRadius: 24)).onChange(of: name) { name = String(name.prefix(30)) }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 48))], spacing: 8) {
                        ForEach(["🌱", "📚", "☀️", "🎨", "🚀", "🎧"], id: \.self) { value in
                            Button { emoji = value } label: { Text(value).font(.title2).frame(minWidth: 40, minHeight: 48).background(emoji == value ? Palette.butter : Palette.surface, in: RoundedRectangle(cornerRadius: 16)) }
                                .buttonStyle(.plain).accessibilityLabel(value).accessibilityAddTraits(emoji == value ? .isSelected : [])
                        }
                    }
                    Text("友だちを選ぶ").font(.headline)
                    ForEach(social.friends) { friend in
                        Button {
                            if selected.contains(friend.id) { selected.remove(friend.id) } else if selected.count < 29 { selected.insert(friend.id) }
                        } label: {
                            HStack(spacing: 14) {
                                ProfileAvatar(name: friend.display_name, style: friend.avatar)
                                Text(friend.display_name).font(.headline); Spacer()
                                Image(systemName: selected.contains(friend.id) ? "checkmark.circle.fill" : "circle").font(.title2).foregroundStyle(Palette.interactive)
                            }.padding(16).background(Palette.surface, in: RoundedRectangle(cornerRadius: 24))
                        }.buttonStyle(.plain).accessibilityAddTraits(selected.contains(friend.id) ? .isSelected : [])
                    }
                    Text("あとからQRでも招待できます。共有したログと、オンにした活動だけがグループに見えます。").font(.footnote).foregroundStyle(Palette.secondary)
                    Button(working ? "作っています…" : "グループを作る") {
                        working = true
                        Task { if await social.createGroup(name: name, emoji: emoji, friends: selected) != nil { dismiss() }; working = false }
                    }.buttonStyle(PrimaryButton()).disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || working)
                }.padding(24)
            }.background(Palette.background).toolbar { ToolbarItem(placement: .topBarTrailing) { SheetCloseButton() } }
        }.alert("作成できませんでした", isPresented: Binding(get: { social.errorMessage != nil }, set: { if !$0 { social.errorMessage = nil } })) {
            Button("OK") { social.errorMessage = nil }
        } message: { Text(social.errorMessage ?? "") }
    }
}
struct GroupDetailView: View {
    let group: FriendGroup
    @Environment(SocialService.self) private var social
    @Environment(\.dismiss) private var dismiss
    @State private var members: [FriendProfile] = []
    @State private var invite: SocialInvite?
    @State private var error: String?
    @State private var working = false
    @State private var leaving = false
    @State private var selectedActivity: SharedActivity?
    private var previewing: Bool {
        #if DEBUG
        ProcessInfo.processInfo.arguments.contains("--design-preview")
        #else
        false
        #endif
    }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                HStack(spacing: 18) {
                    Text(group.emoji).font(.system(size: 44)).frame(width: 80, height: 80).background(Palette.butter, in: RoundedRectangle(cornerRadius: 26))
                    VStack(alignment: .leading, spacing: 6) { Text(group.name).font(.title.bold()); Text("\(members.count)人のグループ").foregroundStyle(Palette.secondary) }
                }
                Text("それぞれのペースで、いっしょに。").font(.headline)
                ForEach(members) { member in
                    HStack(spacing: 16) {
                        Button { selectedActivity = member.currentActivity } label: { ProfileAvatar(name: member.display_name, style: member.avatar, activity: member.currentActivity) }.buttonStyle(.plain)
                        VStack(alignment: .leading, spacing: 5) { Text(member.display_name).font(.headline); Text(member.currentActivity?.label ?? "またあとで").font(.subheadline).foregroundStyle(Palette.secondary) }
                        Spacer()
                        if member.id == social.userID { Text("自分").font(.caption).foregroundStyle(Palette.secondary) }
                        else {
                            Menu {
                                Button("ブロック", role: .destructive) { Task { await social.block(member); await reload() } }
                                Button("問題を報告") { Task { await social.report(member) } }
                            } label: { Image(systemName: "ellipsis").frame(width: 44, height: 44) }.disabled(previewing)
                        }
                    }.padding(18).background(Palette.surface, in: RoundedRectangle(cornerRadius: 26))
                }
                Text("みんなのログ").font(.title2.bold())
                ForEach(social.cards.filter { card in members.contains { $0.id == card.user_id } }) { card in
                    Card {
                        HStack(spacing: 12) { ProfileAvatar(name: card.display_name, style: card.avatar); Text(card.display_name).font(.headline); Spacer() }
                        Text("\(card.duration_seconds / 60)分、集中したよ").font(.title3.bold())
                        HStack {
                            ForEach(["👏", "🌱", "✨"], id: \.self) { emoji in
                                Button { Task { await social.react(card, emoji: emoji) } } label: { Text(emoji).font(.title2).frame(width: 48, height: 44).controlSurface() }.buttonStyle(.plain).disabled(previewing)
                            }
                            Spacer(); Text("\(card.reactions)").font(.caption).foregroundStyle(Palette.secondary)
                        }
                    }
                }
                if let invite {
                    Card(color: Palette.butter) {
                        Text("このグループにおいで。").font(.title3.bold())
                        InviteQRCode(invite: invite).frame(maxWidth: .infinity)
                        Text("24時間有効・1人が参加すると無効になります").font(.footnote).foregroundStyle(Palette.secondary)
                        ShareLink(item: invite.url) { Label("招待リンクを送る", systemImage: "square.and.arrow.up") }.buttonStyle(SecondaryButton())
                    }
                }
                Button(working ? "招待を作っています…" : "QRでメンバーを招待") {
                    working = true
                    Task { do { invite = try await social.createGroupInvite(group.id) } catch { self.error = error.localizedDescription }; working = false }
                }.buttonStyle(PrimaryButton()).disabled(working || previewing)
                Button("グループを抜ける", role: .destructive) { leaving = true }.frame(maxWidth: .infinity, minHeight: 44).disabled(working || previewing)
                if let error { Text(error).foregroundStyle(Palette.secondary) }
            }.padding(24)
        }.background(Palette.background).navigationTitle("グループ").navigationBarTitleDisplayMode(.inline)
            .task { if previewing { members = social.friends } else { while !Task.isCancelled { await reload(); try? await Task.sleep(for: .seconds(20)) } } }
            .refreshable { if !previewing { await reload() } }
            .confirmationDialog("グループを抜けますか？", isPresented: $leaving, titleVisibility: .visible) {
                Button("グループを抜ける", role: .destructive) { working = true; Task { if await social.leaveGroup(group.id) { dismiss() }; working = false } }
            } message: { Text("このグループでログや活動が見えなくなります。自分の記録は残ります。") }
            .alert("いまの活動", isPresented: Binding(get: { selectedActivity != nil }, set: { if !$0 { selectedActivity = nil } })) { Button("OK") { selectedActivity = nil } } message: { Text("\(selectedActivity?.emoji ?? "") \(selectedActivity?.label ?? "")\nAIの推定は目安です。") }
    }
    private func reload() async { do { members = try await social.groupMembers(group.id); await social.refresh() } catch { self.error = error.localizedDescription } }
}
