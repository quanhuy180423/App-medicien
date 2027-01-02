import Foundation
import MedicineCore
import SwiftData
import WidgetKit

@MainActor
final class DoseService {
    let context: ModelContext

    init(context: ModelContext) {
        self.context = context
    }

    // ponytail: giao diện coi lỗi đọc là kho rỗng, không báo; đường đặt báo thức dùng `loadSnapshot` để dừng hẳn khi lỗi.
    func snapshot(meds: [Medication]? = nil) -> Snapshot {
        (try? loadSnapshot(meds: meds)) ?? {
            let settings = AppSettings.load()
            return Snapshot(meds: [], intakes: [], snoozes: [:], times: settings.times, calendar: .current, reminder: settings.reminder)
        }()
    }

    /// Mọi thuốc, kể cả của đợt đã kết thúc: cho Lịch sử theo ngày.
    func allMedsSnapshot() -> Snapshot {
        snapshot(meds: (try? context.fetch(FetchDescriptor<Medication>())) ?? [])
    }

    /// `meds == nil`: chỉ thuốc của đợt đang mở, dùng cho báo thức, Hôm nay và sắp hết.
    func loadSnapshot(meds: [Medication]? = nil) throws -> Snapshot {
        let calendar = Calendar.current
        let meds = try meds ?? openCourseMeds()
        let ids = Set(meds.map(\.id))
        let records = try context.fetch(FetchDescriptor<IntakeRecord>())
        let intakes = records.compactMap { r -> Intake? in
            guard ids.contains(r.medID), let key = Self.key(dayID: r.dayID, slotRaw: r.slotRaw) else { return nil }
            return Intake(medID: r.medID, key: key, takenAt: r.takenAt, pills: r.pills)
        }
        var snoozes: [DoseKey: Date] = [:]
        for s in try context.fetch(FetchDescriptor<DoseSnooze>()) {
            if let key = Self.key(dayID: s.dayID, slotRaw: s.slotRaw) { snoozes[key] = s.until }
        }
        let skips = try Set(context.fetch(FetchDescriptor<SkipRecord>()).compactMap { Self.key(dayID: $0.dayID, slotRaw: $0.slotRaw) })
        let settings = AppSettings.load()
        var snap = Snapshot(meds: meds.map { $0.plan(calendar: calendar, times: settings.times) }, intakes: intakes, snoozes: snoozes, skips: skips,
                            times: settings.times, calendar: calendar, reminder: settings.reminder)
        let relief = try recentReliefDoses()
        if !relief.isEmpty {
            let rules = care(ReliefMed.self)
            // Đổi tên thuốc khi cần ("Thuốc đau đầu" thành "Panadol") thì lần vừa uống vẫn phải tính theo tên mới.
            let renamed = Dictionary(rules.map { ($0.id, $0.value.name) }, uniquingKeysWith: { a, _ in a })
            for med in meds {
                let who = med.person ?? ""
                let same = relief.filter { dose in
                    dose.value.belongs(to: who) && [dose.value.name, renamed[dose.value.medID] ?? ""].contains { sameMedicine($0, med.name ?? "") }
                }.map(\.date)
                guard !same.isEmpty else { continue }
                snap.outside[med.id] = same
                snap.relief[med.id] = try rules.filter { $0.value.belongs(to: who) && sameMedicine($0.value.name, med.name ?? "") }.map {
                    ReliefLoad(med: $0.value, relief: same, taken: try reliefTaken($0.value, id: $0.id, now: .now))
                }
            }
        }
        if meds.contains(where: { $0.rule != nil }) {
            let names = try medNames()
            let people = try medPeople()
            // Xa hơn khoảng cách lịch dài nhất thì không còn cảnh báo được gì.
            let from = Date.now.addingTimeInterval(-Double(DayRule.everyRange.upperBound + 1) * 24 * 3600)
            let recent = records.filter { $0.takenAt > from }
            let today = DayStamp(.now, calendar: calendar)
            for med in meds where med.rule != nil {
                // Hai hàm lượng bác sĩ kê xen kẽ ngày thì không phải uống trùng.
                let alternating = Set(meds.filter { isAlternating((med.name ?? "", med.rule), ($0.name ?? "", $0.rule), from: today) }.map(\.id))
                let twins = recent.filter { $0.medID != med.id && people[$0.medID, default: med.person ?? ""] == med.person ?? "" && !alternating.contains($0.medID) && sameMedicine($0.medName ?? names[$0.medID] ?? "", med.name ?? "") }.map(\.takenAt)
                if !twins.isEmpty { snap.twins[med.id] = twins }
            }
        }
        return snap
    }

