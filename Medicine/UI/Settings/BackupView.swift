import MedicineCore
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

/// Sao lưu dữ liệu ra file và khôi phục trên máy mới.
struct BackupView: View {
    @Environment(\.modelContext) private var modelContext
    var onRestored: () -> Void = {}
    @State private var picking = false
    @State private var found: Backup?
    @State private var restoredFrom: Date?
    @State private var problem: String?

    var body: some View {
        HealthScreen(title: tr("Sao lưu dữ liệu")) {
            // Trên cùng: hai câu này chặn uống hai lần, không được nằm khuất dưới màn.
            if let restoredFrom {
                Card {
                    Label("Đã khôi phục", systemImage: "checkmark.circle").font(.title2.weight(.bold)).foregroundStyle(Color.okGreen)
                    Text("Ngày lưu file: \(whenText(restoredFrom)). Liều đã uống sau lúc đó không có trong file: nhớ kiểm tra trước khi uống, và sửa lại số viên còn.")
                        .font(.title3.weight(.semibold))
                    Text("Máy cũ vẫn tiếp tục nhắc. Hãy xoá app trên máy cũ để không uống hai lần.")
                        .font(.title3.weight(.semibold))
                }
            }
            Card {
                Text("Lưu ra file").font(.title2.weight(.bold))
                Text("Gồm thuốc, ảnh, lịch sử uống, sức khoẻ và cài đặt. Hãy lưu lại sau mỗi lần đổi thuốc.")
                    .font(.title3).foregroundStyle(Color.ink2)
                Label("File không có mật khẩu. Chỉ gửi cho người bạn tin.", systemImage: "exclamationmark.triangle.fill")
                    .font(.title3.weight(.bold)).foregroundStyle(Color.waitAmber)
                BigButton(title: tr("Lưu dữ liệu ra file"), icon: "square.and.arrow.up") { export() }
            }
            if restoredFrom == nil {
                Card {
                    Text("Khôi phục").font(.title2.weight(.bold))
                    Text("Dùng khi đổi sang điện thoại mới. Chỉ khôi phục được vào máy chưa có thuốc nào, để không bị trùng thuốc.")
                        .font(.title3).foregroundStyle(Color.ink2)
                    SecondaryButton(title: tr("Khôi phục từ file"), icon: "square.and.arrow.down") { pick() }
                }
            }
        }
        .onDisappear { ReportFile.remove() }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.json]) { result in
            switch result {
            case .success(let url): open(url)
            case .failure(let error):
                DoseService.log("backup pick failed", error)
                problem = tr("Chưa mở được file. Hãy thử lại.")
            }
        }
        .alert("Khôi phục từ file này?", isPresented: Binding(get: { found != nil }, set: { if !$0 { found = nil } }), presenting: found) { backup in
            Button("Khôi phục") { restore(backup) }
            Button("Để sau", role: .cancel) {}
        } message: { backup in
            Text("Ngày lưu file: \(whenText(backup.savedAt)). Trong file có \(backup.count(.medication)) loại thuốc và \(backup.count(.intakeRecord)) lần ghi uống.")
        }
        .alert("Chưa làm được", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } }), presenting: problem) { _ in
            Button("Đóng", role: .cancel) {}
        } message: { Text($0) }
    }

    private func export() {
        do {
            let day = DayStamp(.now, calendar: .current)
            let url = try ReportFile.write(BackupStore.data(modelContext), name: tr("sao-luu") + "-\(day.id).json")
            if !ReportFile.share(url) { problem = tr("Chưa lưu được file. Hãy thử lại.") }
        } catch {
            DoseService.log("backup export failed", error)
            problem = tr("Chưa lưu được file. Hãy thử lại.")
        }
    }

    /// Báo trước khi chọn file, khỏi bắt người dùng tìm file rồi mới từ chối.
    private func pick() {
        do {
            if let blocked = try BackupStore.blocked(modelContext) { problem = text(blocked) } else { picking = true }
        } catch { problem = text(error) }
    }

    private func open(_ url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do { found = try Backup.read(Data(contentsOf: url)) } catch { problem = text(error) }
    }

    private func restore(_ backup: Backup) {
        do {
            try BackupStore.restore(backup, into: modelContext)
            restoredFrom = backup.savedAt
            onRestored()
            AccessibilityNotification.Announcement(tr("Đã khôi phục")).post()
        } catch { problem = text(error) }
    }

    private func text(_ error: Error) -> String {
        DoseService.log("backup", error)
        switch error {
        case BackupStore.Failure.hasMeds:
            return tr("Máy này đang có thuốc. Khôi phục thêm sẽ bị trùng và nhắc uống hai lần, nên app không làm.")
        case BackupStore.Failure.signedIn:
            return tr("Máy này đang đăng nhập nên thuốc tự về từ tài khoản. Muốn dùng file thì đăng xuất trước.")
        case Backup.Failure.tooNew: return tr("File này từ bản app mới hơn. Hãy cập nhật app rồi thử lại.")
        case Backup.Failure.unreadable: return tr("Đây không phải file sao lưu của app, hoặc file bị hỏng.")
        default: return tr("Chưa khôi phục được, máy này vẫn như cũ. Hãy thử lại.")
        }
    }
}
