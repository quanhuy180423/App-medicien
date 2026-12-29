import AlarmKit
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
        let existing: [Alarm]
        do { existing = try manager.alarms } catch { return DoseService.report("read alarms failed", error) }
        // Quyết định (Ruling F/J) nằm trong MedicineCore và có test; ở đây chỉ thực hiện.
        let changes = snapshot.alarmChanges(existing: existing.map(Self.existing), now: now)
        for id in changes.cancel {
            do { try manager.cancel(id: id) } catch { DoseService.report("cancel alarm failed", error) }
        }
        for id in changes.stop {
            do { try manager.stop(id: id) } catch { DoseService.report("stop alarm failed", error) }
        }
        for occ in changes.schedule {
            do { _ = try await manager.schedule(id: occ.id, configuration: configuration(occ)) } catch {
                DoseService.report("schedule alarm failed", error)
            }
        }
    }

    private static func configuration(_ occ: AlarmOccurrence)
        -> sending AlarmManager.AlarmConfiguration<DoseAlarmMetadata> {
        let key = occ.key
        // Không ghi giờ và số thuốc: ID báo thức chỉ gồm cữ và giờ reo nên đổi thuốc không đặt lại, chữ cũ sẽ còn.
        let title = LocalizedStringResource(stringLiteral: "Cữ \(key.slot.title.lowercased()): đến giờ uống thuốc")
        let taken = AlarmButton(text: "Đã uống", textColor: .white, systemImageName: "checkmark")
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
        return .alarm(schedule: .fixed(occ.fireDate), attributes: attributes,
                      stopIntent: SnoozeIntent(key: key), secondaryIntent: MarkTakenIntent(key: key))
    }
}
