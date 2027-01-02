import MedicineCore
import SwiftData
import SwiftUI

/// Cảnh báo theo tên thuốc sắp thêm hoặc đang sửa: dị ứng trong Thẻ khẩn cấp, cùng hoạt chất với thuốc đang dùng.
/// Không khớp thì không hiện gì, không nói là an toàn.
struct MedicineWarnings: View {
    let name: String
    /// Thuốc của ai, nil = chủ máy: chỉ so với thẻ khẩn cấp và thuốc của chính người đó.
    var person: String?
    /// Chính thuốc đang sửa, để không so với nó.
    var editing: UUID?
    @Query private var records: [CareRecord]
    @Query private var meds: [Medication]
    @Query private var courses: [Course]

    var body: some View {
        let _ = courses.count
        let shown = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if let allergy = records.card(of: person ?? "")?.allergyWarning(for: shown, of: person ?? "") { warning(allergy) }
        ForEach(MedOverlap.find(shown, among: others).map { $0.message(for: shown) }, id: \.self) { warning($0) }
    }

    /// Thuốc của các đợt đang mở của người đó và thuốc khi cần.
    private var others: [String] {
        meds.filter { !$0.isGone && $0.id != editing && $0.person == person && $0.course.map { !$0.isGone && $0.isOpen } == true }.compactMap(\.name)
            + records.care(ReliefMed.self, of: person ?? "").filter { $0.id != editing }.map(\.value.name)
    }

    private func warning(_ text: String) -> some View {
        Card(tint: .dangerBg) {
            Label(text, systemImage: "exclamationmark.triangle.fill").font(.title3.weight(.bold)).foregroundStyle(Color.danger)
        }
    }
}
