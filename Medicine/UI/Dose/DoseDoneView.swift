import MedicineCore
import SwiftData
import SwiftUI

/// Màn Đã uống sau khi xác nhận từ màn Báo thức.
struct DoseDoneView: View {
    struct Summary {
        let key: DoseKey
        let at: Date
        /// Thuốc mà lần xác nhận này vừa ghi; hoàn tác chỉ xoá các ghi nhận đó.
        let medIDs: [UUID]
        /// "Metformin 1 viên", chỉ các thuốc vừa ghi nhận.
        let items: [String]
        /// Cữ đang hoãn lúc xác nhận; hoàn tác thì hoãn lại như cũ.
        let snoozedUntil: Date?
    }

    let summary: Summary
    let onFinish: () -> Void
    let onUndo: () -> Void

    @Environment(\.modelContext) private var modelContext

    var body: some View {
        let key = summary.key
        VStack(spacing: 20) {
            ScrollView {
                VStack(spacing: 16) {
                    Image(systemName: "checkmark")
                        .font(.system(size: 64, weight: .bold)).foregroundStyle(Color.okGreen)
                        .frame(width: 132, height: 132)
                        .background(Color.okGreenBg, in: Circle())
                        .padding(.top, 24)
                        .accessibilityHidden(true)
                    Text("Đã uống lúc \(hmm(summary.at))").font(.largeTitle.weight(.bold)).foregroundStyle(Color.okGreen)
                    Text("Cữ \(key.slot.title.lowercased()): " + summary.items.joined(separator: ", "))
                        .font(.title2).multilineTextAlignment(.center)
                    if let next = nextDose() {
                        Card {
                            Text("Cữ tiếp theo").font(.title3).foregroundStyle(Color.ink2)
                            Text(next).font(.title2.weight(.bold))
                        }
                    }
                }
                .padding(16)
            }
            VStack(spacing: 8) {
                BigButton(title: "Xong", action: onFinish)
                LinkButton(title: "Bấm nhầm, chưa uống", action: onUndo)
            }
            .padding(.horizontal, 16)
        }
    }

    /// Cữ chưa tới kế tiếp trong ngày, không có thì cữ đầu ngày mai; nil nếu không còn.
    private func nextDose() -> String? {
        let snap = DoseService(context: modelContext).snapshot()
        let now = Date.now
        let key = summary.key
        let time = { (k: DoseKey) in snap.times[k.slot].text }
        if let k = snap.keys(on: key.day, now: now).first(where: { $0 > key && snap.status(of: $0, now: now) == .notYet }) {
            return "\(k.slot.title) · \(time(k))"
        }
        if let k = snap.keys(on: key.day.adding(days: 1, calendar: snap.calendar), now: now).first {
            return "Ngày mai · \(k.slot.title) · \(time(k))"
        }
        return nil
    }
}
