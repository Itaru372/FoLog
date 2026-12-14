import SwiftUI
import SwiftData

struct ReflectionView: View {
    @Environment(FocusCoordinator.self) private var focus
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    let session: FocusSession
    @State private var rating: Int?
    @State private var saveError: String?
    @State private var step = 0
    private var hasClip: Bool { session.videoURL != nil || session.clipState == "creating" }

    var body: some View {
        NavigationStack {
            Group {
                if step == 2 {
                    ClipDetailView(sessions: [session])
                } else {
                    VStack(alignment: .leading, spacing: Space.lg) {
                        StepBars(count: hasClip ? 3 : 2, index: step)
                        StepContent {
                            VStack(alignment: .leading, spacing: Space.lg) {
                                if step == 0 { ratingStep } else { scoreStep }
                            }
                        }
                    }.padding(.horizontal, Space.xl).padding(.top, Space.xs).readableContent()
                        .animation(reduceMotion ? nil : .snappy(duration: 0.24), value: step)
                }
            }
            .safeAreaBar(edge: .bottom, spacing: 0) {
                VStack(spacing: 4) {
                    if step == 0 {
                        Button("スコアを見る") { advance(to: 1) }.buttonStyle(PrimaryButton())
                            .disabled(rating == nil).accessibilityIdentifier("showFocusScore")
                        Button("スキップ") { advance(to: 1) }.tapTarget().accessibilityIdentifier("skipRating")
                    } else if step == 1 {
                        if hasClip {
                            Button { advance(to: 2) } label: { Label("動画を見る", systemImage: "play.fill") }
                                .buttonStyle(PrimaryButton()).accessibilityIdentifier("editReflectionClip")
                        } else {
                            Button("完了") { finishReflection(rating) }.buttonStyle(PrimaryButton())
                        }
                    }
                }.padding(.horizontal, step < 2 ? Space.xl : 0).padding(.vertical, step < 2 ? 10 : 0).readableContent()
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if step == 1 {
                        Button("実感", systemImage: "chevron.left") { step = 0 }.accessibilityIdentifier("backToRating")
                    } else if step == 2 {
                        Button("スコア", systemImage: "chevron.left") { step = 1 }.accessibilityIdentifier("backToScore")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    // One "完了" at a time: the bottom button owns it when the score is the last step.
                    if step != 1 || hasClip { Button("完了") { finishReflection(step == 2 ? session.selfRating : rating) } }
                }
            }
        }.fologSheet().onAppear { rating = session.selfRating }
            .alert("保存について", isPresented: Binding(get: { saveError != nil }, set: { if !$0 { saveError = nil } })) { Button("OK") {} } message: { Text(saveError ?? "") }
    }

