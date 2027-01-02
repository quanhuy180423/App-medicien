import Foundation
import MedicineCore
import SwiftData

extension DoseService {
    /// Báo cáo của một người, gồm sổ sức khoẻ và thuốc khi cần của chính người đó.
    /// Đọc lỗi thì ném ra: báo cáo cho bác sĩ không được rỗng hay thiếu vì lỗi.
    func doctorReport(days: Int, of who: String, now: Date = .now) throws -> DoctorReport {
        // Theo nhóm rồi theo tên, "số 2" trước "số 10".
        let meds = try context.fetch(FetchDescriptor<Medication>()).filter { ($0.person ?? "") == who }.sorted {
            let (a, b) = ($0.course?.group?.createdAt ?? .distantPast, $1.course?.group?.createdAt ?? .distantPast)
            return a == b ? $0.shownName.localizedStandardCompare($1.shownName) == .orderedAscending : a < b
        }
        return try DoctorReport(snapshot: loadSnapshot(meds: meds),
                                current: meds.filter { $0.course?.isOpen == true }.map { (id: $0.id, name: $0.shownName) },
                                days: days, now: now, readings: care(HealthReading.self).filter { $0.value.belongs(to: who) }.map { ($0.date, $0.value) },
                                relief: care(ReliefDose.self).filter { $0.value.belongs(to: who) }.map { ($0.date, $0.value) }, mmol: UserDefaults.standard.bool(forKey: "glucoseMmol"))
    }
}
