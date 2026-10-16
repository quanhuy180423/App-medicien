import Foundation
import MedicineCore
import SwiftData

@Model
final class Prescription {
    var name: String
    var startDate: Date
    var createdAt: Date
    @Relationship(deleteRule: .cascade, inverse: \Medication.prescription) var meds: [Medication] = []
    @Relationship(deleteRule: .cascade, inverse: \Course.group) var courses: [Course] = []

    init(name: String, startDate: Date, createdAt: Date = .now) {
        self.name = name
        self.startDate = startDate
        self.createdAt = createdAt
    }

    /// Đợt đang mở; không có thì đợt kết thúc muộn nhất. Không theo ngày bắt đầu: "Dùng lại" trước ngày bắt đầu của đợt cũ
    /// tạo đợt mới bắt đầu sớm hơn.
    var currentCourse: Course? {
        courses.first(where: \.isOpen) ?? courses.max { ($0.endDate ?? .distantPast) < ($1.endDate ?? .distantPast) }
    }

    /// Nhóm đang dùng: có đợt chưa kết thúc.
    var isActive: Bool { courses.contains(where: \.isOpen) }
}

enum CourseEnd: String {
    case cured, stopped

    var title: String {
        switch self {
        case .cured: "Hết bệnh"
        case .stopped: "Ngưng thuốc"
        }
    }
}

/// Một lần dùng của nhóm; thuốc của đợt đã kết thúc không còn xếp lịch.
@Model
final class Course {
    var id: UUID = UUID()
    var startDate: Date
    var endDate: Date?
    var endReasonRaw: String?
    var autoClosed: Bool = false
    var rating: Int?
    var note: String?
    /// Chỉ có ở đợt tạo bằng "Dùng lại".
    var plannedDoses: Int?
    var ratingDismissed: Bool = false
    var group: Prescription?
    @Relationship(inverse: \Medication.course) var meds: [Medication] = []

    init(startDate: Date, plannedDoses: Int? = nil) {
        self.startDate = startDate
        self.plannedDoses = plannedDoses
    }

    var isOpen: Bool { endDate == nil }
}

@Model
final class Medication {
    @Attribute(.unique) var id: UUID = UUID()
    var name: String?
    @Attribute(.externalStorage) var photo: Data?
    /// Số viên mỗi cữ, khoá là `Slot.rawValue`; cữ vắng mặt hoặc 0 là không uống.
    var slotDoses: [String: Int]
    var totalPills: Int
    var startDate: Date
    /// nil ứng với `Spacing.off`.
    var spacingMinHours: Double?
    var prescription: Prescription?
    var course: Course?

    init(name: String? = nil, photo: Data? = nil, slotDoses: [Slot: Int], totalPills: Int,
         startDate: Date, spacingMinHours: Double? = 4) {
        self.name = name
        self.photo = photo
        self.slotDoses = Dictionary(uniqueKeysWithValues: slotDoses.map { ($0.key.rawValue, $0.value) })
        self.totalPills = totalPills
        self.startDate = startDate
        self.spacingMinHours = spacingMinHours
    }

    /// Lịch bắt đầu từ cữ chưa tới giờ đầu tiên; đợt đã kết thúc thì dừng ở cữ cuối cùng đã tới giờ lúc kết thúc.
    func plan(calendar: Calendar, times: SlotTimes) -> MedPlan {
        let doses = Dictionary(uniqueKeysWithValues: slotDoses.compactMap { raw, n in
            Slot(rawValue: raw).map { ($0, min(max(n, 0), 6)) }
        })
        return MedPlan(id: id, startDay: DayStamp(startDate, calendar: calendar),
                       startKey: .firstStarting(atOrAfter: startDate, times: times, calendar: calendar),
                       endKey: course?.endDate.map { .lastStarting(atOrBefore: $0, times: times, calendar: calendar) },
                       doses: doses, totalPills: max(totalPills, 0), spacing: spacingMinHours.map { .warn(minHours: $0) } ?? .off)
    }

    /// "Trưa 1 viên, tối 1 viên"
    var scheduleText: String {
        let p = plan(calendar: .current, times: AppSettings.load().times)
        let text = Slot.allCases.filter { p.pills(at: $0) >= 1 }
            .map { "\($0.title.lowercased()) \(p.pills(at: $0)) viên" }.joined(separator: ", ")
        return text.prefix(1).uppercased() + text.dropFirst()
    }

    func displayName(index: Int) -> String {
        let trimmed = (name ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Thuốc \(index + 1)" : trimmed
    }

    /// Tên hiển thị; thuốc không tên được đánh số theo vị trí trong đợt (bản sao "Dùng lại" không đếm thuốc đợt cũ).
    var shownName: String { displayName(index: (course?.meds ?? prescription?.meds)?.firstIndex(of: self) ?? 0) }
}

@Model
final class IntakeRecord {
    var medID: UUID
    var dayID: String
    var slotRaw: String
    var takenAt: Date
    var pills: Int

    init(medID: UUID, key: DoseKey, takenAt: Date, pills: Int) {
        self.medID = medID
        self.dayID = key.day.id
        self.slotRaw = key.slot.rawValue
        self.takenAt = takenAt
        self.pills = pills
    }
}

@Model
final class DoseSnooze {
    var dayID: String
    var slotRaw: String
    var until: Date

    init(key: DoseKey, until: Date) {
        self.dayID = key.day.id
        self.slotRaw = key.slot.rawValue
        self.until = until
    }
}

@Model
final class SkipRecord {
    var dayID: String
    var slotRaw: String
    var at: Date

    init(key: DoseKey, at: Date) {
        self.dayID = key.day.id
        self.slotRaw = key.slot.rawValue
        self.at = at
    }
}

enum AppModel {
    /// Dùng chung cho giao diện và intent; không có phương án dự phòng trong bộ nhớ vì sẽ làm mất dữ liệu.
    static let container: ModelContainer = {
        do {
            let container = try ModelContainer(for: Prescription.self, Course.self, Medication.self, IntakeRecord.self,
                                               DoseSnooze.self, SkipRecord.self)
            // Trước mọi lần đọc (kể cả intent chạy khi chưa mở giao diện): thuốc chưa có đợt bị coi là ngưng, sẽ tắt nhầm báo thức.
            DoseService(context: container.mainContext).ensureCourses()
            return container
        } catch {
            fatalError("Không tạo được kho dữ liệu SwiftData: \(error)")
        }
    }()
}
