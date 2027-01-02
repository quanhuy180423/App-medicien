import AlarmKit
import AppIntents
import MedicineCore
import SwiftUI

nonisolated struct DoseAlarmMetadata: AlarmMetadata {
    var dayID: String
    var slotRaw: String
}

enum AlarmScheduler {
    /// Lần refresh trước; các lần sau chờ nó xong để không đặt trùng một ID.
    private static var last: Task<Void, Never>?

    static func refresh(_ snapshot: Snapshot, now: Date = .now) async {
        let previous = last
        let task = Task {
            await previous?.value
            await apply(snapshot, now: now)
        }
        last = task
        await task.value
    }

    /// Cữ của báo thức đang reo, nếu có.
    static func alertingDose(snapshot: Snapshot) -> DoseKey? {
        let alarms: [Alarm]
        do { alarms = try AlarmManager.shared.alarms } catch {
            DoseService.report("read alarms failed", error)
            return nil
        }
        return alarms.lazy.compactMap { key(of: $0, snapshot: snapshot) }.first
    }

    static func existing(_ alarm: Alarm) -> ExistingAlarm {
        ExistingAlarm(id: alarm.id, isAlerting: alarm.state == .alerting, fireDate: fireDate(of: alarm))
    }

    static func requestAuthorization() async -> Bool {
        do { return try await AlarmManager.shared.requestAuthorization() == .authorized } catch {
            // Bị từ chối quyền là bình thường (Hôm nay có thẻ nhắc bật chuông), không phải lỗi lập trình.
            DoseService.log("alarm authorization failed", error)
            return false
        }
    }

    private static func key(of alarm: Alarm, snapshot: Snapshot) -> DoseKey? {
        guard alarm.state == .alerting, let fireDate = fireDate(of: alarm) else { return nil }
        return DoseKey.resolve(alarmID: alarm.id, fireDate: fireDate, times: snapshot.times, calendar: snapshot.calendar)
    }

    private static func fireDate(of alarm: Alarm) -> Date? {
        if case .fixed(let date) = alarm.schedule { date } else { nil }
    }

    private static func apply(_ snapshot: Snapshot, now: Date) async {
        let manager = AlarmManager.shared
        guard manager.authorizationState == .authorized else { return }
        var existing: [Alarm]
        // Khoá màn hình cũng chạy vào đây: không được huỷ chuông thử đang chờ reo.
        do { existing = try manager.alarms.filter { $0.id != testID } } catch { return DoseService.report("read alarms failed", error) }
        // Vừa đổi ngôn ngữ: chuông đặt sẵn còn chữ cũ. Huỷ được cái nào thì cái đó được đặt lại ngay bên dưới.
        let language = UserDefaults.standard.string(forKey: "alarmLanguage") ?? "vi"
        if language != AppLanguage.code {
            existing.removeAll { alarm in alarm.state == .scheduled && (try? manager.cancel(id: alarm.id)) != nil }
            UserDefaults.standard.set(AppLanguage.code, forKey: "alarmLanguage")
        }
        func shared(_ occ: AlarmOccurrence) -> Bool { snapshot.people(at: occ.key, now: now).count > 1 }
        // Quyết định (Ruling F/J) nằm trong MedicineCore và có test; ở đây chỉ thực hiện.
        let changes = snapshot.alarmChanges(existing: existing.map(Self.existing), now: now)
        for id in changes.cancel {
            do { try manager.cancel(id: id) } catch { DoseService.report("cancel alarm failed", error) }
        }
        for id in changes.stop {
            do { try manager.stop(id: id) } catch { DoseService.report("stop alarm failed", error) }
        }
        for occ in changes.schedule {
            do { _ = try await manager.schedule(id: occ.id, configuration: configuration(occ, shared: shared(occ))) } catch let limit as AlarmManager.AlarmError where limit == .maximumLimitReached {
                // Apple không công bố giới hạn số báo thức. Hết chỗ thì cữ gần quan trọng hơn: bỏ báo thức xa nhất rồi thử lại.
                // ponytail: phần xa bị bỏ được đặt lại khi app chạy lần sau; thông báo "Mở app" vẫn tính theo lịch đủ 45 cái.
                do {
                    let far = try manager.alarms.filter { $0.state == .scheduled }
                        .compactMap { alarm in fireDate(of: alarm).map { (alarm.id, $0) } }.max { $0.1 < $1.1 }
                    guard let far, far.1 > occ.fireDate else { throw limit }
                    try manager.cancel(id: far.0)
                    _ = try await manager.schedule(id: occ.id, configuration: configuration(occ, shared: shared(occ)))
                } catch { DoseService.report("schedule alarm failed", error) }
            } catch {
                // Lỗi khác không phải do hết chỗ: huỷ báo thức xa chỉ làm mất thêm.
                DoseService.report("schedule alarm failed", error)
            }
        }
    }

