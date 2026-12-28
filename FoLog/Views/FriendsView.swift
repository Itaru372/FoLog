import SwiftUI

struct FriendsView: View {
    @Environment(SocialService.self) private var social
    @Environment(VideoShareService.self) private var videoShare
    @Environment(FocusCoordinator.self) private var focus
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showInvite = false
    @State private var showCreateGroup = false
    @State private var selectedActivity: SharedActivity?
    @State private var respondingGroups = Set<UUID>()

    private var previewing: Bool {
        #if DEBUG
        LaunchFlags.isDesignPreview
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
                        if social.refreshFailed {
                            Label("Couldn't refresh friends", systemImage: "arrow.clockwise")
                                .font(.footnote).foregroundStyle(Palette.secondary)
                        } else if social.profileSyncFailed {
                            Label("Couldn't sync profile", systemImage: "person.crop.circle.badge.exclamationmark")
                                .font(.footnote).foregroundStyle(Palette.secondary)
                        }
                        if social.hasLoadedFeed || previewing {
                            AdaptiveColumns(width: geometry.size.width) {
                                VStack(alignment: .leading, spacing: 28) {
                                    nowStage
                                    groups
                                    if videoShare.hasVisibleShares { FriendsVideoStrip().transition(.opacity) }
                                }
                                    .frame(maxWidth: .infinity, alignment: .topLeading)
                                    .animation(reduceMotion ? nil : SocialDialogMotion.selection, value: videoShare.hasVisibleShares)
                                sharedLogs.frame(maxWidth: .infinity, alignment: .topLeading)
                            }
                        } else {
                            if !social.refreshFailed {
                                ProgressView().accessibilityLabel("Loading")
                            }
                            if !videoShare.receivedClips.isEmpty {
                                FriendsVideoStrip().transition(.opacity)
                            }
                        }
                    } else if !social.available {
                        EmptyCard(title: "Friends isn't available", symbol: "person.2.slash")
                    } else {
                        SocialSignIn()
                    }
                }.padding(.horizontal, Space.lg).padding(.top, Space.xs).padding(.bottom, Space.xl)
                    .readableContent(maxWidth: signedIn ? 1080 : 640)
                    .animation(reduceMotion ? nil : SocialDialogMotion.selection, value: social.hasLoadedFeed)
            }
        }.background(Palette.background).navigationTitle("Friends").refreshable { if !previewing { await social.refresh(); await refreshVideos() } }
        .toolbar {
            if signedIn {
                ToolbarItem(placement: .primaryAction) {
                    Button("Add Friend", systemImage: "person.badge.plus") { setSocialDialog($showInvite, true) }
                        .accessibilityIdentifier("addFriend")
                }
            }
        }
        .task(id: social.userID) { if !previewing { await social.loadReactionChoices() } }
        // Restarts after signing in, so the list is current without a manual pull.
        .task(id: social.userID) { guard social.userID != nil, !previewing else { return }; while !Task.isCancelled { await social.refresh(); await refreshVideos(); try? await Task.sleep(for: .seconds(20)) } }
        .fullScreenCover(isPresented: $showInvite) { FriendInviteView() }
        .fullScreenCover(isPresented: $showCreateGroup) { CreateGroupView() }
        .alert("Current Activity", isPresented: Binding(get: { selectedActivity != nil }, set: { if !$0 { selectedActivity = nil } })) { Button("OK") { selectedActivity = nil } } message: { Text(String(localized: "\(selectedActivity?.emoji ?? "") \(selectedActivity?.label ?? "")\nAI estimates are approximate.")) }
        .socialAlert(when: !showInvite && !showCreateGroup)
    }

    private func refreshVideos() async {
        videoShare.loadLocalReceivedClips()
        guard videoShare.supported else { return }
        try? await videoShare.refresh()
    }

    // Who is at their desk right now. The people come first; managing the list is one tap away.
    private var nowStage: some View {
        let active = social.friends.filter { $0.currentActivity != nil }
        return StageCard(padding: Space.lg) {
            HStack(alignment: .firstTextBaseline) {
                Text("Now").font(.system(.title2, design: .rounded, weight: .black))
                if !active.isEmpty {
                    Text("\(active.count) active").font(.subheadline.weight(.semibold)).foregroundStyle(.white.opacity(0.92))
                }
                Spacer(minLength: Space.xs)
                if !social.friends.isEmpty {
                    NavigationLink { FriendListView() } label: {
                        HStack(spacing: 4) {
                            Text("\(social.friends.count) friends").lineLimit(1).fixedSize()
                            Image(systemName: "chevron.right").font(.caption2.bold())
                        }.font(.subheadline.weight(.semibold)).foregroundStyle(.white.opacity(0.94)).tapTarget()
                            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                    }.accessibilityIdentifier("friendList")
                }
            }
            if social.friends.isEmpty {
                Text("No friends yet").font(.headline).padding(.top, Space.xs)
                Button { setSocialDialog($showInvite, true) } label: { Label("Add Friend", systemImage: "person.badge.plus") }
                    .buttonStyle(SolidButton(tint: .white, ink: Palette.cobalt)).padding(.top, Space.xs)
            } else if active.isEmpty {
                HStack(spacing: -10) {
                    ForEach(social.friends.prefix(5)) { friend in
                        ProfileAvatar(name: friend.display_name, style: friend.avatar, size: 44)
                            .overlay(Circle().strokeBorder(Palette.cobalt, lineWidth: 2)).opacity(0.75)
                    }
                }.accessibilityHidden(true).padding(.top, Space.xs)
                Text("No one is focusing right now").font(.subheadline.weight(.semibold)).foregroundStyle(.white.opacity(0.92))
            } else {
                ScrollView(.horizontal) {
                    HStack(alignment: .top, spacing: Space.md) {
                        ForEach(active) { friend in
                            VStack(spacing: 6) {
                                Button { selectedActivity = friend.currentActivity } label: {
                                    ProfileAvatar(name: friend.display_name, style: friend.avatar, size: 68)
                                        .environment(\.colorScheme, .light)
                                        .padding(4).overlay(Circle().strokeBorder(Palette.yellow, lineWidth: 3))
                                }.buttonStyle(TactileSelection())
                                    .accessibilityLabel(friend.currentActivity.map { String(localized: "\(friend.display_name), \($0.label)") } ?? friend.display_name)
                                    .accessibilityHint("See what this emoji means")
                                Text(friend.display_name).font(.subheadline.bold()).lineLimit(1)
                                if let activity = friend.currentActivity {
                                    HStack(spacing: 4) {
                                        Text(activity.emoji).accessibilityHidden(true)
                                        Text(activity.label)
                                    }.font(.caption.weight(.semibold)).foregroundStyle(.white.opacity(0.9)).lineLimit(1)
                                }
                            }.frame(minWidth: 84)
                        }
                    }.padding(.top, Space.xs).padding(.trailing, Space.xs)
                }.scrollIndicators(.hidden).scrollClipDisabled()
            }
        }
        .animation(reduceMotion ? nil : SocialDialogMotion.selection, value: active.map(\.id))
        .animation(reduceMotion ? nil : SocialDialogMotion.selection, value: social.friends.map(\.id))
    }

    private var groups: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            HStack {
                Text("Groups").font(.title3.bold()).lineLimit(1).minimumScaleFactor(0.5).accessibilityAddTraits(.isHeader); Spacer()
                Button { setSocialDialog($showCreateGroup, true) } label: {
                    Label("Create", systemImage: "plus").fixedSize()
                }.buttonStyle(PrimaryButton(compact: true)).accessibilityIdentifier("createGroup")
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            }
            ForEach(social.groupInvitations) { invitation in
                groupInvitation(invitation)
            }
            if social.groups.isEmpty && social.groupInvitations.isEmpty {
                Text("No groups yet").font(.subheadline).foregroundStyle(Palette.secondary)
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: Space.sm, alignment: .top)], spacing: Space.sm) {
                    ForEach(social.groups) { group in
                        NavigationLink { GroupDetailView(group: group) } label: {
                            VStack(alignment: .leading, spacing: Space.xs) {
                                GroupIcon(emoji: group.emoji, size: 56)
                                    .background(Palette.butter, in: .rect(cornerRadius: Radius.md))
                                Text(group.name).font(.headline).lineLimit(2).multilineTextAlignment(.leading)
                                    .fixedSize(horizontal: false, vertical: true)
                                Text("\(group.member_count) members").font(.subheadline).foregroundStyle(Palette.secondary)
                            }.padding(14).frame(maxWidth: .infinity, minHeight: 148, alignment: .topLeading)
                                .background(Palette.surface, in: .rect(cornerRadius: Radius.lg))
                        }.buttonStyle(TactileSelection())
                    }
                }
            }
        }
        .animation(reduceMotion ? nil : SocialDialogMotion.selection, value: social.groups)
        .animation(reduceMotion ? nil : SocialDialogMotion.selection, value: social.groupInvitations)
    }

    private func groupInvitation(_ invitation: GroupInvitation) -> some View {
        let responding = respondingGroups.contains(invitation.group_id)
        return VStack(alignment: .leading, spacing: Space.sm) {
            HStack(spacing: 12) {
                GroupIcon(emoji: invitation.emoji, size: 48)
                    .background(Palette.butter, in: .rect(cornerRadius: Radius.md)).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(invitation.name).font(.headline).lineLimit(2)
                    Text("Invited by \(invitation.inviter_name)").font(.subheadline).foregroundStyle(Palette.secondary).lineLimit(2)
                }
                Spacer(minLength: 0)
            }.accessibilityElement(children: .combine)
            HStack(spacing: Space.sm) {
                Button { respond(invitation, accept: true) } label: {
                    Text("Join").lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity)
                }
                    .buttonStyle(PrimaryButton(compact: true)).accessibilityIdentifier("acceptGroupInvitation")
                Button { respond(invitation, accept: false) } label: {
                    Text("Decline").lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity)
                }
                    .buttonStyle(SecondaryButton(compact: true)).accessibilityIdentifier("declineGroupInvitation")
            }.disabled(responding || previewing).dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        }.padding(14).frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.surface, in: .rect(cornerRadius: Radius.lg))
    }

    private func respond(_ invitation: GroupInvitation, accept: Bool) {
        respondingGroups.insert(invitation.group_id)
        Task { _ = await social.respond(to: invitation, accept: accept); respondingGroups.remove(invitation.group_id) }
    }

    private var sharedLogs: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            Text("Friends' Logs").font(.title3.bold()).accessibilityAddTraits(.isHeader)
            if social.cards.isEmpty { Text("No logs yet").font(.subheadline).foregroundStyle(Palette.secondary) }
            LazyVStack(spacing: Space.sm) {
                ForEach(social.cards) { card in
                    SharedLogCard(card: card, previewing: previewing)
                }
            }
        }
    }
}

