import Foundation
import MedicineCore
import SwiftData

/// Một bản ghi Sức khoẻ đã giải mã.
struct CareItem<T: CarePayload>: Identifiable {
    let record: CareRecord
    let id: UUID
    let date: Date
    let value: T
}

private struct Who: Decodable { var person: String? }

extension [CareRecord] {
    /// Mới nhất trước. Bản ghi không đọc được (từ bản app mới hơn) bị bỏ qua, không bị xoá.
    // ponytail: lọc và giải mã lại mỗi lần vẽ; tới vài nghìn số đo mà màn chậm thì lọc bằng #Predicate theo tháng.
    func care<T: CarePayload>(_ type: T.Type) -> [CareItem<T>] {
        let decoder = JSONDecoder()
        return filter { !$0.isGone && $0.typeRaw == T.type }.compactMap { r in
            guard let id = r.syncID, let value = try? decoder.decode(T.self, from: r.payload) else { return nil }
            return CareItem(record: r, id: id, date: r.at, value: value)
        }
        .sorted { $0.date > $1.date }
    }

    /// Chỉ của một người; "" là chủ máy.
    func care<T: PersonalCare>(_ type: T.Type, of who: String) -> [CareItem<T>] { care(type).filter { $0.value.belongs(to: who) } }

    /// Thẻ khẩn cấp của một người; nil khi chưa điền.
    func card(of who: String) -> EmergencyCard? {
        who.isEmpty ? care(EmergencyCard.self).first?.value : PersonCard.combined(care(PersonCard.self).map { ($0.id, $0.value) }, of: who)?.card
    }

    /// Chủ của các bản ghi sức khoẻ, kể cả khi nhóm thuốc của họ đã bị xoá.
    var people: [String?] {
        let decoder = JSONDecoder()
        let personal = [ReliefMed.type, ReliefDose.type, HealthReading.type, Visit.type, PersonCard.type]
        return filter { !$0.isGone && personal.contains($0.typeRaw) }.map { (try? decoder.decode(Who.self, from: $0.payload))?.person }
    }
}

extension DoseService {
    func care<T: CarePayload>(_ type: T.Type) -> [CareItem<T>] {
        ((try? context.fetch(FetchDescriptor<CareRecord>())) ?? []).care(type)
    }

    /// Ghi mới, hoặc sửa bản ghi có `id`. false khi chưa lưu được: không giữ lại gì, để màn hình báo người dùng thử lại.
    @discardableResult
    func saveCare<T: CarePayload>(_ value: T, at date: Date = .now, id: UUID = UUID()) -> Bool {
        do {
            let payload = try JSONEncoder().encode(value)
            if let old = try context.fetch(FetchDescriptor<CareRecord>()).first(where: { $0.syncID == id && $0.typeRaw == T.type }) {
                old.at = date
                old.payload = payload
            } else {
                context.insert(CareRecord(id: id, typeRaw: T.type, at: date, payload: payload))
            }
            try context.save()
        } catch {
            Self.log("care save failed", error)
            context.rollback()
            return false
        }
        didChange()
        return true
    }

    func saveCard(_ card: EmergencyCard, of who: String) -> Bool {
        guard !who.isEmpty else { return saveCare(card, id: EmergencyCard.recordID) }
        let all = care(PersonCard.self).filter { $0.value.belongs(to: who) }
        let keep = PersonCard.combined(all.map { ($0.id, $0.value) }, of: who)?.keep ?? UUID()
        guard saveCare(PersonCard(person: who, card: card), id: keep) else { return false }
        // Bản trùng từ máy khác đã được gộp vào bản vừa lưu; để lại thì mục vừa xoá sẽ hiện lại.
        for extra in all where extra.id != keep { deleteCare(extra.record) }
        return true
    }

    /// Sửa tên người: chuyển cả sổ sức khoẻ, thuốc khi cần, tái khám và thẻ khẩn cấp sang tên mới. Để lại tên cũ thì cảnh báo
    /// dị ứng và các lần vừa uống không còn tính cho người này.
    func moveCare(from old: String, to new: String) -> Bool {
        let types = [ReliefMed.type, ReliefDose.type, HealthReading.type, Visit.type]
        do {
            for record in try context.fetch(FetchDescriptor<CareRecord>()) where !record.isGone && types.contains(record.typeRaw) {
                // Sửa thẳng trên JSON để không làm mất trường của bản app mới hơn.
                guard case .object(var fields)? = try? JSONDecoder().decode(JSONValue.self, from: record.payload),
                      (fields["person"] ?? .null) == (old.isEmpty ? .null : .string(old)) else { continue }
                fields["person"] = new.isEmpty ? .null : .string(new)
                record.payload = try JSONEncoder().encode(JSONValue.object(fields))
            }
            try context.save()
        } catch {
            Self.log("move care failed", error)
            context.rollback()
            return false
        }
        let records = (try? context.fetch(FetchDescriptor<CareRecord>())) ?? []
        if !old.isEmpty, let mine = records.card(of: old) {
            let card = records.card(of: new).map { EmergencyCard.merged(server: $0, local: mine) } ?? mine
            guard saveCard(card, of: new) else { return false }
            for item in care(PersonCard.self) where item.value.belongs(to: old) { deleteCare(item.record) }
        }
        didChange()
        return true
    }

