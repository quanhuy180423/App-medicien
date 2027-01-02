import Foundation
import MedicineCore
import SwiftData

// Trường trong `data` đã lên server: đổi tên là máy khác không đọc được; chỉ được thêm trường tuỳ chọn.
// Số âm bị kẹp về 0 vì server từ chối cả lô (400) và lô đó sẽ chặn hàng đợi mãi.

struct PrescriptionData: Codable {
    var name: String
    /// "" = chủ máy; vắng (bản app cũ gửi) thì giữ người đang ghi trên máy.
    var person: String?
    var startDate: Date
    var createdAt: Date
}

struct CourseData: Codable {
    var prescriptionID: UUID?
    var startDate: Date
    var endDate: Date?
    var endReasonRaw: String?
    var autoClosed: Bool
    var rating: Int?
    var note: String?
    var plannedDoses: Int?
    var ratingDismissed: Bool
}

struct MedicationData: Codable {
    var prescriptionID: UUID?
    var courseID: UUID?
    var name: String?
    var photo: Data?
    var slotDoses: [String: Int]
    /// Vắng ở bản app cũ: khi kéo về thì giữ lịch sử đang có trên máy. Bản này luôn gửi, kể cả rỗng: bỏ trống thì máy kia
    /// không biết đã huỷ tạm ngưng và im lặng tới hết hạn.
    var pastDoses: [PastDoses]?
    var totalPills: Int
    var startDate: Date
    var spacingMinHours: Double?
    /// Rỗng là không có lời dặn; vắng ở bản app cũ, khi kéo về thì giữ lời dặn đang có trên máy.
    /// ponytail: bản app chưa biết trường này mà đã phát hành thì máy cập nhật sau phải đọc lại như `knowsPeople`.
    var note: String?
}

struct IntakeData: Codable {
    var medID: UUID
    var dayID: String
    var slotRaw: String
    var takenAt: Date
    var pills: Int
    var medName: String?
}

struct SnoozeData: Codable {
    var dayID: String
    var slotRaw: String
    var until: Date
}

struct SkipData: Codable {
    var dayID: String
    var slotRaw: String
    var at: Date
}

struct CareData: Codable {
    var typeRaw: String
    var at: Date
    /// JSON của `CarePayload`, server không đọc bên trong.
    var payload: Data
}

/// Mọi bản ghi có id trên máy, tra theo `SyncRef` và theo `persistentModelID` (cho lịch sử thay đổi).
struct LocalRecords {
    var models: [SyncRef: any PersistentModel] = [:]
    var refByPID: [PersistentIdentifier: SyncRef] = [:]

    init(_ context: ModelContext) throws {
        add(try context.fetch(FetchDescriptor<Prescription>()), .prescription) { $0.syncID }
        add(try context.fetch(FetchDescriptor<Course>()), .course) { $0.id }
        add(try context.fetch(FetchDescriptor<Medication>()), .medication) { $0.id }
        add(try context.fetch(FetchDescriptor<IntakeRecord>()), .intakeRecord) { $0.syncID }
        add(try context.fetch(FetchDescriptor<DoseSnooze>()), .doseSnooze) { $0.syncID }
        add(try context.fetch(FetchDescriptor<SkipRecord>()), .skipRecord) { $0.syncID }
        add(try context.fetch(FetchDescriptor<CareRecord>()), .careRecord) { $0.syncID }
    }

    private mutating func add<T: PersistentModel>(_ rows: [T], _ kind: SyncKind, _ id: (T) -> UUID?) {
        for row in rows {
            guard let uuid = id(row) else { continue }
            let ref = SyncRef(kind, uuid.uuidString)
            models[ref] = row
            refByPID[row.persistentModelID] = ref
        }
    }

    var refs: [SyncRef] { Array(models.keys) }

