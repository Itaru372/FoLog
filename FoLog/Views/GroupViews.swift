import SwiftUI
import SwiftData

struct CreateGroupView: View {
    @Environment(SocialService.self) private var social
    @Environment(\.dismiss) private var dismiss
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.dynamicTypeSize) private var typeSize
    @Query(filter: #Predicate<FocusSession> { $0.state == "finished" }, sort: \FocusSession.startedAt, order: .reverse)
    private var sessions: [FocusSession]
    @State private var name = ""
    @State private var emoji = "🫶"
    @State private var customEmoji = ""
    @State private var page: Page = .overview
    @State private var emojiPage = 0
    @State private var friendPage = 0
    @State private var selected = Set<UUID>()
    @State private var working = false
    @SwiftUI.FocusState private var enteringText: Bool
    private enum Page { case overview, name, emoji, customEmoji, friends }
    private var previewing: Bool {
        #if DEBUG
        ProcessInfo.processInfo.arguments.contains("--design-preview")
        #else
        false
        #endif
    }
    private var title: String {
        switch page {
        case .overview: "グループを作る"
        case .name: "グループ名"
        case .emoji, .customEmoji: "絵文字を選ぶ"
        case .friends: "友だちを選ぶ"
        }
    }
    private var compact: Bool { verticalSizeClass == .compact || typeSize.isAccessibilitySize }
    private var pageSize: Int { compact ? 1 : 3 }
    private var emojis: [String] { GroupEmojiChoices.values(subjects: sessions.prefix(20).map(\.clipSubject)) }
    private var emojiPageSize: Int { compact ? 4 : 8 }
    private var friendPageCount: Int { max(1, (social.friends.count + pageSize - 1) / pageSize) }
    private var emojiPageCount: Int { max(1, (emojis.count + emojiPageSize - 1) / emojiPageSize) }
    var body: some View {
        SocialDialogFrame(title: title, back: page == .overview ? nil : { goBack() }) {
            switch page {
            case .overview: overview
            case .name:
                TextField("グループ名", text: $name)
                    .focused($enteringText).submitLabel(.done).onSubmit { goBack() }
                    .padding(18).background(Palette.surface, in: .rect(cornerRadius: 18))
                    .accessibilityIdentifier("groupNameField")
                    .onChange(of: name) { name = String(name.prefix(30)) }
                Button("完了") { goBack() }.buttonStyle(SocialDialogAction()).accessibilityIdentifier("finishGroupName")
            case .emoji: emojiPicker
            case .customEmoji:
                TextField("絵文字", text: $customEmoji)
                    .font(.largeTitle).multilineTextAlignment(.center).focused($enteringText)
                    .autocorrectionDisabled().submitLabel(.done)
                    .padding(18).background(Palette.surface, in: .rect(cornerRadius: 18))
                    .accessibilityIdentifier("customGroupEmoji")
                    .onChange(of: customEmoji) {
                        if let value = customEmoji.last(where: { $0.isGroupEmoji }) {
                            emoji = String(value); customEmoji = String(value)
                        } else if !customEmoji.isEmpty { customEmoji = "" }
                    }
                    .onSubmit { enteringText = false; page = .overview }
                Button("完了") { enteringText = false; page = .overview }
                    .buttonStyle(SocialDialogAction()).accessibilityIdentifier("finishGroupEmoji")
            case .friends: friendPicker
            }
        }
        .sensoryFeedback(.selection, trigger: emoji)
        .onChange(of: compact) { friendPage = 0; emojiPage = 0 }
        .onChange(of: social.friends.count) { friendPage = min(friendPage, friendPageCount - 1) }
        .onChange(of: emojis) { emojiPage = min(emojiPage, emojiPageCount - 1) }
        .alert("作成できませんでした", isPresented: Binding(get: { social.errorMessage != nil }, set: { if !$0 { social.errorMessage = nil } })) {
            Button("OK") { social.errorMessage = nil }
        } message: { Text(social.errorMessage ?? "") }
    }
    private var overview: some View {
        VStack(spacing: 14) {
            HStack(spacing: 16) {
                Button { page = .emoji } label: {
                    Text(emoji).font(.system(size: 38)).frame(width: 70, height: 70)
                        .background(Palette.butter, in: .rect(cornerRadius: 23))
                        .overlay(alignment: .bottomTrailing) {
                            Image(systemName: "plus.circle.fill").font(.title3).symbolRenderingMode(.palette)
                                .foregroundStyle(Palette.interactive, Palette.background).offset(x: 4, y: 4)
                        }
                }.accessibilityLabel("絵文字を選ぶ").accessibilityIdentifier("chooseGroupEmoji").accessibilityValue(emoji)
                Button { page = .name } label: {
                    HStack {
                        Text(name.isEmpty ? "グループ名" : name).font(.headline).lineLimit(2)
                            .foregroundStyle(name.isEmpty ? Palette.secondary : Palette.ink)
                        Spacer(minLength: 4)
                        Image(systemName: "pencil").foregroundStyle(Palette.secondary)
                    }.frame(minHeight: 54).contentShape(.rect)
                }.accessibilityIdentifier("editGroupName")
            }
            Button { page = .friends } label: {
                SocialDialogRow(title: "友だちを選ぶ", symbol: "person.2", value: selected.isEmpty ? nil : "\(selected.count)人")
            }.accessibilityIdentifier("chooseGroupFriends")
            Button(working ? "作成中…" : "作る") { create() }
                .buttonStyle(SocialDialogAction())
                .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || working || previewing)
                .accessibilityIdentifier("submitCreateGroup")
        }
    }
    private var emojiPicker: some View {
        VStack(spacing: 12) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 4), spacing: 10) {
                ForEach(Array(emojis.dropFirst(min(emojiPage, emojiPageCount - 1) * emojiPageSize).prefix(emojiPageSize)), id: \.self) { value in
                    Button { emoji = value; page = .overview } label: {
                        Text(value).font(.title).frame(maxWidth: .infinity, minHeight: 54)
                            .background(emoji == value ? Palette.yellow : Palette.surface.opacity(0.7), in: .rect(cornerRadius: 18))
                    }.accessibilityLabel(value).accessibilityAddTraits(emoji == value ? .isSelected : [])
                }
            }
            SocialPageControls(page: $emojiPage, count: emojiPageCount)
            Button { customEmoji = ""; page = .customEmoji } label: {
                SocialDialogRow(title: "絵文字を入力", symbol: "face.smiling")
            }.accessibilityIdentifier("enterCustomGroupEmoji")
        }
    }
    private var friendPicker: some View {
        VStack(spacing: 12) {
            if social.friends.isEmpty {
                Text("友だちはまだいません").foregroundStyle(Palette.secondary).frame(maxWidth: .infinity, minHeight: 54)
            }
            ForEach(Array(social.friends.dropFirst(min(friendPage, friendPageCount - 1) * pageSize).prefix(pageSize))) { friend in
                let included = selected.contains(friend.id)
                Button {
                    if included { selected.remove(friend.id) }
                    else if selected.count < 29 { selected.insert(friend.id) }
                } label: {
                    HStack(spacing: 12) {
                        Text(friend.display_name).font(.headline).lineLimit(2)
                        Spacer()
                        Image(systemName: included ? "checkmark.circle.fill" : "circle")
                            .font(.title2).foregroundStyle(included ? .black : Palette.interactive)
                    }.foregroundStyle(included ? .black : Palette.ink)
                        .padding(16).frame(minHeight: 54)
                        .background(included ? Palette.yellow : Palette.surface.opacity(0.7), in: .rect(cornerRadius: 18))
                }.buttonStyle(TactileSelection()).accessibilityAddTraits(included ? .isSelected : [])
                    .disabled(!included && selected.count >= 29)
            }
            SocialPageControls(page: $friendPage, count: friendPageCount)
            Button(selected.isEmpty ? "完了" : "完了（\(selected.count)人）") { page = .overview }
                .buttonStyle(SocialDialogAction()).accessibilityIdentifier("finishGroupFriends")
        }
    }
    private func goBack() { enteringText = false; page = page == .customEmoji ? .emoji : .overview }
    private func create() {
        working = true; social.errorMessage = nil
        Task {
            let currentFriends = Set(social.friends.map(\.id))
            let result = await social.createGroup(name: name.trimmingCharacters(in: .whitespacesAndNewlines), emoji: emoji, friends: selected.intersection(currentFriends))
            working = false
            if result != nil {
                var transaction = Transaction(animation: nil); transaction.disablesAnimations = true
                withTransaction(transaction) { dismiss() }
            }
        }
    }
}

