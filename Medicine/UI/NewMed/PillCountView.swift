import ImageIO
import MedicineCore
import PhotosUI
import SwiftData
import SwiftUI

/// Dữ liệu đang nhập của luồng "Thêm thuốc"; giữ ở ngoài để bấm "Quay lại" không mất gì.
struct NewMedDraft {
    var name = ""
    /// Mỗi ảnh một vỉ; nhập tay là một vỉ không ảnh. Rỗng khi chưa chọn cách nhập.
    var strips: [PillStrip] = []
    /// Tăng mỗi lần `reset()`: kết quả đếm của ảnh đã bỏ không được ghi vào ảnh mới.
    var generation = 0
    var packOf7 = false
    var doses: [Slot: Int] = [:]

    var count: Int { PillStrip.total(strips, packOf7: packOf7) }
    /// JPEG đã thu nhỏ. Khi lưu chỉ giữ ảnh đầu tiên; các vỉ sau chỉ góp vào số viên.
    var photo: Data? { strips.first?.photo }
    /// Đếm chưa xong thì tổng còn thiếu, chưa được đi tiếp.
    var ready: Bool { count > 0 && !strips.contains(where: \.detecting) }

    /// "Chụp lại": bỏ ảnh và số viên; quay về màn chọn nguồn ảnh.
    mutating func reset() {
        strips = []
        packOf7 = false
        generation += 1
    }
}

enum PillCountMode { case new, restock }

/// Thu nhỏ về cạnh dài 1200px, JPEG 0.8. Chạy ngoài luồng chính.
nonisolated func downscaledJPEG(_ data: Data) -> Data? {
    guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
    let options: [CFString: Any] = [
        kCGImageSourceCreateThumbnailFromImageAlways: true,
        kCGImageSourceCreateThumbnailWithTransform: true,
        kCGImageSourceThumbnailMaxPixelSize: 1200,
    ]
    guard let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
    return UIImage(cgImage: cg).jpegData(compressionQuality: 0.8)
}

/// Bước 1 (và "Đã mua thêm"): lấy ảnh vỉ thuốc, nhập tên và số viên bằng tay.
struct PillCountView: View {
    let mode: PillCountMode
    @Binding var draft: NewMedDraft
    let closeTitle: String
    let onClose: () -> Void
    /// true sau khi đã bấm nút chính: khoá nút để bấm đúp không ghi hai lần.
    var busy = false
    let onDone: () -> Void

    @State private var pickedItem: PhotosPickerItem?
    @State private var addItem: PhotosPickerItem?
    @State private var showCamera = false
    @State private var addingMore = false
    @State private var loadFailed = false