// Signed out: say what crosses to friends before asking to sign in.
struct SocialSignIn: View {
    @Environment(SocialService.self) private var social
    var compact = false
    var body: some View {
        VStack(alignment: .leading, spacing: Space.lg) {
            StageCard(padding: Space.lg) {
                HStack(spacing: -14) {
                    ForEach(0..<3, id: \.self) { index in
                        Image(systemName: "person.fill").font(.system(size: 26, weight: .bold)).foregroundStyle(Palette.onTint)
                            .frame(width: 64, height: 64).background(Palette.avatar(index), in: Circle())
                            .overlay(Circle().strokeBorder(Palette.yellow, lineWidth: 3))
                    }
                }.accessibilityHidden(true).padding(.bottom, Space.xs)
                if !compact { Text("Connect with friends").font(.title.bold()) }
                VStack(alignment: .leading, spacing: Space.xs) {
                    point("clock", "Friends only see your time and subject")
                    point("dot.radiowaves.left.and.right", "\"Focusing now\" shows only when turned on")
                    point("video.slash", "Videos stay private unless you share them")
                }
            }
            Button { Task { await social.signInWithPasskey() } } label: {
                Label(social.busy ? String(localized: "Signing in…") : String(localized: "Sign in with passkey"), systemImage: "person.badge.key.fill")
            }.buttonStyle(PrimaryButton()).disabled(social.busy).accessibilityIdentifier("passkeySignIn")
            Text("New here? Start by verifying your email.").font(.footnote).foregroundStyle(Palette.secondary)
                .frame(maxWidth: .infinity, alignment: .center).multilineTextAlignment(.center)
        }
    }
    private func point(_ symbol: String, _ text: LocalizedStringKey) -> some View {
        Label { Text(text).fixedSize(horizontal: false, vertical: true) } icon: {
            Image(systemName: symbol).foregroundStyle(Palette.yellow)
        }.font(.subheadline.weight(.semibold))
    }
}

