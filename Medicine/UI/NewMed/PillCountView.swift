import ImageIO
import MedicineCore
import PhotosUI
import SwiftData
import SwiftUI

/// Dữ liệu đang nhập của luồng "Thêm thuốc"; giữ ở ngoài để bấm "Quay lại" không mất gì.
struct NewMedDraft {
    var name = ""
    /// JPEG đã thu nhỏ. Khi lưu chỉ giữ ảnh đầu tiên; các vỉ sau chỉ góp vào số viên.
    var photos: [Data] = []
    /// Hộp viên đếm được của từng ảnh (cùng chỉ số với `photos`), chuẩn hoá 0…1 gốc trên-trái.
    var boxes: [[CGRect]] = []
    /// Mẹ đã tự sửa số viên bằng +/−.
    var countEdited = false
    /// Tăng mỗi lần `reset()`: kết quả đếm của ảnh đã bỏ không được ghi vào ảnh mới.
    var generation = 0
    var manual = false
    var count = 0
    var packOf7 = false
    var doses: [Slot: Int] = [:]
}

extension NewMedDraft {
    /// Số đếm của ảnh mới chỉ cộng vào tổng khi mẹ chưa tự sửa; sửa rồi thì số của mẹ được giữ nguyên.
    mutating func absorb(detected: Int) {
        if !countEdited { count = min(999, count + detected) }
    }

    /// "Chụp lại": bỏ ảnh, số đếm và số mẹ đã sửa; quay về màn chọn nguồn ảnh.
    mutating func reset() {
        photos = []; boxes = []; count = 0; countEdited = false; manual = false
        generation += 1
    }

    mutating func edit(by delta: Int) {
        countEdited = true
        count = min(999, max(0, count + delta))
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
    /// Số ảnh đang được đếm.
    @State private var counting = 0

    private var cameraAvailable: Bool { UIImagePickerController.isSourceTypeAvailable(.camera) }
    private var chosen: Bool { !draft.photos.isEmpty || draft.manual }
    private var step: Int { draft.packOf7 ? 7 : 1 }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if mode == .new { Text("Bước 1 trên 2").font(.title3).foregroundStyle(Color.ink2) }
                if chosen { counter } else { chooser }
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
            Button { draft.manual = true } label: { ChoiceLabel(title: "Không chụp, nhập tay", primary: false) }
                .buttonStyle(.plain)
        }
    }

    // MARK: - Ảnh và số viên

    private var counter: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let first = draft.photos.first, let image = UIImage(data: first) {
                Image(uiImage: image).resizable().scaledToFit().accessibilityLabel("Ảnh vỉ thuốc")
                    .overlay { PillMarks(boxes: draft.boxes.first ?? []) }
                    .frame(maxWidth: .infinity, maxHeight: 320)
                    .background(Color.field)
                    .clipShape(RoundedRectangle(cornerRadius: 24))
                    .overlay(alignment: .bottomLeading) {
                        Text(countLabel).font(.title3.weight(.bold)).foregroundStyle(.white)
                            .padding(.horizontal, 14).padding(.vertical, 8)
                            .background(Color.ink.opacity(0.75), in: Capsule()).padding(12)
                    }
            }
            Card {
                if mode == .new {
                    Text("Tên thuốc").font(.title3).foregroundStyle(Color.ink2)
                    TextField("Không bắt buộc", text: $draft.name)
                        .font(.title2.weight(.semibold)).padding(16).frame(minHeight: 60)
                        .background(Color.field, in: RoundedRectangle(cornerRadius: 16))
                }
                Text("Số viên").font(.title3).foregroundStyle(Color.ink2)
                HStack(spacing: 12) {
                    StepSquare(icon: "minus", label: draft.packOf7 ? "Bớt một gói" : "Bớt một viên", enabled: draft.count > 0) {
                        draft.edit(by: -step)
                    }
                    Text(countText).font(.title.weight(.bold)).frame(maxWidth: .infinity)
                        .minimumScaleFactor(0.6).lineLimit(1)
                    StepSquare(icon: "plus", label: draft.packOf7 ? "Thêm một gói" : "Thêm một viên", enabled: draft.count + step <= 999) {
                        draft.edit(by: step)
                    }
                }
                Toggle("Thuốc gói 7 viên", isOn: $draft.packOf7)
                    .font(.title3.weight(.semibold)).tint(Color.accent).frame(minHeight: 56)
            }
            if !draft.photos.isEmpty { addMoreButton }
            BigButton(title: mode == .new ? "Tiếp tục" : "Cộng vào", action: onDone).disabled(draft.count < 1 || busy)
            LinkButton(title: "Chụp lại") { draft.reset() }
        }
    }

    private var detectedTotal: Int { draft.boxes.reduce(0) { $0 + $1.count } }

    private var countLabel: String {
        if counting > 0 { return "Đang đếm…" }
        return detectedTotal > 0 ? "Đếm được \(detectedTotal) viên" : "Không đếm được, hãy nhập số viên"
    }

    private var countText: String {
        draft.packOf7 && draft.count % 7 == 0 ? "\(draft.count) viên (\(draft.count / 7) gói)" : "\(draft.count) viên"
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
        draft.photos.append(jpeg)
        draft.boxes.append([])
        let index = draft.photos.count - 1
        counting += 1
        defer { counting -= 1 }
        let boxes = (try? await Task.detached { () -> [CGRect] in
            guard let cg = CGImageSourceCreateWithData(jpeg as CFData, nil).flatMap({ CGImageSourceCreateImageAtIndex($0, 0, nil) })
            else { return [] }
            return try await PillCounter.detect(in: cg)
        }.value) ?? []
        // "Chụp lại" trong lúc đang đếm thì bỏ kết quả.
        guard draft.generation == generation, draft.boxes.indices.contains(index) else { return }
        draft.boxes[index] = boxes
        draft.absorb(detected: boxes.count)
    }
}

/// Vòng accent quanh từng viên. Phủ đúng lên khung ảnh đã fit nên toạ độ chuẩn hoá nhân thẳng với kích thước.
private struct PillMarks: View {
    let boxes: [CGRect]

    var body: some View {
        GeometryReader { geo in
            ForEach(boxes.indices, id: \.self) { i in
                let r = boxes[i]
                let d = max(r.width * geo.size.width, r.height * geo.size.height) + 6
                Circle().stroke(Color.accent, lineWidth: 4).frame(width: d, height: d)
                    .position(x: r.midX * geo.size.width, y: r.midY * geo.size.height)
            }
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
