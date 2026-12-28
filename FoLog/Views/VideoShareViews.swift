import SwiftUI

// MARK: - Shared bits

extension VideoShareService {
    var hasVisibleShares: Bool { !incomingShares.isEmpty || !receivedClips.isEmpty || !outgoingShares.isEmpty }
}

enum VideoShareCopy {
    static func remaining(until date: Date, now: Date) -> String {
        let seconds = max(0, date.timeIntervalSince(now))
        let hours = Int(seconds / 3_600)
        if hours >= 1 { return String(localized: "\(hours)h left") }
        let minutes = max(1, Int((seconds / 60).rounded(.up)))
        return String(localized: "\(minutes)m left")
    }
    static func length(ms: Int) -> String { DurationCopy.seconds(max(1, Int((Double(ms) / 1_000).rounded()))) }
}

private struct VideoShareSubjectTag: View {
    let subject: Subject
    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: subject.symbol).font(.caption2.bold())
            Text(subject.label).lineLimit(1)
        }
        .font(.caption.bold()).foregroundStyle(Palette.onTint)
        .padding(.horizontal, 10).padding(.vertical, 5)
        .background(Palette.subject(subject), in: Capsule())
    }
}

// MARK: - Send

// One centred glass dialog: what you're sending, who gets it, one button.
struct SendVideoShareDialog: View {
    let videoURL: URL
    let thumbnailURL: URL?
    let subject: Subject
    let caption: String
    let recordedAt: Date
    let focusLabel: String

    @Environment(SocialService.self) private var social
    @Environment(VideoShareService.self) private var videoShare
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var selection
    @State private var selected: UUID?
    @State private var page = 0
    @State private var navigatingBack = false
    @State private var phase: Phase = .choosing
    @State private var error: String?
    @State private var shouldClose = false
    @State private var sentFeedback = 0
    private enum Phase { case choosing, sending, sent }
    private let perPage = 6
    private let columns = Array(repeating: GridItem(.flexible(), spacing: Space.xs), count: 3)

    private var pageCount: Int { max(1, Int((Double(social.friends.count) / Double(perPage)).rounded(.up))) }
    private var selectedFriend: FriendProfile? { social.friends.first { $0.id == selected } }

    var body: some View {
        SocialDialogFrame(title: String(localized: "Send to a Friend"), closingRequested: shouldClose) {
            VStack(spacing: Space.md) {
                summary
                if social.friends.isEmpty {
                    Text("Add a friend first").font(.subheadline.weight(.semibold)).foregroundStyle(Palette.secondary)
                        .frame(maxWidth: .infinity, minHeight: 88)
                } else {
                    friendPage
                    SocialPageControls(page: $page, count: pageCount) { next in
                        navigatingBack = next < page
                        withAnimation(reduceMotion ? nil : SocialDialogMotion.page) { page = next }
                    }
                }
                footer
            }
        }
        .sensoryFeedback(.selection, trigger: selected)
        .sensoryFeedback(.success, trigger: sentFeedback)
    }

