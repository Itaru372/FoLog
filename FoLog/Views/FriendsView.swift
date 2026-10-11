import SwiftUI
import AuthenticationServices

struct FriendsView: View {
    @Environment(SocialService.self) private var social
    @Environment(FocusCoordinator.self) private var focus
    @State private var showInvite = false
    private var previewing: Bool {
        #if DEBUG
        ProcessInfo.processInfo.arguments.contains("--design-preview")
        #else
        false
        #endif
    }
    var body: some View {
        @Bindable var social = social
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                if social.userID != nil || previewing {
                    Card {
                        Toggle("集中中を知らせる", isOn: $social.sharePresence).font(.headline).tint(Palette.interactive).disabled(previewing)
                        Text("オンにすると、友だちに集中中と表示します。休憩や終了、接続切れで表示が消えます。").font(.subheadline).foregroundStyle(Palette.secondary).lineSpacing(3)
                    }
                    HStack {
                        Text("友だち").font(.title2.bold()); Spacer()
                        Button { showInvite = true } label: { Image(systemName: "plus").font(.title2).frame(width: 48, height: 48).controlSurface() }.accessibilityLabel("友だちを追加").disabled(previewing)
                    }
                    if social.friends.isEmpty { EmptyCard(title: "友だちを追加しよう", message: "招待コードを交換すると、ログやリアクションを送り合えます。") }
                    LazyVStack(spacing: 12) {
                        ForEach(social.friends) { friend in
                            HStack(spacing: 16) {
                                ProfileAvatar(name: friend.display_name, style: friend.avatar, focusing: friend.focusing == true)
                                VStack(alignment: .leading, spacing: 5) {
                                    Text(friend.display_name).font(.headline)
                                    Text(friend.focusing == true ? "集中中" : "友だち").font(.subheadline).foregroundStyle(Palette.secondary)
                                }
                                Spacer()
                                Menu {
                                    Button("ブロック", role: .destructive) { Task { await social.block(friend) } }
                                    Button("問題を報告") { Task { await social.report(friend) } }
                                } label: { Image(systemName: "ellipsis").frame(width: 44, height: 44).controlSurface() }.accessibilityLabel("\(friend.display_name)のメニュー").disabled(previewing)
                            }.padding(20).background(Palette.surface, in: RoundedRectangle(cornerRadius: 28))
                        }
                    }
                    Text("みんなのログ").font(.title2.bold())
                    if social.cards.isEmpty { Text("共有されたログがここに並びます。").font(.subheadline).foregroundStyle(Palette.secondary) }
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
                                Text("\(card.duration_seconds / 60)分、集中したよ").font(.title2.bold()).padding(.top, 12)
                                if let subject = Subject(rawValue: card.subject), subject != .unknown { Text(subject.label).font(.subheadline).foregroundStyle(Palette.secondary) }
                                GlassControls {
                                    ViewThatFits(in: .horizontal) {
                                        HStack { reactions(card); Spacer(); Text("\(card.reactions)").font(.caption).foregroundStyle(Palette.secondary) }
                                        VStack(alignment: .leading) { HStack { reactions(card) }; Text("\(card.reactions)件のリアクション").font(.caption) }
                                    }
                                }.padding(.top, 12)
                            }
                        }
                    }
                } else if !social.available {
                    EmptyCard(title: "友だちのログも、ここに。", message: "この開発版では友だち機能を利用できません。自分のログはそのまま使えます。")
                } else {
                    VStack(alignment: .leading, spacing: 24) {
                        FocusEmblem().frame(width: 72, height: 72)
                        Text("今日やったことを、\n友だちにも。").font(.largeTitle.bold()).tracking(-1)
                        Text("招待した友だちと、集中した時間を共有。\n画像や自己評価は、自分だけのものです。").foregroundStyle(Palette.secondary).lineSpacing(4)
                        SignInWithAppleButton(.signIn, onRequest: social.prepareApple, onCompletion: { result in Task { await social.finishApple(result) } }).signInWithAppleButtonStyle(.black).frame(height: 56).clipShape(Capsule()).disabled(social.busy)
                    }.padding(.vertical, 24)
                }
            }.padding(24)
        }.background(Palette.background).navigationTitle("友だち").refreshable { if !previewing { await social.refresh() } }
        .task { guard social.userID != nil, !previewing else { return }; while !Task.isCancelled { await social.refresh(); try? await Task.sleep(for: .seconds(20)) } }
        .onChange(of: social.sharePresence) { _, _ in Task { await social.presence(focusing: focus.active != nil && !focus.isPaused && !focus.isResting) } }
        .sheet(isPresented: $showInvite) { FriendInviteView().fologSheet() }
        .alert("お知らせ", isPresented: Binding(get: { social.errorMessage != nil && !showInvite }, set: { if !$0 { social.errorMessage = nil } })) { Button("OK") { social.errorMessage = nil } } message: { Text(social.errorMessage ?? "") }
    }
    private func reactions(_ card: FriendCard) -> some View {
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
    @State private var working = false
    private var trimmedCode: String { code.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() }
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    Text("友だちを追加").font(.largeTitle.bold())
                    Text("コードを送るか、友だちのコードを入力してね。").foregroundStyle(Palette.secondary)
                    Card {
                        Text("自分の招待コード").font(.headline)
                        if let invite = social.inviteCode {
                            Text(invite).font(.system(.largeTitle, design: .rounded, weight: .bold)).monospaced().textSelection(.enabled).padding(.vertical, 12)
                            Text("24時間有効・1回だけ使えます").font(.footnote).foregroundStyle(Palette.secondary)
                            ShareLink(item: "FoLogの招待コード: \(invite)（24時間・1回限り）") { Label("招待を共有", systemImage: "square.and.arrow.up") }.buttonStyle(PrimaryButton()).disabled(working)
                        } else if working {
                            ProgressView("コードを作っています…").padding(.vertical, 16)
                        }
                        Button("新しいコードを作る") { makeInvite() }.font(.subheadline).padding(.vertical, 8).disabled(working)
                    }
                    VStack(alignment: .leading, spacing: 16) {
                        Text("友だちのコード").font(.headline)
                        TextField("招待コード", text: $code).textInputAutocapitalization(.characters).autocorrectionDisabled().submitLabel(.done)
                            .padding(22).background(Palette.surface, in: RoundedRectangle(cornerRadius: 24))
                        Button(working ? "確認しています…" : "友だちを追加") {
                            working = true; social.errorMessage = nil
                            Task { await social.redeem(trimmedCode); working = false; if social.errorMessage == nil { dismiss() } }
                        }.buttonStyle(PrimaryButton()).disabled(trimmedCode.isEmpty || working)
                    }
                }.padding(24)
            }.scrollDismissesKeyboard(.interactively).toolbar { ToolbarItem(placement: .topBarTrailing) { SheetCloseButton() } }
        }.task { if social.inviteCode == nil { makeInvite() } }
        .alert("コードを確認してください", isPresented: Binding(get: { social.errorMessage != nil }, set: { if !$0 { social.errorMessage = nil } })) { Button("OK") { social.errorMessage = nil } } message: { Text(social.errorMessage ?? "") }
    }
    private func makeInvite() {
        working = true; social.errorMessage = nil
        Task { await social.createInvite(); working = false }
    }
}
