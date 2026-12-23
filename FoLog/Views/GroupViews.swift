import SwiftUI
import SwiftData

struct CreateGroupView: View {
    @Environment(SocialService.self) private var social
    @Environment(\.dismiss) private var dismiss
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Query(filter: #Predicate<FocusSession> { $0.state == "finished" }, sort: \FocusSession.startedAt, order: .reverse)
    private var sessions: [FocusSession]
    @State private var name = ""
    @State private var emoji = GroupEmojiChoices.compatible[0]
    @State private var customEmojiSupported = false
    @State private var multipleEmojiSupported = false
    @State private var draftEmoji = ""
    @State private var customEmoji = ""
    @State private var page: Page = .overview
    @State private var navigatingBack = false
    @State private var emojiPage = 0
    @State private var emojiPagingBack = false
    @State private var friendPage = 0
    @State private var friendPagingBack = false
    @State private var selected = Set<UUID>()
    @State private var working = false
    @State private var shouldClose = false
    @SwiftUI.FocusState private var enteringText: Bool
    private enum Page { case overview, name, emoji, customEmoji, friends }
    private var previewing: Bool {
        #if DEBUG
        LaunchFlags.isDesignPreview
        #else
        false
        #endif
    }
    private var demoing: Bool {
        #if DEBUG
        social.isDemoActive
        #else
        false
        #endif
    }
    private var title: String {
        switch page {
        case .overview: String(localized: "New Group")
        case .name: String(localized: "Group Name")
        case .emoji: allowsMultiple ? String(localized: "Up to 3 emoji") : String(localized: "Group icon")
        case .customEmoji: String(localized: "Group icon")
        case .friends: String(localized: "Choose Friends")
        }
    }
    private var compact: Bool { verticalSizeClass == .compact || typeSize.isAccessibilitySize }
    private var pageSize: Int { compact ? 1 : 3 }
    private var allowsCustomEmoji: Bool {
        #if DEBUG
        if previewing { return !LaunchFlags.has("--design-legacy-group-emoji") }
        #endif
        return customEmojiSupported
    }
    private var allowsMultiple: Bool { allowsCustomEmoji && (previewing || multipleEmojiSupported) }
    private var emojis: [String] {
        allowsCustomEmoji ? GroupEmojiChoices.values(subjects: sessions.prefix(20).map(\.clipSubject)) : GroupEmojiChoices.compatible
    }
    private var emojiPageSize: Int { compact ? 4 : 8 }
    private var friendPageCount: Int { max(1, (social.friends.count + pageSize - 1) / pageSize) }
    private var emojiPageCount: Int { max(1, (emojis.count + emojiPageSize - 1) / emojiPageSize) }
    var body: some View {
        let pageTransition = SocialDialogMotion.pageTransition(back: navigatingBack, reduceMotion: reduceMotion)
        SocialDialogFrame(title: title, back: page == .overview ? nil : { goBack() }, closingRequested: shouldClose) {
            ZStack(alignment: .top) {
                switch page {
                case .overview:
                    overview.transition(pageTransition)
                case .name:
                    VStack(spacing: 14) {
                        TextField("Group Name", text: $name)
                            .focused($enteringText).submitLabel(.done).onSubmit { goBack() }
                            .padding(18).background(Palette.surface, in: .rect(cornerRadius: 18))
                            .accessibilityIdentifier("groupNameField")
                            .onChange(of: name) { name = String(name.prefix(30)) }
                        Button("Done") { goBack() }.buttonStyle(SocialDialogAction()).accessibilityIdentifier("finishGroupName")
                    }
                    .transition(pageTransition)
                case .emoji:
                    emojiPicker.transition(pageTransition)
                case .customEmoji:
                    VStack(spacing: 14) {
                        TextField("Emoji", text: $customEmoji)
                            .font(.largeTitle).multilineTextAlignment(.center).focused($enteringText)
                            .autocorrectionDisabled().submitLabel(.done)
                            .padding(18).background(Palette.surface, in: .rect(cornerRadius: 18))
                            .accessibilityIdentifier("customGroupEmoji")
                            .onChange(of: customEmoji) {
                                if let value = customEmoji.last(where: { $0.isGroupEmoji }) {
                                    customEmoji = String(value)
                                } else if !customEmoji.isEmpty { customEmoji = "" }
                            }
                            .onSubmit { applyCustomEmoji() }
                        Button("Done") { applyCustomEmoji() }.disabled(customEmoji.isEmpty)
                            .buttonStyle(SocialDialogAction()).accessibilityIdentifier("finishGroupEmoji")
                    }
                    .transition(pageTransition)
                case .friends:
                    friendPicker.transition(pageTransition)
                }
            }
        }
        .task {
            if !previewing {
                customEmojiSupported = await social.supportsCustomGroupEmoji()
                if customEmojiSupported { multipleEmojiSupported = await social.supportsMultipleGroupEmoji() }
            }
        }
        .sensoryFeedback(.selection, trigger: emoji)
        .sensoryFeedback(.selection, trigger: selected)
        .onChange(of: compact) { friendPage = 0; emojiPage = 0 }
        .onChange(of: social.friends.count) { friendPage = min(friendPage, friendPageCount - 1) }
        .onChange(of: emojis) { emojiPage = min(emojiPage, emojiPageCount - 1) }
        .socialAlert("Couldn't create group")
    }
    // The group's face first: its emoji and name read as one card, the way it will appear in the list.
    private var overview: some View {
        VStack(spacing: 14) {
            let layout = compact ? AnyLayout(HStackLayout(spacing: 16)) : AnyLayout(VStackLayout(spacing: 6))
            layout {
                Button { draftEmoji = emoji; navigate(to: .emoji) } label: {
                    GroupIcon(emoji: emoji, size: compact ? 70 : 104)
                        .background(Palette.butter, in: .rect(cornerRadius: compact ? 22 : 32))
                        .overlay(alignment: .bottomTrailing) {
                            Image(systemName: "face.smiling").font(.footnote.bold()).foregroundStyle(.white)
                                .frame(width: 30, height: 30).background(Palette.cobalt, in: Circle())
                                .overlay(Circle().strokeBorder(Palette.background, lineWidth: 2)).offset(x: 6, y: 6)
                        }
                }.buttonStyle(TactileSelection()).accessibilityLabel("Group icon").accessibilityIdentifier("chooseGroupEmoji").accessibilityValue(emoji)
                Button { navigate(to: .name) } label: {
                    HStack(spacing: 6) {
                        Text(name.isEmpty ? String(localized: "Name your group") : name).font(.title3.bold()).lineLimit(2).multilineTextAlignment(.center)
                            .foregroundStyle(name.isEmpty ? Palette.secondary : Palette.ink)
                        Image(systemName: "pencil").font(.footnote.bold()).foregroundStyle(Palette.secondary)
                    }.frame(maxWidth: compact ? .infinity : nil, minHeight: 48, alignment: compact ? .leading : .center)
                        .padding(.horizontal, Space.xs).contentShape(.rect)
                }.buttonStyle(TactileSelection()).accessibilityIdentifier("editGroupName")
            }
            Button { navigate(to: .friends) } label: {
                HStack(spacing: 12) {
                    Image(systemName: "person.2.fill").frame(width: 24).foregroundStyle(Palette.interactive)
                    Text(selected.isEmpty ? String(localized: "Invite friends") : String(localized: "\(selected.count) selected")).font(.body.weight(.semibold))
                        .contentTransition(.numericText())
                    Spacer(minLength: 4)
                    HStack(spacing: -8) {
                        ForEach(social.friends.filter { selected.contains($0.id) }.prefix(3)) { friend in
                            ProfileAvatar(name: friend.display_name, style: friend.avatar, size: 28)
                                .overlay(Circle().strokeBorder(Palette.background, lineWidth: 1.5))
                                .transition(.scale(scale: 0.6).combined(with: .opacity))
                        }
                    }.accessibilityHidden(true)
                        .animation(reduceMotion ? nil : SocialDialogMotion.selection, value: selected)
                    Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(Palette.secondary)
                }.padding(16).frame(minHeight: 54).background(Palette.surface.opacity(0.7), in: .rect(cornerRadius: Radius.md))
                    .contentShape(.rect(cornerRadius: Radius.md))
            }.buttonStyle(TactileSelection()).accessibilityIdentifier("chooseGroupFriends")
                .accessibilityLabel(selected.isEmpty ? String(localized: "Invite friends") : String(localized: "Choose Friends, \(selected.count) selected"))
            Button(working ? String(localized: "Creating…") : String(localized: "Create")) { create() }
                .buttonStyle(SocialDialogAction())
                .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || working || previewing)
                .accessibilityIdentifier("submitCreateGroup")
        }
    }
    private func applyCustomEmoji() {
        guard !customEmoji.isEmpty else { return }
        if allowsMultiple {
            if !draftEmoji.contains(customEmoji), draftEmoji.count < 3 { draftEmoji += customEmoji }
            navigate(to: .emoji, back: true)
        } else {
            emoji = customEmoji
            navigate(to: .overview, back: true)
        }
    }
    private var emojiPicker: some View {
        let emojiTransition = SocialDialogMotion.pageTransition(back: emojiPagingBack, reduceMotion: reduceMotion)
        return VStack(spacing: 12) {
            if allowsMultiple {
                HStack(spacing: 8) {
                    ForEach(0..<3, id: \.self) { index in
                        if let item = draftEmoji.dropFirst(index).first {
                            Button { draftEmoji.removeAll { $0 == item } } label: {
                                Text(String(item)).font(.title2).frame(width: 48, height: 48)
                                    .background(Palette.butter, in: Circle())
                                    .overlay(alignment: .topTrailing) {
                                        Image(systemName: "xmark.circle.fill").font(.caption).foregroundStyle(Palette.ink, Palette.surface)
                                    }
                            }.buttonStyle(TactileSelection()).accessibilityLabel(String(localized: "Remove \(String(item))"))
                        } else {
                            Circle().strokeBorder(Palette.secondary.opacity(0.5), style: StrokeStyle(lineWidth: 1, dash: [4]))
                                .frame(width: 48, height: 48).accessibilityHidden(true)
                        }
                    }
                    Spacer()
                    Button("Done") { emoji = draftEmoji; navigate(to: .overview, back: true) }
                        .font(.headline).foregroundStyle(Palette.interactive).frame(minHeight: 44)
                        .disabled(draftEmoji.isEmpty).accessibilityIdentifier("applyGroupIcons")
                }.sensoryFeedback(.selection, trigger: draftEmoji)
            }
            ZStack(alignment: .top) {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 4), spacing: 10) {
                    ForEach(Array(emojis.dropFirst(min(emojiPage, emojiPageCount - 1) * emojiPageSize).prefix(emojiPageSize)), id: \.self) { value in
                        let chosen = draftEmoji.contains(value)
                        Button {
                            if !allowsMultiple { emoji = value; navigate(to: .overview, back: true) }
                            else if chosen { draftEmoji.removeAll { String($0) == value } }
                            else if draftEmoji.count < 3 { draftEmoji += value }
                        } label: {
                            Text(value).font(.title).frame(maxWidth: .infinity, minHeight: 54)
                                .background(chosen ? Palette.yellow : Palette.surface.opacity(0.7), in: .rect(cornerRadius: 18))
                        }.buttonStyle(TactileSelection()).accessibilityLabel(value).accessibilityAddTraits(chosen ? .isSelected : [])
                            .disabled(allowsMultiple && !chosen && draftEmoji.count == 3)
                    }
                }
                .id(emojiPage)
                .transition(emojiTransition)
            }
            SocialPageControls(page: $emojiPage, count: emojiPageCount) { next in
                emojiPagingBack = next < emojiPage
                withAnimation(reduceMotion ? nil : SocialDialogMotion.page) { emojiPage = next }
            }
            if allowsCustomEmoji {
                Button { customEmoji = ""; navigate(to: .customEmoji) } label: {
                    SocialDialogRow(title: "More emoji", symbol: "face.smiling")
                }.buttonStyle(TactileSelection()).disabled(allowsMultiple && draftEmoji.count == 3).accessibilityIdentifier("enterCustomGroupEmoji")
            }
        }
    }
    private var friendPicker: some View {
        let friendTransition = SocialDialogMotion.pageTransition(back: friendPagingBack, reduceMotion: reduceMotion)
        return VStack(spacing: 12) {
            if social.friends.isEmpty {
                Text("No friends yet").foregroundStyle(Palette.secondary).frame(maxWidth: .infinity, minHeight: 54)
            } else {
                ZStack(alignment: .top) {
                    VStack(spacing: 12) {
                        ForEach(Array(social.friends.dropFirst(min(friendPage, friendPageCount - 1) * pageSize).prefix(pageSize))) { friend in
                            let included = selected.contains(friend.id)
                            Button {
                                withAnimation(reduceMotion ? nil : SocialDialogMotion.selection) {
                                    if included { selected.remove(friend.id) }
                                    else if selected.count < 29 { selected.insert(friend.id) }
                                }
                            } label: {
                                HStack(spacing: 12) {
                                    ProfileAvatar(name: friend.display_name, style: friend.avatar, size: 36).accessibilityHidden(true)
                                    Text(friend.display_name).font(.headline).lineLimit(2)
                                    Spacer()
                                    Image(systemName: included ? "checkmark.circle.fill" : "circle")
                                        .font(.title2).foregroundStyle(included ? Palette.onYellow : Palette.interactive)
                                        .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
                                }.foregroundStyle(included ? Palette.onYellow : Palette.ink)
                                    .padding(.horizontal, 14).padding(.vertical, 9).frame(minHeight: 54)
                                    .background(included ? Palette.yellow : Palette.surface.opacity(0.7), in: .rect(cornerRadius: Radius.md))
                                    .animation(reduceMotion ? nil : SocialDialogMotion.selection, value: included)
                            }.buttonStyle(TactileSelection()).accessibilityLabel(friend.display_name).accessibilityAddTraits(included ? .isSelected : [])
                                .disabled(!included && selected.count >= 29)
                        }
                    }
                    .id(friendPage)
                    .transition(friendTransition)
                }
            }
            SocialPageControls(page: $friendPage, count: friendPageCount) { next in
                friendPagingBack = next < friendPage
                withAnimation(reduceMotion ? nil : SocialDialogMotion.page) { friendPage = next }
            }
            Button(selected.isEmpty ? String(localized: "Done") : String(localized: "Done (\(selected.count))")) { navigate(to: .overview, back: true) }
                .contentTransition(.numericText())
                .animation(reduceMotion ? nil : SocialDialogMotion.selection, value: selected.count)
                .buttonStyle(SocialDialogAction()).accessibilityIdentifier("finishGroupFriends")
        }
    }
    private func navigate(to next: Page, back: Bool = false) {
        enteringText = false
        navigatingBack = back
        withAnimation(reduceMotion ? nil : SocialDialogMotion.page) { page = next }
    }
    private func goBack() { navigate(to: page == .customEmoji ? .emoji : .overview, back: true) }
    private func create() {
        working = true; social.errorMessage = nil
        Task {
            let currentFriends = Set(social.friends.map(\.id))
            let result = await social.createGroup(name: name.trimmingCharacters(in: .whitespacesAndNewlines), emoji: emoji, friends: selected.intersection(currentFriends))
            working = false
            if result != nil {
                shouldClose = true
            }
        }
    }
}

