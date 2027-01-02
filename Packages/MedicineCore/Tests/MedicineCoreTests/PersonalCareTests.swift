import Foundation
import Testing
@testable import MedicineCore

/// Sổ sức khoẻ tách theo người dùng chung máy.
@Suite struct PersonalCareTests {
    @Test func oldRecordsBelongToTheOwner() throws {
        let old = #"{"kind":"pressure","value":130,"low":80}"#
        let reading = try JSONDecoder().decode(HealthReading.self, from: Data(old.utf8))
        #expect(reading.belongs(to: "") && !reading.belongs(to: "Bà"))
        // Bản ghi của chủ máy giữ nguyên dạng cũ, app bản cũ đọc như trước.
        #expect(!String(decoding: try JSONEncoder().encode(reading), as: UTF8.self).contains("person"))
    }

    /// Ông uống Hapacol thì lần đó không được khoá Panadol của Bà, và ngược lại không được bỏ sót lần Bà tự uống.
    @Test func reliefDoseCountsOnlyForWhoTookIt() {
        let id = UUID(), hers = ReliefMed(name: "Panadol 500mg", pills: 1, minHours: 6, maxPerDay: 3, person: "Bà")
        #expect(!ReliefDose(medID: UUID(), name: "Panadol 500mg", pills: 1).counts(toward: hers, id: id))
        #expect(ReliefDose(medID: UUID(), name: "Panadol 500mg", pills: 1, person: "Bà").counts(toward: hers, id: id))
        #expect(ReliefDose(medID: id, name: "Tên cũ", pills: 1).counts(toward: hers, id: id))
    }

    @Test func allergyNamesThePerson() {
        var card = EmergencyCard()
        card.allergies = "Penicillin"
        #expect(card.allergyWarning(for: "Penicillin V", of: "Bà")?.contains("của Bà") == true)
        #expect(card.allergyWarning(for: "Augmentin", of: "Bà")?.contains("của Bà") == true)
        #expect(card.allergyWarning(for: "Augmentin")?.contains("bạn ghi") == true)
        #expect(card.allergyWarning(for: "Metformin", of: "Bà") == nil)
    }

    @Test func twoPhonesCardsForOnePersonKeepEveryAllergy() throws {
        func card(_ allergies: String) -> EmergencyCard { var c = EmergencyCard(); c.allergies = allergies; return c }
        let a = UUID(uuidString: "00000000-0000-0000-0000-00000000000A")!, b = UUID(uuidString: "00000000-0000-0000-0000-00000000000B")!
        let all = [(b, PersonCard(person: "Bà", card: card("Aspirin"))), (a, PersonCard(person: "Bà", card: card("Penicillin"))),
                   (UUID(), PersonCard(person: "Ông", card: card("Ibuprofen")))].map { (id: $0.0, value: $0.1) }
        let found = try #require(PersonCard.combined(all, of: "Bà"))
        #expect(found.keep == a && found.card.allergies == "Penicillin, Aspirin")
        #expect(PersonCard.combined(Array(all.reversed()), of: "Bà")?.card == found.card)
        #expect(PersonCard.combined(all, of: "Cô") == nil)
    }
}

/// Các lỗi tìm được khi soi lại phần nhiều người dùng chung máy.
struct SharedPhoneReviewTests {
    @Test func oneSpellingPerPerson() {
        #expect(People.clean("bà") == "Bà" && People.clean("BÀ") == "Bà")
        #expect(People.clean("Cô Hoà") == People.clean("cô hòa"))
        #expect(People.clean("Thuý") == "Thúy" && People.clean("Khoẻ") == "Khỏe")
        #expect(People.clean("Quý") == "Quý" && People.clean("Hoàng") == "Hoàng" && People.clean("đào") == "Đào")
        #expect(People.clean("Ba") != People.clean("Bà"))
    }

    private func change(_ payload: some Encodable, _ note: String = "") throws -> SyncChange {
        SyncChange(kind: .careRecord, id: "r", data: .object(["typeRaw": .string("x"), "at": .double(1), "payload": .string(try JSONEncoder().encode(payload).base64EncodedString())]))
    }

    private func merged<T: Decodable>(_ base: some Encodable, _ local: some Encodable, _ server: some Encodable, as type: T.Type) throws -> T {
        let result = Sync.rebase(base: [try change(base)], local: [try change(local)], server: [try change(server)]).apply
        guard case .object(let fields)? = result.first?.data, case .string(let text)? = fields["payload"] else { throw Backup.Failure.unreadable }
        return try JSONDecoder().decode(type, from: Data(base64Encoded: text)!)
    }

    @Test func restoredFileDoesNotBringBackOldLimits() throws {
        let file = ReliefMed(name: "Panadol", pills: 1, minHours: 4, maxPerDay: 6, stock: 20, stockAt: .init(timeIntervalSinceReferenceDate: 1))
        var local = file, server = file
        local.stock = 12
        (server.minHours, server.maxPerDay) = (8, 3)
        let result = try merged(file, local, server, as: ReliefMed.self)
        #expect(result.minHours == 8 && result.maxPerDay == 3 && result.stock == 12)
    }

    @Test func restoredCardKeepsNewAllergy() throws {
        var file = EmergencyCard()
        file.allergies = "Aspirin"
        var local = file, server = file
        local.conditions = "Tiểu đường"
        server.allergies = "Aspirin, Penicillin"
        func card(_ c: EmergencyCard) -> PersonCard { PersonCard(person: "Bà", card: c) }
        let one = try merged(card(file), card(local), card(server), as: PersonCard.self)
        #expect(one.card.allergies == "Aspirin, Penicillin" && one.card.conditions == "Tiểu đường" && one.person == "Bà")
        // Hai bên cùng sửa mục dị ứng thì không mất mục nào.
        local.allergies = "Aspirin, Cefixim"
        let both = try merged(card(file), card(local), card(server), as: PersonCard.self).card
        #expect(both.allergy(in: "Cefixim 200") != nil && both.allergy(in: "Penicillin V") != nil)
    }

    @Test func allergyTypedOnTelexKeyboard() {
        var card = EmergencyCard()
        card.allergies = "Loảtan"
        #expect(card.allergy(in: "Losartan 50mg") != nil)
        #expect(card.allergy(in: "Metformin 500mg") == nil)
        card.allergies = "Losartan"
        #expect(card.allergy(in: "Loảtan 50mg") != nil)
        #expect(MedGroup.of("Hâpcol Đau Nhức").contains(.antiInflammatory))
    }

    @Test func duplicateWarningsArePerPerson() {
        let (a, b) = (UUID(), UUID())
        let mine = SameNameMeds.find([(a, "Panadol", [.sang]), (b, "Panadol", [.sang])])[0]
        let hers = SameNameMeds.find([(a, "Panadol", [.sang]), (b, "Panadol", [.sang])], of: "Bà")[0]
        #expect(mine.id == "panadol|sang" && hers.id != mine.id && hers.message.contains("của Bà"))
        #expect(OverlapMeds.find([(a, "Panadol"), (b, "Hapacol")], of: "Bà")[0].message.hasPrefix("Thuốc của Bà: "))
    }
}
