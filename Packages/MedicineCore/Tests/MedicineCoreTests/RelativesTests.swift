import Foundation
import Testing
@testable import MedicineCore

private let med = "11111111-1111-1111-1111-111111111111"
private let other = "22222222-2222-2222-2222-222222222222"

/// Giây kể từ 2001 của một thời điểm RFC 3339.
private func ref(_ text: String) -> Double { RelativeBoard.date(text)!.timeIntervalSinceReferenceDate }

private func json(_ id: String, name: String = "Huyết áp", slots: String = #"{"sang":1}"#, pills: Int = 60,
                  start: String = "2026-12-01T00:00:00Z", extra: String = "") -> String {
    #"{"id":"\#(id)","courseID":"\#(med)","name":"\#(name)","slotDoses":\#(slots),"totalPills":\#(pills),"startDate":\#(ref(start))\#(extra)}"#
}

private func taken(_ id: String, _ day: String, _ slot: String, _ at: String) -> String {
    #"{"medID":"\#(id)","dayID":"\#(day)","slotRaw":"\#(slot)","takenAt":\#(ref(at)),"pills":1}"#
}

/// Giờ cữ mặc định 08:00 / 12:00 / 18:30, múi giờ máy mẹ UTC+7.
private func board(synced: String?, server: String = "2026-12-24T05:00:00Z", zone: String? = "Asia/Ho_Chi_Minh",
                   meds: [String] = [json(med)], intakes: [String] = [], skips: String = "[]", snoozes: String = "[]") throws -> RelativeBoard? {
    func opt(_ s: String?) -> String { s.map { "\"\($0)\"" } ?? "null" }
    let body = #"{"time_zone":\#(opt(zone)),"synced_at":\#(opt(synced)),"server_time":"\#(server)","slot_times":null,"meds":[\#(meds.joined(separator: ","))],"intakes":[\#(intakes.joined(separator: ","))],"snoozes":\#(snoozes),"skips":\#(skips)}"#
    return RelativeBoard(try JSONDecoder().decode(RelativeData.self, from: Data(body.utf8)))
}

private func todayText(_ board: RelativeBoard) -> [String] { board.today.map { board.text($0.status) } }

@Test func relativeNeverSyncedConcludesNothing() throws {
    #expect(try board(synced: nil) == nil)
    #expect(try board(synced: "2026-12-24T04:00:00Z", zone: nil) == nil)
    #expect(try board(synced: "2026-12-24T04:00:00Z", zone: "Khong/Co") == nil)
}

/// Cữ Sáng 08:00 giờ Việt Nam = 01:00Z.
@Test(arguments: [("2026-12-24T00:59:59Z", "Chưa có tin mới từ 07:59"),
                  ("2026-12-24T01:00:00Z", "Chưa có tin mới từ 08:00"),
                  ("2026-12-24T01:00:01Z", "Chưa ghi uống (tính đến 08:00)"),
                  ("2026-12-23T13:00:00Z", "Chưa có tin mới từ 20:00 ngày 23/12")])
func relativeConcludesOnlyAfterSyncPastDoseTime(synced: String, expected: String) throws {
    let b = try #require(try board(synced: synced))
    #expect(todayText(b) == [expected])
    #expect(b.today[0].status.needsAsking)
}

@Test func relativeUpcomingAndSnoozed() throws {
    let before = try #require(try board(synced: "2026-12-24T00:00:00Z", server: "2026-12-24T00:30:00Z"))
    #expect(todayText(before) == ["Cữ tới 08:00"])
    #expect(!before.today[0].status.needsAsking)
    let snoozed = #"[{"dayID":"2026-12-24","slotRaw":"sang","until":\#(ref("2026-12-24T01:20:00Z"))}]"#
    let b = try #require(try board(synced: "2026-12-24T01:05:00Z", server: "2026-12-24T01:10:00Z", snoozes: snoozed))
    #expect(todayText(b) == ["Chưa ghi uống (tính đến 08:05)"])
}