    /// Báo thức thử: không gắn với cữ nào nên không ghi nhận uống. ID cố định để bấm lại thì dời giờ, không chồng thêm.
    static let testID = UUID(uuidString: "00000000-0000-4000-8000-0000000A1A4D")!

    static func scheduleTest(after seconds: TimeInterval) async throws {
        let manager = AlarmManager.shared
        if try manager.alarms.contains(where: { $0.id == testID }) { try manager.cancel(id: testID) }
        let title: LocalizedStringResource = "Thử chuông: bạn nghe thấy là được"
        let alert: AlarmPresentation.Alert = if #available(iOS 26.1, *) { .init(title: title) } else {
            .init(title: title, stopButton: AlarmButton(text: "Tắt", textColor: .white, systemImageName: "stop.fill"))
        }
        let attributes = AlarmAttributes(presentation: AlarmPresentation(alert: alert),
                                         metadata: DoseAlarmMetadata(dayID: "", slotRaw: ""), tintColor: .accent)
        _ = try await manager.schedule(id: testID, configuration: .alarm(schedule: .fixed(.now.addingTimeInterval(seconds)), attributes: attributes))
    }

    /// Số báo thức uống thuốc đang chờ, cữ reo sớm nhất, và có cữ nào trong 2 ngày tới chưa được đặt không; nil khi không đọc được.
    static func pending(snapshot: Snapshot, now: Date = .now) -> (count: Int, next: (key: DoseKey, date: Date)?, missingSoon: Bool)? {
        guard let alarms = try? AlarmManager.shared.alarms else { return nil }
        let doses = alarms.filter { $0.state == .scheduled }.compactMap { alarm -> (key: DoseKey, date: Date)? in
            guard let date = fireDate(of: alarm),
                  let key = DoseKey.resolve(alarmID: alarm.id, fireDate: date, times: snapshot.times, calendar: snapshot.calendar) else { return nil }
            return (key, date)
        }
        // Chỉ xét cữ gần: các cữ xa có thể chưa đặt được vì iPhone giới hạn số báo thức.
        let missing = snapshot.alarmChanges(existing: alarms.map(existing), now: now).schedule.contains { $0.fireDate < now.addingTimeInterval(2 * 86400) }
        return (doses.count, doses.min { $0.date < $1.date }, missing)
    }

    /// `shared`: cữ có thuốc của nhiều người, màn hình khoá không biết ai vừa uống nên nút thứ hai mở app.
    // ponytail: chuông đã đặt trước khi thêm người thứ hai vẫn còn nút "Đã uống"; `MarkTakenIntent` tự chặn trường hợp đó.
    private static func configuration(_ occ: AlarmOccurrence, shared: Bool)
        -> sending AlarmManager.AlarmConfiguration<DoseAlarmMetadata> {
        let key = occ.key
        // Không ghi giờ và số thuốc: ID báo thức chỉ gồm cữ và giờ reo nên đổi thuốc không đặt lại, chữ cũ sẽ còn.
        let title: LocalizedStringResource = switch key.slot {
        case .sang: "Cữ sáng: đến giờ uống thuốc"
        case .trua: "Cữ trưa: đến giờ uống thuốc"
        case .toi: "Cữ tối: đến giờ uống thuốc"
        }
        let taken = shared ? AlarmButton(text: "Mở app", textColor: .white, systemImageName: "arrow.up.forward.app")
            : AlarmButton(text: "Đã uống", textColor: .white, systemImageName: "checkmark")
        let alert: AlarmPresentation.Alert
        if #available(iOS 26.1, *) {
            alert = .init(title: title, secondaryButton: taken, secondaryButtonBehavior: .custom)
        } else {
            alert = .init(title: title, stopButton: AlarmButton(text: "Hoãn", textColor: .white, systemImageName: "clock"),
                          secondaryButton: taken, secondaryButtonBehavior: .custom)
        }
        let attributes = AlarmAttributes(presentation: AlarmPresentation(alert: alert),
                                         metadata: DoseAlarmMetadata(dayID: key.day.id, slotRaw: key.slot.rawValue),
                                         tintColor: .accent)
        // Nút Dừng của hệ thống là Hoãn; chỉ "Đã uống" mới ghi nhận uống.
        let second: any LiveActivityIntent = shared ? OpenDoseIntent(key: key) : MarkTakenIntent(key: key)
        return .alarm(schedule: .fixed(occ.fireDate), attributes: attributes,
                      stopIntent: SnoozeIntent(key: key), secondaryIntent: second)
    }
}
