import SwiftUI
import SwiftData

struct ReflectionView: View {
    @Environment(FocusCoordinator.self) private var focus
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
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
                        Text("\(step + 1) / 3").font(.caption.bold()).monospacedDigit().foregroundStyle(Palette.secondary)
                        StepContent {
                            VStack(alignment: .leading, spacing: Space.lg) {
                                if step == 0 {
                                    StageCard {
                                        Text(session.title).font(.headline).foregroundStyle(.white.opacity(0.75))
                                        Text(session.durationLabel).font(.display(72)).tracking(-2).monospacedDigit()
                                            .lineLimit(1).minimumScaleFactor(0.5)
                                        FocusMeter(progress: session.activeSeconds / (Double(max(1, session.targetMinutes)) * 60))
                                    }.accessibilityElement(children: .combine)
                                    Text("どれくらい集中できた？").font(.title.bold())
                                        .fixedSize(horizontal: false, vertical: true)
                                        .accessibilityAddTraits(.isHeader)
                                    RatingPicker(rating: $rating)
                                } else {
                                    FocusReportView(session: session, rating: rating, showDetails: false, compact: true)
                                    NavigationLink("詳しい記録を見る") { SessionDetailView(session: session, showsClip: false) }
                                        .tapTarget()
                                }
                            }
                        }
                    }.padding(Space.xl).readableContent()
                        .animation(reduceMotion ? nil : .snappy(duration: 0.24), value: step)
                }
            }
            .safeAreaBar(edge: .bottom, spacing: 0) {
                VStack(spacing: 4) {
                    if step == 0 {
                        Button("スコアを見る") { advance(to: 1) }.buttonStyle(PrimaryButton())
                            .disabled(rating == nil).accessibilityIdentifier("showFocusScore")
                        Button("評価せずに進む") { advance(to: 1) }.tapTarget()
                    } else if step == 1 {
                        if hasClip {
                            Button("動画を編集") { advance(to: 2) }.buttonStyle(PrimaryButton())
                                .accessibilityIdentifier("editReflectionClip")
                        } else {
                            Button("完了") { finishReflection(rating) }.buttonStyle(PrimaryButton())
                        }
                        Button("評価に戻る") { step = 0 }.tapTarget()
                    } else {
                        Button("完了") { finishReflection(session.selfRating) }.buttonStyle(PrimaryButton())
                    }
                }.padding(.horizontal, Space.xl).padding(.vertical, 10).readableContent()
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if step == 2 { Button("スコアに戻る") { step = 1 } }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    // One "完了" at a time: the bar owns it once there is no video step left.
                    if step == 0 || (step == 1 && hasClip) { Button("完了") { finishReflection(rating) } }
                }
            }
        }.fologSheet().onAppear { rating = session.selfRating }
            .alert("保存について", isPresented: Binding(get: { saveError != nil }, set: { if !$0 { saveError = nil } })) { Button("OK") {} } message: { Text(saveError ?? "") }
    }
    private func advance(to next: Int) {
        session.selfRating = rating
        do { try context.save(); step = next }
        catch { saveError = "評価を保存できませんでした。もう一度お試しください。" }
    }
    private func finishReflection(_ value: Int?) {
        session.selfRating = value
        do { try context.save(); focus.completed = nil; dismiss() }
        catch { saveError = "記録を保存できませんでした。空き容量を確認してください。" }
    }
}

struct RatingPicker: View {
    @Binding var rating: Int?
    var tile = Palette.surface
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let symbols = ["cloud.rain", "cloud", "cloud.sun", "sun.max", "sun.max.fill"]
    private let labels = ["いまいち", "少し", "ふつう", "できた", "ばっちり"]
    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { choices }
            VStack(spacing: 8) { choices }
        }
        .animation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.62), value: rating)
        .sensoryFeedback(.selection, trigger: rating)
    }
    private var choices: some View {
        ForEach(1...5, id: \.self) { value in
            let selected = rating == value
            Button { rating = value } label: {
                VStack(spacing: 12) {
                    Image(systemName: symbols[value - 1]).font(.system(size: 28, weight: .semibold))
                    Text(labels[value - 1]).font(.caption2.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.75)
                }.frame(maxWidth: .infinity).padding(.vertical, 22).padding(.horizontal, 4)
                    .foregroundStyle(selected ? Palette.onYellow : Palette.ink)
                    .background(selected ? Palette.yellow : tile, in: .rect(cornerRadius: Radius.md))
                    .scaleEffect(selected && !reduceMotion ? 1.06 : 1)
                    .offset(y: selected && !reduceMotion ? -4 : 0)
            }.buttonStyle(TactileSelection())
                .accessibilityLabel("集中の実感 \(value)、5段階中").accessibilityAddTraits(selected ? .isSelected : [])
        }
    }
}