    // What was just recorded, then one question answered with one drag.
    @ViewBuilder private var ratingStep: some View {
        StageCard(padding: Space.lg) {
            HStack(alignment: .bottom, spacing: Space.md) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(session.title).font(.headline).foregroundStyle(.white.opacity(0.75))
                    Text(session.durationLabel).font(.display(64)).tracking(-2).monospacedDigit()
                        .lineLimit(1).minimumScaleFactor(0.5)
                }
                Spacer(minLength: 0)
                if session.thumbnailURL != nil, !typeSize.isAccessibilitySize {
                    ClipPrint(url: session.thumbnailURL, height: 112, showsPlay: false).padding(.trailing, 6).padding(.bottom, 2)
                }
            }
            FocusMeter(progress: session.activeSeconds / (Double(max(1, session.targetMinutes)) * 60))
        }.accessibilityElement(children: .combine)
        VStack(spacing: Space.md) {
            Text("どうだった？").font(.title.bold()).accessibilityAddTraits(.isHeader)
            // At the largest sizes the track must stay on screen, so the big face gives way to a word.
            if !typeSize.isAccessibilitySize { RatingFace(rating: rating) }
            RatingPicker(rating: $rating)
            if typeSize.isAccessibilitySize, let label = RatingScale.label(rating) {
                Text(label).font(.headline).accessibilityHidden(true)
            }
        }.frame(maxWidth: .infinity)
    }

    @ViewBuilder private var scoreStep: some View {
        let summary = session.focusSummary
        FocusReportView(session: session, rating: rating, showDetails: false, compact: true, reveal: true)
        NavigationLink { SessionDetailView(session: session, showsClip: false) } label: {
            VStack(alignment: .leading, spacing: Space.sm) {
                HStack {
                    Text("集中のながれ").font(.headline).foregroundStyle(Palette.ink)
                    Spacer()
                    HStack(spacing: 4) {
                        Text("くわしく").font(.subheadline.weight(.semibold))
                        Image(systemName: "chevron.right").font(.caption.bold()).accessibilityHidden(true)
                    }.foregroundStyle(Palette.secondary)
                }
                VStack(spacing: 6) {
                    FocusTimeline(session: session, precomputedSummary: summary).frame(height: 22)
                    HStack {
                        Text("0:00"); Spacer(); Text(timeLabel(session.activeSeconds))
                    }.font(.caption2).monospacedDigit().foregroundStyle(Palette.secondary)
                }
                FocusLegend(summary: summary)
            }.padding(Space.md).background(Palette.surface, in: .rect(cornerRadius: Radius.lg))
        }.buttonStyle(TactileSelection()).accessibilityIdentifier("reflectionDetails")
    }

    private func advance(to next: Int) {
        session.selfRating = rating
        do { try context.save(); step = next }
        catch { saveError = "保存できませんでした。もう一度試してください。" }
    }
    private func finishReflection(_ value: Int?) {
        session.selfRating = value
        do { try context.save(); focus.completed = nil; dismiss() }
        catch { saveError = "記録を保存できませんでした。空き容量を確認してください。" }
    }
}

enum RatingScale {
    static let symbols = ["cloud.rain.fill", "cloud.fill", "cloud.sun.fill", "sun.max.fill", "sparkles"]
    static let labels = ["ぜんぜん", "いまいち", "ふつう", "いい感じ", "最高"]
    static func symbol(_ rating: Int?) -> String { rating.flatMap { (1...5).contains($0) ? symbols[$0 - 1] : nil } ?? "questionmark" }
    static func label(_ rating: Int?) -> String? { rating.flatMap { (1...5).contains($0) ? labels[$0 - 1] : nil } }
}

// The chosen weather, large enough to feel like an answer.
struct RatingFace: View {
    let rating: Int?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        VStack(spacing: Space.xs) {
            Image(systemName: RatingScale.symbol(rating)).font(.system(size: 56, weight: .bold))
                .foregroundStyle(rating == nil ? Palette.secondary.opacity(0.5) : Palette.onYellow)
                .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
                .frame(width: 112, height: 112)
                .background(rating == nil ? Palette.surface : Palette.yellow, in: Circle())
                .scaleEffect(rating == nil || reduceMotion ? 1 : 1 + CGFloat(rating ?? 0) * 0.02)
            Text(RatingScale.label(rating) ?? "なぞって選ぶ").font(.headline)
                .foregroundStyle(rating == nil ? Palette.secondary : Palette.ink)
                .contentTransition(.opacity)
        }
        .animation(reduceMotion ? nil : .spring(response: 0.32, dampingFraction: 0.6), value: rating)
        .accessibilityHidden(true)
    }
}

// Five stops on one track; tap a stop or drag the yellow lens across.
struct RatingPicker: View {
    @Binding var rating: Int?
    var track = Palette.surface
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width / 5
            ZStack(alignment: .leading) {
                if let rating {
                    Capsule().fill(Palette.yellow).frame(width: max(0, width - 8), height: 52)
                        .offset(x: CGFloat(rating - 1) * width + 4)
                        .transition(.scale(scale: 0.6).combined(with: .opacity))
                        .accessibilityHidden(true)
                }
                HStack(spacing: 0) {
                    ForEach(1...5, id: \.self) { value in
                        let selected = rating == value
                        Button { rating = value } label: {
                            Image(systemName: RatingScale.symbols[value - 1]).font(.system(size: 22, weight: .semibold))
                                .foregroundStyle(selected ? Palette.onYellow : Palette.secondary)
                                .frame(width: width, height: 60).contentShape(.rect)
                        }.buttonStyle(.plain)
                            .accessibilityLabel("集中の実感 \(value)、5段階中").accessibilityValue(RatingScale.labels[value - 1])
                            .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }
            }
            .background(track, in: Capsule())
            .contentShape(.capsule)
            .simultaneousGesture(DragGesture(minimumDistance: 8).onChanged { gesture in
                guard abs(gesture.translation.width) > abs(gesture.translation.height) else { return }
                let value = min(5, max(1, Int(gesture.location.x / max(1, width)) + 1))
                if rating != value { rating = value }
            })
        }
        .frame(height: 60)
        .animation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.8), value: rating)
        .sensoryFeedback(.selection, trigger: rating)
    }
}

