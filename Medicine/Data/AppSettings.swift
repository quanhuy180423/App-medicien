import Foundation
import MedicineCore

struct AppSettings: Codable {
    var times: SlotTimes = .standard
    var lowStockDays = 3

    private static let key = "appSettings"

    static func load() -> AppSettings {
        UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(AppSettings.self, from: $0) } ?? AppSettings()
    }

    func save() {
        guard let data = try? JSONEncoder().encode(self) else { return assertionFailure("AppSettings encode failed") }
        UserDefaults.standard.set(data, forKey: Self.key)
    }
}
