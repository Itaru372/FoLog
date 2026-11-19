import SwiftUI

struct FriendsView: View {
    @Environment(SocialService.self) private var social
    @Environment(FocusCoordinator.self) private var focus
    @State private var showInvite = false
    @State private var showCreateGroup = false
    @State private var selectedActivity: SharedActivity?
    @State private var blocking: FriendProfile?
    @State private var reporting: FriendProfile?

    private var previewing: Bool {
        #if DEBUG
        ProcessInfo.processInfo.arguments.contains("--design-preview")
        #else
        false
        #endif
    }
    private var signedIn: Bool { social.userID != nil || previewing }

    var body: some View {
        GeometryReader { geometry in
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    if signedIn {
                        AdaptiveColumns(width: geometry.size.width) {
                            community.frame(maxWidth: .infinity, alignment: .topLeading)
                            sharedLogs.frame(maxWidth: .infinity, alignment: .topLeading)
                        }
                    } else if !social.available {
                        EmptyCard(title: "友だち機能を利用できません", symbol: "person.2.slash")
                    } else {
                        signIn
                    }
                }.padding(.horizontal, Space.lg).padding(.top, Space.xs).padding(.bottom, Space.xl)
                    .readableContent(maxWidth: signedIn ? 1080 : 640)
            }
        }.background(Palette.background).navigationTitle("友だち").refreshable { if !previewing { await social.refresh() } }
        .toolbar {
            if signedIn {
                ToolbarItem(placement: .primaryAction) {
                    Button("友だちを追加", systemImage: "person.badge.plus") { setSocialDialog($showInvite, true) }
                        .accessibilityIdentifier("addFriend")
                }
            }
        }
        // Restarts after signing in, so the list is current without a manual pull.
        .task(id: social.userID) { guard social.userID != nil, !previewing else { return }; while !Task.isCancelled { await social.refresh(); try? await Task.sleep(for: .seconds(20)) } }
        .fullScreenCover(isPresented: $showInvite) { FriendInviteView() }
        .fullScreenCover(isPresented: $showCreateGroup) { CreateGroupView() }
        .alert("いまの活動", isPresented: Binding(get: { selectedActivity != nil }, set: { if !$0 { selectedActivity = nil } })) { Button("OK") { selectedActivity = nil } } message: { Text("\(selectedActivity?.emoji ?? "") \(selectedActivity?.label ?? "")\nAIの推定は目安です。") }
        .alert("お知らせ", isPresented: Binding(get: { social.errorMessage != nil && !showInvite && !showCreateGroup }, set: { if !$0 { social.errorMessage = nil } })) { Button("OK") { social.errorMessage = nil } } message: { Text(social.errorMessage ?? "") }
        .confirmationDialog("\(blocking?.display_name ?? "")さんをブロックしますか？", isPresented: Binding(get: { blocking != nil }, set: { if !$0 { blocking = nil } }), titleVisibility: .visible, presenting: blocking) { friend in
            Button("ブロック", role: .destructive) { Task { await social.block(friend) } }
        } message: { _ in Text("お互いのログと活動が見えなくなります。") }
        .confirmationDialog("\(reporting?.display_name ?? "")さんについて報告しますか？", isPresented: Binding(get: { reporting != nil }, set: { if !$0 { reporting = nil } }), titleVisibility: .visible, presenting: reporting) { friend in
            Button("問題を報告") { Task { await social.report(friend) } }
        }
    }

    private var signIn: some View {
        VStack(alignment: .leading, spacing: Space.xl) {
            Image(systemName: "person.2.fill").font(.title.bold()).foregroundStyle(Palette.onYellow)
                .frame(width: 72, height: 72).background(Palette.yellow, in: Circle()).accessibilityHidden(true)
            Text("ログイン").font(.largeTitle.bold()).tracking(-1)
            Button { Task { await social.signInWithPasskey() } } label: {
                Label(social.busy ? "ログイン中…" : "パスキーでログイン", systemImage: "person.badge.key.fill")
            }.buttonStyle(PrimaryButton()).disabled(social.busy).accessibilityIdentifier("passkeySignIn")
            Text("はじめての方は、メールを確認してパスキーを作成します。").font(.footnote).foregroundStyle(Palette.secondary)
        }.padding(.vertical, Space.xl)
    }

    @ViewBuilder private var community: some View {
        let active = social.friends.filter { $0.currentActivity != nil }
        VStack(alignment: .leading, spacing: 28) {
            if !active.isEmpty {
                VStack(alignment: .leading, spacing: Space.sm) {
                    Text("いま").font(.title3.bold()).accessibilityAddTraits(.isHeader)
                    ScrollView(.horizontal) {
                        HStack(alignment: .top, spacing: Space.md) {
                            ForEach(active) { friend in
                                VStack(spacing: Space.xs) {
                                    Button { selectedActivity = friend.currentActivity } label: {
                                        ProfileAvatar(name: friend.display_name, style: friend.avatar, activity: friend.currentActivity, size: 64)
                                            .padding(4).overlay(Circle().strokeBorder(Palette.yellow, lineWidth: 3))
                                    }.buttonStyle(TactileSelection()).accessibilityHint("絵文字の意味を見る")
                                    Text(friend.display_name).font(.caption.weight(.semibold)).lineLimit(1)
                                        .frame(maxWidth: 80)
                                }
                            }
                        }.padding(.trailing, Space.xs).padding(.bottom, 6)
                    }.scrollIndicators(.hidden).scrollClipDisabled()
                }
            }
            VStack(alignment: .leading, spacing: Space.sm) {
                HStack {
                    Text("グループ").font(.title3.bold()).accessibilityAddTraits(.isHeader); Spacer()
                    Button { setSocialDialog($showCreateGroup, true) } label: {
                        Label("作る", systemImage: "plus").fixedSize()
                    }.buttonStyle(PrimaryButton(compact: true)).accessibilityIdentifier("createGroup")
                }
                if social.groups.isEmpty { Text("グループはありません").font(.subheadline).foregroundStyle(Palette.secondary) }
                ForEach(social.groups) { group in
                    NavigationLink { GroupDetailView(group: group) } label: {
                        HStack(spacing: Space.md) {
                            Text(group.emoji).font(.title).frame(width: 52, height: 52).background(Palette.butter, in: .rect(cornerRadius: Radius.sm))
                            VStack(alignment: .leading, spacing: 4) { Text(group.name).font(.headline); Text("\(group.member_count)人").font(.subheadline).foregroundStyle(Palette.secondary) }
                            Spacer(); Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(Palette.secondary).accessibilityHidden(true)
                        }.padding(14).background(Palette.surface, in: .rect(cornerRadius: Radius.lg))
                    }.buttonStyle(TactileSelection())
                }
            }
            VStack(alignment: .leading, spacing: Space.sm) {
                Text("友だち").font(.title3.bold()).accessibilityAddTraits(.isHeader)
                if social.friends.isEmpty { EmptyCard(title: "友だちはまだいません", symbol: "person.2") }
                else {
                    VStack(spacing: 0) {
                        ForEach(social.friends) { friend in
                            HStack(spacing: Space.sm) {
                                ProfileAvatar(name: friend.display_name, style: friend.avatar, size: 40).accessibilityHidden(true)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(friend.display_name).font(.headline)
                                    Text(friend.currentActivity?.label ?? "—").font(.subheadline)
                                        .foregroundStyle(friend.currentActivity == nil ? Palette.secondary : Palette.interactive)
                                        .accessibilityLabel(friend.currentActivity?.label ?? "活動なし")
                                }
                                Spacer()
                                Menu {
                                    Button("ブロック", role: .destructive) { blocking = friend }
                                    Button("問題を報告") { reporting = friend }
                                } label: { Image(systemName: "ellipsis").font(.body.weight(.semibold)).foregroundStyle(Palette.secondary).frame(width: 44, height: 44).contentShape(.rect) }
                                    .accessibilityLabel("\(friend.display_name)のメニュー").disabled(previewing)
                            }.padding(.leading, 14).padding(.trailing, 6).padding(.vertical, Space.xs)
                            if friend.id != social.friends.last?.id { Divider().padding(.leading, 66) }
                        }
                    }.background(Palette.surface, in: .rect(cornerRadius: Radius.lg))
                }
            }
        }
    }

    private var sharedLogs: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            Text("みんなのログ").font(.title3.bold()).accessibilityAddTraits(.isHeader)
            if social.cards.isEmpty { Text("共有されたログはありません").font(.subheadline).foregroundStyle(Palette.secondary) }
            LazyVStack(spacing: Space.sm) {
                ForEach(social.cards) { card in
                    SharedLogCard(card: card, previewing: previewing)
                }
            }
        }
    }
}

