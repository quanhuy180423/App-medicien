import AlarmKit
import MedicineCore
import SwiftData
import SwiftUI
import UserNotifications

/// Kiểm tra chuông: đủ quyền chưa, đã đặt báo thức chưa, và cho reo thử để người dùng tự nghe.
struct AlarmCheckView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    @State private var alarmOn = AlarmManager.shared.authorizationState == .authorized
    @State private var notifyOn = true
    @State private var testNote: String?
    @State private var testing = false

    var body: some View {
        let snap = DoseService(context: modelContext).snapshot()
        let pending = AlarmScheduler.pending(snapshot: snap)
        HealthScreen(title: tr("Kiểm tra chuông")) {
            Card {
                line(alarmOn, ok: tr("Đã cho phép chuông báo thức"), bad: tr("Chưa cho phép chuông báo thức. App không nhắc uống thuốc được."))
                Divider().overlay(Color.divider)
                line(notifyOn, ok: tr("Đã cho phép thông báo"), bad: tr("Chưa cho phép thông báo. App không báo được sắp hết thuốc và tái khám."))
                if !alarmOn || !notifyOn { SecondaryButton(title: tr("Mở Cài đặt")) { openURL(URL(string: UIApplication.openSettingsURLString)!) } }
            }
            if alarmOn {
                Card {
                    if let pending, let next = pending.next, !pending.missingSoon {
                        line(true, ok: tr("Đã đặt \(pending.count) báo thức"), bad: "")
                        Text("Reo gần nhất: \(next.key.slot.title) · \(whenText(next.date))").font(.title3)
                    } else if snap.meds.isEmpty {
                        Text("Không có thuốc đang uống nên chưa có báo thức.").font(.title3)
                    } else if let pending, pending.next == nil, !pending.missingSoon {
                        Text("Chưa có cữ nào trong 30 ngày tới nên chưa có báo thức.").font(.title3)
                    } else {
                        line(false, ok: "", bad: tr("Có cữ sắp tới chưa đặt được báo thức. Hãy đóng app rồi mở lại."))
                    }
                }
                Card {
                    Text("Nghe thử chuông").font(.title2.weight(.bold))
                    Text("Bấm nút, khoá màn hình rồi đợi 10 giây. Chuông phải reo cả khi máy đang để im lặng.").font(.title3).foregroundStyle(Color.ink2)
                    if let testNote { Text(testNote).font(.title3.weight(.semibold)) }
                    BigButton(title: tr("Thử chuông"), icon: "bell.fill") {
                        testing = true
                        Task {
                            await test()
                            testing = false
                        }
                    }
                    .disabled(testing)
                    Text("Reo nhỏ hoặc không nghe thấy: vào Cài đặt của iPhone, mục Âm thanh & Cảm ứng, kéo to âm lượng chuông rồi thử lại.")
                        .font(.title3).foregroundStyle(Color.ink2)
                }
            }
        }
        .task { for await state in AlarmManager.shared.authorizationUpdates { alarmOn = state == .authorized } }
        .task(id: scenePhase) { notifyOn = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .authorized }
    }

    private func line(_ good: Bool, ok: String, bad: String) -> some View {
        Label(good ? ok : bad, systemImage: good ? "checkmark.circle" : "exclamationmark.triangle.fill")
            .font(.title3.weight(.bold)).foregroundStyle(good ? Color.okGreen : Color.danger)
    }

    private func test() async {
        do {
            try await AlarmScheduler.scheduleTest(after: 10)
            testNote = tr("Chuông sẽ reo sau 10 giây. Hãy khoá màn hình.")
        } catch {
            DoseService.log("alarm test failed", error)
            testNote = tr("Chưa đặt được chuông thử. Hãy đóng app rồi mở lại.")
        }
    }
}