    // A small print of the clip with its subject and time.
    private var summary: some View {
        HStack(spacing: Space.md) {
            ClipPrint(url: thumbnailURL, height: 96, showsPlay: false)
                .frame(width: 84, height: 104)
                .scaleEffect(phase == .sent && !reduceMotion ? 1.08 : 1)
                .rotationEffect(.degrees(phase == .sent && !reduceMotion ? -6 : 0))
            VStack(alignment: .leading, spacing: 6) {
                if subject != .unknown { VideoShareSubjectTag(subject: subject) }
                Text(focusLabel).font(.display(32)).tracking(-0.5).lineLimit(1).minimumScaleFactor(0.6)
                if !caption.isEmpty {
                    Text(caption).font(.subheadline.weight(.semibold)).foregroundStyle(Palette.supportingText).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }

    private var friendPage: some View {
        let start = page * perPage
        let slice = Array(social.friends.dropFirst(start).prefix(perPage))
        let rows = min(2, Int((Double(social.friends.count) / 3).rounded(.up)))
        return ZStack(alignment: .top) {
            LazyVGrid(columns: columns, spacing: Space.xs) {
                ForEach(0..<(rows * 3), id: \.self) { index in
                    if index < slice.count { friendCell(slice[index]) }
                    else { Color.clear.frame(height: 1) }
                }
            }
            .id(page)
            .transition(SocialDialogMotion.pageTransition(back: navigatingBack, reduceMotion: reduceMotion))
        }
        .clipped()
        .allowsHitTesting(phase == .choosing)
    }

    private func friendCell(_ friend: FriendProfile) -> some View {
        let isSelected = selected == friend.id
        return Button {
            error = nil
            withAnimation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.72)) {
                selected = isSelected ? nil : friend.id
            }
        } label: {
            VStack(spacing: 6) {
                ProfileAvatar(name: friend.display_name, style: friend.avatar, size: 56)
                    .environment(\.colorScheme, .light)
                    .overlay(alignment: .bottomTrailing) {
                        if isSelected {
                            Image(systemName: "checkmark").font(.caption.bold()).foregroundStyle(.white)
                                .frame(width: 24, height: 24).background(Palette.cobalt, in: Circle())
                                .overlay(Circle().strokeBorder(Palette.yellow, lineWidth: 2))
                                .offset(x: 4, y: 4)
                                .transition(reduceMotion ? .opacity : .scale(scale: 0.4).combined(with: .opacity))
                        }
                    }
                    .scaleEffect(isSelected && !reduceMotion ? 1.06 : 1)
                Text(friend.display_name).font(.subheadline.bold()).lineLimit(1).minimumScaleFactor(0.8)
                    .foregroundStyle(isSelected ? Palette.onYellow : Palette.ink)
            }
            .frame(maxWidth: .infinity).padding(.vertical, Space.sm)
            .background {
                if isSelected {
                    RoundedRectangle(cornerRadius: Radius.md, style: .continuous).fill(Palette.yellow)
                        .matchedGeometryEffect(id: "selected", in: selection)
                } else {
                    RoundedRectangle(cornerRadius: Radius.md, style: .continuous).fill(Palette.surface.opacity(0.7))
                }
            }
            .contentShape(.rect(cornerRadius: Radius.md))
        }
        .buttonStyle(TactileSelection())
        .accessibilityLabel(friend.display_name)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var footer: some View {
        VStack(spacing: Space.sm) {
            Label { Text("Only they can pick it up, within 24 hours") } icon: { Image(systemName: "clock") }
                .font(.footnote.weight(.semibold)).foregroundStyle(Palette.supportingText)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button { send() } label: {
                HStack(spacing: 8) {
                    switch phase {
                    case .choosing:
                        Image(systemName: "paperplane.fill")
                        Text(selectedFriend.map { String(localized: "Send to \($0.display_name)") } ?? String(localized: "Choose a friend"))
                            .lineLimit(1)
                    case .sending:
                        ProgressView().tint(.white)
                        Text("Sending…")
                    case .sent:
                        Image(systemName: "checkmark").symbolEffect(.bounce, value: sentFeedback)
                        Text("Sent")
                    }
                }
                .contentTransition(.opacity)
            }
            .buttonStyle(SolidButton(tint: phase == .sent ? Palette.yellow : Palette.cobalt, ink: phase == .sent ? Palette.onYellow : .white))
            .disabled(selected == nil && phase == .choosing)
            .allowsHitTesting(phase == .choosing)
            .accessibilityIdentifier("sendVideoShare")
            if let error {
                Text(error).font(.footnote).foregroundStyle(Palette.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading).fixedSize(horizontal: false, vertical: true)
                    .transition(.opacity)
            }
        }
        .animation(reduceMotion ? nil : SocialDialogMotion.selection, value: phase)
        .animation(reduceMotion ? nil : SocialDialogMotion.selection, value: error)
    }

    private func send() {
        guard let recipient = selected, phase == .choosing else { return }
        error = nil
        phase = .sending
        Task {
            do {
                _ = try await videoShare.sendVideo(fileURL: videoURL, to: recipient, subject: subject,
                                                   caption: caption, recordedAt: recordedAt)
                withAnimation(reduceMotion ? nil : .spring(response: 0.34, dampingFraction: 0.58)) { phase = .sent }
                sentFeedback += 1
                try? await Task.sleep(for: .milliseconds(reduceMotion ? 700 : 950))
                shouldClose = true
            } catch {
                phase = .choosing
                self.error = VideoShareError.userMessage(for: error)
            }
        }
    }
}

// MARK: - Friends rail

// New videos glow cobalt, opened ones sit like prints, sent ones wait quietly underneath.
struct FriendsVideoStrip: View {
    @Environment(VideoShareService.self) private var videoShare
    @Environment(SocialService.self) private var social
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pending: IncomingVideoShare?
    @State private var opening: UUID?
    @State private var playing: ReceivedVideoClip?
    @State private var showSent = false
    @State private var cancelling: OutgoingVideoShare?
    @State private var error: String?
    @State private var openedFeedback = 0

    private let cardHeight: CGFloat = 188

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            VStack(alignment: .leading, spacing: Space.sm) {
                HStack(alignment: .firstTextBaseline, spacing: Space.xs) {
                    Text("Videos").font(.title3.bold()).accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 0)
                }
                if !videoShare.incomingShares.isEmpty || !videoShare.receivedClips.isEmpty {
                    ScrollView(.horizontal) {
                        HStack(alignment: .top, spacing: Space.md) {
                            ForEach(videoShare.incomingShares) { share in
                                newCard(share, now: context.date)
                                    .transition(reduceMotion ? .opacity : .scale(scale: 0.85).combined(with: .opacity))
                            }
                            ForEach(Array(videoShare.receivedClips.enumerated()), id: \.element.id) { index, clip in
                                printCard(clip, tilt: index.isMultiple(of: 2) ? -2.5 : 2.5)
                                    .transition(reduceMotion ? .opacity : .scale(scale: 0.85).combined(with: .opacity))
                            }
                        }
                        .padding(.vertical, Space.xs).padding(.horizontal, 4)
                    }
                    .scrollIndicators(.hidden).scrollClipDisabled()
                }
                if !videoShare.outgoingShares.isEmpty {
                    DisclosureGroup(isExpanded: $showSent) {
                        ForEach(videoShare.outgoingShares) { share in
                            pendingRow(share, now: context.date)
                        }
                    } label: {
                        Label("Sent videos", systemImage: "paperplane").font(.subheadline.bold())
                            .foregroundStyle(Palette.supportingText).frame(minHeight: 44)
                    }.accessibilityIdentifier("sentVideos")
                }
                if let error {
                    Text(error).font(.footnote).foregroundStyle(Palette.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .animation(reduceMotion ? nil : .spring(response: 0.38, dampingFraction: 0.8), value: videoShare.incomingShares.map(\.id))
        .animation(reduceMotion ? nil : .spring(response: 0.38, dampingFraction: 0.8), value: videoShare.receivedClips.map(\.id))
        .animation(reduceMotion ? nil : SocialDialogMotion.selection, value: videoShare.outgoingShares.map(\.id))
        .sensoryFeedback(.success, trigger: openedFeedback)
        .confirmationDialog("Keep this video on your device until you delete it?",
                            isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }),
                            titleVisibility: .visible, presenting: pending) { share in
            Button("Watch Clip") { open(share) }
            Button("Report Video") { Task { await social.reportVideo(id: share.id, sender: share.sender_id) } }
            if let friend = social.friends.first(where: { $0.id == share.sender_id }) {
                Button("Block", role: .destructive) {
                    Task { await social.block(friend); try? await videoShare.refresh() }
                }
            }
        }
        .sheet(item: $playing) { clip in ReceivedClipPlayerSheet(clip: clip) }
        .confirmationDialog(
            cancelling.map { String(localized: "Cancel sending to \(name(for: $0))?") } ?? "",
            isPresented: Binding(get: { cancelling != nil }, set: { if !$0 { cancelling = nil } }),
            titleVisibility: .visible,
            presenting: cancelling
        ) { share in
            Button("Cancel Send", role: .destructive) { cancel(share) }
        } message: { _ in Text("They won't be able to open it.") }
    }

    // MARK: Cards

    private func newCard(_ share: IncomingVideoShare, now: Date) -> some View {
        let isOpening = opening == share.id
        return Button { pending = share } label: {
            ZStack {
                StageField(animated: false)
                playBadge(size: 60).opacity(isOpening ? 0 : 1)
                VStack(alignment: .leading, spacing: 2) {
                    Spacer(minLength: 0)
                    Text(share.sender_display_name).font(.headline).lineLimit(1)
                    Text(VideoShareCopy.remaining(until: share.expires_at, now: now))
                        .font(.caption.weight(.semibold)).foregroundStyle(.white.opacity(0.75)).monospacedDigit()
                }
                .frame(maxWidth: .infinity, alignment: .leading).padding(Space.sm)
                if isOpening {
                    VStack(spacing: Space.xs) {
                        ProgressView().tint(.white)
                        Text("Opening…").font(.caption.bold())
                    }
                    .padding(.horizontal, Space.md).padding(.vertical, Space.sm)
                    .glass(in: RoundedRectangle(cornerRadius: Radius.sm))
                    .transition(.opacity)
                }
            }
            .overlay(alignment: .topLeading) {
                ProfileAvatar(name: share.sender_display_name, style: share.sender_avatar, size: 36)
                    .environment(\.colorScheme, .light)
                    .padding(3).overlay(Circle().strokeBorder(Palette.yellow, lineWidth: 2.5))
                    .padding(Space.xs)
            }
            .overlay(alignment: .topTrailing) {
                Text("New").font(.caption2.weight(.heavy)).foregroundStyle(Palette.onYellow)
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background(Palette.yellow, in: Capsule()).padding(Space.sm)
            }
            .foregroundStyle(.white)
            .frame(width: 136, height: cardHeight)
            .clipShape(.rect(cornerRadius: Radius.lg))
            .environment(\.colorScheme, .dark)
            .shadow(color: Palette.cobalt.opacity(0.35), radius: 12, y: 6)
            .animation(reduceMotion ? nil : SocialDialogMotion.selection, value: isOpening)
        }
        .buttonStyle(TactileSelection())
        .disabled(opening != nil && !isOpening)
        .accessibilityLabel(String(localized: "New video from \(share.sender_display_name)"))
        .accessibilityValue(VideoShareCopy.remaining(until: share.expires_at, now: now))
        .accessibilityHint("Open and play")
        .accessibilityIdentifier("incomingVideoShare")
    }

    private func printCard(_ clip: ReceivedVideoClip, tilt: Double) -> some View {
        Button { playing = clip } label: {
            VStack(spacing: Space.xs) {
                Color.clear.frame(width: 120, height: 152)
                    .overlay { ClipThumbnail(url: videoShare.thumbnailURL(for: clip)) }
                    .clipShape(.rect(cornerRadius: Radius.sm))
                    .overlay { RoundedRectangle(cornerRadius: Radius.sm).strokeBorder(.white, lineWidth: 4) }
                    .overlay { playBadge(size: 40, animated: false) }
                    .overlay(alignment: .bottomLeading) {
                        ProfileAvatar(name: clip.senderDisplayName, style: clip.senderAvatar, size: 32)
                            .environment(\.colorScheme, .light)
                            .overlay(Circle().strokeBorder(.white, lineWidth: 2)).padding(Space.xs)
                    }
                    .rotationEffect(.degrees(reduceMotion ? 0 : tilt))
                    .shadow(color: .black.opacity(0.22), radius: 10, y: 5)
                Text(clip.senderDisplayName).font(.subheadline.bold()).lineLimit(1)
                    .frame(width: 120)
            }
            .frame(height: cardHeight, alignment: .top)
        }
        .buttonStyle(TactileSelection())
        .accessibilityLabel(String(localized: "Video from \(clip.senderDisplayName)"))
        .accessibilityHint("Play")
    }

    private func playBadge(size: CGFloat, animated: Bool = true) -> some View {
        Image(systemName: "play.fill").font(.system(size: size * 0.38, weight: .bold)).foregroundStyle(Palette.onYellow)
            .frame(width: size, height: size).background(Palette.yellow, in: Circle())
            .phaseAnimator(animated && !reduceMotion ? [1.0, 1.08] : [1.0]) { view, scale in
                view.scaleEffect(scale)
            } animation: { _ in .easeInOut(duration: 0.9) }
            .accessibilityHidden(true)
    }

    private func pendingRow(_ share: OutgoingVideoShare, now: Date) -> some View {
        let friend = social.friends.first { $0.id == share.recipient_id }
        let displayName = share.recipient_display_name.isEmpty ? friend?.display_name ?? "" : share.recipient_display_name
        return HStack(spacing: Space.sm) {
            ZStack(alignment: .bottomTrailing) {
                ProfileAvatar(name: displayName.isEmpty ? "?" : displayName, style: friend?.avatar ?? share.recipient_avatar, size: 36)
                    .environment(\.colorScheme, .light)
                Image(systemName: "paperplane.fill").font(.system(size: 9, weight: .bold)).foregroundStyle(Palette.onYellow)
                    .frame(width: 18, height: 18).background(Palette.yellow, in: Circle())
                    .overlay(Circle().strokeBorder(Palette.surface, lineWidth: 2))
                    .offset(x: 4, y: 4)
            }
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(displayName.isEmpty ? String(localized: "Sent") : displayName)
                    .font(.subheadline.weight(.semibold)).lineLimit(1)
                Text(VideoShareCopy.remaining(until: share.expires_at, now: now))
                    .font(.caption).foregroundStyle(Palette.secondary).monospacedDigit()
            }
            Spacer(minLength: Space.xs)
            Menu {
                Button("Cancel Send", systemImage: "xmark.circle", role: .destructive) { cancelling = share }
            } label: {
                Image(systemName: "ellipsis").font(.body.weight(.semibold)).foregroundStyle(Palette.secondary)
                    .frame(width: 44, height: 44).contentShape(.rect)
            }
            .accessibilityLabel("Sent video menu")
        }
        .padding(.leading, Space.sm).padding(.trailing, 4).padding(.vertical, 4)
        .background(Palette.surface, in: Capsule())
        .accessibilityElement(children: .combine)
    }