enum RecordRoute: Hashable { case day(Date), session(UUID) }

// Everything the log screen shows, worked out once for each update instead of once for each row and day.
struct RecordsSummary {
    struct ClipDay: Identifiable {
        let date: Date
        let seconds: Double
        let cover: URL?
        var id: Date { date }
    }
    let finished: [FocusSession]
    let week: [(date: Date, minutes: Double)]
    let clipDays: [ClipDay]

    // `sessions` arrive newest first, so a day's cover is its latest video.
    init(sessions: [FocusSession], now: Date = .now, calendar: Calendar = .current, existingFiles: Set<String> = ClipFiles.existingFileNames()) {
        finished = sessions.filter { $0.endedAt != nil }
        var seconds: [Date: Double] = [:]
        var covers: [Date: URL?] = [:]
        for session in finished {
            let day = calendar.startOfDay(for: session.startedAt)
            seconds[day, default: 0] += session.activeSeconds
            if covers[day] == nil, let video = session.videoFile, existingFiles.contains(video) {
                let thumb = session.thumbnailFile.flatMap { existingFiles.contains($0) ? ClipFiles.url($0) : nil }
                covers[day] = .some(thumb)
            }
        }
        let today = calendar.startOfDay(for: now)
        week = (0..<7).compactMap { calendar.date(byAdding: .day, value: $0 - 6, to: today) }
            .map { ($0, (seconds[$0] ?? 0) / 60) }
        clipDays = covers.keys.sorted(by: >).map { ClipDay(date: $0, seconds: seconds[$0] ?? 0, cover: covers[$0] ?? nil) }
    }
}

struct RecordsView: View {
    @Environment(\.modelContext) private var context
    @Environment(SocialService.self) private var social
    @Query(sort: \FocusSession.startedAt, order: .reverse) private var sessions: [FocusSession]
    @AppStorage("weeklyGoal") private var weeklyGoal = 300
    @State private var deleting: FocusSession?
    @State private var removing = false
    @State private var deleteError: String?
    @Namespace private var zoom

