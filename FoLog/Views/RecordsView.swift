import SwiftUI
import SwiftData

struct ReflectionView: View {
    @Environment(FocusCoordinator.self) private var focus
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    let session: FocusSession
    @State private var rating: Int?
    @State private var saveError: String?
    @State private var step = 0
    var body: some View {
        NavigationStack {
            Group {
                if step == 2 {
                    ClipDetailView(sessions: [session])
                } else {
                    VStack(alignment: .leading, spacing: 20) {
                        Text(step == 0 ? "集中を振り返る" : "集中スコア")
                            .font(.title.bold()).accessibilityAddTraits(.isHeader)
                        Text("\(step + 1) / 3").font(.caption.bold()).foregroundStyle(Palette.secondary)
                        StepContent {
                            VStack(alignment: .leading, spacing: 20) {
                                if step == 0 {
                                    Text("\(session.title) · \(session.durationLabel)").font(.headline)
                                    Text("どれくらい集中できた？").font(.title2.bold())
                                    RatingPicker(rating: $rating)
                                } else {
                                    FocusReportView(session: session, rating: rating, showDetails: false, compact: true)
                                    NavigationLink("詳しい記録を見る") { SessionDetailView(session: session, showsClip: false) }
                                        .frame(minHeight: 44)
                                }
                            }
                        }
                    }.padding(24).readableContent()
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                VStack(spacing: 8) {
                    if step == 0 {
                        Button("スコアを見る") { advance(to: 1) }.buttonStyle(PrimaryButton())
                            .disabled(rating == nil).accessibilityIdentifier("showFocusScore")
                        Button("評価せずに進む") { advance(to: 1) }.frame(minHeight: 44)
                    } else if step == 1 {
                        Button("動画を編集") { advance(to: 2) }.buttonStyle(PrimaryButton())
                            .accessibilityIdentifier("editReflectionClip")
                        Button("評価に戻る") { step = 0 }.frame(minHeight: 44)
                    } else {
                        Button("完了") { finishReflection(session.selfRating) }.buttonStyle(PrimaryButton())
                    }
                }.padding(.horizontal, 24).padding(.vertical, 10).readableContent().background(Palette.background)
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if step == 2 { Button("スコアに戻る") { step = 1 } }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    if step < 2 { Button("完了") { finishReflection(rating) } }
                }
            }
        }.background(Palette.background).fologSheet().onAppear { rating = session.selfRating }
            .sensoryFeedback(.selection, trigger: rating)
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
    private let symbols = ["cloud.rain", "cloud", "cloud.sun", "sun.max", "sparkles"]
    private let labels = ["いまいち", "少し", "ふつう", "できた", "ばっちり"]
    var body: some View {
        GlassControls {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { choices }
                VStack(spacing: 8) { choices }
            }
        }
    }
    private var choices: some View {
        ForEach(1...5, id: \.self) { value in
            Button { rating = value } label: {
                VStack(spacing: 10) {
                    Image(systemName: symbols[value - 1]).font(.system(size: 24, weight: .medium))
                    Text(labels[value - 1]).font(.caption2.weight(.medium)).fixedSize()
                }.frame(maxWidth: .infinity).padding(.vertical, 16).padding(.horizontal, 4)
                    .foregroundStyle(rating == value ? Palette.interactive : Palette.ink)
                    .controlSurface(rating == value ? Palette.peach : .clear)
                    .overlay(Capsule().stroke(rating == value ? Palette.interactive : .clear, lineWidth: 2))
            }.buttonStyle(.plain).accessibilityLabel("集中の実感 \(value)、5段階中").accessibilityAddTraits(rating == value ? .isSelected : [])
        }
    }
}
struct RecordsView: View {
    @Query(sort: \FocusSession.startedAt, order: .reverse) private var sessions: [FocusSession]
    @AppStorage("weeklyGoal") private var weeklyGoal = 300
    private var finished: [FocusSession] { sessions.filter { $0.endedAt != nil } }
    private var clipDays: [Date] { Array(Set(finished.filter { $0.videoURL != nil }.map { Calendar.current.startOfDay(for: $0.startedAt) })).sorted(by: >) }
    private var days: [Date] { (0..<7).compactMap { Calendar.current.date(byAdding: .day, value: $0 - 6, to: Calendar.current.startOfDay(for: .now)) } }
    private func minutes(on date: Date) -> Double { finished.filter { Calendar.current.isDate($0.startedAt, inSameDayAs: date) }.reduce(0) { $0 + $1.activeSeconds } / 60 }
    private var weekMinutes: Double { days.reduce(0) { $0 + minutes(on: $1) } }
    @State private var selectedSessionID: UUID?