struct GroupIcon: View {
    let emoji: String
    let size: CGFloat

    var body: some View {
        let marks = Array(emoji.prefix(3))
        ZStack {
            ForEach(marks.indices, id: \.self) { index in
                let point = position(index, count: marks.count)
                Text(String(marks[index]))
                    .font(.system(size: size * (marks.count == 1 ? 0.53 : 0.36)))
                    .offset(x: point.x * size, y: point.y * size)
            }
        }.frame(width: size, height: size)
            .accessibilityElement(children: .ignore).accessibilityLabel(emoji)
    }

    private func position(_ index: Int, count: Int) -> CGPoint {
        switch count {
        case 3: [CGPoint(x: 0, y: -0.2), CGPoint(x: -0.19, y: 0.15), CGPoint(x: 0.19, y: 0.15)][index]
        case 2: index == 0 ? CGPoint(x: -0.17, y: -0.13) : CGPoint(x: 0.17, y: 0.13)
        default: .zero
        }
    }
}

// Local history only; inferred subjects never cross the social boundary.
enum GroupEmojiChoices {
    static let compatible = ["🌱", "📚", "☀️", "🎨", "🚀", "🎧"]

    static func values(subjects: [Subject]) -> [String] {
        var result: [String] = []
        for subject in subjects {
            let value: String? = switch subject {
            case .english: "🔤"; case .math: "📐"; case .japanese: "📖"; case .science: "🔬"
            case .social: "🌏"; case .programming: "💻"; case .creative: "🎨"; case .study, .other, .unknown: nil
            }
            if let value, !result.contains(value) { result.append(value) }
            if result.count == 3 { break }
        }
        for value in ["🎧", "🪩", "🧃", "🌙", "📚", "📐", "💻", "🎨"] where !result.contains(value) {
            result.append(value)
        }
        return result
    }
}
private extension Character {
    var isGroupEmoji: Bool {
        unicodeScalars.contains { $0.properties.isEmojiPresentation } ||
        (unicodeScalars.count > 1 && unicodeScalars.contains { $0.properties.isEmoji })
    }
}