    var body: some View {
        let summary = RecordsSummary(sessions: sessions)
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 28) {
                    weeklySummary(summary.week)
                    if !summary.clipDays.isEmpty { clipStrip(summary.clipDays) }
                    VStack(alignment: .leading, spacing: Space.sm) {
                        Text("これまでのログ").font(.title3.bold()).accessibilityAddTraits(.isHeader)
                        if summary.finished.isEmpty {
                            EmptyCard(title: "まだログはありません", symbol: "film.stack")
                        } else {
                            ForEach(summary.finished) { session in
                                NavigationLink(value: RecordRoute.session(session.id)) {
                                    SessionRow(session: session)
                                        .padding(.horizontal, 14).padding(.vertical, Space.xs)
                                        .background(Palette.surface, in: .rect(cornerRadius: Radius.lg))
                                }.buttonStyle(TactileSelection())
                                    .matchedTransitionSource(id: RecordRoute.session(session.id), in: zoom)
                                    .contextMenu {
                                        Button("ログを削除", systemImage: "trash", role: .destructive) { deleting = session }
                                    }
                                    .disabled(removing)
                                    // Asked from the row itself, so the question points at the log it is about.
                                    .confirmationDialog("このログを削除？", isPresented: Binding(get: { deleting?.id == session.id }, set: { if !$0 { deleting = nil } }),
                                                        titleVisibility: .visible) {
                                        Button("ログを削除", role: .destructive) { delete(session) }
                                    } message: { Text("動画と記録が消えます。元に戻せません。") }
                            }
                        }
                    }
                }.padding(.horizontal, Space.lg).padding(.top, Space.xs).padding(.bottom, Space.xl).readableContent()
            }
            .background(Palette.background)
            .navigationTitle("ログ")
            .navigationDestination(for: RecordRoute.self) { route in destination(route, in: summary.finished) }
            .alert("削除できませんでした", isPresented: Binding(get: { deleteError != nil }, set: { if !$0 { deleteError = nil } })) { Button("OK") {} } message: { Text(deleteError ?? "") }
            .socialAlert(when: deleteError == nil)
        }
    }

    // Nothing of a deleted log stays with friends: the share is withdrawn first, and the log is kept if that fails.
    private func delete(_ session: FocusSession) {
        guard !removing else { return }
        removing = true; social.errorMessage = nil
        Task {
            defer { removing = false }
            guard await social.withdrawShare(of: session, context: context) else {
                if social.errorMessage == nil { deleteError = "共有を取り消せませんでした。少し待ってもう一度試してください。" }
                return
            }
            do { try FocusSession.delete(session, in: context) }
            catch { deleteError = "空き容量を確認してもう一度試してください。" }
        }
    }

    @ViewBuilder private func destination(_ route: RecordRoute, in finished: [FocusSession]) -> some View {
        switch route {
        case .day(let date):
            DayClipView(day: date).navigationTransition(.zoom(sourceID: route, in: zoom))
        case .session(let id):
            if let session = finished.first(where: { $0.id == id }) {
                if session.videoURL != nil || session.clipState != nil {
                    ClipDetailView(sessions: [session]).navigationTransition(.zoom(sourceID: route, in: zoom))
                } else {
                    SessionDetailView(session: session)
                }
            } else {
                ContentUnavailableView("ログが見つかりません", systemImage: "film.stack")
            }
        }
    }

    private func weeklySummary(_ week: [(date: Date, minutes: Double)]) -> some View {
        let values = week.map(\.minutes)
        let total = values.reduce(0, +)
        let maximum = max(1, values.max() ?? 0)
        return StageCard {
            let goal = Text("目標 \(weeklyGoal)分").font(.footnote.bold()).foregroundStyle(.white.opacity(0.7))
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline) {
                    Text("この7日間").font(.headline).fixedSize()
                    Spacer(minLength: Space.xs)
                    goal.fixedSize()
                }
                VStack(alignment: .leading, spacing: 4) { Text("この7日間").font(.headline); goal }
            }
            Text("\(Int(total))分").font(.display(64)).tracking(-2).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.5)
            FocusMeter(progress: total / Double(max(1, weeklyGoal)))
            HStack(alignment: .bottom, spacing: 8) {
                ForEach(week, id: \.date) { date, value in
                    VStack(spacing: 6) {
                        Capsule().fill(value == 0 ? Color.white.opacity(0.26) : Palette.yellow)
                            .frame(height: value == 0 ? 6 : max(10, value / maximum * 64))
                        Text(date, format: .dateTime.weekday(.narrow))
                            .font(.caption.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.65)
                            .foregroundStyle(.white.opacity(Calendar.current.isDateInToday(date) ? 1 : 0.6))
                    }.frame(maxWidth: .infinity)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(Text(date, format: .dateTime.month().day()))
                        .accessibilityValue("\(Int(value))分")
                }
            }.frame(minHeight: 88, alignment: .bottom).padding(.top, Space.xs)
        }
    }

    // Days line up like frames on a strip of film.
    private func clipStrip(_ days: [RecordsSummary.ClipDay]) -> some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            Text("動画").font(.title3.bold()).accessibilityAddTraits(.isHeader)
            ScrollView(.horizontal) {
                LazyHStack(spacing: Space.sm) {
                    ForEach(days) { day in
                        let date = day.date
                        NavigationLink(value: RecordRoute.day(date)) {
                            Color.clear.frame(width: 156, height: 208)
                                .overlay { ClipThumbnail(url: day.cover) }
                                .overlay(alignment: .bottomLeading) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(date, format: .dateTime.month().day()).font(.caption.bold())
                                        Text(clipDuration(day.seconds))
                                            .font(.system(.title3, design: .rounded, weight: .black))
                                    }
                                    // The tile has a fixed width; its caption stops growing before it truncates.
                                    .lineLimit(1).minimumScaleFactor(0.6).dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                                    .foregroundStyle(.white).padding(14)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(LinearGradient(colors: [.clear, .black.opacity(0.7)], startPoint: .top, endPoint: .bottom))
                                }
                                .clipShape(.rect(cornerRadius: Radius.lg))
                                .matchedTransitionSource(id: RecordRoute.day(date), in: zoom)
                        }.buttonStyle(TactileSelection())
                    }
                }.scrollTargetLayout()
            }
            .scrollTargetBehavior(.viewAligned).scrollIndicators(.hidden).scrollClipDisabled()
        }
    }
}

