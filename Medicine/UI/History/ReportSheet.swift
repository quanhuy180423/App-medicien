import MedicineCore
import SwiftData
import SwiftUI

/// Chọn khoảng ngày, tạo PDF trên máy rồi mở bảng chia sẻ (AC-105).
struct ReportSheet: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @State private var making = false
    @State private var failed = false
    /// Người đang xem ở màn mở tờ này.
    var start = ""
    @State private var showingPlus = false
    @State private var who = ""
    @State private var people: [String] = []

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("Báo cáo cho bác sĩ").font(.largeTitle.weight(.bold)).padding(.top, 24)
                if people.count > 1 {
                    Text("Báo cáo của ai?").font(.title2.weight(.bold))
                    ForEach(people, id: \.self) { name in CapsuleChoice(options: [(People.label(name), name)], selection: $who) }
                }
                Text("Chọn số ngày, tính cả hôm nay.").font(.title3).foregroundStyle(Color.ink2)
                SecondaryButton(title: tr("7 ngày")) { make(7) }
                SecondaryButton(title: tr("30 ngày")) { make(30) }
                longReportButton
                if making { ProgressView("Đang tạo báo cáo...").font(.title3).frame(maxWidth: .infinity) }
                if failed {
                    Text("Chưa tạo được báo cáo. Hãy thử lại.").font(.title3.weight(.semibold)).foregroundStyle(Color.danger)
                }
                LinkButton(title: tr("Đóng")) { dismiss() }
            }
            .padding(.horizontal, 16)
            .disabled(making)
        }
        .background(Color.bg)
        .onAppear { people = (try? DoseService(context: modelContext).people()) ?? []; who = people.contains(start) ? start : people.first ?? "" }
        .onDisappear { ReportFile.remove() }
        .sheet(isPresented: $showingPlus) { PlusSheet(closeWhenBought: true) }
    }

    /// 90 ngày cần Medicine Plus (AC-126); 7 và 30 ngày luôn miễn phí.
    @ViewBuilder private var longReportButton: some View {
        if PlusStore.shared.isPlus {
            SecondaryButton(title: tr("90 ngày")) { make(90) }
        } else {
            Button { showingPlus = true } label: {
                VStack(spacing: 4) {
                    Label("90 ngày", systemImage: "lock.fill").font(.title2.weight(.semibold))
                    Text("Cần gói Plus").font(.title3)
                }
                .frame(maxWidth: .infinity, minHeight: 68)
                .padding(.vertical, 8)
                .background(Color.field, in: RoundedRectangle(cornerRadius: 34))
                .outlined(RoundedRectangle(cornerRadius: 34))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    private func make(_ days: Int) {
        making = true
        failed = false
        Task {
            defer { making = false }
            // Nhường một nhịp để vòng xoay kịp hiện.
            try? await Task.sleep(for: .milliseconds(50))
            do {
                let url = try ReportFile.write(ReportPDF.data(DoseService(context: modelContext).doctorReport(days: days, of: who), of: who))
                failed = !ReportFile.share(url)
            } catch {
                DoseService.log("report failed", error)
                failed = true
            }
        }
    }
}

/// Tệp tạm để chia sẻ (PDF, file sao lưu): một thư mục riêng, tên tệp cố định không chứa thông tin cá nhân, xoá sau khi chia sẻ.
@MainActor
enum ReportFile {
    private static let folder = FileManager.default.temporaryDirectory.appendingPathComponent("bao-cao", isDirectory: true)

    static func write(_ data: Data, name: String = tr("bao-cao-uong-thuoc") + ".pdf") throws -> URL {
        remove()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent(name)
        try data.write(to: url, options: [.atomic, .completeFileProtection])
        return url
    }

    static func remove() {
        try? FileManager.default.removeItem(at: folder)
    }

    /// Mở thẳng bằng UIKit để `completionWithItemsHandler` chạy cả khi người dùng huỷ.
    static func share(_ url: URL) -> Bool {
        // Cửa sổ chính, không lấy keyWindow: khi báo thức đang mở thì keyWindow là cửa sổ màn uống.
        let window = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows).first { $0.windowLevel == .normal }
        guard var top = window?.rootViewController else { remove(); return false }
        while let next = top.presentedViewController { top = next }
        let share = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        share.completionWithItemsHandler = { _, _, _, _ in Task { @MainActor in remove() } }
        // iPad cần điểm neo, thiếu là văng app.
        share.popoverPresentationController?.sourceView = top.view
        share.popoverPresentationController?.sourceRect = CGRect(x: top.view.bounds.midX, y: top.view.bounds.midY, width: 0, height: 0)
        top.present(share, animated: true)
        return true
    }
}
