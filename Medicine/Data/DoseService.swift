import Foundation
import MedicineCore
import SwiftData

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
        let intakes = try context.fetch(FetchDescriptor<IntakeRecord>()).compactMap { r -> Intake? in
            guard ids.contains(r.medID), let key = Self.key(dayID: r.dayID, slotRaw: r.slotRaw) else { return nil }
            return Intake(medID: r.medID, key: key, takenAt: r.takenAt, pills: r.pills)
        }
        var snoozes: [DoseKey: Date] = [:]
        for s in try context.fetch(FetchDescriptor<DoseSnooze>()) {
            if let key = Self.key(dayID: s.dayID, slotRaw: s.slotRaw) { snoozes[key] = s.until }
        }
        let skips = try Set(context.fetch(FetchDescriptor<SkipRecord>()).compactMap { Self.key(dayID: $0.dayID, slotRaw: $0.slotRaw) })
        let settings = AppSettings.load()
        return Snapshot(meds: meds.map { $0.plan(calendar: calendar, times: settings.times) }, intakes: intakes, snoozes: snoozes, skips: skips,
                        times: settings.times, calendar: calendar, reminder: settings.reminder)
    }

    func confirm(_ key: DoseKey, medIDs: [UUID], at: Date = .now) {
        var seen = Set<UUID>()
        let unique = medIDs.filter { seen.insert($0).inserted }
        // Đọc lỗi thì không ghi: bộ lọc chống xác nhận hai lần cần đủ ghi nhận cũ.
        let snap: Snapshot
        do { snap = try loadSnapshot() } catch { return Self.report("confirm fetch failed", error) }
        for id in snap.medIDsToRecord(unique, at: key) {
            guard let plan = snap.meds.first(where: { $0.id == id }) else { continue }
            context.insert(IntakeRecord(medID: id, key: key, takenAt: at, pills: plan.pills(at: key.slot)))
        }
        deleteSnoozes(key)
        deleteSkips(key) // bỏ qua cũ không còn đúng khi đã uống
        didChange()
    }

    /// Xoá ghi nhận của cả cữ; có `medIDs` thì chỉ xoá ghi nhận của các thuốc đó.
    /// Đợt tự đóng vì cữ vừa xoá mà nay còn cữ phải uống thì mở lại; đợt kết thúc bằng tay không bao giờ mở lại.
    func undo(_ key: DoseKey, medIDs: [UUID]? = nil, now: Date = .now) {
        let (day, slot) = (key.day.id, key.slot.rawValue)
        var descriptor = FetchDescriptor<IntakeRecord>(predicate: #Predicate { $0.dayID == day && $0.slotRaw == slot })
        if let medIDs {
            let ids = Set(medIDs)
            descriptor = FetchDescriptor<IntakeRecord>(predicate: #Predicate { $0.dayID == day && $0.slotRaw == slot && ids.contains($0.medID) })
        }
        let removed: [IntakeRecord]
        do { removed = try context.fetch(descriptor) } catch { return Self.report("undo fetch failed", error) }
        let affected = Set(removed.map(\.medID))
        removed.forEach(context.delete)
        do { try context.save() } catch { Self.report("undo save failed", error) }
        reopenAutoClosed(medIDs: affected, now: now)
        didChange()
    }

    private func reopenAutoClosed(medIDs: Set<UUID>, now: Date) {
        let meds: [Medication]
        do { meds = try context.fetch(FetchDescriptor<Medication>(predicate: #Predicate { medIDs.contains($0.id) })) } catch {
            return Self.report("reopen fetch failed", error)
        }
        // Nhóm đã có đợt mở khác ("Dùng lại") thì không mở thêm: hai đợt mở là uống hai lần.
        for course in Set(meds.compactMap(\.course)) where course.autoClosed && !course.isOpen && course.group?.isActive != true {
            // Xét như đợt còn mở: bỏ cữ kết thúc mà `endDate` đặt cho từng thuốc.
            guard var snap = try? loadSnapshot(meds: course.meds) else { continue }
            snap.meds = snap.meds.map { var plan = $0; plan.endKey = nil; return plan }
            guard !snap.isFinished(Set(course.meds.map(\.id)), now: now) else { continue }
            course.endDate = nil
            course.endReasonRaw = nil
            course.autoClosed = false
            course.rating = nil
            course.ratingDismissed = false
        }
    }

    /// Chỉ hoãn cữ còn chờ và còn lần nhắc; `stop(id:)` có thể chạy SnoozeIntent cho cữ vừa uống xong.
    func snooze(_ key: DoseKey, from: Date = .now) {
        let snap = snapshot()
        switch snap.status(of: key, now: from) {
        case .due, .snoozed: break
        default: return
        }
        // Chuỗi nhắc đã hết: bản ghi hoãn sẽ hiện "Nhắc lại lúc …" mà không có gì reo.
        guard snap.ringNumber(of: key, now: from) < snap.reminder.maxRings else { return }
        deleteSnoozes(key)
        context.insert(DoseSnooze(key: key, until: from.addingTimeInterval(snap.reminder.interval)))
        didChange()
    }

    /// Chỉ bỏ qua cữ còn chờ; xoá hoãn của cữ để chuỗi nhắc không chạy tiếp.
    func skip(_ key: DoseKey, at: Date = .now) {
        switch snapshot().status(of: key, now: at) {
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

    func createGroup(name: String, start: Date, now: Date = .now) -> Prescription {
        let startDate = Self.startDate(start, now: now)
        let group = Prescription(name: name, startDate: startDate, createdAt: now)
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

    /// Chỉ đổi được khi đợt chưa có lần uống nào (đọc lỗi cũng coi là đã có).
    func setStart(_ course: Course, to day: Date, now: Date = .now) -> Bool {
        let ids = Set(course.meds.map(\.id))
        let taken: Int
        do { taken = try context.fetchCount(FetchDescriptor<IntakeRecord>(predicate: #Predicate { ids.contains($0.medID) })) } catch {
            Self.report("setStart count failed", error)
            return false
        }
        guard taken == 0 else { return false }
        let start = Self.startDate(day, now: now)
        course.startDate = start
        course.meds.forEach { $0.startDate = start }
        if course.group?.courses.count == 1 { course.group?.startDate = start }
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
        for course in courses where !course.meds.isEmpty {
            let ids = Set(course.meds.map(\.id))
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
    func reuse(_ group: Prescription, doses: Int, perDay: Int, now: Date = .now) -> Course {
        precondition(doses >= 1, "doses must be >= 1")
        if let open = group.courses.first(where: \.isOpen) {
            Self.report("reuse of an active group", group.name)
            return open
        }
        let slots = ReuseMath.slots(perDay: perDay)
        let previous = group.currentCourse?.meds ?? []
        let course = Course(startDate: now, plannedDoses: doses)
        context.insert(course)
        course.group = group
        for old in previous {
            let perDose = max(old.slotDoses.values.max() ?? 1, 1)
            let med = Medication(name: old.name, photo: old.photo,
                                 slotDoses: Dictionary(uniqueKeysWithValues: slots.map { ($0, perDose) }),
                                 totalPills: doses * perDose, startDate: now, spacingMinHours: old.spacingMinHours)
            context.insert(med)
            med.course = course
            med.prescription = group
        }
        didChange()
        return course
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

    func restock(_ med: Medication, pills: Int) {
        med.totalPills += pills
        didChange()
    }

    /// Lưu rồi đặt lại báo thức và thông báo sắp hết ở nền, không chặn giao diện.
    func didChange() {
        do { try context.save() } catch { Self.report("save failed", error) }
        Task { await refreshReminders() }
    }

    /// Đọc lỗi thì không đụng tới báo thức: kế hoạch từ dữ liệu thiếu sẽ huỷ nhầm báo thức thật.
    func refreshReminders() async {
        // Không dừng sớm khi có đợt vừa đóng: intent chờ hàm này trước khi app bị treo. Lần chạy do `didChange` hẹn
        // không còn đợt nào để đóng (đợt đã đóng không mở lại), nên không lặp.
        closeFinishedCourses()
        let meds: [Medication], snap: Snapshot
        do {
            meds = try context.fetch(FetchDescriptor<Medication>())
            snap = try loadSnapshot()
        } catch { return Self.report("refresh fetch failed", error) }
        let names = Dictionary(meds.map { ($0.id, $0.shownName) }, uniquingKeysWith: { a, _ in a })
        await AlarmScheduler.refresh(snap)
        await LowStockNotifier.refresh(snapshot: snap, thresholdDays: AppSettings.load().lowStockDays, names: names,
                                       excluding: refillFreeMedIDs())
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

    static func key(dayID: String, slotRaw: String) -> DoseKey? {
        guard let day = DayStamp(id: dayID), let slot = Slot(rawValue: slotRaw) else { return nil }
        return DoseKey(day: day, slot: slot)
    }
}

extension Snapshot {
    /// Thuốc còn đủ không quá `days` ngày, trừ `excluding`.
    func lowStockMeds(days: Int, now: Date, excluding: Set<UUID>) -> [MedPlan] {
        meds.filter { !excluding.contains($0.id) && daysCovered($0, now: now) <= days }
    }
}
