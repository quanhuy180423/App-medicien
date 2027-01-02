import Foundation
import Testing
@testable import MedicineCore

/// Hai ông bà chung một máy: hai thuốc của chủ máy, một thuốc của Bà, cùng cữ Sáng (8:00).
struct PeopleTests {
    private let mine = med(start: 16, slots: [.sang], total: 30)
    private let mine2 = med(start: 16, slots: [.sang], total: 30)
    private let hers: MedPlan = { var m = med(start: 16, slots: [.sang], total: 30); m.person = "Bà"; return m }()
    private let sang = key(16, .sang)

    private func snap(taken: [MedPlan] = [], snoozes: [DoseKey: Date] = [:], skips: Set<DoseKey> = []) -> Snapshot {
        Snapshot(meds: [mine, mine2, hers], intakes: taken.map { Intake(medID: $0.id, key: sang, takenAt: oct(16, 8, 2), pills: 1) },
                 snoozes: snoozes, skips: skips, times: .standard, calendar: vnCal)
    }

    @Test func onePersonTakingKeepsRingingForTheOther() {
        let s = snap(taken: [mine, mine2])
        #expect(s.status(of: sang, now: oct(16, 8, 3)) == .partial(taken: 2, of: 3))
        #expect(s.ringStatus(of: sang, now: oct(16, 8, 3)) == .due)
        #expect(s.pendingPeople(at: sang, now: oct(16, 8, 3)) == ["Bà"])
        #expect(s.alarmOccurrences(now: oct(16, 8, 3), horizonDays: 1).map(\.fireDate) == [oct(16, 8, 10), oct(16, 8, 20)])
        // Uống sớm trước giờ cữ: chuông đúng giờ vẫn còn cho người kia.
        #expect(s.alarmOccurrences(now: oct(16, 7, 0), horizonDays: 1).first?.fireDate == oct(16, 8, 0))
    }

    /// Một người uống thiếu thì vẫn im như trước nay.
    @Test func ownPartialStaysSilent() {
        var s = snap(taken: [mine])
        s.meds = [mine, mine2]
        #expect(s.ringStatus(of: sang, now: oct(16, 8, 3)) == .partial(taken: 1, of: 2))
        #expect(s.alarmOccurrences(now: oct(16, 8, 3), horizonDays: 1).isEmpty)
        #expect(s.ringForOthers(after: sang, now: oct(16, 8, 3)) == nil)
        // Mỗi người đều đã uống một phần: cũng im.
        var both = snap(taken: [mine, hers])
        #expect(both.ringStatus(of: sang, now: oct(16, 8, 3)) == .partial(taken: 2, of: 3))
        both = snap(taken: [mine, mine2, hers])
        #expect(both.ringStatus(of: sang, now: oct(16, 8, 3)) == .taken(at: oct(16, 8, 2)))
    }

    /// Chuông đang reo tắt cho người vừa uống, rồi reo lại cho người kia, kể cả khi đó là lần nhắc cuối.
    @Test func ringingStopsThenComesBack() throws {
        for minute in [3, 21] {
            let now = oct(16, 8, minute)
            var s = snap(taken: [mine, mine2])
            let until = try #require(s.ringForOthers(after: sang, now: now))
            s.snoozes[sang] = until
            let ringing = ExistingAlarm(id: sang.alarmID(.main, fireDate: oct(16, 8, 0)), isAlerting: true, fireDate: oct(16, 8, 0))
            let changes = s.alarmChanges(existing: [ringing], now: now)
            #expect(changes.stop == [ringing.id])
            #expect(changes.schedule.contains { $0.fireDate == until && $0.key == sang })
            #expect(s.alarmToOpen(existing: [ringing], opened: [], now: now) == nil)
        }
    }

    @Test func noRingAfterSkipOrCutoff() {
        #expect(snap(taken: [mine, mine2], skips: [sang]).ringStatus(of: sang, now: oct(16, 8, 30)) == .skipped)
        #expect(snap(taken: [mine, mine2]).ringForOthers(after: sang, now: sang.cutoff(times: .standard, calendar: vnCal).addingTimeInterval(-60)) == nil)
    }

    @Test func siriNamesEachPerson() {
        #expect(snap(taken: [mine, mine2]).spokenToday(now: oct(16, 8, 3)) == "Cữ sáng: chủ máy đã uống, Bà chưa ghi uống.")
        #expect(snap().spokenDose(sang, of: "Bà", items: [("Amlodipin", 1, nil)]) == "Cữ sáng. Thuốc của Bà. Uống 1 loại. Amlodipin, 1 viên.")
    }

    @Test func namesAreCleaned() {
        #expect(People.clean("  ") == nil)
        #expect(People.clean("Tôi") == nil)
        #expect(People.clean(" bà   ngoại ", existing: ["Bà Ngoại"]) == "Bà Ngoại")
        #expect(People.sorted(["Ông", nil, "Bà", "Bà"]) == ["", "Bà", "Ông"])
        #expect(People.tag("Metformin", nil) == "Metformin" && People.tag("Metformin", "Bà") == "Metformin (Bà)")
    }

    /// Dữ liệu widget ghi bởi bản cũ không có `person`.
    @Test func oldPlansStillDecode() throws {
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(hers)) as? [String: Any])
        json["person"] = nil
        #expect(try JSONDecoder().decode(MedPlan.self, from: JSONSerialization.data(withJSONObject: json)).person == nil)
    }
}