struct SessionDetailView: View {
    @Environment(\.modelContext) private var context
    @Environment(SocialService.self) private var social
    @Bindable var session: FocusSession
    var showsClip: Bool
    @State private var selected: DeskObservation?
    @State private var errorMessage: String?
    @Namespace private var zoom

    init(session: FocusSession, showsClip: Bool = true) {
        self.session = session
        self.showsClip = showsClip
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: Space.lg) {
                if showsClip, session.videoURL != nil {
                    NavigationLink {
                        ClipDetailView(sessions: [session]).navigationTransition(.zoom(sourceID: session.id, in: zoom))
                    } label: {
                        Color.clear.frame(height: 220)
                            .overlay { ClipThumbnail(url: session.thumbnailURL) }
                            .overlay {
                                Image(systemName: "play.fill").font(.title2.bold()).foregroundStyle(Palette.onYellow)
                                    .frame(width: 64, height: 64).background(Palette.yellow, in: Circle())
                            }
                            .clipShape(.rect(cornerRadius: Radius.xl))
                            .matchedTransitionSource(id: session.id, in: zoom)
                    }.buttonStyle(TactileSelection()).accessibilityLabel("動画を再生")
                }
                FocusReportView(session: session, rating: session.selfRating)
                Card {
                    HStack {
                        Text("自分の実感").font(.headline)
                        Spacer()
                        Text(RatingScale.label(session.selfRating) ?? "まだ").font(.subheadline.weight(.semibold))
                            .foregroundStyle(session.selfRating == nil ? Palette.secondary : Palette.interactive)
                    }
                    RatingPicker(rating: $session.selfRating, track: Palette.background).padding(.top, Space.xs)
                }
                if let account = social.userID, social.available {
                    let identity = ShareIdentity(sessionID: session.id, account: account)
                    SessionSharingCard(session: session, identity: identity).id(identity)
                }
                Text("AIの判定").font(.title3.bold()).accessibilityAddTraits(.isHeader)
                if session.observations.isEmpty { Text("判定はありません").font(.subheadline).foregroundStyle(Palette.secondary) }
                ForEach(session.observations.sorted { $0.offset < $1.offset }) { observation in
                    Button { selected = observation } label: {
                        HStack(spacing: Space.sm) {
                            Image(systemName: observation.focusState.symbol).font(.title3).foregroundStyle(observation.focusState.color).frame(width: 36, height: 44)
                            VStack(alignment: .leading, spacing: 5) {
                                Text("\(timeLabel(observation.offset))–\(timeLabel(observation.coveredUntil))").font(.caption).monospacedDigit().foregroundStyle(Palette.secondary)
                                Text(observation.focusState.label + " · " + (Subject(rawValue: observation.subject) ?? .unknown).inferredLabel).font(.subheadline.bold())
                                Text(observation.focusReason.label).font(.caption).foregroundStyle(Palette.secondary)
                            }
                            Spacer(minLength: 0)
                            Image(systemName: "pencil").font(.caption).foregroundStyle(Palette.secondary).accessibilityHidden(true)
                        }.padding(Space.md).frame(maxWidth: .infinity, alignment: .leading)
                            .background(Palette.surface, in: .rect(cornerRadius: Radius.lg))
                    }.buttonStyle(.plain).accessibilityHint("判定を直す")
                }
            }.padding(Space.lg).readableContent()
        }.background(Palette.background).navigationTitle(session.title).navigationBarTitleDisplayMode(.inline)
        .onChange(of: session.selfRating) { _, _ in do { try context.save() } catch { errorMessage = "保存できませんでした。" } }
        .sheet(item: $selected) { observation in CorrectionView(observation: observation) }
        .alert("保存について", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) { Button("OK") {} } message: { Text(errorMessage ?? "") }
        .socialAlert(when: errorMessage == nil)
    }
}

