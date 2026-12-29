import Foundation
import MedicineCore

struct AppSettings: Codable {
    var times: SlotTimes = .standard
    var lowStockDays = 3
    var reminder: ReminderRule = .standard

    private static let key = "appSettings"
    private static let intervals: [TimeInterval] = [300, 600, 900]

    init() {}

    /// `decodeIfPresent` để settings lưu từ bản trước (chưa có `reminder`) vẫn đọc được.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        times = try c.decodeIfPresent(SlotTimes.self, forKey: .times) ?? times
        lowStockDays = try c.decodeIfPresent(Int.self, forKey: .lowStockDays) ?? lowStockDays
        reminder = try c.decodeIfPresent(ReminderRule.self, forKey: .reminder) ?? reminder
    }

    /// Giá trị ngoài phạm vi cho phép được kéo về giá trị gần nhất hợp lệ.
    func clamped() -> AppSettings {
        var s = self
        s.reminder.interval = Self.intervals.min { abs($0 - reminder.interval) < abs($1 - reminder.interval) }!
        s.reminder.maxRings = min(max(reminder.maxRings, 2), 5)
        s.lowStockDays = min(max(lowStockDays, 1), 10)
        return s
    }

    static func load() -> AppSettings {
        (UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(AppSettings.self, from: $0) } ?? AppSettings()).clamped()
    }

    /// `fromSync`: giờ cữ kéo từ server, không đánh dấu cần đẩy lại.
    func save(fromSync: Bool = false) {
        guard let data = try? JSONEncoder().encode(clamped()) else { return assertionFailure("AppSettings encode failed") }
        if !fromSync, Self.load().times != times { UserDefaults.standard.set(true, forKey: SyncEngine.slotTimesDirtyKey) }
        UserDefaults.standard.set(data, forKey: Self.key)
    }
}