enum RecordRoute: Hashable { case day(Date), session(UUID) }

struct RecordsView: View {
    @Query(sort: \FocusSession.startedAt, order: .reverse) private var sessions: [FocusSession]
    @AppStorage("weeklyGoal") private var weeklyGoal = 300
    @Namespace private var zoom
    private var finished: [FocusSession] { sessions.filter { $0.endedAt != nil } }
    private var clipDays: [Date] { Array(Set(finished.filter { $0.videoURL != nil }.map { Calendar.current.startOfDay(for: $0.startedAt) })).sorted(by: >) }
    private var days: [Date] { (0..<7).compactMap { Calendar.current.date(byAdding: .day, value: $0 - 6, to: Calendar.current.startOfDay(for: .now)) } }
    private func minutes(on date: Date) -> Double { finished.filter { Calendar.current.isDate($0.startedAt, inSameDayAs: date) }.reduce(0) { $0 + $1.activeSeconds } / 60 }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 28) {
                    weeklySummary
                    if !clipDays.isEmpty { clipStrip }
                    VStack(alignment: .leading, spacing: Space.sm) {
                        Text("これまでのログ").font(.title3.bold()).accessibilityAddTraits(.isHeader)
                        if finished.isEmpty {
                            EmptyCard(title: "まだログはありません", symbol: "film.stack")
                        } else {
                            ForEach(finished) { session in
                                NavigationLink(value: RecordRoute.session(session.id)) {
                                    SessionRow(session: session)
                                        .padding(.horizontal, 14).padding(.vertical, Space.xs)
                                        .background(Palette.surface, in: .rect(cornerRadius: Radius.lg))
                                }.buttonStyle(TactileSelection())
                                    .matchedTransitionSource(id: RecordRoute.session(session.id), in: zoom)
                            }
                        }
                    }
                }.padding(.horizontal, Space.lg).padding(.top, Space.xs).padding(.bottom, Space.xl).readableContent()
            }
            .background(Palette.background)
            .navigationTitle("ログ")
            .navigationDestination(for: RecordRoute.self) { route in destination(route) }
        }
    }

    @ViewBuilder private func destination(_ route: RecordRoute) -> some View {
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

    private var weeklySummary: some View {
        let values = days.map { minutes(on: $0) }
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
                ForEach(Array(zip(days, values)), id: \.0) { date, value in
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
    private var clipStrip: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            Text("動画").font(.title3.bold()).accessibilityAddTraits(.isHeader)
            ScrollView(.horizontal) {
                LazyHStack(spacing: Space.sm) {
                    ForEach(clipDays, id: \.self) { date in
                        let day = finished.filter { Calendar.current.isDate($0.startedAt, inSameDayAs: date) }
                        NavigationLink(value: RecordRoute.day(date)) {
                            Color.clear.frame(width: 156, height: 208)
                                .overlay { ClipThumbnail(url: day.first(where: { $0.videoURL != nil })?.thumbnailURL) }
                                .overlay(alignment: .bottomLeading) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(date, format: .dateTime.month().day()).font(.caption.bold())
                                        Text(clipDuration(day.reduce(0) { $0 + $1.activeSeconds }))
                                            .font(.system(.title3, design: .rounded, weight: .black))
                                    }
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
    var showsClip = true
    @State private var selected: DeskObservation?
    @State private var errorMessage: String?
    @Namespace private var zoom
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
                Text("机に向かった時間 \(session.durationLabel)").font(.subheadline).foregroundStyle(Palette.secondary)
                Card {
                    Text("自己評価").font(.headline)
                    RatingPicker(rating: $session.selfRating, tile: Palette.background).padding(.top, Space.xs)
                }
                if social.userID != nil {
                    Card {
                        Text("友だちに共有").font(.headline)
                        Text("時間・教科を友だちとグループに共有").font(.caption).foregroundStyle(Palette.secondary)
                        if session.shared {
                            Button("共有を取り消す") { Task { await social.unshare(session, context: context) } }.tapTarget()
                        } else {
                            Button("この記録を共有する") { social.enqueue(session, context: context) }.buttonStyle(PrimaryButton())
                        }
                    }
                }
                Text("判定の記録").font(.title3.bold()).accessibilityAddTraits(.isHeader)
                if session.observations.isEmpty { Text("AIの判定はありません").font(.subheadline).foregroundStyle(Palette.secondary) }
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
    @ScaledMetric(relativeTo: .largeTitle) private var scoreSize: CGFloat = 96
    private var summary: FocusSummary { session.focusSummary }
    var body: some View {
        VStack(alignment: .leading, spacing: Space.xl) {
            if showScore { scoreCard }
            if showDetails { details }
        }
    }
    private var details: some View {
        VStack(alignment: .leading, spacing: Space.xl) {
            VStack(alignment: .leading, spacing: Space.md) {
                HStack {
                    Text("集中のながれ").font(.headline)
                    Spacer()
                    Text("AI判定 \(summary.coveragePercent)%").font(.caption).foregroundStyle(Palette.secondary)
                }
                FocusTimeline(session: session).frame(height: 24)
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
            Text("停滞は動きの少なさからの推定です。タップして修正できます。")
                .font(.caption).foregroundStyle(Palette.secondary).lineSpacing(3)
        }
    }
    private var scoreCard: some View {
        StageCard {
            Text("集中スコア").font(.headline).foregroundStyle(.white.opacity(0.75))
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(summary.score(rating: rating).map(String.init) ?? "—")
                    .font(.display(compact ? 88 : min(scoreSize, 132))).tracking(-4).monospacedDigit()
                    .contentTransition(.numericText()).minimumScaleFactor(0.5).lineLimit(1)
                    .accessibilityIdentifier("focusScore")
                Text("/ 100").font(.title3.bold()).foregroundStyle(.white.opacity(0.7))
            }.accessibilityElement(children: .combine).accessibilityIdentifier("focusScoreGroup")
            Text(!summary.canScore ? "判定データ不足" : rating == nil ? "自己評価を選択" : "AI判定・自己評価から算出")
                .font(.subheadline).foregroundStyle(.white.opacity(0.75))
            Rectangle().fill(.white.opacity(0.22)).frame(height: 1).padding(.vertical, 4)
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(summary.focusPercent.map { "\($0)%" } ?? "—")
                    .font(.system(.largeTitle, design: .rounded, weight: .black)).monospacedDigit().accessibilityIdentifier("focusPercent")
                Text("集中（推定）").font(.headline)
            }
            if !compact {
                Text("記録全体に対する推定 · \(session.durationLabel)のうち\(duration(summary.focused))")
                    .font(.caption).foregroundStyle(.white.opacity(0.75))
                if summary.judged == 0 {
                    Text("AI判定なし").font(.caption).foregroundStyle(.white.opacity(0.75))
                } else {
                    Text("判定できた時間の集中率 \(summary.assessedPercent ?? 0)% · 自己評価 \(rating.map { "\($0)/5" } ?? "未入力")")
                        .font(.caption).foregroundStyle(.white.opacity(0.75))
                }
            }
        }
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

struct FocusTimeline: View {
    let session: FocusSession
    var body: some View {
        let summary = session.focusSummary
        Canvas { context, size in
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Palette.line))
            guard session.activeSeconds > 0 else { return }
            for observation in session.observations where observation.focusState != .unknown {
                let start = max(0, min(1, observation.offset / session.activeSeconds))
                let end = max(start, min(1, observation.coveredUntil / session.activeSeconds))
                // Short moments away stay visible instead of vanishing below a pixel.
                let width = max(observation.focusState == .focused ? 0 : 2, (end - start) * size.width)
                let rect = CGRect(x: start * size.width, y: 0, width: width, height: size.height)
                context.fill(Path(rect), with: .color(observation.focusState.color))
            }
        }.clipShape(Capsule()).accessibilityElement(children: .ignore)
            .accessibilityLabel("集中のながれ。集中\(Int(summary.focused))秒、停滞\(Int(summary.still))秒、別のこと・離席\(Int(summary.distracted + summary.away))秒、未判定\(Int(summary.unknown))秒")
    }
}