private struct SessionSharingCard: View {
    @Environment(\.modelContext) private var context
    @Environment(SocialService.self) private var social
    let session: FocusSession
    let identity: ShareIdentity
    @Query private var pendingJobs: [ShareJob]
    @State private var unsharing = false
    @State private var refreshID = UUID()

    init(session: FocusSession, identity: ShareIdentity) {
        self.session = session
        self.identity = identity
        let sessionID = identity.sessionID, cardID = identity.cardID
        _pendingJobs = Query(filter: #Predicate<ShareJob> { $0.sessionID == sessionID || $0.sessionID == cardID })
    }

    var body: some View {
        let status = social.shareStatus(identity, jobs: pendingJobs)
        Card {
            Text("友だちに見せる").font(.headline)
            Text("見えるのは時間と教科だけです。動画やスコアは送りません。").font(.caption).foregroundStyle(Palette.secondary)
                .fixedSize(horizontal: false, vertical: true)
            switch status {
            case .checking:
                ProgressView("共有状況を確認中").font(.subheadline)
            case .unavailable, .unshared:
                if status == .unavailable {
                    Text("共有状況を確認できませんでした。").font(.caption).foregroundStyle(Palette.secondary)
                    Button("もう一度確認") { refreshID = UUID() }.tapTarget()
                }
                Button("このログを共有") {
                    social.errorMessage = nil
                    social.enqueue(session, identity: identity, context: context)
                }.buttonStyle(SolidButton()).disabled(unsharing)
            case .pending, .shared:
                let pending = status == .pending
                Label(pending ? "送信待ち" : "共有中", systemImage: pending ? "clock.fill" : "checkmark.circle.fill")
                    .font(.subheadline.bold()).foregroundStyle(pending ? Palette.secondary : Palette.interactive)
                Button(unsharing ? "取り消し中…" : "共有をやめる") {
                    unsharing = true; social.errorMessage = nil
                    Task { await social.unshare(identity, context: context); unsharing = false }
                }.tapTarget().disabled(unsharing)
            }
        }.task(id: refreshID) { await social.checkShareStatus(identity, context: context) }
    }
}

struct CorrectionView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    let observation: DeskObservation
    @State private var activity = Activity.study
    @State private var subject = Subject.unknown
    @State private var focusState = FocusState.unknown
    @State private var errorMessage: String?
    var body: some View {
        NavigationStack {
            Form {
                Section("この区間を直す") {
                    Picker("集中の状態", selection: $focusState) { ForEach(FocusState.allCases, id: \.self) { Text($0.label).tag($0) } }
                    Picker("活動", selection: $activity) { ForEach(Activity.allCases, id: \.self) { Text($0.label).tag($0) } }
                    Picker("教科・作業", selection: $subject) { ForEach(Subject.allCases, id: \.self) { Text($0.label).tag($0) } }
                }
                Section { Text("変更は自分の記録に反映されます").font(.footnote).foregroundStyle(Palette.secondary) }
            }
            .navigationTitle("記録を訂正").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("保存") { save() } }
                ToolbarItem(placement: .cancellationAction) { Button("キャンセル") { dismiss() } }
            }
        }
        .presentationDetents([.medium, .large])
        .onAppear { focusState = observation.focusState; activity = Activity(rawValue: observation.activity) ?? .unknown; subject = Subject(rawValue: observation.subject) ?? .unknown }
        .alert("お知らせ", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) { Button("OK") {} } message: { Text(errorMessage ?? "") }
    }
    private func save() {
        observation.activity = activity.rawValue; observation.subject = subject.rawValue; observation.source = "manual"
        observation.focusStateRaw = focusState.rawValue; observation.focusReasonRaw = FocusReason.manual.rawValue
        do { try context.save(); dismiss() } catch { errorMessage = "保存できませんでした。" }
    }
}

