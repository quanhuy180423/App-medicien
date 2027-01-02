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
    @State private var datingBox = false
    @State private var pausing = false
    @State private var resumedNote: String?
    @State private var resumeFailed = false
    @Query private var care: [CareRecord]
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
                if let person = med.person { Text(People.title(tr("Thuốc"), of: person)).font(.title2.weight(.bold)) }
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
                    BigButton(title: tr("Đã mua thêm")) { restocking = true }
                }
                expiryCard(covered: end, today: DayStamp(.now, calendar: snap.calendar))
                if med.course?.isOpen == true { pauseCard(service) }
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
        .sheet(isPresented: $pausing) {
            PauseSheet(name: med.shownName, current: med.pausedUntil) { service.pause(med, until: $0) }
        }
        .alert("Chưa lưu được", isPresented: $resumeFailed) { Button("Đóng", role: .cancel) {} } message: { Text("Thuốc vẫn đang tạm ngưng. Hãy thử lại.") }
        .sheet(isPresented: $datingBox) {
            ExpirySheet(current: care.expiries[med.id]) { service.saveExpiry($0, of: med.id) }
        }
    }

    // MARK: - Hạn dùng

    private func expiryCard(covered: DayStamp?, today: DayStamp) -> some View {
        let day = care.expiries[med.id]
        return Card {
            Text("Hạn dùng").font(.title2.weight(.bold))
            if let day {
                Text("Đến hết ngày \(day.dmy)").font(.title3)
                if let notice = ExpiryNotice(day, covered: covered, today: today) { ExpiryLabel(notice: notice) }
            } else {
                Text("Ghi ngày hết hạn trên hộp, app sẽ nhắc trước 2 tuần.").font(.title3).foregroundStyle(Color.ink2)
            }
            SecondaryButton(title: day == nil ? tr("Ghi hạn dùng") : tr("Đổi hạn dùng"), icon: "calendar") { datingBox = true }
        }
    }

    // MARK: - Tạm ngưng

    private func pauseCard(_ service: DoseService) -> some View {
        let until = med.pausedUntil
        return Card(tint: until == nil ? .white : .lowBg) {
            Text(tr("title.pause", "Tạm ngưng")).font(.title2.weight(.bold))
            if let until {
                Label("Đang tạm ngưng, app không nhắc thuốc này. Uống lại từ ngày \(until.dmy).", systemImage: "pause.circle.fill")
                    .font(.title3.weight(.bold)).foregroundStyle(Color.lowInk)
                SecondaryButton(title: tr("Uống lại từ bây giờ"), icon: "play") { resume(service) }
                SecondaryButton(title: tr("Đổi ngày uống lại"), icon: "calendar") { pausing = true }
            } else {
                if let resumedNote { Label(resumedNote, systemImage: "checkmark.circle").font(.title3.weight(.bold)).foregroundStyle(Color.okGreen) }
                Text("Bác sĩ dặn nghỉ thuốc này vài hôm? Chọn ngày uống lại, tới ngày đó app tự nhắc tiếp.").font(.title3).foregroundStyle(Color.ink2)
                SecondaryButton(title: tr("Tạm ngưng thuốc này"), icon: "pause") { pausing = true }
            }
        }
    }

    /// Cữ đã tới giờ lúc bấm có thể không được nhắc nữa, nên nói rõ cữ tiếp theo thay vì để người dùng chờ chuông.
    private func resume(_ service: DoseService) {
        guard service.pause(med, until: nil) else { resumeFailed = true; return }
        let snap = service.snapshot()
        let next = snap.meds.first { $0.id == med.id }.flatMap { snap.nextDose(of: $0, now: .now) }
        resumedNote = tr("Đã bật nhắc lại.") + (next.map { tr(" Cữ tiếp theo: \($0.slot.title) \(weekdayDayText($0.day, calendar: .current)).") } ?? "")
        AccessibilityNotification.Announcement(resumedNote!).post()
    }

    // MARK: - Khi uống gần nhau

    private var spacingCard: some View {
        let hours = med.spacingMinHours
        return Card {
            Text("Khi uống gần nhau").font(.title2.weight(.bold))
            AdaptiveRow {
                choice(tr("Cảnh báo"), on: hours != nil) { med.spacingMinHours = hours ?? Self.defaultSpacingHours }
                choice(tr("Không cảnh báo"), on: hours == nil) { med.spacingMinHours = nil }
            }
            if let hours {
                let h = Int(hours)
                Text("Cách ít nhất \(h) giờ").font(.title3.weight(.semibold))
                HStack(spacing: 16) {
                    StepSquare(icon: "minus", label: tr("Bớt một giờ"), enabled: h > 1) { med.spacingMinHours = Double(h - 1) }
                    Text("\(h) giờ").font(.title.weight(.bold)).frame(maxWidth: .infinity)
                    StepSquare(icon: "plus", label: tr("Thêm một giờ"), enabled: h < 12) { med.spacingMinHours = Double(h + 1) }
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
        let cal = Calendar.current
        let c = cal.dateComponents([.weekday], from: r.takenAt)
        let slot = Slot(rawValue: r.slotRaw)?.title ?? ""
        return "\(DayRule.weekdayName(c.weekday!)) \(DayStamp(r.takenAt, calendar: cal).dm) · \(slot) · \(hmm(r.takenAt))"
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
    @State private var rule: DayRule?
    /// Đang hỏi cữ mới bắt đầu từ khi nào; `askedAt` là lúc bấm "Lưu".
    @State private var question: AddedSlotQuestion?
    @State private var askedAt = Date.now

    init(med: Medication) {
        self.med = med
        _name = State(initialValue: med.name ?? "")
        _note = State(initialValue: med.note ?? "")
        let plan = med.plan(calendar: .current, times: AppSettings.load().times)
        _doses = State(initialValue: Dictionary(uniqueKeysWithValues: plan.slots.map { ($0, plan.pills(at: $0)) }))
        _rule = State(initialValue: med.rule)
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
                MedicineWarnings(name: name, person: med.person, editing: med.id)
                Text("Uống ngày nào?").font(.title3).foregroundStyle(Color.ink2)
                DayRulePicker(rule: $rule)
                Text("Uống vào cữ nào?").font(.title3).foregroundStyle(Color.ink2)
                SlotDosePicker(doses: $doses)
                if doses.isEmpty { Text("Chưa chọn cữ nào.").font(.title3).foregroundStyle(Color.danger) }
                NoteField(note: $note)
                BigButton(title: tr("Lưu"), action: trySave)
                .disabled(doses.isEmpty || rule?.isValid == false)
                LinkButton(title: tr("Huỷ")) { dismiss() }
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

    private var newDoses: [String: Int] { DayRule.schedule(doses, rule) }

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