    var body: some View {
        NavigationSplitView {
            List(selection: $selectedSessionID) {
                Section {
                    weeklySummary.listRowInsets(EdgeInsets(top: 12, leading: 20, bottom: 20, trailing: 20))
                        .listRowSeparator(.hidden)
                }
                if !clipDays.isEmpty {
                    Section("動画") {
                        ForEach(clipDays, id: \.self) { date in
                            let day = finished.filter { Calendar.current.isDate($0.startedAt, inSameDayAs: date) }
                            NavigationLink { ClipDetailView(sessions: day, isDay: true) } label: {
                                HStack(spacing: 16) {
                                    ClipThumbnail(url: day.first(where: { $0.videoURL != nil })?.thumbnailURL)
                                        .frame(width: 68, height: 84).clipShape(.rect(cornerRadius: 16))
                                    VStack(alignment: .leading, spacing: 8) {
                                        Text(date, format: .dateTime.month().day()).font(.headline)
                                        Text(clipDuration(day.reduce(0) { $0 + $1.activeSeconds })).font(.title3.bold())
                                    }
                                }
                            }
                        }
                    }
                }
                Section("これまでのログ") {
                    if finished.isEmpty {
                        EmptyCard(title: "まだログはありません").listRowSeparator(.hidden)
                    } else {
                        ForEach(finished) { session in
                            NavigationLink {
                                if session.videoURL != nil || session.clipState != nil { ClipDetailView(sessions: [session]) }
                                else { SessionDetailView(session: session) }
                            } label: { SessionRow(session: session, showsDisclosure: false) }
                                .listRowSeparator(.hidden)
                        }
                    }
                }
            }
            .listStyle(.plain)
            .background(Palette.background)
            .navigationTitle("ログ")
            .navigationSplitViewColumnWidth(min: 260, ideal: 340, max: 420)
        } detail: {
            if let session = finished.first(where: { $0.id == selectedSessionID }) {
                SessionDetailView(session: session)
            } else {
                ContentUnavailableView("ログを選択", systemImage: "square.stack")
            }
        }
    }
    private var weeklySummary: some View {
        Card {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("この7日間").font(.subheadline).foregroundStyle(Palette.secondary)
                    Text("\(Int(weekMinutes))分").font(.system(.largeTitle, design: .rounded, weight: .bold)).monospacedDigit()
                }
                Spacer()
                FocusEmblem().frame(width: 48, height: 48)
            }
            HStack(alignment: .bottom, spacing: 12) {
                ForEach(days, id: \.self) { date in
                    let value = minutes(on: date)
                    VStack(spacing: 10) {
                        RoundedRectangle(cornerRadius: 6).fill(value == 0 ? Palette.line : Palette.coral)
                            .frame(height: value == 0 ? 5 : max(8, value / max(1, days.map { minutes(on: $0) }.max() ?? 1) * 72))
                        Text(date, format: .dateTime.weekday(.narrow)).font(.caption).foregroundStyle(Palette.secondary)
                    }.frame(maxWidth: .infinity)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(Text(date, format: .dateTime.month().day()))
                        .accessibilityValue("\(Int(value))分")
                }
            }.frame(height: 105, alignment: .bottom).padding(.top, 16)
            Text("目標 \(weeklyGoal)分").font(.footnote).foregroundStyle(Palette.secondary).padding(.top, 8)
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
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if showsClip, session.videoURL != nil {
                    NavigationLink { ClipDetailView(sessions: [session]) } label: {
                        ClipThumbnail(url: session.thumbnailURL).frame(height: 220).clipShape(.rect(cornerRadius: 26))
                            .overlay { Image(systemName: "play.circle.fill").font(.system(size: 52)).foregroundStyle(.white) }
                    }.buttonStyle(.plain)
                }
                FocusReportView(session: session, rating: session.selfRating)
                Text("机に向かった時間 \(session.durationLabel)").font(.subheadline).foregroundStyle(Palette.secondary)
                Card { Text("自己評価").font(.headline); RatingPicker(rating: $session.selfRating).padding(.top, 12) }
                if social.userID != nil {
                    Card() {
                        Text("友だちに共有").font(.headline)
                        Text("時間・教科を友だちとグループに共有").font(.caption).padding(.vertical, 8)
                        if session.shared { Button("共有を取り消す") { Task { await social.unshare(session, context: context) } } }
                        else { Button("この記録を共有する") { social.enqueue(session, context: context) }.buttonStyle(PrimaryButton()) }
                    }
                }
                Text("判定の記録").font(.headline)
                if session.observations.isEmpty { Text("AIの判定はありません").font(.subheadline).foregroundStyle(Palette.secondary) }
                ForEach(session.observations.sorted { $0.offset < $1.offset }) { observation in
                    Button { selected = observation } label: {
                        HStack(spacing: 12) {
                            Image(systemName: observation.focusState.symbol).font(.title3).foregroundStyle(observation.focusState.color).frame(width: 36, height: 44)
                            VStack(alignment: .leading, spacing: 5) {
                                Text("\(timeLabel(observation.offset))–\(timeLabel(observation.coveredUntil))").font(.caption).monospacedDigit().foregroundStyle(Palette.secondary)
                                Text(observation.focusState.label + " · " + (Subject(rawValue: observation.subject) ?? .unknown).inferredLabel).font(.subheadline.bold())
                                Text(observation.focusReason.label).font(.caption).foregroundStyle(Palette.secondary)
                            }
                            Spacer(minLength: 0)
                            Image(systemName: "pencil").font(.caption).foregroundStyle(Palette.secondary)
                        }.padding(16).frame(maxWidth: .infinity, alignment: .leading).background(Palette.surface, in: RoundedRectangle(cornerRadius: 24))
                    }.buttonStyle(.plain)
                }
            }.padding(22).readableContent()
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
    var body: some View { NavigationStack { Form {
        Section("この区間を直す") { Picker("集中の状態", selection: $focusState) { ForEach(FocusState.allCases, id: \.self) { Text($0.label).tag($0) } }; Picker("活動", selection: $activity) { ForEach(Activity.allCases, id: \.self) { Text($0.label).tag($0) } }; Picker("教科・作業", selection: $subject) { ForEach(Subject.allCases, id: \.self) { Text($0.label).tag($0) } } }
        Section { Text("変更は自分の記録に反映されます").font(.footnote).foregroundStyle(Palette.secondary) }
    }.navigationTitle("記録を訂正").toolbar { ToolbarItem(placement: .confirmationAction) { Button("保存") { observation.activity = activity.rawValue; observation.subject = subject.rawValue; observation.source = "manual"; observation.focusStateRaw = focusState.rawValue; observation.focusReasonRaw = FocusReason.manual.rawValue; do { try context.save(); dismiss() } catch { errorMessage = "保存できませんでした。" } } }; ToolbarItem(placement: .cancellationAction) { Button("キャンセル") { dismiss() } } } }
        .onAppear { focusState = observation.focusState; activity = Activity(rawValue: observation.activity) ?? .unknown; subject = Subject(rawValue: observation.subject) ?? .unknown }
        .alert("お知らせ", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) { Button("OK") {} } message: { Text(errorMessage ?? "") }
    }
}