/// Máy người xem ở đâu cũng vậy: ngày và giờ theo máy mẹ.
@Test func relativeUsesOwnerTimeZoneAroundMidnight() throws {
    let night = json(med, slots: #"{"toi":1}"#)
    // 17:30Z ngày 24 là 00:30 ngày 25 ở Việt Nam, còn là 12:30 ngày 24 ở New York.
    let vn = try #require(try board(synced: "2026-12-24T17:10:00Z", server: "2026-12-24T17:30:00Z", meds: [night]))
    #expect(todayText(vn) == ["Cữ tới 18:30"])
    #expect(vn.past.first?.day.id == "2026-12-24")
    #expect(vn.past.first.map { vn.text($0.doses[0].status) } == "Chưa ghi uống (tính đến 00:10)")
    #expect(vn.stamp(RelativeBoard.date("2026-12-24T16:59:00Z")!) == "23:59 ngày 24/12")
    let ny = try #require(try board(synced: "2026-12-24T17:10:00Z", server: "2026-12-24T17:30:00Z", zone: "America/New_York", meds: [night]))
    #expect(todayText(ny) == ["Cữ tới 18:30"])
    #expect(ny.past.first?.day.id == "2026-12-23")
}

@Test func relativeOldDoseFollowsSameRuleAndNeverSaysMissed() throws {
    // Lần đồng bộ cuối 10:00 ngày 22: cữ ngày 22 đã đồng bộ sau giờ, cữ ngày 23 thì chưa.
    let b = try #require(try board(synced: "2026-12-22T03:00:00Z"))
    #expect(b.past.count == 6)
    #expect(b.past.map { b.text($0.doses[0].status) }.prefix(2) == ["Chưa có tin mới từ 10:00 ngày 22/12",
                                                                   "Chưa ghi uống (tính đến 10:00 ngày 22/12)"])
    let all = (b.today + b.past.flatMap(\.doses)).map { b.text($0.status) }
    #expect(!all.contains { $0.contains("Quên") || $0.contains("Bỏ lỡ") })
}

@Test func relativeTakenPartialSkippedDuplicate() throws {
    let both = [json(med, slots: #"{"sang":1,"trua":1}"#), json(other, name: "  ", slots: #"{"sang":1}"#)]
    let b = try #require(try board(synced: "2026-12-24T04:00:00Z", server: "2026-12-24T06:00:00Z", meds: both,
                                   intakes: [taken(med, "2026-12-24", "sang", "2026-12-24T01:05:00Z"),
                                             taken(med, "2026-12-24", "sang", "2026-12-24T01:07:00Z")],
                                   skips: #"[{"dayID":"2026-12-24","slotRaw":"trua"}]"#))
    #expect(todayText(b) == ["Đã uống 1 trên 2 loại", "Bỏ qua"])
    #expect(b.today[0].status.needsAsking && !b.today[1].status.needsAsking)
    #expect(b.today[0].medNames == ["Huyết áp", "Thuốc 2"])
    #expect(b.duplicates == ["Huyết áp cữ Sáng: Có thể đã uống trùng"])
    let done = try #require(try board(synced: "2026-12-24T04:00:00Z",
                                      intakes: [taken(med, "2026-12-24", "sang", "2026-12-24T01:05:00Z")]))
    #expect(todayText(done) == ["Đã uống lúc 08:05"])
}

@Test func relativeLowStockThresholdCountsPillsTakenBeforeWindow() throws {
    // Sau giờ cữ Sáng hôm nay còn N viên, mỗi ngày 1 viên.
    func low(_ total: Int) throws -> [String] {
        let m = json(med, pills: total, extra: #","pillsTakenBefore":10"#)
        return try #require(try board(synced: "2026-12-24T04:00:00Z", meds: [m],
                                      intakes: [taken(med, "2026-12-24", "sang", "2026-12-24T01:05:00Z")])).lowStock.map(\.text)
    }
    // daysCovered tính cả hôm nay (đã uống).
    #expect(try low(13) == ["Huyết áp chỉ còn đủ 3 ngày"])
    #expect(try low(14) == [])
    #expect(try low(11) == ["Huyết áp đã hết thuốc"])
}