// A shared log shows time and subject only; reactions stay one tap away.
struct SharedLogCard: View {
    let card: FriendCard
    let previewing: Bool
    @Environment(SocialService.self) private var social
    var body: some View {
        let liked = social.likedCardIDs.contains(card.id)
        Card {
            HStack(spacing: Space.sm) {
                ProfileAvatar(name: card.display_name, style: card.avatar, size: 40)
                VStack(alignment: .leading, spacing: 3) {
                    Text(card.display_name).font(.headline)
                    Text(card.completed_at, format: .dateTime.month().day().hour().minute()).font(.caption).foregroundStyle(Palette.secondary)
                }
            }
            HStack(alignment: .firstTextBaseline, spacing: Space.xs) {
                Text("\(card.duration_seconds / 60)分").font(.display(34)).monospacedDigit()
                if let subject = Subject(rawValue: card.subject), subject != .unknown { Text(subject.label).font(.subheadline.weight(.semibold)).foregroundStyle(Palette.secondary) }
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Space.xs) { reactions(liked: liked); Spacer(minLength: 0); count }
                VStack(alignment: .leading, spacing: Space.xs) { HStack(spacing: Space.xs) { reactions(liked: liked) }; count }
            }
        }.modifier(DoubleTapLike { guard !previewing else { return false }; return await social.like(card) })
    }
    private var count: some View {
        Text("\(card.reactions)").font(.caption.bold()).monospacedDigit().foregroundStyle(Palette.secondary)
            .accessibilityLabel("リアクション \(card.reactions)件")
    }
    @ViewBuilder private func reactions(liked: Bool) -> some View {
        Button { Task { _ = await social.like(card, enabled: !liked) } } label: {
            Image(systemName: liked ? "heart.fill" : "heart").font(.body.bold())
                .foregroundStyle(liked ? Palette.onYellow : Palette.ink)
                .frame(width: 48, height: 44).background(liked ? Palette.yellow : Palette.background, in: Capsule())
        }.buttonStyle(TactileSelection()).accessibilityLabel("いいね").accessibilityValue(liked ? "オン" : "オフ").disabled(previewing)
        ForEach(["👏", "🌱", "✨"], id: \.self) { emoji in
            Button { Task { await social.react(card, emoji: emoji) } } label: {
                Text(emoji).font(.title3).frame(width: 48, height: 44).background(Palette.background, in: Capsule())
            }.buttonStyle(TactileSelection())
                .accessibilityLabel(emoji == "👏" ? "拍手を送る" : emoji == "🌱" ? "芽のリアクションを送る" : "きらきらを送る").disabled(previewing)
        }
    }
}

