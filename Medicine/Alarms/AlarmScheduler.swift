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

    static func requestAuthorization() async -> Bool {
        do { return try await AlarmManager.shared.requestAuthorization() == .authorized } catch {
            DoseService.report("alarm authorization failed", error)
            return false
        }
    }

    private static func key(of alarm: Alarm, snapshot: Snapshot) -> DoseKey? {
        guard alarm.state == .alerting, case .fixed(let fireDate) = alarm.schedule else { return nil }
        return DoseKey.resolve(alarmID: alarm.id, fireDate: fireDate, times: snapshot.times, calendar: snapshot.calendar)
    }

    private static func apply(_ snapshot: Snapshot, now: Date) async {
        let manager = AlarmManager.shared
        guard manager.authorizationState == .authorized else { return }
        let plan = snapshot.alarmOccurrences(now: now)
        let planned = Set(plan.map(\.id))
        let existing: [Alarm]
        do { existing = try manager.alarms } catch { return DoseService.report("read alarms failed", error) }

        for alarm in existing where !planned.contains(alarm.id) {
            do {
                if alarm.state != .alerting {
                    try manager.cancel(id: alarm.id)
                } else if let key = key(of: alarm, snapshot: snapshot), snapshot.status(of: key, now: now) != .due {
                    // Đang reo mà cữ đã được trả lời (uống, hoãn, uống thiếu) trong app thì tắt; còn chờ thì để reo tiếp.
                    try manager.stop(id: alarm.id)
                }
            } catch { DoseService.report("cancel alarm failed", error) }
        }
        let present = Set(existing.map(\.id))
        for occ in plan where !present.contains(occ.id) {
            do { _ = try await manager.schedule(id: occ.id, configuration: configuration(occ, snapshot: snapshot, now: now)) } catch {
                DoseService.report("schedule alarm failed", error)
            }
        }
    }

    private static func configuration(_ occ: AlarmOccurrence, snapshot: Snapshot, now: Date)
        -> sending AlarmManager.AlarmConfiguration<DoseAlarmMetadata> {
        let key = occ.key
        let count = snapshot.scheduledMeds(at: key, now: now).count
        let title = LocalizedStringResource(stringLiteral:
            "Cữ \(key.slot.title.lowercased()) · \(snapshot.times[key.slot].text) — uống \(count) loại thuốc")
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