extension FocusState {
    var color: Color {
        switch self {
        case .focused: Palette.coral; case .still: Palette.secondary
        case .distracted, .away: Palette.accent; case .unknown: Palette.secondary.opacity(0.35)
        }
    }
}

struct FocusReportView: View {
    let session: FocusSession
    let rating: Int?
    var showScore = true
    var showDetails = true
    var compact = false
    @ScaledMetric(relativeTo: .largeTitle) private var scoreSize: CGFloat = 80
    private var summary: FocusSummary { session.focusSummary }
    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            if showScore { scoreCard }
            if showDetails { details }
        }
    }
    private var details: some View {
        VStack(alignment: .leading, spacing: 24) {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text("集中のながれ").font(.headline)
                    Spacer()
                    Text("AI判定 \(summary.coveragePercent)%").font(.caption).foregroundStyle(Palette.secondary)
                }
                FocusTimeline(session: session).frame(height: 22)
                HStack {
                    Text("0:00"); Spacer(); Text(timeLabel(session.activeSeconds))
                }.font(.caption2).monospacedDigit().foregroundStyle(Palette.secondary)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 16) { legend }
                    VStack(alignment: .leading, spacing: 10) { legend }
                }
            }
            VStack(spacing: 14) {
                durationRow("集中（推定）", seconds: summary.focused, symbol: "pencil.and.outline", color: Palette.coral)
                durationRow("停滞（推定）", seconds: summary.still, symbol: "pause.circle", color: Palette.secondary)
                durationRow("別のこと・離席", seconds: summary.distracted + summary.away, symbol: "arrow.turn.up.right", color: Palette.accent)
                durationRow("未判定", seconds: summary.unknown, symbol: "questionmark.circle", color: Palette.secondary)
            }
            Text("停滞は動きの少なさからの推定です。タップして修正できます。")
                .font(.caption).foregroundStyle(Palette.secondary).lineSpacing(3)

        }
    }
    private var scoreCard: some View {
        VStack(alignment: .leading, spacing: compact ? 12 : 20) {
            HStack {
                Text("集中スコア").font(.headline)
                Spacer()
                Image(systemName: "sparkle").font(.title2).foregroundStyle(Palette.interactive).accessibilityHidden(true)
            }
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(summary.score(rating: rating).map(String.init) ?? "—")
                    .font(.system(size: compact ? 64 : scoreSize, weight: .black, design: .rounded)).tracking(-4).monospacedDigit()
                    .foregroundStyle(Palette.interactive).contentTransition(.numericText()).minimumScaleFactor(0.5).lineLimit(1)
                    .accessibilityIdentifier("focusScore")
                Text("/ 100").font(.title3.bold()).foregroundStyle(Palette.secondary)
            }.accessibilityElement(children: .combine).accessibilityIdentifier("focusScoreGroup")
            Text(!summary.canScore ? "判定データ不足" : rating == nil ? "自己評価を選択" : "AI判定・自己評価から算出")
                .font(.subheadline).foregroundStyle(Palette.secondary)
            Rectangle().fill(Palette.line).frame(height: 1)
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(summary.focusPercent.map { "\($0)%" } ?? "—")
                    .font(.system(.largeTitle, design: .rounded, weight: .bold)).monospacedDigit().accessibilityIdentifier("focusPercent")
                Text("集中（推定）").font(.headline)
            }
            if !compact {
            Text("記録全体に対する推定 · \(session.durationLabel)のうち\(duration(summary.focused))")
                .font(.caption).foregroundStyle(Palette.secondary)
            if summary.judged == 0 {
                Text("AI判定なし").font(.caption).foregroundStyle(Palette.secondary)
            } else {
                Text("判定できた時間の集中率 \(summary.assessedPercent ?? 0)% · 自己評価 \(rating.map { "\($0)/5" } ?? "未入力")")
                    .font(.caption).foregroundStyle(Palette.secondary)
            }
            }
        }.padding(24).frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.surface, in: RoundedRectangle(cornerRadius: 32))
    }
    @ViewBuilder private var legend: some View {
        Label("集中", systemImage: "circle.fill").foregroundStyle(Palette.coral)
        Label("停滞・別のこと", systemImage: "pause.circle.fill").foregroundStyle(Palette.secondary)
        Label("未判定", systemImage: "circle.dotted").foregroundStyle(Palette.secondary)
    }
    private func durationRow(_ title: String, seconds: Double, symbol: String, color: Color) -> some View {
        HStack(spacing: 12) {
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
        Canvas { context, size in
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Palette.line))
            guard session.activeSeconds > 0 else { return }
            for observation in session.observations {
                let start = max(0, min(1, observation.offset / session.activeSeconds))
                let end = max(start, min(1, observation.coveredUntil / session.activeSeconds))
                let rect = CGRect(x: start * size.width, y: 0, width: (end - start) * size.width, height: size.height)
                context.fill(Path(rect), with: .color(observation.focusState.color))
            }
        }.clipShape(Capsule()).accessibilityElement(children: .ignore)
            .accessibilityLabel("集中のながれ。集中\(Int(session.focusSummary.focused))秒、停滞\(Int(session.focusSummary.still))秒、未判定\(Int(session.focusSummary.unknown))秒")
    }
}