    // MARK: Actions

    private func name(for share: OutgoingVideoShare) -> String {
        if !share.recipient_display_name.isEmpty { return share.recipient_display_name }
        return social.friends.first { $0.id == share.recipient_id }?.display_name ?? String(localized: "your friend")
    }

    private func open(_ share: IncomingVideoShare) {
        guard opening == nil else { return }
        error = nil
        opening = share.id
        Task {
            do {
                let clip = try await videoShare.receive(share)
                opening = nil
                openedFeedback += 1
                playing = clip
            } catch {
                opening = nil
                self.error = VideoShareError.userMessage(for: error)
            }
        }
    }

    private func cancel(_ share: OutgoingVideoShare) {
        error = nil
        Task {
            do { try await videoShare.cancelOutgoingShare(share.id) }
            catch { self.error = VideoShareError.userMessage(for: error) }
        }
    }
}

// MARK: - Player

// A friend's video, in the same player as your own.
struct ReceivedClipPlayerSheet: View {
    let clip: ReceivedVideoClip
    @Environment(VideoShareService.self) private var videoShare
    @Environment(\.dismiss) private var dismiss
    @Environment(SocialService.self) private var social
    @State private var confirmReport = false
    @State private var confirmDelete = false
    @State private var error: String?
    @State private var containerSize = CGSize.zero