// Local history only; inferred subjects never cross the social boundary.
enum GroupEmojiChoices {
    static func values(subjects: [Subject]) -> [String] {
        var result: [String] = []
        for subject in subjects {
            let value: String? = switch subject {
            case .english: "🔤"; case .math: "📐"; case .japanese: "📖"; case .science: "🔬"
            case .social: "🌏"; case .programming: "💻"; case .creative: "🎨"; case .other, .unknown: nil
            }
            if let value, !result.contains(value) { result.append(value) }
        }
        for value in ["📚", "✏️", "🫶", "🎧", "🐈", "🐶", "🍀", "🌙", "🧋", "🎮", "🌷", "🦋"] where !result.contains(value) {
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
    @State private var members: [FriendProfile] = []
    @State private var invite: SocialInvite?
    @State private var error: String?
    @State private var working = false
    @State private var leaving = false
    @State private var loaded = false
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
    var body: some View {
        let cards = social.cards.filter { card in members.contains { $0.id == card.user_id } }
        ScrollView {
            VStack(alignment: .leading, spacing: Space.xl) {
                HStack(spacing: Space.md) {
                    Text(group.emoji).font(.system(size: 44)).frame(width: 80, height: 80).background(Palette.butter, in: .rect(cornerRadius: Radius.lg))
                    VStack(alignment: .leading, spacing: 4) {
                        Text(group.name).font(.title.bold())
                        if loaded { Text("\(members.count)人のグループ").foregroundStyle(Palette.secondary) }
                        else { ProgressView().accessibilityLabel("読み込み中") }
                    }
                }
                if !members.isEmpty {
                    VStack(spacing: 0) {
                        ForEach(members) { member in
                            HStack(spacing: Space.sm) {
                                Button { selectedActivity = member.currentActivity } label: { ProfileAvatar(name: member.display_name, style: member.avatar, activity: member.currentActivity, size: 44) }
                                    .buttonStyle(TactileSelection()).accessibilityHint("絵文字の意味を見る")
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(member.display_name).font(.headline)
                                    Text(member.currentActivity?.label ?? "—").font(.subheadline)
                                        .foregroundStyle(member.currentActivity == nil ? Palette.secondary : Palette.interactive)
                                        .accessibilityLabel(member.currentActivity?.label ?? "活動なし")
                                }
                                Spacer()
                                if member.id == social.userID { Text("自分").font(.caption).foregroundStyle(Palette.secondary).padding(.trailing, Space.xs) }
                                else {
                                    Menu {
                                        Button("ブロック", role: .destructive) { blocking = member }
                                        Button("問題を報告") { reporting = member }
                                    } label: { Image(systemName: "ellipsis").font(.body.weight(.semibold)).foregroundStyle(Palette.secondary).frame(width: 44, height: 44).contentShape(.rect) }
                                        .accessibilityLabel("\(member.display_name)のメニュー").disabled(previewing)
                                }
                            }.padding(.leading, 14).padding(.trailing, 6).padding(.vertical, 10)
                            if member.id != members.last?.id { Divider().padding(.leading, 70) }
                        }
                    }.background(Palette.surface, in: .rect(cornerRadius: Radius.lg))
                }
                VStack(alignment: .leading, spacing: Space.sm) {
                    Text("みんなのログ").font(.title3.bold()).accessibilityAddTraits(.isHeader)
                    if loaded && cards.isEmpty { Text("共有されたログはありません").font(.subheadline).foregroundStyle(Palette.secondary) }
                    ForEach(cards) { card in SharedLogCard(card: card, previewing: previewing) }
                }
                if let invite {
                    Card {
                        Text("メンバーを招待").font(.title3.bold())
                        InviteQRCode(invite: invite).frame(maxWidth: .infinity)
                        Text("24時間有効・1人が参加すると無効になります").font(.footnote).foregroundStyle(Palette.secondary)
                        ShareLink(item: invite.url) { Label("招待リンクを送る", systemImage: "square.and.arrow.up") }.buttonStyle(SolidButton())
                    }
                }
                VStack(spacing: Space.xs) {
                    Button(working ? "招待を作っています…" : "QRでメンバーを招待") {
                        working = true
                        Task { do { invite = try await social.createGroupInvite(group.id) } catch { self.error = error.localizedDescription }; working = false }
                    }.buttonStyle(PrimaryButton()).disabled(working || previewing)
                    Button("グループを抜ける", role: .destructive) { leaving = true }.frame(maxWidth: .infinity, minHeight: 44).disabled(working || previewing)
                }
                if let error { Text(error).font(.footnote).foregroundStyle(Palette.secondary) }
            }.padding(.horizontal, Space.lg).padding(.bottom, Space.xl).readableContent()
        }.background(Palette.background).navigationTitle("グループ").navigationBarTitleDisplayMode(.inline)
            .task { if previewing { members = social.friends; loaded = true } else { while !Task.isCancelled { await reload(); try? await Task.sleep(for: .seconds(20)) } } }
            .refreshable { if !previewing { await reload() } }
            .confirmationDialog("グループを抜けますか？", isPresented: $leaving, titleVisibility: .visible) {
                Button("グループを抜ける", role: .destructive) { working = true; Task { if await social.leaveGroup(group.id) { dismiss() }; working = false } }
            } message: { Text("このグループでログや活動が見えなくなります。自分の記録は残ります。") }
            .confirmationDialog("\(blocking?.display_name ?? "")さんをブロックしますか？", isPresented: Binding(get: { blocking != nil }, set: { if !$0 { blocking = nil } }), titleVisibility: .visible, presenting: blocking) { member in
                Button("ブロック", role: .destructive) { Task { await social.block(member); await reload() } }
            } message: { _ in Text("お互いのログと活動が見えなくなります。") }
            .confirmationDialog("\(reporting?.display_name ?? "")さんについて報告しますか？", isPresented: Binding(get: { reporting != nil }, set: { if !$0 { reporting = nil } }), titleVisibility: .visible, presenting: reporting) { member in
                Button("問題を報告") { Task { await social.report(member) } }
            }
            .alert("いまの活動", isPresented: Binding(get: { selectedActivity != nil }, set: { if !$0 { selectedActivity = nil } })) { Button("OK") { selectedActivity = nil } } message: { Text("\(selectedActivity?.emoji ?? "") \(selectedActivity?.label ?? "")\nAIの推定は目安です。") }
    }
    private func reload() async {
        do { members = try await social.groupMembers(group.id); await social.refresh() } catch { self.error = error.localizedDescription }
        loaded = true
    }
}