struct GroupDetailView: View {
    let group: FriendGroup
    @Environment(SocialService.self) private var social
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var members: [FriendProfile] = []
    @State private var invite: SocialInvite?
    @State private var error: String?
    @State private var membersRefreshFailed = false
    @State private var working = false
    @State private var leaving = false
    @State private var loaded = false
    @State private var selectedActivity: SharedActivity?
    @State private var blocking: FriendProfile?
    @State private var reporting: FriendProfile?
    @State private var reportingGroupName = false
    @State private var containerWidth: CGFloat = 0
    private var previewing: Bool {
        #if DEBUG
        LaunchFlags.isDesignPreview
        #else
        false
        #endif
    }
    private var demoing: Bool {
        #if DEBUG
        social.isDemoActive
        #else
        false
        #endif
    }
    var body: some View {
        let cards = social.cards.filter { card in members.contains { $0.id == card.user_id } }
        let wide = containerWidth >= 840
        ScrollView {
            AdaptiveColumns(width: containerWidth, minimumWidth: 840) {
                VStack(alignment: .leading, spacing: Space.xl) {
                    StageCard(padding: Space.lg) {
                        HStack(spacing: Space.md) {
                            GroupIcon(emoji: group.emoji, size: 80).background(Palette.butter, in: .rect(cornerRadius: Radius.lg))
                            VStack(alignment: .leading, spacing: 4) {
                                Text(group.name).font(.title2.bold()).fixedSize(horizontal: false, vertical: true)
                                if loaded { Text("Group of \(members.count)").font(.subheadline.weight(.semibold)).foregroundStyle(.white.opacity(0.75)) }
                                else if !membersRefreshFailed { ProgressView().tint(.white).accessibilityLabel("Loading") }
                            }
                            Spacer(minLength: 0)
                            Menu {
                                Button("Report Group Name", systemImage: "exclamationmark.bubble") { reportingGroupName = true }
                            } label: {
                                Image(systemName: "ellipsis").font(.body.weight(.semibold)).foregroundStyle(.white)
                                    .frame(width: 44, height: 44).contentShape(.rect)
                            }.accessibilityLabel("Group menu").disabled(previewing)
                                .confirmationDialog("Report group name?", isPresented: $reportingGroupName, titleVisibility: .visible) {
                                    Button("Report") { Task { await social.reportGroupName(group) } }
                                }
                        }
                        let active = members.filter { $0.currentActivity?.countsAsFocusing == true }.count
                        if loaded, active > 0 {
                            Label("\(active) focusing now", systemImage: "dot.radiowaves.left.and.right").font(.subheadline.bold())
                                .foregroundStyle(Palette.yellow).padding(.top, Space.xs)
                        }
                    }
                    if membersRefreshFailed {
                        Label("Couldn't refresh members", systemImage: "arrow.clockwise")
                            .font(.footnote).foregroundStyle(Palette.secondary)
                    }
                    if !members.isEmpty {
                        VStack(spacing: 0) {
                            ForEach(members) { member in
                                HStack(spacing: Space.sm) {
                                    Button { selectedActivity = member.currentActivity } label: { ProfileAvatar(name: member.display_name, style: member.avatar, activity: member.currentActivity, size: 44) }
                                        .buttonStyle(TactileSelection()).accessibilityHint("See what this emoji means")
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(member.display_name).font(.headline)
                                        if let activity = member.currentActivity {
                                            Text(activity.label).font(.subheadline).foregroundStyle(Palette.interactive)
                                        }
                                    }
                                    Spacer()
                                    if member.id == social.userID { Text("You").font(.caption).foregroundStyle(Palette.secondary).padding(.trailing, Space.xs) }
                                    else {
                                        Menu {
                                            Button("Block", role: .destructive) { blocking = member }
                                            Button("Report") { reporting = member }
                                        } label: { Image(systemName: "ellipsis").font(.body.weight(.semibold)).foregroundStyle(Palette.secondary).frame(width: 44, height: 44).contentShape(.rect) }
                                            .accessibilityLabel("\(member.display_name) menu").disabled(previewing)
                                    }
                                }.padding(.leading, 14).padding(.trailing, 6).padding(.vertical, 10)
                                    .confirmationDialog("Block \(member.display_name)?", isPresented: Binding(get: { blocking?.id == member.id }, set: { if !$0 { blocking = nil } }), titleVisibility: .visible) {
                                        Button("Block", role: .destructive) { Task { await social.block(member); await reload() } }
                                    } message: { Text("You won't see each other's logs or activity.") }
                                    .confirmationDialog("Report \(member.display_name)?", isPresented: Binding(get: { reporting?.id == member.id }, set: { if !$0 { reporting = nil } }), titleVisibility: .visible) {
                                        Button("Report") { Task { await social.report(member) } }
                                    }
                                if member.id != members.last?.id { Divider().padding(.leading, 70) }
                            }
                        }.background(Palette.surface, in: .rect(cornerRadius: Radius.lg))
                    }
                    if let invite {
                        Card {
                            Text("Invite Members").font(.title3.bold())
                            InviteQRCode(invite: invite).frame(maxWidth: .infinity)
                            Text("Valid for 24 hours and 1 use. Expires after it's used.").font(.footnote).foregroundStyle(Palette.secondary)
                            ShareLink(item: invite.url) { Label("Send Link", systemImage: "square.and.arrow.up") }.buttonStyle(SolidButton())
                        }
                    }
                    VStack(spacing: Space.xs) {
                        Button(working ? String(localized: "Creating invite…") : String(localized: "Invite Members")) {
                            working = true
                            Task { do { invite = try await social.createGroupInvite(group.id) } catch { self.error = SocialError.userMessage(for: error) }; working = false }
                        }.buttonStyle(PrimaryButton()).disabled(working || previewing)
                        Button("Leave Group", role: .destructive) { leaving = true }.frame(maxWidth: .infinity, minHeight: 44).disabled(working || previewing)
                            .confirmationDialog("Leave group?", isPresented: $leaving, titleVisibility: .visible) {
                                Button("Leave Group", role: .destructive) { working = true; Task { if await social.leaveGroup(group.id) { dismiss() }; working = false } }
                            } message: { Text("You won't see this group's logs or activity. Your own logs will stay saved.") }
                    }
                    if let error { Text(error).font(.footnote).foregroundStyle(Palette.secondary) }
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
                VStack(alignment: .leading, spacing: Space.sm) {
                    Text("Friends' Logs").font(.title3.bold()).accessibilityAddTraits(.isHeader)
                    if loaded && cards.isEmpty { Text("No logs yet").font(.subheadline).foregroundStyle(Palette.secondary) }
                    ForEach(cards) { card in SharedLogCard(card: card, previewing: previewing) }
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
            }
            .padding(.horizontal, Space.lg).padding(.bottom, Space.xl)
            .readableContent(maxWidth: wide ? 1080 : 680)
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { containerWidth = $0 }
        .animation(reduceMotion ? nil : SocialDialogMotion.selection, value: loaded)
        .animation(reduceMotion ? nil : SocialDialogMotion.selection, value: members.map(\.id))
        .animation(reduceMotion ? nil : SocialDialogMotion.selection, value: invite != nil)
        .background(Palette.background).navigationTitle("Group").navigationBarTitleDisplayMode(.inline)
            .task {
                if previewing {
                    members = social.friends; loaded = true
                } else {
                    #if DEBUG
                    if demoing {
                        members = social.demoGroupMembers(for: group.id)
                        loaded = true
                        return
                    }
                    #endif
                    while !Task.isCancelled { await reload(); try? await Task.sleep(for: .seconds(20)) }
                }
            }
            .onChange(of: social.friends.map { "\($0.id):\($0.currentActivity?.rawValue ?? "")" }) {
                #if DEBUG
                if demoing { members = social.demoGroupMembers(for: group.id) }
                #endif
            }
            .refreshable {
                #if DEBUG
                if demoing { social.shuffleDemoFriends(); members = social.demoGroupMembers(for: group.id); return }
                #endif
                if !previewing { await reload() }
            }
            .alert("Current Activity", isPresented: Binding(get: { selectedActivity != nil }, set: { if !$0 { selectedActivity = nil } })) { Button("OK") { selectedActivity = nil } } message: { Text(String(localized: "\(selectedActivity?.emoji ?? "") \(selectedActivity?.label ?? "")\nAI estimates are approximate.")) }
            .socialAlert()
    }
    private func reload() async {
        do {
            members = try await social.groupMembers(group.id)
            loaded = true
            membersRefreshFailed = false
            await social.refresh()
        } catch {
            if !Task.isCancelled { membersRefreshFailed = true }
        }
    }
}
