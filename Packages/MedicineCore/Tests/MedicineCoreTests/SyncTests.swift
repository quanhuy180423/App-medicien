import Foundation
import Testing
@testable import MedicineCore

/// Server giả theo hợp đồng backend: id duy nhất theo (kind, id), bia mộ vĩnh viễn, intake chỉ thêm,
/// con trỏ là số thứ tự nhận; có thể làm hỏng lần đẩy thứ n giữa lô (đã lưu một phần).
actor FakeServer: SyncTransport {
    struct Row { var seq: Int; var change: SyncChange }
    var rows: [SyncRef: Row] = [:]
    var seq = 0
    var pageSize = 2
    var failPushAfter: Int?
    var failPull: SyncError?
    var pushCalls = 0

    func setFailPushAfter(_ n: Int?) { failPushAfter = n }
    func setFailPull(_ e: SyncError?) { failPull = e }

    func push(_ changes: [SyncChange]) async throws {
        pushCalls += 1
        for (i, c) in changes.enumerated() {
            if let n = failPushAfter, i >= n { throw SyncError.status(503) }
            if let old = rows[c.ref] {
                if old.change.isTombstone || old.change == c { continue }
                if c.kind == .intakeRecord && !c.isTombstone { continue }
            }
            seq += 1
            rows[c.ref] = Row(seq: seq, change: c)
        }
    }

    func pull(cursor: String?) async throws -> SyncPage {
        if let failPull { throw failPull }
        let after = Int(cursor ?? "0") ?? 0
        let next = rows.values.filter { $0.seq > after }.sorted { $0.seq < $1.seq }
        let page = Array(next.prefix(pageSize))
        return SyncPage(changes: page.map(\.change), cursor: page.last.map { String($0.seq) } ?? cursor ?? "0",
                        hasMore: next.count > page.count)
    }

    var live: [SyncRef: SyncChange] { rows.filter { !$0.value.change.isTombstone }.mapValues(\.change) }
}

/// Máy giả: kho bản ghi + hàng đợi + con trỏ, áp dụng thay đổi kéo về theo `Sync.action`.
struct FakeDevice {
    var store: [SyncRef: JSONValue] = [:]
    var queue: [SyncRef] = []
    var cursor: String?

    mutating func write(_ ref: SyncRef, _ value: JSONValue?) {
        store[ref] = value
        queue.append(ref)
    }

    /// `during`: thao tác của người dùng sau khi đẩy xong, trước khi áp dụng phần kéo về.
    mutating func sync(_ server: FakeServer, during: (inout FakeDevice) -> Void = { _ in }) async throws {
        try await Sync.push(Sync.outgoing(touched: queue, current: { store[$0] }), via: server)
        queue = []
        let (changes, next, _) = try await Sync.pullAll(from: cursor, via: server)
        during(&self)
        for c in Sync.applicable(changes, pending: Set(queue)) {
            switch Sync.action(for: c, existsLocally: store[c.ref] != nil) {
            case .insert, .update: store[c.ref] = c.data
            case .delete: store[c.ref] = nil
            case .ignore: break
            }
        }
        cursor = next
    }
}

@Suite struct SyncTests {
    let medA = SyncRef(.medication, "A")

    func intake(_ id: String, med: String = "A") -> (SyncRef, JSONValue) {
        (SyncRef(.intakeRecord, id), .object(["medID": .string(med), "dayID": .string("2026-11-18"), "slotRaw": .string("sang"), "pills": .int(1)]))
    }

    @Test func jsonKeepsIntsDatesAndPhotoBytes() throws {
        struct Med: Codable, Equatable { var totalPills: Int; var startDate: Date; var photo: Data?; var spacing: Double? }
        let m = Med(totalPills: 30, startDate: Date(timeIntervalSinceReferenceDate: 815_000_000.123456), photo: Data([0, 1, 255]), spacing: nil)
        let v = try JSONValue(encoding: m)
        guard case .object(let o) = v else { Issue.record("not object"); return }
        #expect(o["totalPills"] == .int(30))
        #expect(o["spacing"] == nil)
        // Đi qua dạng dây (như server lưu rồi trả lại) vẫn đúng từng giá trị.
        let wire = try JSONEncoder().encode(SyncChange(kind: .medication, id: "A", data: v))
        let back = try JSONDecoder().decode(SyncChange.self, from: wire)
        #expect(try back.data?.decode(Med.self) == m)
    }

