import Foundation
import MedicineCore
import SwiftData

@Model
final class Prescription {
    /// Id đồng bộ; nil chỉ ở bản ghi từ bản cũ, được cấp một lần bởi `SyncStore.assignMissingIDs`.
    @Attribute(.preserveValueOnDeletion) var syncID: UUID?
    var name: String
    var startDate: Date
    var createdAt: Date
    @Relationship(deleteRule: .cascade, inverse: \Medication.prescription) var meds: [Medication] = []
    @Relationship(deleteRule: .cascade, inverse: \Course.group) var courses: [Course] = []

    init(name: String, startDate: Date, createdAt: Date = .now) {
        self.name = name
        self.startDate = startDate
        self.createdAt = createdAt
        syncID = UUID()
    }

    /// Đợt đang mở; không có thì đợt kết thúc muộn nhất (không theo ngày bắt đầu: "Dùng lại" trước ngày bắt đầu của đợt cũ
    /// tạo đợt mới bắt đầu sớm hơn). Hai đợt cùng mở (hai máy cùng "Dùng lại", AC-39): lấy đợt bắt đầu sớm nhất, hoà thì theo id,
    /// để hai máy cùng chọn một đợt và "kết thúc đợt này" không kết thúc hai đợt khác nhau.
    var currentCourse: Course? {
        liveCourses.filter(\.isOpen).min { ($0.startDate, $0.id.uuidString) < ($1.startDate, $1.id.uuidString) }
            ?? liveCourses.max { ($0.endDate ?? .distantPast) < ($1.endDate ?? .distantPast) }
    }

    /// Nhóm đang dùng: có đợt chưa kết thúc.
    var isActive: Bool { liveCourses.contains(where: \.isOpen) }

    /// Như `Course.liveMeds`: bỏ đợt vừa xoá còn sót trong quan hệ.
    var liveCourses: [Course] { courses.filter { !$0.isGone } }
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
    /// Cũng là id đồng bộ; giữ sau khi xoá để đẩy bia mộ.
    @Attribute(.preserveValueOnDeletion) var id: UUID = UUID()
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
    /// Cũng là id đồng bộ (IntakeRecord trỏ tới bằng `medID`); giữ sau khi xoá để đẩy bia mộ.
    @Attribute(.unique, .preserveValueOnDeletion) var id: UUID = UUID()
    var name: String?
    @Attribute(.externalStorage) var photo: Data?
    /// Số viên mỗi cữ, khoá là `Slot.rawValue`; cữ vắng mặt hoặc 0 là không uống.
    var slotDoses: [String: Int]
    /// JSON `[PastDoses]` (lịch trước các lần sửa); Data để SwiftData tự nâng cấp kho cũ. nil = chưa sửa lần nào.
    var pastDosesData: Data?
    var totalPills: Int
    var startDate: Date
    /// nil ứng với `Spacing.off`.
    var spacingMinHours: Double?
    /// Lời dặn hiện lúc uống: "Sau ăn", "Trước ăn 30 phút"...
    var note: String?
    var prescription: Prescription?
    var course: Course?

    init(name: String? = nil, photo: Data? = nil, slotDoses: [Slot: Int], totalPills: Int,
         startDate: Date, spacingMinHours: Double? = 4, note: String? = nil) {
        self.name = name
        self.photo = photo
        self.slotDoses = Dictionary(uniqueKeysWithValues: slotDoses.map { ($0.key.rawValue, $0.value) })
        self.totalPills = totalPills
        self.startDate = startDate
        self.spacingMinHours = spacingMinHours
        self.note = note
    }

    var pastDoses: [PastDoses] {
        get { pastDosesData.flatMap { try? JSONDecoder().decode([PastDoses].self, from: $0) } ?? [] }
        set { pastDosesData = newValue.isEmpty ? nil : try? JSONEncoder().encode(newValue) }
    }

    /// Mọi lần người dùng đổi cữ/số viên đi qua đây để ngày cũ không bị tính theo lịch mới (AC-132).
    func setSchedule(_ doses: [String: Int], fromTomorrow: Bool?, now: Date, calendar: Calendar = .current, times: SlotTimes) {
        pastDoses = PastDoses.applying(pastDoses, current: slotDoses, new: doses, fromTomorrow: fromTomorrow, at: now,
                                       times: times, calendar: calendar)
        slotDoses = doses
    }