struct FocusReportView: View {
    let session: FocusSession
    let rating: Int?
    var showScore = true
    var showDetails = true
    var compact = false
    // Count the score up once, the first time it is shown after a session.
    var reveal = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .largeTitle) private var scoreSize: CGFloat = 104
    @State private var counted: Int?
    @State private var beat = 0
    private var summary: FocusSummary { session.focusSummary }
    var body: some View {
        let currentSummary = summary
        let score = currentSummary.score(rating: rating)
        VStack(alignment: .leading, spacing: Space.xl) {
            if showScore { scoreCard(summary: currentSummary, score: score) }
            if showDetails { details(summary: currentSummary) }
        }
    }
    private func details(summary: FocusSummary) -> some View {
        VStack(alignment: .leading, spacing: Space.xl) {
            VStack(alignment: .leading, spacing: Space.md) {
                HStack {
                    Text("集中のながれ").font(.headline)
                    Spacer()
                    Text("AI判定 \(summary.coveragePercent)%").font(.caption).foregroundStyle(Palette.secondary)
                }
                FocusTimeline(session: session, precomputedSummary: summary).frame(height: 24)
                HStack {
                    Text("0:00"); Spacer(); Text(timeLabel(session.activeSeconds))
                }.font(.caption2).monospacedDigit().foregroundStyle(Palette.secondary)
            }
            VStack(spacing: 14) {
                durationRow("集中（推定）", seconds: summary.focused, symbol: "circle.fill", color: FocusState.focused.color)
                durationRow("停滞（推定）", seconds: summary.still, symbol: "pause.circle.fill", color: FocusState.still.color)
                durationRow("別のこと・離席", seconds: summary.distracted + summary.away, symbol: "arrow.turn.up.right.circle.fill", color: FocusState.away.color)
                durationRow("未判定", seconds: summary.unknown, symbol: "circle.dotted", color: Palette.secondary)
            }
            Text("停滞は動きの少なさから推定しています。下の記録をタップすると直せます。")
                .font(.caption).foregroundStyle(Palette.secondary).lineSpacing(3)
        }
    }
    private func scoreCard(summary: FocusSummary, score: Int?) -> some View {
        StageCard(padding: Space.lg) {
            HStack {
                Text(session.title.isEmpty ? "集中スコア" : "\(session.title) · 集中スコア")
                    .font(.headline).foregroundStyle(.white.opacity(0.8))
                Spacer()
                if let label = RatingScale.label(rating) {
                    Label(label, systemImage: RatingScale.symbol(rating)).font(.caption.bold()).foregroundStyle(Palette.onYellow)
                        .lineLimit(1).fixedSize().dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                        .padding(.horizontal, 10).padding(.vertical, 6).background(Palette.yellow, in: Capsule())
                        .accessibilityLabel("実感 \(label)")
                }
            }
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text((counted ?? score).map(String.init) ?? "—")
                    .font(.display(compact ? 96 : min(scoreSize, 132))).tracking(-3).monospacedDigit()
                    .contentTransition(.numericText()).minimumScaleFactor(0.5).lineLimit(1)
                    .accessibilityLabel(score.map(String.init) ?? "スコアなし")
                    .accessibilityIdentifier("focusScore")
                Text("/ 100").font(.title3.bold()).foregroundStyle(.white.opacity(0.7))
            }.accessibilityElement(children: .combine).accessibilityIdentifier("focusScoreGroup")
            FocusMeter(progress: Double(counted ?? score ?? 0) / 100)
            if !summary.canScore {
                Text("判定が足りないためスコアは出せません")
                    .font(.subheadline).foregroundStyle(.white.opacity(0.75))
            } else if rating == nil {
                Text("実感を選ぶとスコアが出ます")
                    .font(.subheadline).foregroundStyle(.white.opacity(0.75))
            }
            Rectangle().fill(.white.opacity(0.22)).frame(height: 1).padding(.vertical, 4)
            HStack(alignment: .top, spacing: Space.md) {
                stat(summary.judged > 0 ? shortFocusDuration(summary.focused) : "—", "集中した時間", id: "focusPercent")
                stat(session.durationLabel, "記録した時間", id: "focusDuration")
            }
            if !compact {
                Text(summary.judged == 0 ? "AIの判定はありません"
                     : "判定できた時間の集中率 \(summary.assessedPercent ?? 0)% · 集中 \(duration(summary.focused))")
                    .font(.caption).foregroundStyle(.white.opacity(0.75))
            }
        }
        .sensoryFeedback(.impact(weight: .light, intensity: 0.7), trigger: beat)
        .task(id: score) {
            guard reveal, !reduceMotion, let score, score > 0 else { counted = nil; return }
            counted = 0
            let beats = 6
            for step in 1...beats {
                guard (try? await Task.sleep(for: .milliseconds(step == 1 ? 250 : 80))) != nil else { return }
                withAnimation(.easeOut(duration: 0.14)) { counted = score * step / beats }
                beat += 1
            }
            counted = nil
        }
    }
    private func stat(_ value: String, _ label: String, id: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.system(.title, design: .rounded, weight: .black)).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.6).accessibilityIdentifier(id)
            Text(label).font(.caption.weight(.semibold)).foregroundStyle(.white.opacity(0.75))
        }.frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
    }
    private func durationRow(_ title: String, seconds: Double, symbol: String, color: Color) -> some View {
        HStack(spacing: Space.sm) {
            Image(systemName: symbol).foregroundStyle(color).frame(width: 24)
            Text(title).font(.subheadline)
            Spacer(minLength: 8)
            Text(duration(seconds)).font(.subheadline.bold()).monospacedDigit()
        }.accessibilityElement(children: .combine)
    }
    private func duration(_ seconds: Double) -> String {
        let value = max(0, Int(seconds.rounded(.down)))
        return value < 60 ? "\(value)秒" : "\(value / 60)分\(value % 60)秒"
    }
}

