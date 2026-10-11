import SwiftUI
import SwiftData

struct ReflectionView: View {
    @Environment(FocusCoordinator.self) private var focus
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    let session: FocusSession
    @State private var rating: Int?
    @State private var saveError: String?
    var body: some View {
        GeometryReader { proxy in ScrollView { VStack(spacing: 24) {
            Spacer(minLength: 0); FocusEmblem().frame(width: 76, height: 80)
            Text("\(session.durationLabel)、おつかれさま。").font(.title.bold())
            Text("どれくらい集中できた？").font(.title3.bold())
            Text("今の気分で選んでね。\nあとからでも残せます。").font(.subheadline).foregroundStyle(Palette.secondary).multilineTextAlignment(.center)
            RatingPicker(rating: $rating)
            Text("自己評価は友だちに公開されません。").font(.footnote).foregroundStyle(Palette.secondary)
            Spacer()
            Button("完了") { finishReflection(rating) }.buttonStyle(PrimaryButton())
            Button("あとで") { finishReflection(nil) }.font(.subheadline).padding(8)
        }.multilineTextAlignment(.center).padding(28).frame(minHeight: proxy.size.height) }.background(Palette.background) }.fologSheet().onAppear { rating = session.selfRating }
            .alert("保存について", isPresented: Binding(get: { saveError != nil }, set: { if !$0 { saveError = nil } })) { Button("OK") {} } message: { Text(saveError ?? "") }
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
    private var days: [Date] { (0..<7).compactMap { Calendar.current.date(byAdding: .day, value: $0 - 6, to: Calendar.current.startOfDay(for: .now)) } }
    private func minutes(on date: Date) -> Double { finished.filter { Calendar.current.isDate($0.startedAt, inSameDayAs: date) }.reduce(0) { $0 + $1.activeSeconds } / 60 }
    private var weekMinutes: Double { days.reduce(0) { $0 + minutes(on: $1) } }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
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
                Text("これまでのログ").font(.title2.bold())
                if finished.isEmpty {
                    EmptyCard(title: "まだログはありません", message: "集中した時間がここに並びます。\nあとから見返したり、実感を残したりできます。")
                } else {
                    LazyVStack(spacing: 12) {
                        ForEach(finished) { session in
                            NavigationLink { SessionDetailView(session: session) } label: { SessionRow(session: session) }.buttonStyle(.plain)
                        }
                    }
                }
            }.padding(24)
        }.background(Palette.background).navigationTitle("ログ")
    }
}
struct SessionDetailView: View {
    @Environment(\.modelContext) private var context
    @Environment(SocialService.self) private var social
    @Bindable var session: FocusSession
    @State private var selected: DeskObservation?
    @State private var errorMessage: String?
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Card() { Text(session.durationLabel).font(.largeTitle.bold()); Text("机に向かった時間").font(.subheadline); Divider().padding(.vertical, 8); Text("活動を確認できた時間 約\(Int(session.estimatedSeconds / 60))分").font(.headline); Text("1分ごとの画像からの推定です。判定なし・中断した時間は含めません。").font(.caption).foregroundStyle(Palette.secondary).padding(.top, 6) }
                Card { Text("どれくらい集中できた？").font(.headline); RatingPicker(rating: $session.selfRating).padding(.top, 12); Text("自分だけに見える記録です。").font(.caption).foregroundStyle(Palette.secondary) }
                if social.userID != nil {
                    Card() {
                        Text("友だちに共有").font(.headline)
                        Text("共有するのは時間と予定の教科だけ。画像・AIの詳細・自己評価は共有しません。").font(.caption).padding(.vertical, 8)
                        if session.shared { Button("共有を取り消す") { Task { await social.unshare(session, context: context) } } }
                        else { Button("この記録を共有する") { social.enqueue(session, context: context) }.buttonStyle(PrimaryButton()) }
                    }
                }
                Text("1分ごとの記録").font(.headline)
                if session.observations.isEmpty { Text("カメラの記録はありません。集中した時間は残っています。").font(.subheadline).foregroundStyle(Palette.secondary) }
                ForEach(session.observations.sorted { $0.offset < $1.offset }) { observation in
                    Button { selected = observation } label: { HStack { Text(timeLabel(observation.offset)).monospacedDigit().font(.subheadline); Image(systemName: (Activity(rawValue: observation.activity) ?? .unknown).symbol).frame(width: 24); Text((Activity(rawValue: observation.activity) ?? .unknown).label); Spacer(); Text((Subject(rawValue: observation.subject) ?? .unknown).inferredLabel).font(.caption); Image(systemName: "pencil").font(.caption) }.padding(16).background(Palette.surface, in: RoundedRectangle(cornerRadius: 24)) }.buttonStyle(.plain)
                }
            }.padding(22)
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
    @State private var errorMessage: String?
    var body: some View { NavigationStack { Form {
        Section("この1分を直す") { Picker("活動", selection: $activity) { ForEach(Activity.allCases, id: \.self) { Text($0.label).tag($0) } }; Picker("教科・作業", selection: $subject) { ForEach(Subject.allCases, id: \.self) { Text($0.label).tag($0) } } }
        Section { Text("訂正は任意です。画像は残っていません。自分で直した記録として保存します。").font(.footnote).foregroundStyle(Palette.secondary) }
    }.navigationTitle("記録を訂正").toolbar { ToolbarItem(placement: .confirmationAction) { Button("保存") { observation.activity = activity.rawValue; observation.subject = subject.rawValue; observation.source = "manual"; do { try context.save(); dismiss() } catch { errorMessage = "保存できませんでした。" } } }; ToolbarItem(placement: .cancellationAction) { Button("キャンセル") { dismiss() } } } }
        .onAppear { activity = Activity(rawValue: observation.activity) ?? .unknown; subject = Subject(rawValue: observation.subject) ?? .unknown }
        .alert("お知らせ", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) { Button("OK") {} } message: { Text(errorMessage ?? "") }
    }
}
