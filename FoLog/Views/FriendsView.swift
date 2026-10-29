import SwiftUI
import AuthenticationServices

struct FriendsView: View {
    @Environment(SocialService.self) private var social
    @Environment(FocusCoordinator.self) private var focus
    @State private var showInvite = false
    @State private var showCreateGroup = false
    @State private var selectedActivity: SharedActivity?

    private var previewing: Bool {
        #if DEBUG
        ProcessInfo.processInfo.arguments.contains("--design-preview")
        #else
        false
        #endif
    }
    var body: some View {
        GeometryReader { geometry in
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    if social.userID != nil || previewing {
                        AdaptiveColumns(width: geometry.size.width) {
                            community.frame(maxWidth: .infinity, alignment: .topLeading)
                            sharedLogs.frame(maxWidth: .infinity, alignment: .topLeading)
                        }
                    } else if !social.available {
                        EmptyCard(title: "友だち機能を利用できません")
                    } else {
                        VStack(alignment: .leading, spacing: 24) {
                            FocusEmblem().frame(width: 72, height: 72)
                            Text("ログイン").font(.largeTitle.bold()).tracking(-1)
                            Button { Task { await social.signInWithPasskey() } } label: {
                                Label(social.busy ? "ログイン中…" : "パスキーでログイン", systemImage: "person.badge.key.fill")
                            }.buttonStyle(PrimaryButton()).disabled(social.busy).accessibilityIdentifier("passkeySignIn")
                            Text("はじめての方は、メールを確認してパスキーを作成します。").font(.footnote).foregroundStyle(Palette.secondary)
                        }.padding(.vertical, 24)
                    }
                }.padding(24).readableContent(maxWidth: social.userID != nil || previewing ? 1080 : 640)
            }
        }.background(Palette.background).navigationTitle("友だち").refreshable { if !previewing { await social.refresh() } }
        .task { guard social.userID != nil, !previewing else { return }; while !Task.isCancelled { await social.refresh(); try? await Task.sleep(for: .seconds(20)) } }
        .sheet(isPresented: $showInvite) { FriendInviteView().fologSheet() }
        .sheet(isPresented: $showCreateGroup) { CreateGroupView().fologSheet() }
        .alert("いまの活動", isPresented: Binding(get: { selectedActivity != nil }, set: { if !$0 { selectedActivity = nil } })) { Button("OK") { selectedActivity = nil } } message: { Text("\(selectedActivity?.emoji ?? "") \(selectedActivity?.label ?? "")\nAIの推定は目安です。") }
        .alert("お知らせ", isPresented: Binding(get: { social.errorMessage != nil && !showInvite }, set: { if !$0 { social.errorMessage = nil } })) { Button("OK") { social.errorMessage = nil } } message: { Text(social.errorMessage ?? "") }
    }
    @ViewBuilder private var community: some View {
        @Bindable var social = social
        VStack(alignment: .leading, spacing: 24) {
            Card {
                Toggle("活動を共有", isOn: $social.sharePresence).font(.headline).tint(Palette.interactive).disabled(previewing)
                Text("友だち・グループに表示").font(.subheadline).foregroundStyle(Palette.secondary).lineSpacing(3)
            }
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text("グループ").font(.title2.bold()); Spacer()
                    Button { showCreateGroup = true } label: { Label("作る", systemImage: "plus").font(.subheadline.bold()).padding(12).controlSurface() }.accessibilityIdentifier("createGroup")
                }
                if social.groups.isEmpty { Text("グループはありません").font(.subheadline).foregroundStyle(Palette.secondary) }
                ForEach(social.groups) { group in
                    NavigationLink { GroupDetailView(group: group) } label: {
                        HStack(spacing: 16) {
                            Text(group.emoji).font(.largeTitle).frame(width: 56, height: 56).background(Palette.butter, in: RoundedRectangle(cornerRadius: 18))
                            VStack(alignment: .leading, spacing: 5) { Text(group.name).font(.headline); Text("\(group.member_count)人").font(.subheadline).foregroundStyle(Palette.secondary) }
                            Spacer(); Image(systemName: "chevron.right").font(.caption.bold())
                        }.padding(18).background(Palette.surface, in: RoundedRectangle(cornerRadius: 28))
                    }.buttonStyle(.plain)
                }
            }
            HStack {
                Text("友だち").font(.title2.bold()); Spacer()
                Button { showInvite = true } label: { Image(systemName: "plus").font(.title2).frame(width: 48, height: 48).controlSurface() }.accessibilityLabel("友だちを追加").disabled(previewing)
            }
            if social.friends.isEmpty { EmptyCard(title: "友だちはまだいません") }
            LazyVStack(spacing: 12) {
                ForEach(social.friends) { friend in
                    HStack(spacing: 16) {
                        Button { selectedActivity = friend.currentActivity } label: {
                            ProfileAvatar(name: friend.display_name, style: friend.avatar, activity: friend.currentActivity)
                        }.buttonStyle(.plain).accessibilityHint("絵文字の意味を見る")
                        VStack(alignment: .leading, spacing: 5) {
                            Text(friend.display_name).font(.headline)
                            Text(friend.currentActivity?.label ?? "—").font(.subheadline).foregroundStyle(Palette.secondary)
                        }
                        Spacer()
                        Menu {
                            Button("ブロック", role: .destructive) { Task { await social.block(friend) } }
                            Button("問題を報告") { Task { await social.report(friend) } }
                        } label: { Image(systemName: "ellipsis").frame(width: 44, height: 44).controlSurface() }.accessibilityLabel("\(friend.display_name)のメニュー").disabled(previewing)
                    }.padding(20).background(Palette.surface, in: RoundedRectangle(cornerRadius: 28))
                }
            }
        }
    }
    private var sharedLogs: some View {
        VStack(alignment: .leading, spacing: 24) {
            Text("みんなのログ").font(.title2.bold())
            if social.cards.isEmpty { Text("共有されたログはありません").font(.subheadline).foregroundStyle(Palette.secondary) }
            LazyVStack(spacing: 16) {
                ForEach(social.cards) { card in
                    Card {
                        HStack(spacing: 12) {
                            ProfileAvatar(name: card.display_name, style: card.avatar)
                            VStack(alignment: .leading, spacing: 5) {
                                Text(card.display_name).font(.headline)
                                Text(card.completed_at, format: .dateTime.month().day().hour().minute()).font(.caption).foregroundStyle(Palette.secondary)
                            }
                        }
                        Text("\(card.duration_seconds / 60)分").font(.title2.bold()).padding(.top, 12)
                        if let subject = Subject(rawValue: card.subject), subject != .unknown { Text(subject.label).font(.subheadline).foregroundStyle(Palette.secondary) }
                        GlassControls {
                            ViewThatFits(in: .horizontal) {
                                HStack { reactions(card); Spacer(); Text("\(card.reactions)").font(.caption).foregroundStyle(Palette.secondary) }
                                VStack(alignment: .leading) { HStack { reactions(card) }; Text("\(card.reactions)件のリアクション").font(.caption) }
                            }
                        }.padding(.top, 12)
                    }.modifier(DoubleTapLike { guard !previewing else { return false }; return await social.like(card) })
                }
            }
        }
    }
    @ViewBuilder private func reactions(_ card: FriendCard) -> some View {
        Button { Task { _ = await social.like(card, enabled: !social.likedCardIDs.contains(card.id)) } } label: {
            Image(systemName: social.likedCardIDs.contains(card.id) ? "heart.fill" : "heart").font(.title2).frame(width: 44, height: 44)
        }.buttonStyle(.plain).accessibilityLabel("いいね").disabled(previewing)
        ForEach(["👏", "🌱", "✨"], id: \.self) { emoji in
            Button { Task { await social.react(card, emoji: emoji) } } label: { Text(emoji).font(.title2).frame(width: 48, height: 44).controlSurface() }
                .buttonStyle(.plain).accessibilityLabel(emoji == "👏" ? "拍手を送る" : emoji == "🌱" ? "芽のリアクションを送る" : "きらきらを送る").disabled(previewing)
        }
    }
}
struct FriendInviteView: View {
    @Environment(SocialService.self) private var social
    @Environment(\.dismiss) private var dismiss
    @State private var code = ""
    @State private var showScanner = false
    @State private var working = false
    private var trimmedCode: String { code.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() }
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    Text("友だちを追加").font(.largeTitle.bold())
                    Card {
                        Text("自分の招待コード").font(.headline)
                        if let invite = social.inviteCode {
                            InviteQRCode(invite: SocialInvite(kind: .friend, code: invite)).frame(maxWidth: .infinity)
                            Text(invite).font(.system(.largeTitle, design: .rounded, weight: .bold)).monospaced().textSelection(.enabled).padding(.vertical, 12)
                            Text("24時間有効・1回だけ使えます").font(.footnote).foregroundStyle(Palette.secondary)
                            ShareLink(item: SocialInvite(kind: .friend, code: invite).url) { Label("招待を共有", systemImage: "square.and.arrow.up") }.buttonStyle(PrimaryButton()).disabled(working)
                        } else if working {
                            ProgressView("コードを作っています…").padding(.vertical, 16)
                        }
                        Button("新しいコードを作る") { makeInvite() }.font(.subheadline).padding(.vertical, 8).disabled(working)
                    }
                    VStack(alignment: .leading, spacing: 16) {
                        Button { showScanner = true } label: { Label("QRを読み取る", systemImage: "qrcode.viewfinder") }.buttonStyle(SecondaryButton())
                        Text("招待リンク・コード").font(.headline)
                        if SocialInvite.parse(code)?.kind == .group { Text("グループへの招待です。参加すると、共有したログと活動がメンバーに見えます。").font(.footnote).foregroundStyle(Palette.secondary) }
                        TextField("招待コード", text: $code).textInputAutocapitalization(.characters).autocorrectionDisabled().submitLabel(.done)
                            .padding(22).background(Palette.surface, in: RoundedRectangle(cornerRadius: 24))
                        Button(working ? "確認しています…" : SocialInvite.parse(code)?.kind == .group ? "グループに参加" : "友だちを追加") {
                            working = true; social.errorMessage = nil
                            Task { guard let invite = SocialInvite.parse(code) else { working = false; return }; let accepted = await social.accept(invite); working = false; if accepted { dismiss() } }
                        }.buttonStyle(PrimaryButton()).disabled(SocialInvite.parse(code) == nil || working)
                    }
                }.padding(24).readableContent()
            }.scrollDismissesKeyboard(.interactively).toolbar { ToolbarItem(placement: .topBarTrailing) { SheetCloseButton() } }
        }.task { if social.inviteCode == nil { makeInvite() } }
        .sheet(isPresented: $showScanner) { QRScannerSheet { code = $0.url.absoluteString }.fologSheet() }
        .alert("コードを確認してください", isPresented: Binding(get: { social.errorMessage != nil }, set: { if !$0 { social.errorMessage = nil } })) { Button("OK") { social.errorMessage = nil } } message: { Text(social.errorMessage ?? "") }
    }
    private func makeInvite() {
        working = true; social.errorMessage = nil
        Task { await social.createInvite(); working = false }
    }
}