    /// false khi chưa lưu được: không ghi gì, báo thức giữ nguyên để cữ còn được nhắc.
    @discardableResult
    func confirm(_ key: DoseKey, medIDs: [UUID], at: Date = .now) -> Bool {
        var seen = Set<UUID>()
        let unique = medIDs.filter { seen.insert($0).inserted }
        // Đọc lỗi thì không ghi: bộ lọc chống xác nhận hai lần cần đủ ghi nhận cũ.
        let snap: Snapshot
        let names: [UUID: String]
        do { (snap, names) = (try loadSnapshot(), try medNames()) } catch { Self.log("confirm fetch failed", error); return false }
        for id in snap.medIDsToRecord(unique, at: key) {
            guard let plan = snap.meds.first(where: { $0.id == id }) else { continue }
            context.insert(IntakeRecord(medID: id, key: key, takenAt: at, pills: snap.pills(plan, at: key),
                                        medName: names[id].flatMap { $0.isEmpty ? nil : $0 }))
        }
        deleteSnoozes(key)
        deleteSkips(key) // bỏ qua cũ không còn đúng khi đã uống
        // Một máy nhiều người: người này uống xong thì người kia vẫn được nhắc lại.
        var after = snap
        after.snoozes[key] = nil
        after.skips.remove(key)
        after.intakes += unique.map { Intake(medID: $0, key: key, takenAt: at, pills: 0) }
        if let until = after.ringForOthers(after: key, now: at) { context.insert(DoseSnooze(key: key, until: until)) }
        do { try context.save() } catch {
            Self.log("confirm save failed", error)
            context.rollback()
            return false
        }
        didChange()
        return true
    }

