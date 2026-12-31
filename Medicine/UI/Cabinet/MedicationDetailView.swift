import MedicineCore
import SwiftData
import SwiftUI

/// Chi tiết một thuốc: số viên, lịch, cài đặt "Khi uống gần nhau", 10 lần uống gần nhất, sửa, xoá.
struct MedicationDetailView: View {
    let med: Medication
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Query private var records: [IntakeRecord]
    @State private var editing = false
    @State private var restocking = false
    @State private var confirmDelete = false
    /// Đã xoá: dựng view rỗng để không đọc model đã bị xoá trong lúc màn đóng lại.
    @State private var gone = false

    private static let defaultSpacingHours = 4.0

    init(med: Medication) {
        self.med = med
        let id = med.id
        _records = Query(filter: #Predicate<IntakeRecord> { $0.medID == id }, sort: \.takenAt, order: .reverse)
    }

    var body: some View {
        Group {
            if gone { Color.bg } else { GoneGuard(model: med) { content } }
        }
        .background(Color.bg)
        .navigationBarBackButtonHidden()
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button { dismiss() } label: {
                    HStack(spacing: 4) { Image(systemName: "chevron.left"); Text("Quay lại") }.font(.title3.weight(.semibold))
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                if !gone { Button("Sửa") { editing = true }.font(.title3.weight(.semibold)) }
            }
        }
    }