    /// Bản hiện tại để đẩy; nil = không còn trên máy (bia mộ).
    func data(_ ref: SyncRef) throws -> JSONValue? {
        switch models[ref] {
        case let p as Prescription:
            return try JSONValue(encoding: PrescriptionData(name: p.name, person: p.person ?? "", startDate: p.startDate, createdAt: p.createdAt))
        case let c as Course:
            return try JSONValue(encoding: CourseData(prescriptionID: c.group?.syncID, startDate: c.startDate, endDate: c.endDate,
                                                      endReasonRaw: c.endReasonRaw, autoClosed: c.autoClosed, rating: c.rating, note: c.note,
                                                      plannedDoses: c.plannedDoses, ratingDismissed: c.ratingDismissed))
        case let m as Medication:
            return try JSONValue(encoding: MedicationData(prescriptionID: m.prescription?.syncID, courseID: m.course?.id, name: m.name,
                                                          photo: m.photo, slotDoses: m.slotDoses.mapValues { max($0, 0) },
                                                          pastDoses: m.pastDoses.map {
                                                              PastDoses(until: $0.until, slotDoses: $0.slotDoses.mapValues { max($0, 0) })
                                                          },
                                                          totalPills: max(m.totalPills, 0), startDate: m.startDate,
                                                          spacingMinHours: m.spacingMinHours, note: m.note ?? ""))
        case let r as IntakeRecord:
            return try JSONValue(encoding: IntakeData(medID: r.medID, dayID: r.dayID, slotRaw: r.slotRaw, takenAt: r.takenAt, pills: max(r.pills, 0),
                                                      medName: r.medName))
        case let s as DoseSnooze:
            return try JSONValue(encoding: SnoozeData(dayID: s.dayID, slotRaw: s.slotRaw, until: s.until))
        case let s as SkipRecord:
            return try JSONValue(encoding: SkipData(dayID: s.dayID, slotRaw: s.slotRaw, at: s.at))
        case let c as CareRecord:
            return try JSONValue(encoding: CareData(typeRaw: c.typeRaw, at: c.at, payload: c.payload))
        default:
            return nil
        }
    }
}

/// Phần SwiftData của đồng bộ: cấp id, đọc hàng đợi từ lịch sử thay đổi của kho, áp dụng thay đổi kéo về.
/// Hàng đợi chính là lịch sử thay đổi bền vững của SwiftData sau token đã đẩy: mọi đường ghi (giao diện, App Intent
/// trên báo thức, xoá dây chuyền) đều vào đó trong cùng giao dịch với dữ liệu, nên không có chỗ ghi nào lọt hàng đợi.
enum SyncStore {
    /// Tác giả giao dịch áp dụng từ server; lịch sử của tác giả này không đẩy lại.
    static let author = "sync"

    static let cardRef = SyncRef(.careRecord, EmergencyCard.recordID.uuidString)

    static func mergeCard(server: JSONValue, local: JSONValue) throws -> JSONValue {
        let theirs = try server.decode(CareData.self)
        var mine = try local.decode(CareData.self)
        let card = EmergencyCard.merged(server: try JSONDecoder().decode(EmergencyCard.self, from: theirs.payload),
                                        local: try JSONDecoder().decode(EmergencyCard.self, from: mine.payload))
        mine.payload = try JSONEncoder().encode(card)
        return try JSONValue(encoding: mine)
    }

    /// Bản ghi từ bản cũ (chưa có id) được cấp id một lần; chạy lại không đổi gì nên không nhân đôi (AC-33).
    static func assignMissingIDs(_ context: ModelContext) {
        do { try fillMissingIDs(context) } catch { DoseService.report("assignMissingIDs failed", error) }
    }

    static func fillMissingIDs(_ context: ModelContext) throws {
        let n = try fill(context, \Prescription.syncID) + fill(context, \IntakeRecord.syncID)
            + fill(context, \DoseSnooze.syncID) + fill(context, \SkipRecord.syncID)
        if n > 0 { try context.save() }
    }

    private static func fill<T: PersistentModel>(_ context: ModelContext, _ id: ReferenceWritableKeyPath<T, UUID?>) throws -> Int {
        let bare = try context.fetch(FetchDescriptor<T>()).filter { $0[keyPath: id] == nil }
        for row in bare { row[keyPath: id] = UUID() }
        return bare.count
    }

