import MedicineCore
import SwiftData
import SwiftUI

/// Biểu ngữ "hai thuốc cùng tên trong một cữ" (AC-131), dùng chung cho Hôm nay và Tủ thuốc.
struct SameNameWarnings: View {
    @Query private var meds: [Medication]
    // @Query này để thẻ cập nhật khi một đợt kết thúc.
    @Query private var courses: [Course]
    // "Đã hiểu": khoá (tên, cữ) → thuốc lúc bấm; chỉ trên máy này, lưu qua lần mở lại.
    @AppStorage("sameNameDismissed") private var blob: Data?

    var body: some View {
        let _ = courses.count
        let dismissed = blob.flatMap { try? JSONDecoder().decode([String: Set<UUID>].self, from: $0) } ?? [:]
        let inUse = meds.filter { !$0.isGone && $0.course.map { !$0.isGone && $0.isOpen } == true }
        let found = SameNameMeds.find(inUse.map { med in
            (med.id, med.name, Set(Slot.allCases.filter { med.slotDoses[$0.rawValue, default: 0] >= 1 }))
        })
        ForEach(found.filter { !$0.isDismissed(dismissed) }) { same in
            Card(tint: .dangerBg) {
                Label(same.message, systemImage: "exclamationmark.triangle.fill")
                    .font(.title3.weight(.bold)).foregroundStyle(Color.danger)
                    .accessibilityLabel("Cảnh báo: \(same.message)")
                SecondaryButton(title: "Đã hiểu") { blob = try? JSONEncoder().encode(same.dismissing(dismissed)) }
            }
        }
    }
}
