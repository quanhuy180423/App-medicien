import ImageIO
import MedicineCore
import PhotosUI
import SwiftData
import SwiftUI

/// Dữ liệu đang nhập của luồng "Thêm thuốc"; giữ ở ngoài để bấm "Quay lại" không mất gì.
struct NewMedDraft {
    var name = ""
    /// JPEG đã thu nhỏ. Khi lưu chỉ giữ ảnh đầu tiên (Task 14 sẽ đếm cả các vỉ sau).
    var photos: [Data] = []
    var manual = false
    var count = 0
    var packOf7 = false
    var doses: [Slot: Int] = [:]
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
                if let jpeg = image.jpegData(compressionQuality: 1) { Task { await add(jpeg) } }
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
            Text("Mẹ chụp vỉ thuốc để dễ nhận ra thuốc nhé").font(.title2.weight(.semibold))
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
            if let first = draft.photos.first {
                MedPhoto(data: first, label: "Ảnh vỉ thuốc", radius: 24).frame(height: 320)
                    .overlay(alignment: .bottomLeading) {
                        // Task 14 đếm tự động; tới lúc đó mẹ nhập tay.
                        Text("Mẹ nhập số viên nhé").font(.title3.weight(.bold)).foregroundStyle(.white)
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
                        draft.count = max(0, draft.count - step)
                    }
                    Text(countText).font(.title.weight(.bold)).frame(maxWidth: .infinity)
                        .minimumScaleFactor(0.6).lineLimit(1)
                    StepSquare(icon: "plus", label: draft.packOf7 ? "Thêm một gói" : "Thêm một viên", enabled: draft.count + step <= 999) {
                        draft.count += step
                    }
                }
                Toggle("Thuốc gói 7 viên", isOn: $draft.packOf7)
                    .font(.title3.weight(.semibold)).tint(Color.accent).frame(minHeight: 56)
            }
            if !draft.photos.isEmpty { addMoreButton }
            BigButton(title: mode == .new ? "Tiếp tục" : "Cộng vào", action: onDone).disabled(draft.count < 1 || busy)
            LinkButton(title: "Chụp lại") { draft.photos = []; draft.manual = false }
        }
    }

    private var countText: String {
        draft.packOf7 && draft.count % 7 == 0 ? "\(draft.count) viên (\(draft.count / 7) gói)" : "\(draft.count) viên"
    }

    /// Có camera thì chụp tiếp, không thì chọn thêm từ thư viện. Ảnh thêm chưa cộng vào số viên (Task 14).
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
        Task {
            if let data = try? await item.loadTransferable(type: Data.self) { await add(data) } else { loadFailed = true }
            pickedItem = nil
            addItem = nil
        }
    }

    private func add(_ data: Data) async {
        guard let jpeg = await Task.detached(operation: { downscaledJPEG(data) }).value else { loadFailed = true; return }
        draft.photos.append(jpeg)
    }
}

private struct ChoiceLabel: View {
    let title: String
    let primary: Bool

    var body: some View {
        Text(title).font(.title2.weight(.bold))
            .foregroundStyle(primary ? Color.white : Color.accent)
            .frame(maxWidth: .infinity, minHeight: 68)
            .background(primary ? Color.accent : Color.field, in: Capsule())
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