    /// Lịch bắt đầu từ cữ chưa tới giờ đầu tiên; đợt đã kết thúc thì dừng ở cữ cuối cùng đã tới giờ lúc kết thúc.
    func plan(calendar: Calendar, times: SlotTimes) -> MedPlan {
        MedPlan(id: id, slotDoses: slotDoses, past: pastDoses, totalPills: max(totalPills, 0), startDate: startDate,
                endDate: course?.endDate, spacing: spacingMinHours.map { .warn(minHours: $0) } ?? .off,
                calendar: calendar, times: times)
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
    var shownName: String { displayName(index: (course?.liveMeds ?? prescription?.liveMeds)?.firstIndex(of: self) ?? 0) }
}

@Model
final class IntakeRecord {
    @Attribute(.preserveValueOnDeletion) var syncID: UUID?
    var medID: UUID
    var dayID: String
    var slotRaw: String
    var takenAt: Date
    var pills: Int
    /// true: bản ghi đến từ máy khác qua đồng bộ. nil/false (cả dữ liệu cũ): do máy này tạo. "Hoàn tác" ưu tiên xoá bản của máy này.
    var fromSync: Bool?

    init(medID: UUID, key: DoseKey, takenAt: Date, pills: Int) {
        self.medID = medID
        self.dayID = key.day.id
        self.slotRaw = key.slot.rawValue
        self.takenAt = takenAt
        self.pills = pills
        syncID = UUID()
    }
}

@Model
final class DoseSnooze {
    @Attribute(.preserveValueOnDeletion) var syncID: UUID?
    var dayID: String
    var slotRaw: String
    var until: Date

    init(key: DoseKey, until: Date) {
        self.dayID = key.day.id
        self.slotRaw = key.slot.rawValue
        self.until = until
        syncID = UUID()
    }
}

@Model
final class SkipRecord {
    @Attribute(.preserveValueOnDeletion) var syncID: UUID?
    var dayID: String
    var slotRaw: String
    var at: Date

    init(key: DoseKey, at: Date) {
        self.dayID = key.day.id
        self.slotRaw = key.slot.rawValue
        self.at = at
        syncID = UUID()
    }
}

extension Course {
    /// `meds` còn giữ thuốc vừa xoá cho tới khi SwiftData làm mới quan hệ: đọc thuộc tính của nó sẽ văng app. Giao diện luôn dùng cái này.
    var liveMeds: [Medication] { meds.live }
}

extension Prescription {
    var liveMeds: [Medication] { meds.live }
}

private extension [Medication] {
    /// Quan hệ SwiftData không giữ thứ tự: sắp cố định để "Thuốc N" không đổi giữa các lần mở và khớp máy người thân.
    var live: [Medication] {
        filter { !$0.isGone }.sorted { ($0.startDate, $0.id.uuidString) < ($1.startDate, $1.id.uuidString) }
    }
}

extension PersistentModel {
    /// Đã bị xoá (từ giao diện hay do đồng bộ): đọc thuộc tính của nó sẽ văng app ("backing data was detached").
    /// View giữ model qua lần xoá phải kiểm cái này trước khi đọc, vì SwiftUI có thể chạy lại `body` của view con
    /// với model đã xoá trước khi view cha kịp bỏ nó khỏi danh sách.
    var isGone: Bool { isDeleted || modelContext == nil }
}

enum AppModel {
    /// Dùng chung cho giao diện và intent; không có phương án dự phòng trong bộ nhớ vì sẽ làm mất dữ liệu.
    static let container: ModelContainer = {
        do {
            let container = try ModelContainer(for: Prescription.self, Course.self, Medication.self, IntakeRecord.self,
                                               DoseSnooze.self, SkipRecord.self,
                                               configurations: ModelConfiguration(groupContainer: storeLocation))
            // Trước mọi lần đọc (kể cả intent chạy khi chưa mở giao diện): thuốc chưa có đợt bị coi là ngưng, sẽ tắt nhầm báo thức.
            DoseService(context: container.mainContext).ensureCourses()
            SyncStore.assignMissingIDs(container.mainContext)
            return container
        } catch {
            fatalError("Không tạo được kho dữ liệu SwiftData: \(error)")
        }
    }()

    /// Có App Group (cho widget) thì SwiftData mặc định chuyển kho vào đó. Trên iOS 26.5 nó tự chép kho cũ sang, nhưng tài liệu
    /// không cam kết; chép hỏng là mất lịch sử uống và huỷ hết báo thức. Nên kho ở nguyên chỗ riêng của app, trừ máy đã
    /// dùng kho trong App Group.
    private static var storeLocation: ModelConfiguration.GroupContainer {
        let shared = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: "group.huytrinh.Medicine")?
            .appending(path: "Library/Application Support/default.store")
        return shared.map { FileManager.default.fileExists(atPath: $0.path) } == true ? .automatic : .none
    }
}