// Everyone you are connected to, with the rarely used actions tucked in a menu.
struct FriendListView: View {
    @Environment(SocialService.self) private var social
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var blocking: FriendProfile?
    @State private var reporting: FriendProfile?
    private var previewing: Bool {
        #if DEBUG
        LaunchFlags.isDesignPreview
        #else
        false
        #endif
    }
    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                ForEach(social.friends) { friend in
                    HStack(spacing: Space.sm) {
                        ProfileAvatar(name: friend.display_name, style: friend.avatar, size: 44).accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(friend.display_name).font(.headline)
                            if let activity = friend.currentActivity {
                                Text(activity.emoji + " " + activity.label).font(.subheadline).foregroundStyle(Palette.interactive)
                            }
                        }
                        Spacer()
                        Menu {
                            Button("Block", systemImage: "hand.raised", role: .destructive) { blocking = friend }
                            Button("Report", systemImage: "exclamationmark.bubble") { reporting = friend }
                        } label: { Image(systemName: "ellipsis").font(.body.weight(.semibold)).foregroundStyle(Palette.secondary).frame(width: 44, height: 44).contentShape(.rect) }
                            .accessibilityLabel("\(friend.display_name) menu").disabled(previewing)
                    }.padding(.leading, 14).padding(.trailing, 6).padding(.vertical, 10)
                        .confirmationDialog("Block \(friend.display_name)?", isPresented: Binding(get: { blocking?.id == friend.id }, set: { if !$0 { blocking = nil } }), titleVisibility: .visible) {
                            Button("Block", role: .destructive) { Task { await social.block(friend) } }
                        } message: { Text("You won't see each other's logs or activity.") }
                        .confirmationDialog("Report \(friend.display_name)?", isPresented: Binding(get: { reporting?.id == friend.id }, set: { if !$0 { reporting = nil } }), titleVisibility: .visible) {
                            Button("Report") { Task { await social.report(friend) } }
                        }
                    if friend.id != social.friends.last?.id { Divider().padding(.leading, 70) }
                }
            }.background(Palette.surface, in: .rect(cornerRadius: Radius.lg))
                .animation(reduceMotion ? nil : SocialDialogMotion.selection, value: social.friends.map(\.id))
                .padding(.horizontal, Space.lg).padding(.vertical, Space.xs).readableContent()
        }
        .background(Palette.background).navigationTitle("\(social.friends.count) friends").navigationBarTitleDisplayMode(.inline)
        .socialAlert()
    }
}