    private var content: some View {
        let service = DoseService(context: modelContext)
        let snap = service.snapshot(meds: [med])
        let plan = med.plan(calendar: snap.calendar, times: snap.times)
        let left = snap.remaining(plan)
        let end = snap.lastCoveredDay(plan, now: .now)
        return ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                MedPhoto(data: med.photo, label: med.shownName).frame(height: 220)
                Text(med.shownName).font(.largeTitle.weight(.bold))
                Card {
                    Label("Còn \(left) viên", systemImage: left > 0 ? "checkmark.circle" : "exclamationmark.triangle.fill")
                        .font(.title2.weight(.bold)).foregroundStyle(left > 0 ? Color.okGreen : Color.lowInk)
                    Text(med.scheduleText).font(.title3)
                    if let note = med.note { Text(note).font(.title3.weight(.semibold)) }
                    if PastDoses.isWaiting(med.pastDoses, now: .now) {
                        // Màn để mở qua 0:00 thì dòng này cũng tự mất.
                        TimelineView(.everyMinute) { time in
                            if PastDoses.isWaiting(med.pastDoses, now: time.date) {
                                Label("Lịch mới bắt đầu từ ngày mai. Hôm nay vẫn theo lịch cũ.", systemImage: "calendar")
                                    .font(.title3).foregroundStyle(Color.waitAmber)
                            }
                        }
                    }
                    Text(end.map { "Đủ đến ngày \(dayText($0))" } ?? "Đã hết thuốc").font(.title3).foregroundStyle(Color.ink2)
                    BigButton(title: "Đã mua thêm") { restocking = true }
                }
                spacingCard
                historyCard
                Button { confirmDelete = true } label: {
                    Label("Xoá thuốc", systemImage: "trash")
                        .font(.title2.weight(.semibold)).foregroundStyle(Color.danger)
                        .frame(maxWidth: .infinity, minHeight: 56)
                        .background(Color.dangerBg, in: Capsule())
                        .outlined(Capsule(), color: .danger)
                }
                .buttonStyle(.plain)
                .confirmationDialog("Xoá \(med.shownName)?", isPresented: $confirmDelete, titleVisibility: .visible) {
                    Button("Xoá thuốc", role: .destructive) {
                        gone = true
                        modelContext.delete(med)
                        service.didChange()
                        dismiss()
                    }
                } message: {
                    Text("Thuốc sẽ biến mất khỏi Tủ thuốc và lịch nhắc.")
                }
            }
            .padding(16)
        }
        .sheet(isPresented: $editing) { EditSheet(med: med) }
        .sheet(isPresented: $restocking) { RestockView(med: med) }
    }

    // MARK: - Khi uống gần nhau

    private var spacingCard: some View {
        let hours = med.spacingMinHours
        return Card {
            Text("Khi uống gần nhau").font(.title2.weight(.bold))
            AdaptiveRow {
                choice("Cảnh báo", on: hours != nil) { med.spacingMinHours = hours ?? Self.defaultSpacingHours }
                choice("Không cảnh báo", on: hours == nil) { med.spacingMinHours = nil }
            }
            if let hours {
                let h = Int(hours)
                Text("Cách ít nhất \(h) giờ").font(.title3.weight(.semibold))
                HStack(spacing: 16) {
                    StepSquare(icon: "minus", label: "Bớt một giờ", enabled: h > 1) { med.spacingMinHours = Double(h - 1) }
                    Text("\(h) giờ").font(.title.weight(.bold)).frame(maxWidth: .infinity)
                    StepSquare(icon: "plus", label: "Thêm một giờ", enabled: h < 12) { med.spacingMinHours = Double(h + 1) }
                }
            }
        }
        .onChange(of: med.spacingMinHours) { DoseService(context: modelContext).didChange() }
    }

    private func choice(_ title: String, on: Bool, pick: @escaping () -> Void) -> some View {
        Button(action: pick) {
            Text(title).font(.title3.weight(.bold)).minimumScaleFactor(0.7).lineLimit(1).padding(.horizontal, 8)
            .frame(maxWidth: .infinity, minHeight: 56)
            .chip(on: on, ink: .ink)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    // MARK: - Lịch sử uống

    private var historyCard: some View {
        let recent = Array(records.prefix(10))
        return Card {
            Text("10 lần uống gần nhất").font(.title2.weight(.bold))
            if recent.isEmpty {
                Text("Chưa có lần uống nào").font(.title3).foregroundStyle(Color.ink2)
            }
            ForEach(recent.indices, id: \.self) { i in
                if i > 0 { Divider().overlay(Color.divider) }
                Text(Self.historyLine(recent[i])).font(.title3)
            }
        }
    }

    /// "Thứ Năm 15/10 · Sáng · 12:20"
    static func historyLine(_ r: IntakeRecord) -> String {
        let weekdays = ["Chủ Nhật", "Thứ Hai", "Thứ Ba", "Thứ Tư", "Thứ Năm", "Thứ Sáu", "Thứ Bảy"]
        let cal = Calendar.current
        let c = cal.dateComponents([.weekday, .day, .month], from: r.takenAt)
        let slot = Slot(rawValue: r.slotRaw)?.title ?? ""
        return "\(weekdays[c.weekday! - 1]) \(c.day!)/\(c.month!) · \(slot) · \(hmm(r.takenAt))"
    }
}

/// Sửa tên và số viên từng cữ; lưu một lần khi bấm "Lưu".
private struct EditSheet: View {
    let med: Medication
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var note: String
    @State private var doses: [Slot: Int]
    /// Đang hỏi cữ mới bắt đầu từ khi nào; `askedAt` là lúc bấm "Lưu".
    @State private var question: AddedSlotQuestion?
    @State private var askedAt = Date.now

    init(med: Medication) {
        self.med = med
        _name = State(initialValue: med.name ?? "")
        _note = State(initialValue: med.note ?? "")
        let plan = med.plan(calendar: .current, times: AppSettings.load().times)
        _doses = State(initialValue: Dictionary(uniqueKeysWithValues: plan.slots.map { ($0, plan.pills(at: $0)) }))
    }

    var body: some View {
        GoneGuard(model: med) { content }
    }

    private var content: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("Sửa thuốc").font(.largeTitle.weight(.bold)).padding(.top, 24)
                Text("Tên thuốc").font(.title3).foregroundStyle(Color.ink2)
                TextField("Tên thuốc", text: $name)
                    .font(.title2.weight(.semibold)).padding(16).frame(minHeight: 60)
                    .background(Color.field, in: RoundedRectangle(cornerRadius: 16))
                Text("Uống vào cữ nào?").font(.title3).foregroundStyle(Color.ink2)
                SlotDosePicker(doses: $doses)
                if doses.isEmpty { Text("Chưa chọn cữ nào.").font(.title3).foregroundStyle(Color.danger) }
                NoteField(note: $note)
                BigButton(title: "Lưu", action: trySave)
                .disabled(doses.isEmpty)
                LinkButton(title: "Huỷ") { dismiss() }
            }
            .padding(.horizontal, 16)
        }
        .background(Color.bg)
        .alert(AddedSlotQuestion.title, isPresented: Binding(get: { question != nil }, set: { if !$0 { question = nil } }),
               presenting: question) { _ in
            Button("Từ ngày mai") { save(fromTomorrow: true) }
            Button("Từ hôm nay") { save(fromTomorrow: false) }
            Button("Quay lại", role: .cancel) {}
        } message: { Text($0.message) }
    }

    private var newDoses: [String: Int] { Dictionary(uniqueKeysWithValues: doses.map { ($0.key.rawValue, $0.value) }) }

    private func trySave() {
        askedAt = .now
        let id = med.id
        let records = (try? modelContext.fetch(FetchDescriptor<IntakeRecord>(predicate: #Predicate { $0.medID == id }))) ?? []
        question = AddedSlotQuestion(history: med.pastDoses, current: med.slotDoses, new: newDoses, takenAt: records.map(\.takenAt),
                                     now: askedAt, times: AppSettings.load().times, calendar: .current)
        if question == nil { save(fromTomorrow: nil) }
    }

    private func save(fromTomorrow: Bool?) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        med.name = trimmed.isEmpty ? nil : trimmed
        med.note = NoteField.stored(note)
        med.setSchedule(newDoses, fromTomorrow: fromTomorrow, now: askedAt, times: AppSettings.load().times)
        DoseService(context: modelContext).didChange()
        dismiss()
    }
}