    func saveExpiry(_ day: DayStamp?, of medID: UUID) -> Bool { saveCare(MedExpiry(day: day), id: MedExpiry.recordID(medID)) }

    /// Thuốc khi cần này cùng là thuốc kháng viêm với một thuốc đang uống theo lịch, hoặc với thuốc khác vừa uống trong
    /// 24 giờ: đủ giờ cũng không được ghi "Uống được".
    func inflammatoryClash(_ name: String, of who: String) -> String? {
        let daily = ((try? context.fetch(FetchDescriptor<Medication>())) ?? []).filter { $0.course?.isOpen == true && ($0.person ?? "") == who }.compactMap(\.name)
        let recent = ((try? recentReliefDoses()) ?? []).filter { $0.value.belongs(to: who) && $0.date > .now.addingTimeInterval(-24 * 3600) }.map(\.value.name)
        // Uống viên cuối thì đợt tự đóng, nhưng liều đó vẫn còn trong người.
        let (names, people, from) = ((try? medNames()) ?? [:], (try? medPeople()) ?? [:], Date.now.addingTimeInterval(-24 * 3600))
        let taken = ((try? context.fetch(FetchDescriptor<IntakeRecord>(predicate: #Predicate { $0.takenAt > from }))) ?? [])
            .filter { people[$0.medID, default: ""] == who }.compactMap { $0.medName ?? names[$0.medID] }
        return MedOverlap.find(name, among: daily + recent + taken).first { if case .antiInflammatory = $0 { true } else { false } }?.message(for: name)
    }

    /// Lưu cả loạt trong một lần. Số đã có trên máy (máy khác lấy rồi đồng bộ về) thì giữ nguyên. false khi chưa lưu được.
    func importReadings(_ readings: [ImportedReading]) -> Bool {
        guard !readings.isEmpty else { return true }
        do {
            let have = Set(try context.fetch(FetchDescriptor<CareRecord>()).compactMap(\.syncID))
            for r in readings where !have.contains(r.id) {
                context.insert(CareRecord(id: r.id, typeRaw: HealthReading.type, at: r.date, payload: try JSONEncoder().encode(r.value)))
            }
            try context.save()
        } catch {
            Self.log("health import failed", error)
            context.rollback()
            return false
        }
        didChange()
        return true
    }

    /// Không dùng cho thẻ khẩn cấp: id của nó cố định, xoá rồi thì đồng bộ không cho tạo lại.
    func deleteCare(_ record: CareRecord) {
        guard !record.isGone else { return }
        context.delete(record)
        didChange()
    }

    /// Lần uống thuốc khi cần trong khoảng cách dài nhất cho chọn. Đọc lỗi thì ném ra như `loadSnapshot`: thiếu nó là mất cảnh báo uống trùng.
    func recentReliefDoses(now: Date = .now) throws -> [(date: Date, value: ReliefDose)] {
        let from = now.addingTimeInterval(-Double(ReliefMed.maxGapHours) * 3600), type = ReliefDose.type
        return try context.fetch(FetchDescriptor<CareRecord>(predicate: #Predicate { $0.typeRaw == type && $0.at > from }))
            .care(ReliefDose.self).map { ($0.date, $0.value) }
    }

    /// Mọi lần vừa uống loại thuốc này, gồm cả thuốc cùng tên trong lịch hằng ngày và thuốc đã xoá rồi tạo lại.
    func reliefTaken(_ med: ReliefMed, id: UUID, now: Date) throws -> [Date] {
        let relief = try recentReliefDoses(now: now).filter { $0.value.counts(toward: med, id: id) }.map(\.date)
        let from = now.addingTimeInterval(-Double(ReliefMed.maxGapHours) * 3600)
        let names = try medNames(), people = try medPeople(), who = med.person ?? ""
        let intakes = try context.fetch(FetchDescriptor<IntakeRecord>(predicate: #Predicate { $0.takenAt > from }))
        // Thuốc đã xoá thì không biết của ai: vẫn tính, thà cảnh báo thừa.
        return relief + intakes.filter { people[$0.medID, default: who] == who }
            .filter { sameMedicine($0.medName ?? names[$0.medID] ?? "", med.name) || sameMedicine(names[$0.medID] ?? "", med.name) }
            .map(\.takenAt)
    }

    /// Mỗi thuốc còn trên máy là của ai, "" là chủ máy.
    func medPeople() throws -> [UUID: String] {
        Dictionary(try context.fetch(FetchDescriptor<Medication>()).map { ($0.id, $0.person ?? "") }, uniquingKeysWith: { a, _ in a })
    }

    /// Tên của mọi thuốc còn trên máy, kể cả đợt đã đóng.
    func medNames() throws -> [UUID: String] {
        Dictionary(try context.fetch(FetchDescriptor<Medication>()).map { ($0.id, $0.name ?? "") }, uniquingKeysWith: { a, _ in a })
    }
}
