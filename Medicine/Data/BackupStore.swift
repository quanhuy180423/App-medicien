import Foundation
import MedicineCore
import SwiftData

/// Sao lưu ra file và khôi phục, cho người không dùng tài khoản. Dùng lại đúng cách đóng gói của đồng bộ.
@MainActor
enum BackupStore {
    enum Failure: Error {
        case signedIn, hasMeds
        /// Có bản ghi trong file không dựng lại được: không giữ lại gì, thiếu thuốc mà không báo là nguy hiểm nhất.
        case incomplete
    }

    private static let mmolKey = "glucoseMmol"

    static func data(_ context: ModelContext) throws -> Data {
        if context.hasChanges { try context.save() }
        try SyncStore.fillMissingIDs(context)
        let local = try LocalRecords(context)
        let records = try Sync.outgoing(touched: local.refs, current: local.data)
        var settings = try JSONValue(encoding: AppSettings.load())
        // Đơn vị đường huyết nằm riêng ngoài `AppSettings`; `AppSettings` bỏ qua khoá lạ khi đọc.
        if case .object(var fields) = settings { fields[mmolKey] = .bool(UserDefaults.standard.bool(forKey: mmolKey)); settings = .object(fields) }
        return try JSONEncoder().encode(Backup(savedAt: .now, records: records, settings: settings))
    }

    /// nil = khôi phục được. Máy đã có thuốc thì không: gộp hai bộ thuốc là nhắc uống hai lần.
    static func blocked(_ context: ModelContext) throws -> Failure? {
        // Theo `mode`, không theo Keychain: phiên cũ trong Keychain còn lại cả khi đã xoá app.
        if AccountStore.shared.mode == .signedIn { return .signedIn }
        return try context.fetchCount(FetchDescriptor<Medication>()) > 0 ? .hasMeds : nil
    }

    /// Được hết hoặc không gì cả.
    static func restore(_ backup: Backup, into context: ModelContext) throws {
        if let blocked = try blocked(context) { throw blocked }
        // Cài đặt hỏng thì từ chối cả file: im lặng về giờ cữ mặc định là chuông reo sai giờ.
        guard let settings = try? backup.settings.decode(AppSettings.self), settings.times.isOrdered else { throw Backup.Failure.unreadable }
        if context.hasChanges { try context.save() }
        let oldSettings = AppSettings.load()
        do {
            // Hoãn, bỏ qua ghi theo cữ chứ không theo thuốc: còn sót từ thuốc thử trước đó thì làm im cữ của thuốc vừa khôi phục.
            try context.fetch(FetchDescriptor<DoseSnooze>()).forEach(context.delete)
            try context.fetch(FetchDescriptor<SkipRecord>()).forEach(context.delete)
            var records = backup.records
            // Máy mới đã điền thẻ khẩn cấp trước khi khôi phục: gộp, không để thẻ nào đè mất dị ứng của thẻ kia.
            if let i = records.firstIndex(where: { $0.ref == SyncStore.cardRef }), let theirs = records[i].data,
               let mine = try LocalRecords(context).data(SyncStore.cardRef) {
                records[i].data = try SyncStore.mergeCard(server: theirs, local: mine)
            }
            try SyncStore.apply(records, to: context)
            let now = try LocalRecords(context)
            guard records.allSatisfy({ now.models[SyncRef($0.kind, $0.id.uppercased())] != nil }) else { throw Failure.incomplete }
            // Trước khi lưu thuốc: app bị tắt ở giữa thì thừa cờ là vô hại, thiếu cờ là lần đăng nhập đầu đè tài khoản bằng file cũ.
            let base = try Sync.outgoing(touched: now.refs, current: now.data)
            SyncEngine.shared.willRestoreFile()
            settings.save()
            UserDefaults.standard.set(false, forKey: SyncEngine.slotTimesDirtyKey)
            try context.save()
            SyncEngine.shared.didRestoreFile(base)
        } catch {
            context.rollback()
            oldSettings.save()
            throw error
        }
        if case .object(let fields) = backup.settings, case .bool(let mmol)? = fields[mmolKey] { UserDefaults.standard.set(mmol, forKey: mmolKey) }
        DoseService(context: context).didChange()
    }
}