    private var cameraAvailable: Bool { UIImagePickerController.isSourceTypeAvailable(.camera) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if mode == .new { Text("Bước 1 trên 2").font(.title3).foregroundStyle(Color.ink2) }
                if draft.strips.isEmpty { chooser } else { counter }
            }
            .padding(16)
        }
        .background(Color.bg)
        .navigationTitle(mode == .new ? "Thuốc mới" : "Mua thêm thuốc")
        .navigationBarBackButtonHidden()
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button(action: onClose) {
                    HStack(spacing: 4) { Image(systemName: "chevron.left"); Text(closeTitle) }.font(.title3.weight(.semibold))
                }
            }
        }
        .fullScreenCover(isPresented: $showCamera) {
            CameraPicker { image in
                let generation = draft.generation
                Task {
                    // Mã hoá ảnh gốc ngoài luồng chính.
                    if let jpeg = await Task.detached(operation: { image.jpegData(compressionQuality: 1) }).value {
                        await add(jpeg, generation: generation)
                    }
                }
            }
            .ignoresSafeArea()
        }
        .onChange(of: pickedItem) { _, item in load(item) }
        .onChange(of: addItem) { _, item in load(item) }
        .alert("Không mở được ảnh này", isPresented: $loadFailed) { Button("Đóng", role: .cancel) {} }
    }

    // MARK: - Chọn nguồn ảnh

    private var chooser: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Chụp vỉ thuốc để dễ nhận ra thuốc nhé").font(.title2.weight(.semibold))
            if cameraAvailable {
                Button { showCamera = true } label: { ChoiceLabel(title: "Chụp ảnh vỉ thuốc", primary: true) }
                    .buttonStyle(.plain)
            }
            PhotosPicker(selection: $pickedItem, matching: .images) {
                ChoiceLabel(title: "Chọn ảnh có sẵn", primary: !cameraAvailable)
            }
            Button { draft.strips = [PillStrip()] } label: { ChoiceLabel(title: "Không chụp, nhập tay", primary: false) }
                .buttonStyle(.plain)
        }
    }

    // MARK: - Ảnh và số viên

    private var counter: some View {
        VStack(alignment: .leading, spacing: 16) {
            ForEach($draft.strips) { $strip in
                if draft.strips.count > 1, let i = draft.strips.firstIndex(where: { $0.id == strip.id }) {
                    Text("Vỉ thứ \(i + 1)").font(.title2.weight(.bold)).accessibilityAddTraits(.isHeader)
                }
                StripEditor(strip: $strip, packOf7: draft.packOf7, total: draft.count)
            }
            Card {
                Toggle("Thuốc gói 7 viên", isOn: $draft.packOf7)
                    .font(.title3.weight(.semibold)).tint(Color.accent).frame(minHeight: 56)
                if mode == .new {
                    Text("Tên thuốc").font(.title3).foregroundStyle(Color.ink2)
                    TextField("Không bắt buộc", text: $draft.name)
                        .font(.title2.weight(.semibold)).padding(16).frame(minHeight: 60)
                        .background(Color.field, in: RoundedRectangle(cornerRadius: 16))
                }
            }
            if draft.photo != nil { addMoreButton }
            Text("Tổng cộng \(draft.count) viên").font(.title.weight(.bold))
            BigButton(title: mode == .new ? "Tiếp tục" : "Cộng vào", action: onDone).disabled(!draft.ready || busy)
            LinkButton(title: draft.photo == nil ? "Chọn cách khác" : "Chụp lại") { draft.reset() }
        }
    }

    /// Có camera thì chụp tiếp, không thì chọn thêm từ thư viện. Số đếm của ảnh thêm cộng dồn vào số viên.
    @ViewBuilder
    private var addMoreButton: some View {
        if cameraAvailable {
            Button { showCamera = true } label: { ChoiceLabel(title: "Chụp thêm vỉ khác", primary: false) }.buttonStyle(.plain)
        } else {
            PhotosPicker(selection: $addItem, matching: .images) { ChoiceLabel(title: "Chụp thêm vỉ khác", primary: false) }
        }
    }

    private func load(_ item: PhotosPickerItem?) {
        guard let item else { return }
        let generation = draft.generation
        Task {
            let data = try? await item.loadTransferable(type: Data.self)
            // Bỏ chọn ngay, không đợi đếm xong: đợi thì chọn lại đúng ảnh đó sẽ không có tác dụng.
            pickedItem = nil
            addItem = nil
            if let data { await add(data, generation: generation) } else { loadFailed = true }
        }
    }

    /// `generation` lấy lúc mẹ chọn ảnh: bấm "Chụp lại" trong lúc chờ thì ảnh cũ không được thêm vào.
    private func add(_ data: Data, generation: Int) async {
        guard let jpeg = await Task.detached(operation: { downscaledJPEG(data) }).value else { loadFailed = true; return }
        guard draft.generation == generation else { return }
        let strip = PillStrip(photo: jpeg)
        draft.strips.append(strip)
        let boxes = (try? await Task.detached { () -> [CGRect] in
            guard let cg = CGImageSourceCreateWithData(jpeg as CFData, nil).flatMap({ CGImageSourceCreateImageAtIndex($0, 0, nil) })
            else { return [] }
            return try await PillCounter.detect(in: cg)
        }.value) ?? []
        // "Chụp lại" trong lúc đang đếm thì bỏ kết quả.
        guard let index = draft.strips.firstIndex(where: { $0.id == strip.id }) else { return }
        draft.strips[index].finishDetecting(boxes)
    }
}

/// Một vỉ: ảnh có khung đánh dấu (chạm để thêm, bỏ), số viên của vỉ và số vỉ giống vậy.
private struct StripEditor: View {
    @Binding var strip: PillStrip
    let packOf7: Bool
    /// Tổng của mọi vỉ, để chặn ở mức tối đa.
    let total: Int

