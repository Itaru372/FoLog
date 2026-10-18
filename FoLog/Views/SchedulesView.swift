import SwiftUI
import SwiftData

struct SchedulesView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \FocusSchedule.hour) private var schedules: [FocusSchedule]
    let service: ScheduleService
    @State private var adding = false
    @State private var editing: FocusSchedule?
    @State private var errorMessage: String?
    var body: some View {
        NavigationStack {
            List {
                if schedules.isEmpty { Section { EmptyCard(title: "まだ予定はありません") }.listRowBackground(Color.clear) }
                ForEach(schedules) { schedule in
                    HStack {
                        Button { editing = schedule } label: { VStack(alignment: .leading, spacing: 6) { Text(String(format: "%02d:%02d", schedule.hour, schedule.minute)).font(.title2.bold().monospacedDigit()); Text("\(schedule.title) · \(schedule.durationMinutes)分").font(.subheadline); Text(schedule.weekdays.sorted().map { ["", "日", "月", "火", "水", "木", "金", "土"][$0] }.joined(separator: " ")).font(.caption).foregroundStyle(Palette.secondary) } }.buttonStyle(.plain)
                        Spacer()
                        Toggle("予定を有効にする", isOn: Binding(get: { schedule.enabled }, set: { value in schedule.enabled = value; persistAndNotify() })).labelsHidden()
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
    @State private var errorMessage: String?
    var body: some View {
        NavigationStack { Form {
            Section { TextField("予定の名前", text: $title); DatePicker("始める時間", selection: $time, displayedComponents: .hourAndMinute); Stepper("集中 \(minutes)分", value: $minutes, in: 5...180, step: 5); Picker("教科・作業", selection: $subject) { ForEach(Subject.allCases, id: \.self) { Text($0.label).tag($0) } } }
            Section("繰り返す曜日") { HStack(spacing: 4) { ForEach(1...7, id: \.self) { day in Button { if days.contains(day) { days.remove(day) } else { days.insert(day) } } label: { Text(["", "日", "月", "火", "水", "木", "金", "土"][day]).font(.system(size: 16, weight: .semibold)).frame(maxWidth: .infinity).padding(.vertical, 14).background(days.contains(day) ? Palette.peach : Color.gray.opacity(0.08), in: Capsule()) }.buttonStyle(.plain).accessibilityAddTraits(days.contains(day) ? .isSelected : []) } } }
            Section { Text("通知から集中の設定を開きます").font(.footnote).foregroundStyle(Palette.secondary) }
        }.scrollContentBackground(.hidden).navigationTitle(existing == nil ? "予定を作る" : "予定を編集").navigationBarTitleDisplayMode(.inline).toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("キャンセル") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) { Button("保存") { save() }.disabled(days.isEmpty || title.trimmingCharacters(in: .whitespaces).isEmpty) }
        } }.calendarSheet().onAppear { if let existing { title = existing.title; days = Set(existing.weekdays); minutes = existing.durationMinutes; subject = Subject(rawValue: existing.subject) ?? .unknown; time = Calendar.current.date(from: DateComponents(hour: existing.hour, minute: existing.minute)) ?? .now } }
            .alert("予定は保存しました", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) { Button("閉じる") { dismiss() } } message: { Text(errorMessage ?? "") }
    }
    private func save() {
        let components = Calendar.current.dateComponents([.hour, .minute], from: time)
        if let existing { existing.title = String(title.prefix(40)); existing.hour = components.hour ?? 19; existing.minute = components.minute ?? 0; existing.weekdays = Array(days); existing.durationMinutes = minutes; existing.subject = subject.rawValue }
        else { context.insert(FocusSchedule(title: String(title.prefix(40)), hour: components.hour ?? 19, minute: components.minute ?? 0, weekdays: Array(days), durationMinutes: minutes, subject: subject)) }
        do { try context.save() } catch { errorMessage = "保存できませんでした。空き容量を確認してください。"; return }
        Task { do { try await service.update(try context.fetch(FetchDescriptor<FocusSchedule>())); dismiss() } catch { errorMessage = error.localizedDescription } }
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
