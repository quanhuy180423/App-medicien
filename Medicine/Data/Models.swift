import Foundation
import MedicineCore
import SwiftData

@Model
final class Prescription {
    var name: String
    var startDate: Date
    var createdAt: Date
    @Relationship(deleteRule: .cascade, inverse: \Medication.prescription) var meds: [Medication] = []

    init(name: String, startDate: Date, createdAt: Date = .now) {
        self.name = name
        self.startDate = startDate
        self.createdAt = createdAt
    }
}

@Model
final class Medication {
    @Attribute(.unique) var id: UUID = UUID()
    var name: String?
    @Attribute(.externalStorage) var photo: Data?
    var pillsPerDose: Int
    var slotsRaw: [String]
    var totalPills: Int
    var startDate: Date
    /// nil ứng với `Spacing.off`.
    var spacingMinHours: Double?
    var prescription: Prescription?

    init(name: String? = nil, photo: Data? = nil, pillsPerDose: Int = 1, slots: Set<Slot>, totalPills: Int,
         startDate: Date, spacingMinHours: Double? = 4) {
        self.name = name
        self.photo = photo
        self.pillsPerDose = pillsPerDose
        self.slotsRaw = Slot.allCases.filter(slots.contains).map(\.rawValue)
        self.totalPills = totalPills
        self.startDate = startDate
        self.spacingMinHours = spacingMinHours
    }

    func plan(calendar: Calendar = .current) -> MedPlan {
        MedPlan(id: id, startDay: DayStamp(startDate, calendar: calendar),
                slots: Set(slotsRaw.compactMap(Slot.init(rawValue:))),
                pillsPerDose: max(pillsPerDose, 1), totalPills: max(totalPills, 0),
                spacing: spacingMinHours.map { .warn(minHours: $0) } ?? .off)
    }

    func displayName(index: Int) -> String {
        let trimmed = (name ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Thuốc \(index + 1)" : trimmed
    }

    /// Tên hiển thị; thuốc không tên được đánh số theo vị trí trong đơn.
    var shownName: String { displayName(index: prescription?.meds.firstIndex(of: self) ?? 0) }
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

enum AppModel {
    /// Dùng chung cho giao diện và intent; không có phương án dự phòng trong bộ nhớ vì sẽ làm mất dữ liệu.
    static let container: ModelContainer = {
        do {
            return try ModelContainer(for: Prescription.self, Medication.self, IntakeRecord.self, DoseSnooze.self)
        } catch {
            fatalError("Không tạo được kho dữ liệu SwiftData: \(error)")
        }
    }()
}