    var body: some View {
        if let data = strip.photo, let image = UIImage(data: data) {
            Image(uiImage: image).resizable().scaledToFit().accessibilityLabel("Ảnh vỉ thuốc")
                .overlay { if !packOf7 { PillMarks(strip: $strip) } }
                .frame(maxWidth: .infinity, maxHeight: 420)
                .background(Color.field)
                .clipShape(RoundedRectangle(cornerRadius: 24))
            if !packOf7 { status }
        }
        Card {
            if !packOf7 {
                stepper(strip.photo == nil ? "Mỗi vỉ có mấy viên?" : "Vỉ này có mấy viên?", value: "\(strip.count) viên", unit: "viên",
                        canLess: strip.count > 0, canMore: total + strip.copies <= PillStrip.maxTotal) { strip.change(by: $0) }
                    .disabled(strip.detecting)
            }
            let unit = packOf7 ? "gói" : "vỉ"
            stepper(strip.photo == nil || packOf7 ? "Có mấy \(unit)?" : "Có mấy vỉ giống vậy?", value: "\(strip.copies) \(unit)", unit: unit,
                    canLess: strip.copies > 1, canMore: total + (packOf7 ? 7 : strip.count) <= PillStrip.maxTotal) { strip.copies += $0 }
            if strip.photo != nil && !packOf7 {
                Text("Tính cả vỉ trong ảnh. Vỉ đang uống dở thì chụp riêng.").font(.title3).foregroundStyle(Color.ink2)
            }
        }
    }

    @ViewBuilder private var status: some View {
        if strip.detecting {
            LoadingLine(text: "Đang đếm...")
        } else if strip.marks.isEmpty {
            WarningLine(text: "Không đếm được. Hãy chạm vào từng viên trên ảnh, hoặc nhập số viên.")
        } else {
            Text("Đã đánh dấu \(strip.marks.count) viên. Thiếu thì chạm vào viên đó, dư thì chạm vào khung để bỏ.")
                .font(.title3.weight(.semibold))
        }
    }

    private func stepper(_ title: String, value: String, unit: String, canLess: Bool, canMore: Bool,
                         change: @escaping (Int) -> Void) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.title3).foregroundStyle(Color.ink2)
            HStack(spacing: 12) {
                StepSquare(icon: "minus", label: "Bớt một \(unit)", enabled: canLess) { change(-1) }
                Text(value).font(.title.weight(.bold)).frame(maxWidth: .infinity).minimumScaleFactor(0.6).lineLimit(1)
                StepSquare(icon: "plus", label: "Thêm một \(unit)", enabled: canMore) { change(1) }
            }
        }
    }
}

/// Khung accent quanh từng viên. Phủ đúng lên khung ảnh đã fit nên toạ độ chuẩn hoá nhân thẳng với kích thước.
/// VoiceOver bỏ qua lớp này: nút cộng, trừ bên dưới làm được cùng việc.
private struct PillMarks: View {
    @Binding var strip: PillStrip

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Color.clear
                ForEach(strip.marks.indices, id: \.self) { i in
                    let r = PillStrip.outline(strip.marks[i], in: geo.size)
                    // Viền trắng bên ngoài để thấy được trên viên hay vỉ cùng tông với màu nhấn.
                    Capsule().stroke(.white, lineWidth: 6).overlay { Capsule().stroke(Color.accent, lineWidth: 3.5) }
                        .frame(width: r.width, height: r.height)
                        .position(x: r.midX, y: r.midY)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture { strip.tap(at: $0, in: geo.size) }
        }
        .accessibilityHidden(true)
    }
}

private struct ChoiceLabel: View {
    let title: String
    let primary: Bool

    var body: some View {
        Text(title).font(.title2.weight(.bold))
            .foregroundStyle(primary ? Color.white : Color.accent)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 24).padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 68)
            .background(primary ? Color.accent : Color.field, in: RoundedRectangle(cornerRadius: 34))
            .outlined(RoundedRectangle(cornerRadius: 34), color: primary ? .clear : .outline)
    }
}

/// Camera hệ thống; chỉ dùng khi `isSourceTypeAvailable(.camera)`.
struct CameraPicker: UIViewControllerRepresentable {
    let onImage: (UIImage) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: CameraPicker
        init(_ parent: CameraPicker) { self.parent = parent }

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let image = info[.originalImage] as? UIImage { parent.onImage(image) }
            parent.dismiss()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { parent.dismiss() }
    }
}

/// "Đã mua thêm": chụp hoặc nhập số viên mua thêm rồi cộng vào thuốc.
struct RestockView: View {
    let med: Medication
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @State private var draft = NewMedDraft()
    @State private var done = false

    var body: some View {
        GoneGuard(model: med) { content }
    }

    private var content: some View {
        NavigationStack {
            PillCountView(mode: .restock, draft: $draft, closeTitle: "Huỷ", onClose: { dismiss() }, busy: done) {
                guard !done else { return }
                done = true
                DoseService(context: modelContext).restock(med, pills: draft.count)
                dismiss()
            }
        }
    }
}
