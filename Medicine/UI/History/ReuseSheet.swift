import MedicineCore
import SwiftData
import SwiftUI

/// "Dùng lại": chọn số ngày hoặc số liều, 2 hoặc 3 liều/ngày; hiện tóm tắt rồi mở đợt mới.
struct ReuseSheet: View {
    let group: Prescription
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Environment(AppRouter.self) private var router
    @State private var byDays = true
    @State private var days = 5
    @State private var doses = 10
    @State private var perDay = 2
    @State private var started = false

    private var previous: [Medication] { group.currentCourse?.liveMeds ?? [] }
    private var total: Int { byDays ? ReuseMath.doses(days: days, perDay: perDay) : doses }

    var body: some View {
        GoneGuard(model: group) { content }
    }

    private var content: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text("Uống lại bao lâu?").font(.title.weight(.bold))
                    CapsuleChoice(options: [("Theo số ngày", true), ("Theo số liều", false)], selection: $byDays)
                    HStack(spacing: 12) {
                        StepSquare(icon: "minus", label: byDays ? "Bớt một ngày" : "Bớt một liều", enabled: value > 1) { value -= 1 }
                        Text(byDays ? "\(days) ngày" : "\(doses) liều").font(.title.weight(.bold)).frame(maxWidth: .infinity)
                            .minimumScaleFactor(0.6).lineLimit(1)
                        StepSquare(icon: "plus", label: byDays ? "Thêm một ngày" : "Thêm một liều", enabled: value < limit) { value += 1 }
                    }
                    CapsuleChoice(options: [("2 liều/ngày", 2), ("3 liều/ngày", 3)], selection: $perDay)
                    Text(summary).font(.title3.weight(.semibold)).padding(16)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.field, in: RoundedRectangle(cornerRadius: 16))
                    BigButton(title: "Bắt đầu dùng lại") {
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
        let last = ReuseMath.lastKey(from: start, slots: ReuseMath.slots(perDay: perDay), doses: total, calendar: cal)
        let need = previous.map { "\($0.shownName) \(total * max($0.slotDoses.values.max() ?? 1, 1)) viên" }.joined(separator: ", ")
        return "\(total) liều, uống đến hết ngày \(last.day.day)/\(last.day.month)." + (need.isEmpty ? "" : " Cần: \(need).")
    }
}
