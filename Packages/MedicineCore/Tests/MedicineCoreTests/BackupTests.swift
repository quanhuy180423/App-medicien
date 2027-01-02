import Foundation
import Testing
@testable import MedicineCore

@Suite struct BackupTests {
    private let group = SyncChange(kind: .prescription, id: UUID().uuidString, data: .object(["name": .string("Huyết áp")]))
    private let med = SyncChange(kind: .medication, id: UUID().uuidString, data: .object(["totalPills": .int(28)]))

    private func file(_ edit: (inout [String: Any]) -> Void = { _ in }) throws -> Data {
        let data = try JSONEncoder().encode(Backup(savedAt: oct(15, 7, 30), records: [med, group], settings: .object(["lowStockDays": .int(5)])))
        var json = try JSONSerialization.jsonObject(with: data) as! [String: Any]
        edit(&json)
        return try JSONSerialization.data(withJSONObject: json)
    }

    @Test func roundTripKeepsEverythingParentsFirst() throws {
        let back = try Backup.read(file())
        #expect(back.records == [group, med])
        #expect(back.savedAt == oct(15, 7, 30))
        #expect(back.settings == .object(["lowStockDays": .int(5)]))
        #expect(back.count(.medication) == 1)
    }

    @Test func refusesForeignCutOrNewerFiles() throws {
        #expect(throws: Backup.Failure.unreadable) { try Backup.read(Data("{}".utf8)) }
        #expect(throws: Backup.Failure.unreadable) { try Backup.read(file().dropLast(20)) }
        #expect(throws: Backup.Failure.unreadable) { try Backup.read(file { $0["app"] = "khac" }) }
        #expect(throws: Backup.Failure.unreadable) { try Backup.read(file { $0["records"] = [["kind": "medication", "id": "1", "data": [:]]] }) }
        // Loại bản ghi lạ trong file bản mới: báo "bản mới hơn", không đọc thiếu.
        #expect(throws: Backup.Failure.tooNew) {
            try Backup.read(file { $0["format"] = 2; $0["records"] = [["kind": "moi", "id": UUID().uuidString, "data": [:]]] })
        }
    }

    private func change(_ of: SyncChange, _ fields: [String: JSONValue]) -> SyncChange { SyncChange(kind: of.kind, id: of.id, data: .object(fields)) }

    /// File tháng trước ghi 2 viên, bác sĩ đã giảm còn 1 viên trên tài khoản. Người dùng chỉ sửa số viên còn lại.
    @Test func accountDoseSurvivesAnEditOfAnotherField() {
        let base = change(med, ["dose": .int(2), "totalPills": .int(28), "name": .string("A")])
        let mine = change(med, ["dose": .int(2), "totalPills": .int(20), "name": .string("A"), "note": .string("x")])
        let theirs = change(med, ["dose": .int(1), "totalPills": .int(28), "name": .string("A"), "moi": .int(7)])
        let r = Sync.rebase(base: [group, base], local: [group, mine], server: [theirs])
        #expect(r.apply == [change(med, ["dose": .int(1), "totalPills": .int(20), "name": .string("A"), "note": .string("x"), "moi": .int(7)])])
        #expect(r.deletions.isEmpty)
    }

    /// Dùng vài tuần sau khi khôi phục rồi mới đăng nhập: liều vừa giảm, trường vừa xoá và thuốc vừa xoá trên máy này không sống lại.
    @Test func editsMadeAfterRestoreAreKept() {
        let base = change(med, ["dose": .int(2), "spacing": .int(4)]), gone = SyncChange(kind: .medication, id: UUID().uuidString, data: .object(["dose": .int(1)]))
        let r = Sync.rebase(base: [base, gone], local: [change(med, ["dose": .int(1)])], server: [base, gone])
        #expect(r.apply == [change(med, ["dose": .int(1), "spacing": .null])])
        #expect(r.deletions == [SyncChange(kind: .medication, id: gone.id, data: nil)])
    }

    @Test func untouchedDeletedAndNewRecordsFollowTheAccount() {
        let theirs = change(med, ["dose": .int(1)]), tomb = SyncChange(kind: .intakeRecord, id: UUID().uuidString, data: nil)
        let fresh = SyncChange(kind: .intakeRecord, id: UUID().uuidString, data: .object([:]))
        let taken = SyncChange(kind: .intakeRecord, id: tomb.id, data: .object([:]))
        let r = Sync.rebase(base: [med, taken], local: [med, taken], server: [theirs, tomb, fresh])
        #expect(r.apply == [theirs, tomb, fresh] && r.deletions.isEmpty)
    }

    /// Gộp xong rồi mất mạng trước khi đẩy: thuốc xoá trong lúc đó vẫn bị xoá, liều bác sĩ vừa đổi vẫn theo tài khoản.
    @Test func losingTheNetworkAfterTheMergeKeepsLaterEdits() {
        let gone = SyncChange(kind: .medication, id: UUID().uuidString, data: .object(["dose": .int(1)]))
        let file = [change(med, ["dose": .int(2), "total": .int(20)]), gone]
        // Trước khi đăng nhập người dùng sửa số viên; tài khoản có liều mới.
        let server = [change(med, ["dose": .int(1), "total": .int(50)]), gone]
        let first = Sync.rebase(base: file, local: [change(med, ["dose": .int(2), "total": .int(7)]), gone], server: server)
        #expect(first.apply.first == change(med, ["dose": .int(1), "total": .int(7)]))
        let base = Sync.mergedBase(local: first.apply, server: server)
        // Ngoại tuyến: xoá `gone`. Máy khác: giảm liều còn 0. Số viên sửa từ trước chưa từng lên được server thì vẫn giữ.
        let second = Sync.rebase(base: base, local: [change(med, ["dose": .int(1), "total": .int(7)])],
                                 server: [change(med, ["dose": .int(0), "total": .int(50)]), gone])
        #expect(second.apply == [change(med, ["dose": .int(0), "total": .int(7)])])
        #expect(second.deletions == [SyncChange(kind: .medication, id: gone.id, data: nil)])
    }

    /// Hết viên theo số trong file cũ nên đợt tự đóng; tài khoản đã mua thêm rồi bác sĩ ngưng. Không được mở lại.
    @Test func selfClosedCourseFollowsTheAccount() {
        func course(_ f: [String: JSONValue]) -> SyncChange { SyncChange(kind: .course, id: med.id, data: .object(f)) }
        let open = course(["autoClosed": .bool(false)]), stopped = course(["autoClosed": .bool(false), "endDate": .int(9), "endReasonRaw": .string("stopped")])
        let selfClosed = course(["autoClosed": .bool(true), "endDate": .int(5), "endReasonRaw": .string("cured")])
        #expect(Sync.rebase(base: [open], local: [selfClosed], server: [stopped]).apply == [stopped])
        // Người dùng đã chấm điểm là đã nói xong đợt: giữ.
        let rated = course(["autoClosed": .bool(true), "endDate": .int(5), "endReasonRaw": .string("cured"), "rating": .int(4)])
        #expect(Sync.rebase(base: [open], local: [rated], server: [open]).apply == [rated])
    }

    @Test func recordMadeAfterRestoreWithAFixedIdWins() {
        let mine = change(med, ["day": .string("2027-05-01")]), theirs = change(med, ["day": .string("2026-01-01")])
        #expect(Sync.rebase(base: [], local: [mine], server: [theirs]).apply == [mine])
    }

    /// File bị sửa tay với số khổng lồ: trước đây khôi phục xong thì app văng ở mỗi lần mở.
    @Test func refusesAbsurdNumbers() throws {
        func record(_ data: [String: Any], kind: String = "medication") -> [[String: Any]] { [["kind": kind, "id": UUID().uuidString, "data": data]] }
        for bad in [Int.max, Int.min, 200_000_000_000] {
            #expect(throws: Backup.Failure.unreadable) { try Backup.read(file { $0["records"] = record(["slotDoses": ["sang": bad]]) }) }
        }
        #expect(throws: Backup.Failure.unreadable) { try Backup.read(file { $0["records"] = record(["startDate": 1e18]) }) }
        #expect(throws: Backup.Failure.unreadable) { try Backup.read(file { $0["settings"] = ["times": ["sang": ["hour": Int.max]]] }) }
        let payload = Data(#"{"value":1e300}"#.utf8).base64EncodedString()
        #expect(throws: Backup.Failure.unreadable) { try Backup.read(file { $0["records"] = record(["payload": payload], kind: "care_record") }) }
        #expect(throws: Never.self) { try Backup.read(file { $0["records"] = record(["startDate": 815_000_000.5, "photo": "AAAA"]) }) }
        #expect(!SlotTimes(sang: .init(hour: 7, minute: 0), trua: .init(hour: 12, minute: 0), toi: .init(hour: 40, minute: 0)).isOrdered)
        #expect(!SlotTimes(sang: .init(hour: 7, minute: 0), trua: .init(hour: 12, minute: 0), toi: .init(hour: .max, minute: 0)).isOrdered)
    }
}
