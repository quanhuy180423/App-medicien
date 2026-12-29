#if DEBUG
import Foundation
import MedicineCore
import SwiftData

/// Cách tái hiện lỗi văng khi thuốc/nhóm bị xoá lúc giao diện đang hiện (T-9): `-seedDemo -stressSync`.
/// Mỗi vòng xoá nhóm (hoặc một thuốc) y như lần kéo đồng bộ về trên context của giao diện, đợi giao diện vẽ, rồi
/// khôi phục; luân phiên 3 tab. App còn sống sau vòng cuối (in `STRESS done`) là qua.
enum DebugStress {
    /// `-debugAutoSync` (kèm `-fakeAppleSub x`): tự đăng nhập thử rồi cứ 3 giây đồng bộ và in `STATE` để kiểm bằng script
    /// (không cần bấm giao diện). `-seedDemo` đi kèm thì máy này là máy 1 có dữ liệu.
    @MainActor
    static func autoSync() async {
        guard ProcessInfo.processInfo.arguments.contains("-debugAutoSync") else { return }
        try? await Task.sleep(for: .seconds(2))
        if AccountStore.shared.mode != .signedIn { print("STATE signin \(await AccountStore.shared.signIn { _ in throw CancellationError() })") }
        let context = AppModel.container.mainContext
        while !Task.isCancelled {
            await SyncEngine.shared.syncNow()
            let service = DoseService(context: context)
            let snap = service.snapshot()
            let day = DayStamp(.now, calendar: snap.calendar)
            let status = Slot.allCases.map { "\($0.rawValue)=\(snap.status(of: DoseKey(day: day, slot: $0), now: .now))" }.joined(separator: " ")
            let all = service.allMedsSnapshot()
            let planned = snap.alarmOccurrences(now: .now, horizonDays: 2).map { "\($0.key.slot.rawValue)@\($0.fireDate.formatted(date: .omitted, time: .shortened))" }
            let groups = (try? context.fetchCount(FetchDescriptor<Prescription>())) ?? -1
            let intakes = (try? context.fetchCount(FetchDescriptor<IntakeRecord>())) ?? -1
            let shown = Slot.allCases.flatMap { slot in all.intakes.filter { $0.key == DoseKey(day: day, slot: slot) } }.count
            print("STATE phase=\(SyncEngine.shared.phase) pending=\(SyncEngine.shared.pendingCount) groups=\(groups) meds=\(all.meds.count) openMeds=\(snap.meds.count) intakesLocal=\(intakes) intakesVisibleToday=\(shown) times=\(AppSettings.load().times) \(status) alarms=\(planned.sorted())")
            try? await Task.sleep(for: .seconds(3))
        }
    }

    @MainActor
    static func run(router: AppRouter, rounds: Int = 120) async {
        guard ProcessInfo.processInfo.arguments.contains("-stressSync") else { return }
        let context = AppModel.container.mainContext
        let engine = SyncEngine.shared
        try? await Task.sleep(for: .seconds(3))
        for round in 0..<rounds {
            router.tab = [AppTab.cabinet, .today, .cabinet, .history][round % 4]
            do {
                let records = try LocalRecords(context)
                let groups = try context.fetch(FetchDescriptor<Prescription>()).filter { !$0.meds.isEmpty }
                guard !groups.isEmpty else { continue }
                let group = groups[round % groups.count]
                let wholeGroup = round % 2 == 0
                var refs = group.meds.map { SyncRef(.medication, $0.id.uuidString) }
                if wholeGroup {
                    refs = [SyncRef(.prescription, group.syncID!.uuidString)] + group.courses.map { SyncRef(.course, $0.id.uuidString) } + refs
                } else { refs = [refs[0]] }
                let restore = try refs.map { SyncChange(kind: $0.kind, id: $0.id, data: try records.data($0)) }
                try engine.apply(refs.map { SyncChange(kind: $0.kind, id: $0.id, data: nil) }, context)
                try await Task.sleep(for: .milliseconds(120))
                try engine.apply(restore, context)
                try await Task.sleep(for: .milliseconds(120))
            } catch { print("STRESS error \(round): \(error)") }
            if round % 10 == 0 { print("STRESS round \(round)") }
        }
        print("STRESS done")
    }
}
#endif