// A shared log shows time and subject only; reactions stay one tap away.
struct SharedLogCard: View {
    let card: FriendCard
    let previewing: Bool
    @Environment(SocialService.self) private var social
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var reactionFailed = false
    private var isOwnCard: Bool { social.userID == card.user_id }

    var body: some View {
        let subject = Subject(rawValue: card.subject) ?? .unknown
        let content = VStack(alignment: .leading, spacing: Space.sm) {
            HStack(spacing: Space.sm) {
                ProfileAvatar(name: card.display_name, style: card.avatar, size: 40).accessibilityHidden(true)
                Text(card.display_name).font(.headline)
                Spacer(minLength: Space.xs)
                Text(card.completed_at, format: .relative(presentation: .named)).font(.caption).foregroundStyle(Palette.secondary)
            }
            HStack(spacing: Space.sm) {
                SubjectTile(subject: subject, width: 56, height: 56)
                VStack(alignment: .leading, spacing: 0) {
                    Text(DurationCopy.minutes(card.duration_seconds / 60)).font(.display(36)).monospacedDigit()
                    if subject != .unknown { Text(subject.label).font(.subheadline.weight(.semibold)).foregroundStyle(Palette.secondary) }
                }
            }
            Text("\(card.reactions) reactions").font(.caption.weight(.semibold)).foregroundStyle(Palette.secondary)
                .contentTransition(.numericText())
                .animation(reduceMotion ? nil : SocialDialogMotion.selection, value: card.reactions)
            if !isOwnCard { reactionPicker }
            if reactionFailed {
                Text("Couldn't update reaction").font(.footnote).foregroundStyle(Palette.secondary)
            }
        }
        .padding(Space.md).frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.surface, in: .rect(cornerRadius: Radius.lg))