/// Cùng dữ liệu, máy mẹ (đủ ghi nhận, tổng viên gốc) và người xem (server đã cộng phần trước cửa sổ) báo sắp hết như nhau (AC-114).
@Test func relativeLowStockMatchesOwner() throws {
    let start = "2026-12-01T00:00:00Z"
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Asia/Ho_Chi_Minh")!
    let now = RelativeBoard.date("2026-12-24T05:00:00Z")!
    let ids = [UUID(uuidString: med)!, UUID(uuidString: other)!]
    // Cả hai còn đủ 2 ngày; thuốc thứ hai thuộc đợt "Dùng lại".
    let plans = ids.map {
        MedPlan(id: $0, slotDoses: ["sang": 1], past: [], totalPills: 13, startDate: RelativeBoard.date(start)!, endDate: nil,
                spacing: .off, calendar: calendar, times: .standard)
    }
    let history = ids.flatMap { id in
        (14...23).map { Intake(medID: id, key: DoseKey(day: DayStamp(id: "2026-12-\($0)")!, slot: .sang), takenAt: now, pills: 1) }
    }
    let owner = Snapshot(meds: plans, intakes: history, snoozes: [:], times: .standard, calendar: calendar)
    let ownerLow = owner.lowStockMeds(days: RelativeBoard.lowStockDays, now: now, excluding: [ids[1]]).map(\.id)

    let meds = [json(med, pills: 13, extra: #","pillsTakenBefore":10"#),
                json(other, pills: 13, extra: #","pillsTakenBefore":10,"plannedDoses":13"#)]
    let viewer = try #require(try board(synced: "2026-12-24T04:00:00Z", meds: meds))
    #expect(viewer.lowStock.map(\.id) == ownerLow)
    #expect(ownerLow == [ids[0]])
}

@Test func relativeEndedCourseOnlyInHistory() throws {
    let ended = json(med, extra: ",\"endDate\":\(ref("2026-12-22T05:00:00Z"))")
    let b = try #require(try board(synced: "2026-12-24T04:00:00Z", meds: [ended]))
    #expect(b.today.isEmpty && b.lowStock.isEmpty)
    #expect(b.past.first?.day.id == "2026-12-22")
}

/// Thêm cữ Trưa lúc 10:00 ngày 23 (giờ VN): các ngày trước đó không được hiện cữ Trưa (AC-132).
@Test func relativePastScheduleFromServer() throws {
    let history = #","pastDoses":[{"until":\#(ref("2026-12-23T03:00:00Z")),"slotDoses":{"sang":1}}]"#
    let edited = json(med, slots: #"{"sang":1,"trua":1}"#, extra: history)
    let b = try #require(try board(synced: "2026-12-24T04:00:00Z", meds: [edited]))
    #expect(b.past.map { $0.doses.map(\.key.slot) }.prefix(3) == [[.sang, .trua], [.sang], [.sang]])
    // Thiếu trường hoặc null: tính theo lịch hiện tại.
    for extra in ["", #","pastDoses":null"#] {
        let old = try #require(try board(synced: "2026-12-24T04:00:00Z", meds: [json(med, slots: #"{"sang":1,"trua":1}"#, extra: extra)]))
        #expect(old.past.last?.doses.map(\.key.slot) == [.sang, .trua])
    }
}

/// Một máy hai người: người xem phải biết ai chưa uống, không đoán từ "1 trên 2 loại".
@Test func relativeNamesWhoTookWhat() throws {
    let meds = [json(med, pills: 1), json(other, name: "Canxi", extra: #","person":"Bà Lan""#)]
    let b = try #require(try board(synced: "2026-12-24T04:00:00Z", meds: meds,
                                   intakes: [taken(other, "2026-12-24", "sang", "2026-12-24T01:05:00Z")]))
    #expect(b.today[0].people.map(\.who) == ["", "Bà Lan"])
    #expect(b.today[0].people.map { b.text($0.status) } == ["Chưa ghi uống (tính đến 11:00)", "Đã uống lúc 08:05"])
    #expect(b.today[0].people.map(\.medNames) == [["Huyết áp"], ["Canxi"]])
    // Cữ chỉ có thuốc của một người khác chủ máy vẫn phải nói là của ai.
    let one = try #require(try board(synced: "2026-12-24T04:00:00Z", meds: [json(other, name: "Canxi", pills: 2, extra: #","person":"Bà Lan""#)]))
    #expect(one.today[0].people.map(\.who) == ["Bà Lan"])
    #expect(one.lowStock.map(\.text) == ["Canxi (Bà Lan) chỉ còn đủ 2 ngày"])
    #expect(try #require(try board(synced: "2026-12-24T04:00:00Z")).today[0].people.isEmpty)
}

@Test func inviteTexts() {
    #expect(InviteText.sanitizedCode("0471 8265 9") == "04718265")
    #expect(InviteText.name("   ") == nil)
    #expect(InviteText.name(" Mẹ ") == "Mẹ")
    #expect(InviteText.name(String(repeating: "a", count: 30)) != nil)
    #expect(InviteText.name(String(repeating: "a", count: 31)) == nil)
    #expect(InviteText.expiry(secondsLeft: 900) == "Hết hạn sau 15 phút")
    #expect(InviteText.expiry(secondsLeft: 59) == "Hết hạn sau 59 giây")
    #expect(InviteText.expiry(secondsLeft: 0) == nil)
}

/// Thuốc không tên được đánh số theo (ngày bắt đầu, id) như máy mẹ, không theo thứ tự server trả về.
@Test func relativeNumbersUnnamedMedsRegardlessOfInputOrder() throws {
    let first = "AAAAAAAA-0000-0000-0000-000000000000", second = "BBBBBBBB-0000-0000-0000-000000000000"
    let low = [json(first, name: "", pills: 1, start: "2026-12-02T00:00:00Z"), json(second, name: "", start: "2026-12-01T00:00:00Z")]
    for input in [low, low.reversed()] {
        let b = try #require(try board(synced: "2026-12-24T00:00:00Z", server: "2026-12-24T00:30:00Z", meds: input))
        #expect(b.today[0].medNames == ["Thuốc 1", "Thuốc 2"])
        // Thuốc sắp hết là thuốc bắt đầu muộn hơn, dù server trả nó trước hay sau.
        #expect(b.lowStock.map(\.text) == ["Thuốc 2 chỉ còn đủ 1 ngày"])
    }
}
