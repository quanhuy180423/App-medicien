import Foundation
import MedicineCore
import SwiftData

extension DoseService {
    /// Đọc lỗi thì ném ra: báo cáo cho bác sĩ không được rỗng hay thiếu vì lỗi.
    func doctorReport(days: Int, now: Date = .now) throws -> DoctorReport {
        // Theo nhóm rồi theo tên, "số 2" trước "số 10".
        let meds = try context.fetch(FetchDescriptor<Medication>()).sorted {
            let (a, b) = ($0.course?.group?.createdAt ?? .distantPast, $1.course?.group?.createdAt ?? .distantPast)
            return a == b ? $0.shownName.localizedStandardCompare($1.shownName) == .orderedAscending : a < b
        }
        return try DoctorReport(snapshot: loadSnapshot(meds: meds),
                                current: meds.filter { $0.course?.isOpen == true }.map { (id: $0.id, name: $0.shownName) },
                                days: days, now: now)
    }
}