private func shortFocusDuration(_ seconds: Double) -> String {
    let value = max(0, Int(seconds.rounded()))
    return value < 60 ? "\(value)秒" : "\(value / 60)分"
}

// The colours of the timeline, showing only states present in this session with their durations.
struct FocusLegend: View {
    let summary: FocusSummary
    private var entries: [(label: String, color: Color, seconds: Double)] {
        [
            ("集中", FocusState.focused.color, summary.focused),
            ("停滞", FocusState.still.color, summary.still),
            ("別のこと・離席", FocusState.away.color, summary.distracted + summary.away),
        ].filter { $0.seconds >= 1 }
    }
    var body: some View {
        if !entries.isEmpty {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Space.md) { items }
                VStack(alignment: .leading, spacing: 6) { items }
            }.font(.caption.weight(.semibold)).foregroundStyle(Palette.secondary)
        }
    }
    @ViewBuilder private var items: some View {
        ForEach(entries, id: \.label) { entry in
            HStack(spacing: 5) {
                Circle().fill(entry.color).frame(width: 8, height: 8)
                Text("\(entry.label) \(shortFocusDuration(entry.seconds))").monospacedDigit().lineLimit(1)
            }
        }
    }
}

struct FocusTimeline: View {
    let session: FocusSession
    var precomputedSummary: FocusSummary? = nil
    var body: some View {
        let summary = precomputedSummary ?? session.focusSummary
        let segments = FocusTimelineLayout.segments(spans: session.focusSpans, elapsed: session.activeSeconds)
        Canvas { context, size in
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Palette.line))
            guard session.activeSeconds > 0 else { return }
            for segment in segments {
                let start = segment.start / session.activeSeconds
                let end = segment.end / session.activeSeconds
                // Short moments away stay visible instead of vanishing below a pixel.
                let width = max(segment.state == .focused ? 0 : 2, (end - start) * size.width)
                let rect = CGRect(x: start * size.width, y: 0, width: width, height: size.height)
                context.fill(Path(rect), with: .color(segment.state.color))
            }
        }.clipShape(Capsule()).accessibilityElement(children: .ignore)
            .accessibilityLabel("集中のながれ。集中\(Int(summary.focused))秒、停滞\(Int(summary.still))秒、別のこと・離席\(Int(summary.distracted + summary.away))秒、未判定\(Int(summary.unknown))秒")
    }
}