struct FriendInviteView: View {
    @Environment(SocialService.self) private var social
    @Environment(\.dismiss) private var dismiss
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @State private var code = ""
    @State private var page: Page = .home
    @State private var showScanner = false
    @State private var working = false
    @SwiftUI.FocusState private var enteringCode: Bool
    private enum Page { case home, invite, code }
    private var previewing: Bool {
        #if DEBUG
        ProcessInfo.processInfo.arguments.contains("--design-preview")
        #else
        false
        #endif
    }
    private var displayedInvite: SocialInvite? {
        if let code = social.inviteCode { return SocialInvite(kind: .friend, code: code) }
        return previewing ? SocialInvite(kind: .friend, code: "A123456789BC") : nil
    }
    private var title: String {
        switch page { case .home: "友だちを追加"; case .invite: "自分のQR"; case .code: "コードを入力" }
    }
    var body: some View {
        SocialDialogFrame(title: title, back: page == .home ? nil : { enteringCode = false; page = .home }) {
            switch page {
            case .home:
                Button { page = .invite; if social.inviteCode == nil && !previewing { makeInvite() } } label: {
                    SocialDialogRow(title: "自分のQRを見せる", symbol: "qrcode")
                }.accessibilityIdentifier("showFriendQR")
                Button { showScanner = true } label: { SocialDialogRow(title: "QRを読み取る", symbol: "qrcode.viewfinder") }
                Button { page = .code } label: { SocialDialogRow(title: "コードを入力", symbol: "keyboard") }
                    .accessibilityIdentifier("enterInviteCode")
            case .invite:
                if let invite = displayedInvite {
                    if verticalSizeClass == .compact {
                        HStack(spacing: 12) {
                            InviteQRCode(invite: invite).frame(width: 112, height: 112)
                            VStack(spacing: 8) {
                                inviteActions(invite)
                                refreshInviteButton
                            }
                        }
                    } else {
                        InviteQRCode(invite: invite).frame(maxWidth: .infinity).frame(maxHeight: 220)
                        inviteActions(invite)
                    }
                } else if working {
                    ProgressView().frame(maxWidth: .infinity).padding()
                }
                if verticalSizeClass != .compact || displayedInvite == nil { refreshInviteButton }
            case .code:
                TextField("招待コード・リンク", text: $code)
                    .textInputAutocapitalization(.characters).autocorrectionDisabled().submitLabel(.done)
                    .focused($enteringCode).onSubmit { enteringCode = false }
                    .padding(18).background(Palette.surface, in: .rect(cornerRadius: Radius.md))
                    .accessibilityIdentifier("inviteCodeField")
                if SocialInvite.parse(code)?.kind == .group {
                    Text("グループへの招待").font(.subheadline).foregroundStyle(Palette.secondary)
                }
                Button(working ? "確認中…" : SocialInvite.parse(code)?.kind == .group ? "グループに参加" : "友だちを追加") { accept() }
                    .buttonStyle(SocialDialogAction()).disabled(SocialInvite.parse(code) == nil || working || previewing)
                    .accessibilityIdentifier("acceptInviteCode")
            }
        }
        .fullScreenCover(isPresented: $showScanner) {
            QRScannerSheet { code = $0.url.absoluteString; page = .code }
        }
        .alert("コードを確認してください", isPresented: Binding(get: { social.errorMessage != nil }, set: { if !$0 { social.errorMessage = nil } })) {
            Button("OK") { social.errorMessage = nil }
        } message: { Text(social.errorMessage ?? "") }
    }
    private func inviteActions(_ invite: SocialInvite) -> some View {
        VStack(spacing: 12) {
            Text(invite.code).font(.system(.title3, design: .monospaced, weight: .bold))
                .lineLimit(1).minimumScaleFactor(0.65).textSelection(.enabled).frame(maxWidth: .infinity)
            Text("24時間・1回限り").font(.caption).foregroundStyle(Palette.secondary).frame(maxWidth: .infinity)
            ShareLink(item: invite.url) { Label("招待を送る", systemImage: "square.and.arrow.up") }
                .buttonStyle(SocialDialogAction()).disabled(working || previewing)
        }
    }
    private var refreshInviteButton: some View {
        Button("新しいコード") { makeInvite() }.frame(maxWidth: .infinity, minHeight: 44).disabled(working || previewing)
    }
    private func accept() {
        guard let invite = SocialInvite.parse(code) else { return }
        enteringCode = false; working = true; social.errorMessage = nil
        Task {
            let accepted = await social.accept(invite); working = false
            if accepted {
                var transaction = Transaction(animation: nil); transaction.disablesAnimations = true
                withTransaction(transaction) { dismiss() }
            }
        }
    }
    private func makeInvite() {
        working = true; social.errorMessage = nil
        Task { await social.createInvite(); working = false }
    }
}