        if isOwnCard || previewing { content }
        else { content.modifier(DoubleTapLike { await send(.heart, toggling: false) }) }
    }

    // Keep targets still under the finger when a send changes the ranking.
    @State private var choices: [CardReaction] = []

    private var reactionPicker: some View {
        let current = social.ownReactions[card.id]
        let ranked = choices.isEmpty ? social.reactionChoices : choices
        var quick = Array(ranked.prefix(4))
        if let current, !quick.contains(current) { quick[3] = current }
        let more = ranked.filter { !quick.contains($0) }
        return reactionBar(quick, more: more)
    }

    private func reactionBar(_ quick: [CardReaction], more: [CardReaction]) -> some View {
        HStack(spacing: Space.xs) {
            ForEach(quick, id: \.self) { reaction in
                let selected = social.ownReactions[card.id] == reaction
                Button { Task { await send(reaction) } } label: {
                    HStack(spacing: 2) {
                        if reaction == .heart {
                            Image(systemName: selected ? "heart.fill" : "heart").font(.body.bold())
                                .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
                        }
                        else { Text(reaction.rawValue).font(.system(size: 21)) }
                        if selected { Image(systemName: "xmark").font(.system(size: 10, weight: .bold)) }
                    }
                    .foregroundStyle(selected ? Palette.onYellow : Palette.ink)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(selected ? Palette.yellow : .clear, in: Capsule())
                    .contentShape(Capsule())
                }.buttonStyle(TactileSelection())
                    .accessibilityLabel(reaction.label)
                    .accessibilityHint(selected ? String(localized: "Remove") : String(localized: "Send reaction"))
                    .accessibilityAddTraits(selected ? .isSelected : [])
            }
            if !more.isEmpty {
                Menu {
                    ForEach(more, id: \.self) { reaction in
                        Button { Task { await send(reaction) } } label: {
                            Text(reaction.rawValue + " " + reaction.label)
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis").foregroundStyle(Palette.ink)
                        .frame(width: 44, height: 44).contentShape(Circle())
                }.accessibilityLabel("More reactions")
            }
        }
        .animation(reduceMotion ? nil : SocialDialogMotion.selection, value: social.ownReactions[card.id])
        .onAppear { choices = previewing ? CardReaction.allCases : social.reactionChoices }
        .onChange(of: social.supportsMoreReactions) { choices = social.reactionChoices }
        .sensoryFeedback(.selection, trigger: social.ownReactions[card.id])
        .padding(4).background(Palette.background, in: Capsule())
        .accessibilityElement(children: .contain).accessibilityLabel("Choose a reaction")
        .disabled(previewing || social.reactingCardIDs.contains(card.id))
    }

    @discardableResult
    private func send(_ reaction: CardReaction, toggling: Bool = true) async -> Bool {
        reactionFailed = false
        do { return try await social.react(card, with: reaction, toggling: toggling) }
        catch { reactionFailed = true; return false }
    }
}

struct FriendInviteView: View {
    @Environment(SocialService.self) private var social
    @Environment(\.dismiss) private var dismiss
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var code = ""
    @State private var page: Page = .home
    @State private var navigatingBack = false
    @State private var showScanner = false
    @State private var working = false
    @State private var shouldClose = false
    @SwiftUI.FocusState private var enteringCode: Bool
    private enum Page { case home, invite, code }
    private var previewing: Bool {
        #if DEBUG
        LaunchFlags.isDesignPreview
        #else
        false
        #endif
    }
    private var displayedInvite: SocialInvite? {
        if let code = social.inviteCode { return SocialInvite(kind: .friend, code: code) }
        return previewing ? SocialInvite(kind: .friend, code: "A123456789BC") : nil
    }
    private var title: String {
        switch page { case .home: String(localized: "Add Friend"); case .invite: String(localized: "My QR"); case .code: String(localized: "Enter Code") }
    }
    var body: some View {
        let pageTransition = SocialDialogMotion.pageTransition(back: navigatingBack, reduceMotion: reduceMotion)
        SocialDialogFrame(title: title, back: page == .home ? nil : { navigate(to: .home, back: true) }, closingRequested: shouldClose) {
            ZStack(alignment: .top) {
                switch page {
                case .home:
                    VStack(spacing: 14) {
                        // Side by side in the same room: one shows, the other reads.
                        HStack(spacing: 10) {
                            Button { navigate(to: .invite); if social.inviteCode == nil && !previewing { makeInvite() } } label: {
                                SocialDialogTile(title: "Show QR", symbol: "qrcode")
                            }.buttonStyle(TactileSelection()).accessibilityIdentifier("showFriendQR")
                            Button { showScanner = true } label: { SocialDialogTile(title: "Scan QR", symbol: "qrcode.viewfinder") }
                                .buttonStyle(TactileSelection()).accessibilityIdentifier("scanFriendQR")
                        }
                        Button { navigate(to: .code) } label: { SocialDialogRow(title: "Enter Code", symbol: "keyboard") }
                            .buttonStyle(TactileSelection()).accessibilityIdentifier("enterInviteCode")
                    }
                    .transition(pageTransition)
                case .invite:
                    VStack(spacing: 14) {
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
                    }
                    .animation(reduceMotion ? nil : SocialDialogMotion.selection, value: displayedInvite != nil)
                    .transition(pageTransition)
                case .code:
                    VStack(spacing: 14) {
                        TextField("Code or link", text: $code)
                            .font(.system(.title3, design: .monospaced, weight: .bold))
                            .textInputAutocapitalization(.characters).autocorrectionDisabled().submitLabel(.done)
                            .focused($enteringCode).onSubmit { enteringCode = false }
                            .padding(18).background(Palette.surface, in: .rect(cornerRadius: Radius.md))
                            .accessibilityIdentifier("inviteCodeField")
                        if SocialInvite.parse(code)?.kind == .group {
                            Label("Group invite", systemImage: "person.3.fill").font(.subheadline).foregroundStyle(Palette.secondary)
                                .transition(.opacity)
                        }
                        Button(working ? String(localized: "Checking…") : SocialInvite.parse(code)?.kind == .group ? String(localized: "Join Group") : String(localized: "Add Friend")) { accept() }
                            .buttonStyle(SocialDialogAction()).disabled(SocialInvite.parse(code) == nil || working || previewing)
                            .accessibilityIdentifier("acceptInviteCode")
                    }
                    .animation(reduceMotion ? nil : SocialDialogMotion.selection, value: SocialInvite.parse(code)?.kind)
                    .transition(pageTransition)
                }
            }
        }
        .fullScreenCover(isPresented: $showScanner) {
            QRScannerSheet { code = $0.url.absoluteString; navigate(to: .code) }
        }
        .socialAlert("Check this code")
    }
    private func navigate(to next: Page, back: Bool = false) {
        enteringCode = false
        navigatingBack = back
        withAnimation(reduceMotion ? nil : SocialDialogMotion.page) { page = next }
    }
    private func inviteActions(_ invite: SocialInvite) -> some View {
        VStack(spacing: 10) {
            Text(invite.code).font(.system(.title3, design: .monospaced, weight: .bold))
                .lineLimit(1).minimumScaleFactor(0.65).textSelection(.enabled).frame(maxWidth: .infinity)
            Text("24 hours · 1 use").font(.caption).foregroundStyle(Palette.secondary).frame(maxWidth: .infinity)
            ShareLink(item: invite.url) { Label("Send Link", systemImage: "square.and.arrow.up") }
                .buttonStyle(SocialDialogAction()).disabled(working || previewing)
        }
    }
    private var refreshInviteButton: some View {
        Button("New Code") { makeInvite() }.frame(maxWidth: .infinity, minHeight: 44).disabled(working || previewing)
    }
    private func accept() {
        guard let invite = SocialInvite.parse(code) else { return }
        enteringCode = false; working = true; social.errorMessage = nil
        Task {
            let accepted = await social.accept(invite); working = false
            if accepted {
                shouldClose = true
            }
        }
    }
    private func makeInvite() {
        working = true; social.errorMessage = nil
        Task { await social.createInvite(); working = false }
    }
}
