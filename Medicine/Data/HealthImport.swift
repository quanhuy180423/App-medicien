import Foundation
import HealthKit
import MedicineCore

/// Lấy huyết áp, đường huyết, cân nặng từ Apple Health (máy đo Bluetooth hay ghi vào đó). Chỉ đọc, chỉ khi người dùng bấm nút. Apple Health trên máy là của chủ máy.
enum HealthImport {
    static var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    /// Đã từng lấy được huyết áp, tức là chắc chắn đã được phép đọc.
    static var hasReadPressure: Bool { anchor("pressure") != nil }

    private static let store = HKHealthStore()
    private static let high = HKQuantityType(.bloodPressureSystolic), low = HKQuantityType(.bloodPressureDiastolic)
    private static let glucose = HKQuantityType(.bloodGlucose), weight = HKQuantityType(.bodyMass)
    private static let note = tr("Từ Apple Health")

    /// Lưu các số đo mới trong 30 ngày, trả về số bản đã lưu và số đo cần khuyên ngay; nil khi không lưu được vào máy.
    /// Nhớ chỗ đã đọc, nên số người dùng đã xoá khỏi sổ không quay lại ở lần bấm sau.
    static func run(into service: DoseService) async throws -> (count: Int, urgent: [HealthReading])? {
        try await store.requestAuthorization(toShare: [], read: [high, low, glucose, weight])
        let recent = HKQuery.predicateForSamples(withStart: .now.addingTimeInterval(-30 * 86400), end: nil)
        let mmHg = HKUnit.millimeterOfMercury(), mgdL = HKUnit(from: "mg/dL"), kg = HKUnit.gramUnit(with: .kilo)
        var anchors: [String: HKQueryAnchor] = [:]
        var found: [ImportedReading] = []

        func new<T: HKSample>(_ key: String, _ predicate: HKSamplePredicate<T>, _ read: (T) -> HealthReading?) async throws {
            let result = try await HKAnchoredObjectQueryDescriptor(predicates: [predicate], anchor: anchor(key)).result(for: store)
            // Chưa được phép đọc thì Apple Health cũng trả về rỗng; nhớ chỗ lúc đó là mất luôn các số cũ khi người dùng cho phép sau.
            if !result.addedSamples.isEmpty { anchors[key] = result.newAnchor }
            found += result.addedSamples.compactMap { s in read(s).map { ImportedReading(id: s.uuid, date: s.startDate, value: $0) } }
        }
        try await new("pressure", .correlation(type: HKCorrelationType(.bloodPressure), predicate: recent)) { c in
            func value(_ type: HKQuantityType) -> Double? { (c.objects(for: type).first as? HKQuantitySample)?.quantity.doubleValue(for: mmHg).rounded() }
            guard let top = value(high), let bottom = value(low) else { return nil }
            return HealthReading(kind: .pressure, value: top, low: bottom, note: note)
        }
        try await new("glucose", .quantitySample(type: glucose, predicate: recent)) {
            HealthReading(kind: .glucose, value: $0.quantity.doubleValue(for: mgdL), note: note)
        }
        try await new("weight", .quantitySample(type: weight, predicate: recent)) {
            HealthReading(kind: .weight, value: $0.quantity.doubleValue(for: kg), note: note)
        }
        let typed = service.care(HealthReading.self).filter { $0.value.belongs(to: "") }.map { ImportedReading(id: $0.id, date: $0.date, value: $0.value) }
        let kept = ImportedReading.thinned(found, calendar: .current)
        guard service.importReadings(kept) else { return nil }
        // Chỉ nhớ chỗ đã đọc sau khi đã lưu: lưu hỏng thì lần sau vẫn lấy lại được.
        for (key, anchor) in anchors { save(anchor, key) }
        // Xét trên dữ liệu trước khi rút gọn, để số bị bỏ bớt không kéo theo lời khuyên.
        // Người dùng vừa tự gõ số mới hơn thì số đó mới là hiện trạng, và đã được khuyên lúc gõ.
        let new = Set(found.map(\.id))
        return (kept.count, ImportedReading.urgent(found + typed, now: .now).filter { new.contains($0.id) }.map(\.value))
    }

    private static func anchor(_ key: String) -> HKQueryAnchor? {
        UserDefaults.standard.data(forKey: "healthAnchor.\(key)").flatMap { try? NSKeyedUnarchiver.unarchivedObject(ofClass: HKQueryAnchor.self, from: $0) }
    }

    private static func save(_ anchor: HKQueryAnchor, _ key: String) {
        UserDefaults.standard.set(try? NSKeyedArchiver.archivedData(withRootObject: anchor, requiringSecureCoding: true), forKey: "healthAnchor.\(key)")
    }
}