    /// Xoá ghi nhận của cả cữ (chỉ bản do máy này tạo nếu thuốc có cả bản từ đồng bộ); có `medIDs` thì chỉ xoá ghi nhận của các thuốc đó.
    /// Đợt tự đóng vì cữ vừa xoá mà nay còn cữ phải uống thì mở lại; đợt kết thúc bằng tay không bao giờ mở lại.
    /// `snoozedUntil`: lần hoãn mà `confirm` đã xoá; trả lại để hoàn tác xong vẫn được nhắc.
    func undo(_ key: DoseKey, medIDs: [UUID]? = nil, snoozedUntil: Date? = nil, now: Date = .now) {
        let (day, slot) = (key.day.id, key.slot.rawValue)
        var descriptor = FetchDescriptor<IntakeRecord>(predicate: #Predicate { $0.dayID == day && $0.slotRaw == slot })
        if let medIDs {
            let ids = Set(medIDs)
            descriptor = FetchDescriptor<IntakeRecord>(predicate: #Predicate { $0.dayID == day && $0.slotRaw == slot && ids.contains($0.medID) })
        }
        var removed: [IntakeRecord]
        do { removed = try context.fetch(descriptor) } catch { return Self.report("undo fetch failed", error) }
        // Cữ không chọn thuốc: không xoá bản ghi liều của thuốc đã xoá (máy khác xoá thuốc), chúng không hiện ở đâu để mẹ bấm nhầm.
        if medIDs == nil {
            let live = Set(((try? context.fetch(FetchDescriptor<Medication>())) ?? []).map(\.id))
            removed = removed.filter { live.contains($0.medID) }
        }
        // Mỗi thuốc: có bản của máy này thì chỉ xoá các bản đó (bản máy khác giữ, để máy kia không mất dữ liệu);
        // chỉ có bản từ máy khác thì vẫn xoá để người dùng không bị kẹt.
        let hasLocal = Set(removed.filter { $0.fromSync != true }.map(\.medID))
        removed = removed.filter { $0.fromSync != true || !hasLocal.contains($0.medID) }
        let affected = Set(removed.map(\.medID))
        removed.forEach(context.delete)
        // "Bỏ qua" ghi cho cả cữ: người kia đã bỏ qua mà giữ lại thì liều vừa huỷ cũng thành bỏ qua và không ai được nhắc.
        if !removed.isEmpty { deleteSkips(key) }
        if let snoozedUntil, snoozedUntil > now { deleteSnoozes(key); context.insert(DoseSnooze(key: key, until: snoozedUntil)) }
        do { try context.save() } catch { Self.report("undo save failed", error) }
        reopenAutoClosed(medIDs: affected, now: now)
        didChange()
    }

    /// Đợt tự đóng vì hết viên mà nay lại đủ viên: máy khác đã bấm "Đã mua thêm" trước khi máy này kịp đồng bộ.
    /// Người dùng đã chấm điểm hoặc bấm "Bỏ qua" là đã nói xong đợt, không tự mở lại.
    private func reopenRefilled(now: Date) {
        let courses = ((try? context.fetch(FetchDescriptor<Course>())) ?? [])
            .filter { $0.autoClosed && !$0.isOpen && $0.rating == nil && !$0.ratingDismissed && $0.group?.isActive == false && $0.group?.currentCourse == $0 }
        let ids = Set(courses.flatMap(\.liveMeds).map(\.id))
        if !ids.isEmpty { reopenAutoClosed(medIDs: ids, now: now) }
        if courses.contains(where: \.isOpen) { didChange() }
    }

    private func reopenAutoClosed(medIDs: Set<UUID>, now: Date) {
        let meds: [Medication]
        do { meds = try context.fetch(FetchDescriptor<Medication>(predicate: #Predicate { medIDs.contains($0.id) })) } catch {
            return Self.report("reopen fetch failed", error)
        }
        // Nhóm đã có đợt mở khác ("Dùng lại") thì không mở thêm: hai đợt mở là uống hai lần.
        for course in Set(meds.compactMap(\.course)) where course.autoClosed && !course.isOpen && course.group?.isActive != true {
            // Xét như đợt còn mở: bỏ cữ kết thúc mà `endDate` đặt cho từng thuốc.
            guard var snap = try? loadSnapshot(meds: course.liveMeds) else { continue }
            snap.meds = snap.meds.map { var plan = $0; plan.endKey = nil; return plan }
            guard !snap.isFinished(Set(course.liveMeds.map(\.id)), now: now) else { continue }
            course.endDate = nil
            course.endReasonRaw = nil
            course.autoClosed = false
            course.rating = nil
            course.ratingDismissed = false
        }
    }

    /// Chỉ hoãn cữ còn chờ và còn lần nhắc; `stop(id:)` có thể chạy SnoozeIntent cho cữ vừa uống xong.
    /// `promised`: màn khoá đã hứa nhắc lại (bấm "Đã uống" mà không ghi được cho ai) thì nhắc thêm dù đã hết số lần.
    func snooze(_ key: DoseKey, from: Date = .now, promised: Bool = false) {
        let snap = snapshot()
        switch snap.ringStatus(of: key, now: from) {
        case .due, .snoozed: break
        default: return
        }
        // Chuỗi nhắc đã hết: bản ghi hoãn sẽ hiện "Nhắc lại lúc …" mà không có gì reo.
        guard promised || snap.ringNumber(of: key, now: from) < snap.reminder.maxRings else { return }
        deleteSnoozes(key)
        context.insert(DoseSnooze(key: key, until: from.addingTimeInterval(snap.reminder.interval)))
        didChange()
    }

    /// Chỉ bỏ qua cữ còn chờ; xoá hoãn của cữ để chuỗi nhắc không chạy tiếp.
    func skip(_ key: DoseKey, at: Date = .now) {
        switch snapshot().ringStatus(of: key, now: at) {
        case .due, .snoozed: break
        default: return
        }
        deleteSnoozes(key)
        deleteSkips(key)
        context.insert(SkipRecord(key: key, at: at))
        didChange()
    }

    func unskip(_ key: DoseKey) {
        deleteSkips(key)
        didChange()
    }

    // MARK: - Nhóm và đợt

    /// Mỗi nhóm chưa có đợt (dữ liệu trước khi có đợt) được một đợt mở chứa mọi thuốc của nó. Chạy lại không đổi gì.
    func ensureCourses() {
        let groups: [Prescription]
        do { groups = try context.fetch(FetchDescriptor<Prescription>()) } catch { return Self.report("ensureCourses fetch failed", error) }
        let bare = groups.filter(\.courses.isEmpty)
        guard !bare.isEmpty else { return }
        for group in bare {
            let course = Course(startDate: group.startDate)
            context.insert(course)
            course.group = group
            group.meds.forEach { $0.course = course }
        }
        do { try context.save() } catch { Self.report("ensureCourses save failed", error) }
    }

    /// Bắt đầu hôm nay (hoặc ngày đã qua) thì tính từ lúc này; ngày sau thì từ 0:00 ngày đó.
    private static func startDate(_ day: Date, now: Date) -> Date {
        let midnight = Calendar.current.startOfDay(for: day)
        return midnight > now ? midnight : now
    }

    func createGroup(name: String, person: String? = nil, start: Date, now: Date = .now) -> Prescription {
        let startDate = Self.startDate(start, now: now)
        let group = Prescription(name: name, startDate: startDate, createdAt: now)
        group.person = person
        let course = Course(startDate: startDate)
        context.insert(group)
        context.insert(course)
        course.group = group
        didChange()
        return group
    }

    /// Thuốc thêm sau bắt đầu từ ngày muộn hơn trong hai ngày: lúc thêm và ngày bắt đầu của đợt.
    func addMedication(_ med: Medication, to course: Course, now: Date = .now) {
        med.startDate = max(now, course.startDate)
        context.insert(med)
        med.course = course
        med.prescription = course.group
        didChange()
    }

    func rename(_ group: Prescription, to name: String) {
        group.name = name
        didChange()
    }

    func setPerson(_ group: Prescription, to person: String?) {
        group.person = person
        didChange()
    }

    /// Những người có nhóm thuốc hoặc sổ sức khoẻ trên máy này, chủ máy ("") trước.
    func people() throws -> [String] {
        People.sorted(try context.fetch(FetchDescriptor<Prescription>()).map(\.person) + context.fetch(FetchDescriptor<CareRecord>()).people)
    }

    /// Chỉ đổi được khi đợt chưa có lần uống nào (đọc lỗi cũng coi là đã có).
    func setStart(_ course: Course, to day: Date, now: Date = .now) -> Bool {
        let ids = Set(course.liveMeds.map(\.id))
        let taken: Int
        do { taken = try context.fetchCount(FetchDescriptor<IntakeRecord>(predicate: #Predicate { ids.contains($0.medID) })) } catch {
            Self.report("setStart count failed", error)
            return false
        }
        guard taken == 0 else { return false }
        let start = Self.startDate(day, now: now)
        course.startDate = start
        course.liveMeds.forEach { $0.startDate = start }
        if course.group?.liveCourses.count == 1 { course.group?.startDate = start }
        didChange()
        return true
    }

    /// Đợt đã kết thúc thì không đổi; thuốc của đợt dừng ở cữ cuối cùng đã tới giờ lúc `at`.
    func endCourse(_ course: Course, reason: CourseEnd, at: Date = .now) {
        guard close(course, reason: reason, at: at) else { return }
        // Đợt chưa tới ngày bắt đầu thì chưa uống gì để chấm.
        if at < course.startDate { course.ratingDismissed = true }
        didChange()
    }

    private func close(_ course: Course, reason: CourseEnd, at: Date) -> Bool {
        guard course.isOpen else { return false }
        course.endDate = at
        course.endReasonRaw = reason.rawValue
        return true
    }

    func rate(_ course: Course, rating: Int?, note: String?) {
        course.rating = rating.map { min(max($0, 1), 10) }
        course.note = note
        didChange()
    }

    func dismissRating(_ course: Course) {
        course.ratingDismissed = true
        didChange()
    }

    /// Đóng ("Hết bệnh", tự động) mọi đợt đang mở có thuốc mà không còn cữ nào phải uống.
    /// Trả `true` khi có đợt vừa đóng (đã lưu qua `didChange`).
    @discardableResult
    func closeFinishedCourses(now: Date = .now) -> Bool {
        let courses: [Course], snap: Snapshot
        do {
            courses = try context.fetch(FetchDescriptor<Course>()).filter(\.isOpen)
            snap = try loadSnapshot()
        } catch { Self.report("closeFinishedCourses fetch failed", error); return false }
        var closed = false
        // Nhóm vừa tạo chưa có thuốc thì chưa xong.
        for course in courses where !course.liveMeds.isEmpty {
            let ids = Set(course.liveMeds.map(\.id))
            guard snap.isFinished(ids, now: now) else { continue }
            let last = snap.intakes.filter { ids.contains($0.medID) }.map(\.key).max()
            guard close(course, reason: .cured, at: last?.start(times: snap.times, calendar: snap.calendar) ?? now) else { continue }
            course.autoClosed = true
            closed = true
        }
        if closed { didChange() }
        return closed
    }

    /// Đợt mới của nhóm với bản sao từng thuốc của đợt gần nhất; thuốc đợt cũ giữ nguyên để lịch sử không đổi.
    /// Nhóm đang dùng thì không mở thêm đợt: trả lại đợt đang mở để không bao giờ có hai đợt mở.
    /// `perDay` nil: giữ nguyên cữ và số viên của lần trước.
    func reuse(_ group: Prescription, doses: Int, perDay: Int?, now: Date = .now) -> Course {
        precondition(doses >= 1, "doses must be >= 1")
        if let open = group.liveCourses.first(where: \.isOpen) {
            Self.report("reuse of an active group", group.name)
            return open
        }
        let times = AppSettings.load().times
        let previous = group.currentCourse?.liveMeds ?? []
        let slots = Self.reuseSlots(previous, perDay: perDay)
        let expiries = care(MedExpiry.self)
        let course = Course(startDate: now, plannedDoses: doses)
        context.insert(course)
        course.group = group
        for old in previous {
            // Thuốc không uống mỗi ngày giữ nguyên lịch cũ: thuốc mỗi tuần mà thành 2 lần mỗi ngày là quá liều nặng.
            let plan = old.plan(calendar: .current, times: times)
            let perDose = max(plan.doses.values.max() ?? 1, 1)
            let med = Medication(name: old.name, photo: old.photo,
                                 slotDoses: old.rule == nil && perDay != nil ? Dictionary(uniqueKeysWithValues: slots.map { ($0, perDose) }) : plan.doses,
                                 totalPills: Self.reusePills(old, doses: doses, slots: slots, keep: perDay == nil, now: now, times: times),
                                 startDate: now, spacingMinHours: old.spacingMinHours, rule: old.rule, note: old.note)
            context.insert(med)
            med.course = course
            med.prescription = group
            // Dùng lại thường là uống tiếp hộp cũ: mang hạn dùng theo.
            if let box = expiries.first(where: { $0.id == MedExpiry.recordID(old.id) }) {
                context.insert(CareRecord(id: MedExpiry.recordID(med.id), typeRaw: MedExpiry.type, at: now, payload: box.record.payload))
            }
        }
        didChange()
        return course
    }

    /// Các cữ trong ngày của đợt "Dùng lại"; giữ lịch cũ thì là mọi cữ có ít nhất một thuốc.
    static func reuseSlots(_ previous: [Medication], perDay: Int?) -> [Slot] {
        if let perDay { return ReuseMath.slots(perDay: perDay) }
        let used = Slot.allCases.filter { slot in previous.contains { $0.slotDoses[slot.rawValue, default: 0] >= 1 } }
        return used.isEmpty ? Slot.allCases : used
    }

    /// Số viên cần cho đợt "Dùng lại".
    static func reusePills(_ old: Medication, doses: Int, slots: [Slot], keep: Bool, now: Date, times: SlotTimes) -> Int {
        let plan = old.plan(calendar: .current, times: times)
        if old.rule == nil, !keep { return doses * max(plan.doses.values.max() ?? 1, 1) }
        let start = DoseKey.firstStarting(atOrAfter: now, times: times, calendar: .current)
        let last = ReuseMath.lastKey(from: start, slots: slots, doses: doses, calendar: .current)
        return old.rule?.pills(plan.doses, from: start, through: last.day) ?? ReuseMath.pills(plan.doses, from: start, through: last)
    }

    private static var reportedOrphans = false

    /// Thuốc không có đợt (không nên có sau `ensureCourses`) bị coi là ngưng và chỉ báo một lần.
    private func openCourseMeds() throws -> [Medication] {
        let all = try context.fetch(FetchDescriptor<Medication>())
        let orphans = all.filter { $0.course == nil }.count
        if orphans > 0, !Self.reportedOrphans {
            Self.reportedOrphans = true
            Self.report("medications without course", orphans)
        }
        return all.filter { $0.course?.isOpen == true }
    }

    /// Thuốc của đợt "Dùng lại" có đúng số viên cần cho đợt nên không bao giờ báo sắp hết.
    func refillFreeMedIDs() -> Set<UUID> {
        Set(((try? context.fetch(FetchDescriptor<Medication>())) ?? []).filter { $0.course?.plannedDoses != nil }.map(\.id))
    }

    /// Thuốc sắp hết trong `snap` theo ngưỡng ở Cài đặt.
    func lowStockMeds(_ snap: Snapshot, now: Date) -> [MedPlan] {
        snap.lowStockMeds(days: AppSettings.load().lowStockDays, now: now, excluding: refillFreeMedIDs())
    }

    /// Tạm ngưng tới ngày `resume`; nil là uống lại ngay.
    func pause(_ med: Medication, until resume: DayStamp?, now: Date = .now) -> Bool {
        let times = AppSettings.load().times
        // Hết thuốc từ trước khi ngưng: ghi lại ngay, để mua thêm lúc đang ngưng thì những ngày đó không thành "Quên".
        if resume != nil { recordOutOfStock(med, now: now) }
        med.pastDoses = resume.map { PastDoses.pausing(med.pastDoses, current: med.slotDoses, until: $0, now: now, calendar: .current) }
            ?? PastDoses.resuming(med.pastDoses, current: med.slotDoses, now: now, times: times, calendar: .current)
        do { try context.save() } catch {
            Self.log("pause save failed", error)
            context.rollback()
            return false
        }
        didChange()
        return true
    }

    /// true khi thuốc đã hết sạch; những ngày không có thuốc được ghi vào lịch sử lịch uống.
    @discardableResult
    private func recordOutOfStock(_ med: Medication, now: Date) -> Bool {
        guard let snap = try? loadSnapshot(meds: [med]), let plan = snap.meds.first, let last = snap.ranOut(plan, now: now) else { return false }
        med.pastDoses = PastDoses.outOfStock(med.pastDoses, current: med.slotDoses, lastTaken: last.key, now: now, times: snap.times, calendar: snap.calendar)
        return true
    }

    func restock(_ med: Medication, pills: Int) {
        let emptied = recordOutOfStock(med, now: .now)
        // Hộp cũ đã hết hoặc quá hạn: hạn dùng đang ghi là của hộp cũ, giữ lại sẽ báo sai cho hộp mới.
        if let day = care(MedExpiry.self).first(where: { $0.id == MedExpiry.recordID(med.id) })?.value.day.flatMap(DayStamp.init(id:)),
           emptied || day < DayStamp(.now, calendar: .current) { saveExpiry(nil, of: med.id) }
        med.totalPills += pills
        // Uống hết viên cuối là đợt tự đóng: mua thêm mà không mở lại thì app im lặng không nhắc nữa.
        reopenAutoClosed(medIDs: [med.id], now: .now)
        didChange()
    }

    /// Lưu rồi đặt lại báo thức và thông báo sắp hết ở nền, không chặn giao diện.
    func didChange() {
        do { try context.save() } catch { Self.report("save failed", error) }
        Task { await refreshReminders() }
        // Ghi cục bộ trước; đẩy là nỗ lực tốt nhất, không chặn và không cần mạng hay đăng nhập.
        SyncEngine.shared.requestSync()
    }

    /// Đọc lỗi thì không đụng tới báo thức: kế hoạch từ dữ liệu thiếu sẽ huỷ nhầm báo thức thật.
    func refreshReminders() async {
        // Không dừng sớm khi có đợt vừa đóng: intent chờ hàm này trước khi app bị treo. Lần chạy do `didChange` hẹn
        // không còn đợt nào để đóng (đợt đã đóng không mở lại), nên không lặp.
        reopenRefilled(now: .now)
        closeFinishedCourses()
        let meds: [Medication], snap: Snapshot
        do {
            meds = try context.fetch(FetchDescriptor<Medication>())
            snap = try loadSnapshot()
        } catch { return Self.report("refresh fetch failed", error) }
        // Trước mọi `await`: intent trên báo thức có thể bị treo app ngay sau khi trả về.
        updateWidget(snap, allMeds: meds)
        let names = Dictionary(meds.map { ($0.id, $0.taggedName) }, uniquingKeysWith: { a, _ in a })
        await AlarmScheduler.refresh(snap)
        await LowStockNotifier.refresh(snapshot: snap, thresholdDays: AppSettings.load().lowStockDays, names: names,
                                       excluding: refillFreeMedIDs(), visits: care(Visit.self),
                                       boxes: datedBoxes(snap, names: names), empty: outOfStock(snap, names: names, now: .now))
    }

    /// Thuốc đã hết sạch: của nhóm vừa tự đóng, và của nhóm còn dùng thuốc khác. Trừ thuốc "Dùng lại" (đủ đúng số viên của đợt).
    private func outOfStock(_ snap: Snapshot, names: [UUID: String], now: Date) -> [(name: String, since: Date)] {
        let planned = refillFreeMedIDs()
        let closed = (try? ranOut(within: 5, now: now)).flatMap { try? loadSnapshot(meds: $0) }
        return [snap, closed].compactMap { $0 }.flatMap { s in
            s.meds.filter { !planned.contains($0.id) }.compactMap { med in s.ranOut(med, now: now).map { (names[med.id] ?? tr("Thuốc"), $0.takenAt) } }
        }
    }

    /// Thuốc đang dùng và thuốc khi cần có ghi hạn dùng.
    private func datedBoxes(_ snap: Snapshot, names: [UUID: String]) -> [(id: UUID, name: String, day: DayStamp)] {
        let records = (try? context.fetch(FetchDescriptor<CareRecord>())) ?? [], days = records.expiries
        let inUse = snap.meds.map { ($0.id, names[$0.id] ?? tr("Thuốc")) } + records.care(ReliefMed.self).map { ($0.id, People.tag($0.value.name, $0.value.person)) }
        return inUse.compactMap { id, name in days[id].map { (id, name, $0) } }
    }

    /// Thuốc uống hằng ngày đã hết sạch nên đợt tự đóng, nhóm chưa dùng lại, người dùng chưa bảo là đã xong.
    func ranOut(within days: Int, now: Date = .now) throws -> [Medication] {
        try context.fetch(FetchDescriptor<Prescription>()).filter { !$0.isActive }.compactMap(\.currentCourse)
            .filter { $0.autoClosed && $0.plannedDoses == nil && $0.rating == nil && !$0.ratingDismissed && $0.endDate.map { $0 > now.addingTimeInterval(-Double(days) * 86400) } == true }
            .flatMap(\.liveMeds)
    }

    /// Mọi đường ghi (app, intent, đồng bộ, Cài đặt, mở app) đều qua `refreshReminders` nên chỉ cần ghi ảnh chụp ở đây.
    private func updateWidget(_ snap: Snapshot, allMeds: [Medication]) {
        guard let url = WidgetData.fileURL else { return Self.log("widget", "no app group container") }
        do {
            // Chưa lưu được thì giữ ảnh cũ: widget không được ghi "Đã uống" cho liều chưa nằm trong kho.
            if context.hasChanges { try context.save() }
            var full = snap
            full.intakes = try loadSnapshot(meds: allMeds).intakes
            try WidgetData(full, startDates: Dictionary(allMeds.map { ($0.id, $0.startDate) }, uniquingKeysWith: { a, _ in a }), now: .now)
                .write(to: url)
        } catch { Self.log("widget write failed", error) }
        WidgetCenter.shared.reloadAllTimelines()
    }

    private func deleteSnoozes(_ key: DoseKey) {
        let (day, slot) = (key.day.id, key.slot.rawValue)
        fetchAndDelete(FetchDescriptor<DoseSnooze>(predicate: #Predicate { $0.dayID == day && $0.slotRaw == slot }))
    }

    private func deleteSkips(_ key: DoseKey) {
        let (day, slot) = (key.day.id, key.slot.rawValue)
        fetchAndDelete(FetchDescriptor<SkipRecord>(predicate: #Predicate { $0.dayID == day && $0.slotRaw == slot }))
    }

    private func fetchAndDelete<T: PersistentModel>(_ descriptor: FetchDescriptor<T>) {
        do { try context.fetch(descriptor).forEach(context.delete) } catch { Self.report("delete failed", error) }
    }

    static func report(_ what: String, _ error: Any) {
        #if DEBUG
        print("DoseService \(what): \(error)")
        #endif
        assertionFailure("DoseService \(what): \(error)")
    }

    /// Lỗi đã lường trước (mạng, dữ liệu lạ từ server): chỉ ghi log ở Debug, không dừng app như `report`.
    static func log(_ what: String, _ detail: Any) {
        #if DEBUG
        print("Sync \(what): \(detail)")
        #endif
    }

    static func key(dayID: String, slotRaw: String) -> DoseKey? {
        guard let day = DayStamp(id: dayID), let slot = Slot(rawValue: slotRaw) else { return nil }
        return DoseKey(day: day, slot: slot)
    }
}
