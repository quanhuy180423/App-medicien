import MedicineCore
import SwiftData
import SwiftUI

/// "Dùng lại": chọn số ngày hoặc số liều, giữ lịch cũ hoặc 2, 3 liều/ngày; hiện tóm tắt rồi mở đợt mới.
struct ReuseSheet: View {
    let group: Prescription
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Environment(AppRouter.self) private var router
    @State private var byDays = true
    @State private var days = 5
    @State private var doses = 10
    /// nil: giữ lịch lần trước.
    @State private var perDay: Int?
    @State private var started = false
    @Query private var care: [CareRecord]

    private var previous: [Medication] { group.currentCourse?.liveMeds ?? [] }
    private var slots: [Slot] { DoseService.reuseSlots(previous, perDay: perDay) }
    private var total: Int { byDays ? ReuseMath.doses(days: days, perDay: slots.count) : doses }

    var body: some View {
        GoneGuard(model: group) { content }
    }

    private var content: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    ForEach(previous) { MedicineWarnings(name: $0.name ?? "", person: $0.person, editing: $0.id) }
                    ForEach(previous) { med in
                        if let day = care.expiries[med.id], let notice = ExpiryNotice(day, today: DayStamp(.now, calendar: .current)) {
                            ExpiryLabel(notice: notice, name: med.shownName)
                        }
                    }
                    Text("Uống lại bao lâu?").font(.title.weight(.bold))
                    CapsuleChoice(options: [(tr("Theo số ngày"), true), (tr("Theo số liều"), false)], selection: $byDays)
                    HStack(spacing: 12) {
                        StepSquare(icon: "minus", label: byDays ? tr("Bớt một ngày") : tr("Bớt một liều"), enabled: value > 1) { value -= 1 }
                        Text(byDays ? "\(days) ngày" : "\(doses) liều").font(.title.weight(.bold)).frame(maxWidth: .infinity)
                            .minimumScaleFactor(0.6).lineLimit(1)
                        StepSquare(icon: "plus", label: byDays ? tr("Thêm một ngày") : tr("Thêm một liều"), enabled: value < limit) { value += 1 }
                    }
                    Text("Mỗi ngày uống thế nào?").font(.title2.weight(.bold))
                    CapsuleChoice(options: [(tr("Như cũ"), nil), (tr("2 liều/ngày"), 2), (tr("3 liều/ngày"), 3)], selection: $perDay)
                    Text(summary).font(.title3.weight(.semibold)).padding(16)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.field, in: RoundedRectangle(cornerRadius: 16))
                    BigButton(title: tr("Bắt đầu dùng lại")) {
                        guard !started else { return }
                        started = true
                        _ = DoseService(context: modelContext).reuse(group, doses: total, perDay: perDay)
                        dismiss()
                        router.tab = .cabinet
                    }
                    .disabled(started)
                }
                .padding(16)
            }
            .background(Color.bg)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Huỷ") { dismiss() }.font(.title3.weight(.semibold)) }
            }
        }
    }

    /// Ô số đang sửa; số ngày 1…60, số liều 1…180 (số liều 0 làm `ReuseMath.lastKey` dừng).
    private var value: Int {
        get { byDays ? days : doses }
        nonmutating set { if byDays { days = newValue } else { doses = newValue } }
    }
    private var limit: Int { byDays ? 60 : 180 }

    /// "10 liều, uống đến hết ngày 21/10. Cần: Paracetamol 10 viên, Vitamin C 10 viên."
    private var summary: String {
        let settings = AppSettings.load()
        let cal = Calendar.current
        let start = DoseKey.firstStarting(atOrAfter: .now, times: settings.times, calendar: cal)
        let last = ReuseMath.lastKey(from: start, slots: slots, doses: total, calendar: cal)
        let need = previous.map {
            tr("\($0.shownName) \(DoseService.reusePills($0, doses: total, slots: slots, keep: perDay == nil, now: .now, times: settings.times)) viên")
        }.joined(separator: ", ")
        let kept = previous.filter { perDay == nil || $0.rule != nil }.map { tr("\n\($0.shownName) giữ lịch cũ: \($0.scheduleText).") }.joined()
        return tr("\(total) liều, uống đến hết ngày \(last.day.dm).") + (need.isEmpty ? "" : tr(" Cần: \(need).")) + kept
    }
}
