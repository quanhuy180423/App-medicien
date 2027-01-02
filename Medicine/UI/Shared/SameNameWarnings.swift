import MedicineCore
import SwiftData
import SwiftUI

/// Biểu ngữ "hai thuốc cùng tên trong một cữ" (AC-131), "hai thuốc cùng hoạt chất" và "thuốc đang dùng nằm trong mục dị ứng", dùng chung cho Hôm nay và Tủ thuốc.
struct SameNameWarnings: View {
    @Query private var meds: [Medication]
    // @Query này để thẻ cập nhật khi một đợt kết thúc.
    @Query private var courses: [Course]
    @Query private var records: [CareRecord]
    // "Đã hiểu": khoá (tên, cữ) → thuốc lúc bấm; chỉ trên máy này, lưu qua lần mở lại.
    @AppStorage("sameNameDismissed") private var blob: Data?

    var body: some View {
        let _ = courses.count
        let dismissed = blob.flatMap { try? JSONDecoder().decode([String: Set<UUID>].self, from: $0) } ?? [:]
        let inUse = meds.filter { !$0.isGone && $0.course.map { !$0.isGone && $0.isOpen } == true }
        // Hai người cùng uống một loại thuốc không phải là uống trùng.
        let perPerson = Dictionary(grouping: inUse) { $0.person ?? "" }.sorted { $0.key < $1.key }
        let found = perPerson.flatMap { SameNameMeds.find($0.value.map { med in
            (med.id, med.name, Set(Slot.allCases.filter { med.slotDoses[$0.rawValue, default: 0] >= 1 }))
        }, of: $0.key) }
        let overlaps = perPerson.flatMap { OverlapMeds.find($0.value.map { ($0.id, $0.name) }, of: $0.key) }
        // Ghi dị ứng SAU khi đã thêm thuốc thì các màn thêm và sửa không còn dịp nhắc.
        ForEach(allergies(inUse).filter { dismissed[$0.id] == nil }, id: \.id) { hit in
            card(hit.text) { blob = try? JSONEncoder().encode(dismissed.merging([hit.id: []]) { $1 }) }
        }
        ForEach(found.filter { !$0.isDismissed(dismissed) }) { same in
            card(same.message) { blob = try? JSONEncoder().encode(same.dismissing(dismissed)) }
        }
        ForEach(overlaps.filter { dismissed[$0.id].map($0.medIDs.isSubset) != true }, id: \.medIDs) { pair in
            card(pair.message) { blob = try? JSONEncoder().encode(dismissed.merging([pair.id: pair.medIDs]) { $1 }) }
        }
    }

    /// Khoá "Đã hiểu" là chính câu cảnh báo: đổi tên thuốc hay sửa mục dị ứng thì nhắc lại.
    private func allergies(_ inUse: [Medication]) -> [(id: String, text: String)] {
        let relief = records.care(ReliefMed.self).map(\.value)
        return People.sorted(inUse.map(\.person) + relief.map(\.person)).flatMap { who -> [(id: String, text: String)] in
            guard let card = records.card(of: who) else { return [] }
            let names = Set(inUse.filter { ($0.person ?? "") == who }.compactMap(\.name) + relief.filter { $0.belongs(to: who) }.map(\.name))
            return names.sorted().compactMap { name in card.allergyWarning(for: name, of: who).map { ("allergy|" + $0, $0) } }
        }
    }

    private func card(_ message: String, understood: @escaping () -> Void) -> some View {
        Card(tint: .dangerBg) {
            Label(message, systemImage: "exclamationmark.triangle.fill")
                .font(.title3.weight(.bold)).foregroundStyle(Color.danger)
                .accessibilityLabel("Cảnh báo: \(message)")
            SecondaryButton(title: tr("Đã hiểu"), action: understood)
        }
    }
}
