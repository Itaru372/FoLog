import SwiftUI
import SwiftData

private let weekdayNames = ["", "日", "月", "火", "水", "木", "金", "土"]

struct SchedulesView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: [SortDescriptor(\FocusSchedule.hour), SortDescriptor(\FocusSchedule.minute)]) private var schedules: [FocusSchedule]
    let service: ScheduleService
    @State private var adding = false
    @State private var editing: FocusSchedule?
    @State private var errorMessage: String?
    var body: some View {
        NavigationStack {
            List {
                if schedules.isEmpty { Section { EmptyCard(title: "まだ予定はありません", symbol: "calendar") }.listRowBackground(Color.clear).listRowInsets(EdgeInsets()) }
                ForEach(schedules) { schedule in
                    HStack {
                        Button { editing = schedule } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(String(format: "%02d:%02d", schedule.hour, schedule.minute)).font(.system(.title, design: .rounded, weight: .black)).monospacedDigit()
                                Text("\(schedule.title) · \(schedule.durationMinutes)分").font(.subheadline)
                                Text(schedule.weekdays.sorted().map { weekdayNames[$0] }.joined(separator: " ")).font(.caption).foregroundStyle(Palette.secondary)
                                    .accessibilityLabel(schedule.weekdays.sorted().map { weekdayNames[$0] + "曜日" }.joined(separator: "、"))
                            }.frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect)
                        }.buttonStyle(.plain).accessibilityHint("予定を編集")
                        Toggle("\(schedule.title)の予定を有効にする", isOn: Binding(get: { schedule.enabled }, set: { value in schedule.enabled = value; persistAndNotify() })).labelsHidden()
                    }.padding(.vertical, 6).swipeActions { Button("削除", role: .destructive) { context.delete(schedule); persistAndNotify() } }
                }
            }.scrollContentBackground(.hidden).navigationTitle("予定")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { SheetCloseButton() }
                    ToolbarItem(placement: .primaryAction) {
                        Button { adding = true } label: { Image(systemName: "plus") }
                            .accessibilityLabel("予定を追加")
                    }
                }
                .sheet(isPresented: $adding) { ScheduleEditor(service: service) }
                .sheet(item: $editing) { schedule in ScheduleEditor(service: service, existing: schedule) }
                .alert("予定の通知", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) { Button("OK") {} } message: { Text(errorMessage ?? "") }
        }.calendarSheet()
    }
    private func persistAndNotify() {
        do { try context.save() } catch { errorMessage = "予定を保存できませんでした。"; return }
        Task { do { try await service.update(try context.fetch(FetchDescriptor<FocusSchedule>())) } catch { errorMessage = error.localizedDescription } }
    }
}

struct ScheduleEditor: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    let service: ScheduleService
    var existing: FocusSchedule?
    @State private var title = "自分の時間"
    @State private var time = Calendar.current.date(from: DateComponents(hour: 19, minute: 0)) ?? .now
    @State private var days = Set([2, 3, 4, 5, 6])
    @State private var minutes = 25
    @State private var subject = Subject.unknown
    // A failed save keeps the editor open; a saved schedule with a notification problem closes it.
    @State private var saveFailure: String?
    @State private var savedNotice: String?
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("予定の名前", text: $title)
                    DatePicker("始める時間", selection: $time, displayedComponents: .hourAndMinute)
                    MinuteSlider(title: "集中する時間", minutes: $minutes)
                    Picker("教科・作業", selection: $subject) { ForEach(Subject.allCases, id: \.self) { Text($0.label).tag($0) } }
                }
                Section("繰り返す曜日") {
                    HStack(spacing: 4) {
                        ForEach(1...7, id: \.self) { day in
                            let selected = days.contains(day)
                            Button {
                                if selected { days.remove(day) } else { days.insert(day) }
                            } label: {
                                Text(weekdayNames[day])
                                    .font(.callout.bold())
                                    .foregroundStyle(selected ? Palette.onYellow : Palette.ink)
                                    .frame(maxWidth: .infinity, minHeight: 44)
                                    .background(selected ? Palette.yellow : Palette.line, in: Capsule())
                            }.buttonStyle(TactileSelection())
                                .accessibilityLabel(weekdayNames[day] + "曜日").accessibilityAddTraits(selected ? .isSelected : [])
                        }
                    }.dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                }
                Section { Text("通知から集中の設定を開きます").font(.footnote).foregroundStyle(Palette.secondary) }
            }
            .navigationTitle(existing == nil ? "予定を作る" : "予定を編集").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("キャンセル") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("保存") { save() }.disabled(days.isEmpty || title.trimmingCharacters(in: .whitespaces).isEmpty) }
            }
        }.calendarSheet().onAppear { if let existing { title = existing.title; days = Set(existing.weekdays); minutes = existing.durationMinutes; subject = Subject(rawValue: existing.subject) ?? .unknown; time = Calendar.current.date(from: DateComponents(hour: existing.hour, minute: existing.minute)) ?? .now } }
            .alert("保存できませんでした", isPresented: Binding(get: { saveFailure != nil }, set: { if !$0 { saveFailure = nil } })) { Button("OK") {} } message: { Text(saveFailure ?? "") }
            .alert("予定は保存しました", isPresented: Binding(get: { savedNotice != nil }, set: { if !$0 { savedNotice = nil } })) { Button("閉じる") { dismiss() } } message: { Text(savedNotice ?? "") }
    }
    private func save() {
        let components = Calendar.current.dateComponents([.hour, .minute], from: time)
        if let existing { existing.title = String(title.prefix(40)); existing.hour = components.hour ?? 19; existing.minute = components.minute ?? 0; existing.weekdays = Array(days); existing.durationMinutes = minutes; existing.subject = subject.rawValue }
        else { context.insert(FocusSchedule(title: String(title.prefix(40)), hour: components.hour ?? 19, minute: components.minute ?? 0, weekdays: Array(days), durationMinutes: minutes, subject: subject)) }
        do { try context.save() } catch { saveFailure = "空き容量を確認して、もう一度お試しください。"; return }
        Task { do { try await service.update(try context.fetch(FetchDescriptor<FocusSchedule>())); dismiss() } catch { savedNotice = error.localizedDescription } }
    }
}

private extension View {
    func calendarSheet() -> some View {
        // Partial-height sheets supply native Liquid Glass on iOS 26+.
        // Leave their background and corner shape to the system.
        presentationDetents([.fraction(0.75)])
            .presentationDragIndicator(.visible)
            .presentationContentInteraction(.scrolls)
    }
}
