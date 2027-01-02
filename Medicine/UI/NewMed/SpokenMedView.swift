import AVFoundation
import MedicineCore
import SwiftUI

/// "Nói cách uống": nghe một câu, hiện lại điều app hiểu và hỏi số viên nếu câu nói thiếu. Chỉ điền sẵn, chưa lưu gì.
struct SpokenMedView: View {
    let onDone: (SpokenMed) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    @State private var listener = SpeechListener()
    @State private var text = ""
    @State private var typing = false
    /// Số viên mỗi lần, người dùng chọn khi câu nói không có.
    @State private var pills: Int?
    @FocusState private var focused: Bool
    private let times = AppSettings.load().times

    private var med: SpokenMed { .read(text) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    switch listener.state {
                    case .idle: idle
                    case .starting, .finishing: LoadingLine(text: listener.state == .starting ? "Đang bật micro..." : "Đang chép lại...")
                    case .listening: listening
                    }
                }
                .padding(16)
            }
            .scrollDismissesKeyboard(.immediately)
            .background(Color.bg)
            .navigationTitle("Nói cách uống")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Đóng") { dismiss() }.font(.title3.weight(.semibold)) }
            }
        }
        .onChange(of: listener.state) { _, state in if state == .idle { text = listener.text } }
        .onChange(of: text) { pills = nil }
        .onChange(of: scenePhase) { _, phase in if phase == .background { listener.cancel() } }
        // Cuộc gọi hoặc chuông báo thức chen vào thì micro đã bị ngắt.
        .task {
            for await _ in NotificationCenter.default.notifications(named: AVAudioSession.interruptionNotification) { listener.finish() }
        }
        .onDisappear { listener.cancel() }
    }

    @ViewBuilder private var idle: some View {
        if text.isEmpty && !typing {
            Text("Nói một loại thuốc, uống cữ nào, mỗi lần mấy viên").font(.title2.weight(.semibold))
            Text("Ví dụ: “Thuốc ho uống 3 ngày, sáng 1 viên, tối 1 viên, sau ăn”.").font(.title3).foregroundStyle(Color.ink2)
        }
        if let problem = listener.problem {
            WarningLine(text: problem.text)
            if problem == .denied, let url = URL(string: UIApplication.openSettingsURLString) {
                SecondaryButton(title: "Mở Cài đặt") { openURL(url) }
            }
        }
        if text.isEmpty { BigButton(title: listener.problem == nil ? "Bấm để nói" : "Nói lại", icon: "mic.fill") { listener.start() } }
        if !text.isEmpty || typing || listener.problem != nil {
            Text(listener.text.isEmpty ? "Gõ cách uống" : "App nghe được (chạm vào để sửa)").font(.title3).foregroundStyle(Color.ink2)
            TextField("Thuốc ho, sáng 1 viên...", text: $text, axis: .vertical)
                .focused($focused)
                .font(.title2.weight(.semibold)).padding(16).frame(minHeight: 60)
                .background(Color.field, in: RoundedRectangle(cornerRadius: 16))
        } else {
            LinkButton(title: "Gõ chữ thay vì nói") { (typing, focused) = (true, true) }
        }
        if !text.isEmpty { review }
    }

    private var listening: some View {
        VStack(alignment: .leading, spacing: 16) {
            Label("Đang nghe...", systemImage: "waveform").font(.title2.weight(.bold)).foregroundStyle(Color.accent)
            Text(listener.text.isEmpty ? "Hãy nói cách uống thuốc" : listener.text).font(.title.weight(.semibold))
                .foregroundStyle(listener.text.isEmpty ? Color.ink2 : Color.ink)
            BigButton(title: "Nói xong", icon: "stop.fill") { listener.finish() }
        }
    }

    @ViewBuilder private var review: some View {
        if med.isEmpty {
            WarningLine(text: "App chưa hiểu câu này. Hãy nói lại, hoặc sửa chữ ở trên.")
        } else {
            understood(med)
        }
        SecondaryButton(title: "Nói lại", icon: "mic.fill") { listener.start() }
    }

    @ViewBuilder private func understood(_ med: SpokenMed) -> some View {
        Card {
            Text("App hiểu là").font(.title2.weight(.bold)).accessibilityAddTraits(.isHeader)
            row("Tên thuốc", med.name)
            // Kèm giờ: "chiều" được xếp vào cữ Tối, phải thấy rõ là mấy giờ.
            row("Uống", med.slots.isEmpty ? nil : med.slots.sorted().map { slot in
                "\(slot.title) \(times[slot].text)" + ((med.doses[slot] ?? pills).map { ": \($0) viên" } ?? "")
            }.joined(separator: "\n"))
            row("Trong", med.days.map { "\($0) ngày" })
            row("Lời dặn", med.note)
        }
        ForEach(med.warnings, id: \.self) { WarningLine(text: $0) }
        if med.missingDose {
            let asked = med.slots.sorted().filter { med.doses[$0] == nil }.map { $0.title.lowercased() }.joined(separator: " và ")
            Text("Cữ \(asked) uống mỗi lần mấy viên?").font(.title2.weight(.bold))
            CapsuleChoice(options: (1...4).map { ("\($0)", Optional($0)) }, selection: $pills)
        }
        if med.slots.isEmpty { Text("Chưa rõ uống cữ nào. Bạn sẽ tự chọn ở bước 2.").font(.title3).foregroundStyle(Color.ink2) }
        BigButton(title: "Đúng rồi, tiếp tục") {
            var result = med
            for slot in med.slots where result.doses[slot] == nil { result.doses[slot] = pills }
            onDone(result)
            dismiss()
        }
        .disabled(med.missingDose && pills == nil)
    }

    private func row(_ title: String, _ value: String?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.title3).foregroundStyle(Color.ink2)
            Text(value ?? "Chưa rõ").font(.title2.weight(.semibold)).foregroundStyle(value == nil ? Color.ink2 : Color.ink)
        }
        .accessibilityElement(children: .combine)
    }
}