    @Test func tombstoneWireFormat() throws {
        let json = try #require(String(data: JSONEncoder().encode(SyncChange(kind: .intakeRecord, id: "x", data: nil)), encoding: .utf8))
        #expect(json.contains("\"deleted\":true") && !json.contains("data"))
        let pulled = try JSONDecoder().decode(SyncPage.self, from: Data(#"{"changes":[{"kind":"dose_snooze","id":"s","deleted":true},{"kind":"slot_times","id":"slot_times","deleted":false,"data":{"a":1}}],"cursor":"7","has_more":false}"#.utf8))
        #expect(pulled.changes[0].isTombstone && pulled.changes[0].kind == .doseSnooze)
        #expect(pulled.changes[1].data == .object(["a": .int(1)]) && pulled.cursor == "7" && !pulled.hasMore)
    }

    @Test func unknownKindIsSkippedNotFatal() throws {
        let json = #"{"changes":[{"kind":"from_the_future","id":"1","deleted":false,"data":{}},{"kind":"skip_record","id":"2","deleted":true}],"cursor":"9","has_more":false}"#
        let page = try JSONDecoder().decode(SyncPage.self, from: Data(json.utf8))
        #expect(page.changes == [SyncChange(kind: .skipRecord, id: "2", data: nil)] && page.skippedUnknown && page.cursor == "9")
        // Loại đã biết mà thiếu trường thì vẫn là lỗi.
        #expect(throws: (any Error).self) {
            try JSONDecoder().decode(SyncPage.self, from: Data(#"{"changes":[{"kind":"course"}],"cursor":"9","has_more":false}"#.utf8))
        }
    }

    @Test func outgoingDedupesAndTombstonesWhatIsGone() {
        let out = Sync.outgoing(touched: [medA, SyncRef(.intakeRecord, "1"), medA]) { $0 == medA ? .object([:]) : nil }
        #expect(out.map(\.ref) == [medA, SyncRef(.intakeRecord, "1")])
        #expect(!out[0].isTombstone && out[1].isTombstone)
    }

    @Test func batchesParentsFirstAndSplitBySize() {
        let photo = JSONValue.object(["photo": .string(String(repeating: "x", count: 600))])
        let changes = [SyncChange(kind: .intakeRecord, id: "i", data: .object([:])),
                       SyncChange(kind: .medication, id: "m1", data: photo),
                       SyncChange(kind: .medication, id: "m2", data: photo),
                       SyncChange(kind: .medication, id: "huge", data: .object(["photo": .string(String(repeating: "x", count: 2000))])),
                       SyncChange(kind: .prescription, id: "p", data: .object([:]))]
        let b = Sync.batches(changes, maxBytes: 1000)
        #expect(b.map { $0.map(\.id) } == [["p", "m1"], ["m2", "i"], ["huge"]])
    }

    @Test func actionRules() {
        let live = SyncChange(kind: .intakeRecord, id: "1", data: .object([:]))
        #expect(Sync.action(for: live, existsLocally: true) == .ignore)
        #expect(Sync.action(for: live, existsLocally: false) == .insert)
        let med = SyncChange(kind: .medication, id: "A", data: .object([:]))
        #expect(Sync.action(for: med, existsLocally: true) == .update)
        let gone = SyncChange(kind: .medication, id: "A", data: nil)
        #expect(Sync.action(for: gone, existsLocally: true) == .delete)
        #expect(Sync.action(for: gone, existsLocally: false) == .ignore)
    }

    @Test func latestKeepsLastPerRecord() {
        let a1 = SyncChange(kind: .medication, id: "A", data: .int(1))
        let a2 = SyncChange(kind: .medication, id: "A", data: .int(2))
        let p = SyncChange(kind: .prescription, id: "P", data: .int(0))
        #expect(Sync.latest([a1, p, a2]) == [p, a2])
    }

    @Test func pullPaginatesAndResumesFromCursor() async throws {
        let server = FakeServer()
        try await server.push((1...5).map { SyncChange(kind: .intakeRecord, id: "\($0)", data: .object([:])) })
        let first = try await Sync.pullAll(from: nil, via: server)
        #expect(first.changes.count == 5 && first.cursor == "5")
        let again = try await Sync.pullAll(from: first.cursor, via: server)
        #expect(again.changes.isEmpty && again.cursor == "5")
        try await server.push([SyncChange(kind: .intakeRecord, id: "6", data: .object([:]))])
        #expect(try await Sync.pullAll(from: "5", via: server).changes.map(\.id) == ["6"])
    }

    /// AC-32/33: đẩy hỏng giữa lô thì hàng đợi còn nguyên; đẩy lại cả hàng đợi không nhân đôi.
    @Test func failedPushKeepsQueueAndRetryDoesNotDuplicate() async throws {
        let server = FakeServer()
        var phone = FakeDevice()
        for i in 1...4 { let (r, v) = intake("\(i)"); phone.write(r, v) }
        phone.write(medA, .object(["name": .string("Para")]))
        await server.setFailPushAfter(2)
        await #expect(throws: SyncError.status(503)) { try await phone.sync(server) }
        #expect(phone.queue.count == 5 && phone.store.count == 5)
        await server.setFailPushAfter(nil)
        try await phone.sync(server)
        try await phone.sync(server)
        #expect(await server.live.count == 5)
        #expect(phone.queue.isEmpty && phone.store.count == 5)
    }

    /// AC-36/38/43 + quy tắc 1, 2: hai máy cùng ghi một cữ giữ cả hai; hoàn tác chỉ xoá đúng bản đó;
    /// áp dụng lại thay đổi của chính mình vô hại; đăng nhập lại (con trỏ cũ) không nhân đôi.
    @Test func twoDevicesKeepBothIntakesAndTombstoneOnlyThatOne() async throws {
        let server = FakeServer()
        var one = FakeDevice(), two = FakeDevice()
        one.write(medA, .object(["name": .string("Para")]))
        try await one.sync(server)
        try await two.sync(server)
        #expect(two.store[medA] == .object(["name": .string("Para")]))

        let (r1, v1) = intake("one"), (r2, v2) = intake("two")
        one.write(r1, v1)
        two.write(r2, v2)
        try await one.sync(server)
        try await two.sync(server)
        try await one.sync(server)
        #expect(one.store[r1] != nil && one.store[r2] != nil && two.store[r1] != nil && two.store[r2] != nil)

        one.write(r1, nil) // Hoàn tác
        try await one.sync(server)
        try await two.sync(server)
        #expect(two.store[r1] == nil && two.store[r2] != nil)

        // Máy khác đẩy lại lô cũ có bản ghi đã xoá: không hồi sinh.
        try await server.push([SyncChange(kind: .intakeRecord, id: "one", data: v1)])
        try await two.sync(server)
        #expect(two.store[r1] == nil)

        let before = await server.rows.count
        try await one.sync(server)
        try await one.sync(server)
        #expect(await server.rows.count == before)
    }

    /// Server trả lại chính bản vừa đẩy: hoàn tác hay sửa lúc đang đồng bộ không được bị bản cũ đó đè.
    @Test func editsMadeDuringSyncSurviveTheEcho() async throws {
        let server = FakeServer()
        var phone = FakeDevice(), other = FakeDevice()
        let (r, v) = intake("1")
        phone.write(r, v)
        phone.write(medA, .object(["sang": .int(2)]))
        let halved: JSONValue = .object(["sang": .int(1)])
        try await phone.sync(server) { $0.write(r, nil); $0.write(medA, halved) }
        #expect(phone.store[r] == nil && phone.store[medA] == halved)
        try await phone.sync(server)
        try await other.sync(server)
        #expect(phone.store[r] == nil && phone.store[medA] == halved)
        #expect(other.store[r] == nil && other.store[medA] == halved)
    }

    /// Bia mộ vẫn thắng bản sửa đang chờ, vì server không bao giờ cho hồi sinh.
    @Test func tombstoneBeatsPendingEdit() {
        let dead = SyncChange(kind: .medication, id: "A", data: nil), edit = SyncChange(kind: .medication, id: "B", data: .object([:]))
        #expect(Sync.applicable([dead, edit], pending: [dead.ref, edit.ref]) == [dead])
    }

    /// Quy tắc 3: bản sửa server nhận sau cùng thắng ở cả hai máy.
    @Test func lastEditReceivedWins() async throws {
        let server = FakeServer()
        var one = FakeDevice(), two = FakeDevice()
        one.write(medA, .object(["totalPills": .int(10)]))
        try await one.sync(server)
        try await two.sync(server)
        one.write(medA, .object(["totalPills": .int(20)]))
        two.write(medA, .object(["totalPills": .int(30)]))
        try await one.sync(server)
        try await two.sync(server)
        try await one.sync(server)
        #expect(one.store[medA] == .object(["totalPills": .int(30)]))
        #expect(two.store[medA] == .object(["totalPills": .int(30)]))
    }

    @Test func pullFailureLeavesCursorAndStore() async throws {
        let server = FakeServer()
        var phone = FakeDevice()
        let (r, v) = intake("1")
        phone.write(r, v)
        await server.setFailPull(.unauthorized)
        await #expect(throws: SyncError.unauthorized) { try await phone.sync(server) }
        #expect(phone.cursor == nil && phone.store[r] == v)
    }

    @Test func rejectedSessionBecomesExpired() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        var r = AccountRecord()
        r.loggedIn(.apple(sub: "userA"), expiresAt: now.addingTimeInterval(3600))
        r.sessionRejected(now: now)
        #expect(r.mode(now: now) == .expired)
        var local = AccountRecord()
        local.continueLocally()
        local.sessionRejected(now: now)
        #expect(local.mode(now: now) == .localOnly)
    }
}