    /// Bản ghi đổi sau `token` (trừ thay đổi áp dụng từ server, có thể lặp) và token mới nhất đã đọc.
    static func touched(_ context: ModelContext, after token: DefaultHistoryToken?, records: LocalRecords) throws
        -> (refs: [SyncRef], last: DefaultHistoryToken?) {
        var descriptor = HistoryDescriptor<DefaultHistoryTransaction>()
        if let token { descriptor.predicate = #Predicate { $0.token > token } }
        let transactions = try context.fetchHistory(descriptor)
        var refs: [SyncRef] = []
        for tx in transactions where tx.author != author {
            for change in tx.changes {
                switch change {
                // Bản ghi đã bị xoá sau đó không còn trong `records`: lần xoá phía sau mang bia mộ của nó.
                case .insert, .update: records.refByPID[change.changedPersistentIdentifier].map { refs.append($0) }
                case .delete(let d):
                    if let ref = tombstone(d) { refs.append(ref) } else { DoseService.log("history delete without id", change.changedPersistentIdentifier) }
                @unknown default:
                    records.refByPID[change.changedPersistentIdentifier].map { refs.append($0) }
                }
            }
        }
        return (refs, transactions.map(\.token).max() ?? token)
    }

    /// Token mới nhất hiện có; đọc trước khi chụp toàn bộ dữ liệu cho lần đẩy đầu.
    static func latestToken(_ context: ModelContext) throws -> DefaultHistoryToken? {
        try context.fetchHistory(HistoryDescriptor<DefaultHistoryTransaction>()).map(\.token).max()
    }

    private static func tombstone(_ d: any HistoryDelete) -> SyncRef? {
        func ref(_ kind: SyncKind, _ value: (any Sendable)?) -> SyncRef? { (value as? UUID).map { SyncRef(kind, $0.uuidString) } }
        switch d {
        case let d as DefaultHistoryDelete<Prescription>: return ref(.prescription, d.tombstone[\.syncID])
        case let d as DefaultHistoryDelete<Course>: return ref(.course, d.tombstone[\.id])
        case let d as DefaultHistoryDelete<Medication>: return ref(.medication, d.tombstone[\.id])
        case let d as DefaultHistoryDelete<IntakeRecord>: return ref(.intakeRecord, d.tombstone[\.syncID])
        case let d as DefaultHistoryDelete<DoseSnooze>: return ref(.doseSnooze, d.tombstone[\.syncID])
        case let d as DefaultHistoryDelete<SkipRecord>: return ref(.skipRecord, d.tombstone[\.syncID])
        case let d as DefaultHistoryDelete<CareRecord>: return ref(.careRecord, d.tombstone[\.syncID])
        default: return nil
        }
    }

    /// Áp dụng thay đổi kéo về (đã xếp cha trước con, mỗi bản ghi một lần). Không lưu; người gọi lưu với `author`.
    /// Bản ghi không đọc được (ví dụ từ bản app khác) bị bỏ qua, không làm hỏng cả lần đồng bộ.
    static func apply(_ changes: [SyncChange], to context: ModelContext) throws {
        var records = try LocalRecords(context)
        var deletes: [any PersistentModel] = []
        for change in changes where change.kind != .slotTimes {
            guard let uuid = UUID(uuidString: change.id) else { continue }
            let ref = SyncRef(change.kind, uuid.uuidString)
            let existing = records.models[ref]
            switch Sync.action(for: change, existsLocally: existing != nil) {
            case .ignore: break
            case .delete: existing.map { deletes.append($0) }
            case .insert, .update:
                guard let data = change.data else { continue }
                do { records.models[ref] = try upsert(ref.kind, uuid, data, existing, records, context) } catch {
                    DoseService.log("skip undecodable \(change.kind.rawValue)", error)
                }
            }
        }
        // Con trước cha: cha xoá dây chuyền sau cùng nên không xoá một bản ghi hai lần.
        for model in deletes.reversed() where !model.isDeleted { context.delete(model) }
    }

    private static func upsert(_ kind: SyncKind, _ id: UUID, _ data: JSONValue, _ existing: (any PersistentModel)?,
                               _ records: LocalRecords, _ context: ModelContext) throws -> any PersistentModel {
        func parent<T>(_ kind: SyncKind, _ id: UUID?, keep: T?) -> T? {
            guard let id else { return nil }
            return records.models[SyncRef(kind, id.uuidString)] as? T ?? keep
        }
        switch kind {
        case .prescription:
            let d = try data.decode(PrescriptionData.self)
            let p = existing as? Prescription ?? insert(Prescription(name: d.name, startDate: d.startDate, createdAt: d.createdAt), context)
            p.syncID = id
            p.name = d.name
            if let person = d.person { p.person = People.clean(person) }
            p.startDate = d.startDate
            p.createdAt = d.createdAt
            return p
        case .course:
            let d = try data.decode(CourseData.self)
            let c = existing as? Course ?? insert(Course(startDate: d.startDate), context)
            c.id = id
            c.group = parent(.prescription, d.prescriptionID, keep: c.group)
            c.startDate = d.startDate
            c.endDate = d.endDate
            c.endReasonRaw = d.endReasonRaw
            c.autoClosed = d.autoClosed
            c.rating = d.rating
            c.note = d.note
            c.plannedDoses = d.plannedDoses
            c.ratingDismissed = d.ratingDismissed
            return c
        case .medication:
            let d = try data.decode(MedicationData.self)
            let m = existing as? Medication ?? insert(Medication(slotDoses: [:], totalPills: d.totalPills, startDate: d.startDate), context)
            m.id = id
            m.prescription = parent(.prescription, d.prescriptionID, keep: m.prescription)
            m.course = parent(.course, d.courseID, keep: m.course)
            m.name = d.name
            if m.photo != d.photo { m.photo = d.photo }
            m.slotDoses = d.slotDoses
            if let past = d.pastDoses { m.pastDoses = past }
            m.totalPills = d.totalPills
            m.startDate = d.startDate
            m.spacingMinHours = d.spacingMinHours
            if let note = d.note { m.note = note.isEmpty ? nil : note }
            return m
        case .intakeRecord:
            // Chỉ thêm (Sync.action không bao giờ trả update cho loại này).
            let d = try data.decode(IntakeData.self)
            guard let key = DoseService.key(dayID: d.dayID, slotRaw: d.slotRaw) else { throw SyncError.status(400) }
            let r = insert(IntakeRecord(medID: d.medID, key: key, takenAt: d.takenAt, pills: d.pills, medName: d.medName), context)
            r.syncID = id
            r.fromSync = true
            return r
        case .doseSnooze:
            let d = try data.decode(SnoozeData.self)
            guard let key = DoseService.key(dayID: d.dayID, slotRaw: d.slotRaw) else { throw SyncError.status(400) }
            let s = existing as? DoseSnooze ?? insert(DoseSnooze(key: key, until: d.until), context)
            (s.syncID, s.dayID, s.slotRaw, s.until) = (id, d.dayID, d.slotRaw, d.until)
            return s
        case .skipRecord:
            let d = try data.decode(SkipData.self)
            guard let key = DoseService.key(dayID: d.dayID, slotRaw: d.slotRaw) else { throw SyncError.status(400) }
            let s = existing as? SkipRecord ?? insert(SkipRecord(key: key, at: d.at), context)
            (s.syncID, s.dayID, s.slotRaw, s.at) = (id, d.dayID, d.slotRaw, d.at)
            return s
        case .careRecord:
            let d = try data.decode(CareData.self)
            let c = existing as? CareRecord ?? insert(CareRecord(id: id, typeRaw: d.typeRaw, at: d.at, payload: d.payload), context)
            (c.typeRaw, c.at, c.payload) = (d.typeRaw, d.at, d.payload)
            return c
        case .slotTimes:
            throw SyncError.status(400)
        }
    }

    private static func insert<T: PersistentModel>(_ model: T, _ context: ModelContext) -> T {
        context.insert(model)
        return model
    }
}