    var body: some View {
        let subject = Subject(rawValue: clip.subject) ?? .unknown
        VStack(alignment: .leading, spacing: Space.md) {
            HStack(spacing: Space.sm) {
                ProfileAvatar(name: clip.senderDisplayName, style: clip.senderAvatar, size: 48)
                    .environment(\.colorScheme, .light)
                VStack(alignment: .leading, spacing: 4) {
                    Text(clip.senderDisplayName).font(.headline).lineLimit(1)
                    HStack(spacing: 6) {
                        if subject != .unknown { VideoShareSubjectTag(subject: subject) }
                        Text(VideoShareCopy.length(ms: clip.durationMs))
                            .font(.caption.weight(.semibold)).foregroundStyle(Palette.secondary).monospacedDigit()
                    }
                }
                .accessibilityElement(children: .combine)
                Spacer(minLength: Space.xs)
                Menu {
                    Button("Report Video", systemImage: "flag") { confirmReport = true }
                    if let friend = social.friends.first(where: { $0.id == clip.senderID }) {
                        Button("Block", systemImage: "hand.raised", role: .destructive) {
                            Task { await social.block(friend); dismiss(); try? await videoShare.refresh() }
                        }
                    }
                    Button("Delete Video", systemImage: "trash", role: .destructive) { confirmDelete = true }
                } label: {
                    Image(systemName: "ellipsis").font(.body.weight(.semibold)).foregroundStyle(Palette.ink)
                        .frame(width: 44, height: 44).glass(interactive: true, in: Circle())
                }
                .accessibilityLabel("Video menu")
                SheetCloseButton(floating: true)
            }
            if let url = videoShare.videoURL(for: clip) {
                ClipPlayerSurface(source: .file(url), title: clip.caption,
                                  maxHeight: playerHeight, onLike: { false }) { EmptyView() }
            } else {
                ContentUnavailableView("Couldn't open the video", systemImage: "play.slash")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            if let error { Text(error).font(.footnote).foregroundStyle(Palette.secondary) }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Space.lg).padding(.top, Space.lg)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .readableContent()
        .onGeometryChange(for: CGSize.self) { $0.size } action: { containerSize = $0 }
        .background(Palette.background)
        .confirmationDialog("Report this video? We get the IDs for you, the sender and the video, but no footage.",
                            isPresented: $confirmReport, titleVisibility: .visible) {
            Button("Report Video") { Task { dismiss(); await social.reportVideo(id: clip.id, sender: clip.senderID) } }
        }
        .confirmationDialog("Delete this video?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete Video", role: .destructive) { delete() }
        } message: { Text("You can't undo this.") }
        .fologSheet()
    }

    // Hug the video so it sits right under the header instead of floating mid-sheet.
    private var playerHeight: CGFloat {
        guard containerSize.width > 0 else { return 560 }
        let width = min(640, containerSize.width) - Space.lg * 2
        return max(320, min(width / 0.7, containerSize.height - 140))
    }

    private func delete() {
        do {
            try videoShare.deleteReceivedClip(clip.id)
            dismiss()
        } catch {
            self.error = VideoShareError.userMessage(for: error)
        }
    }
}
