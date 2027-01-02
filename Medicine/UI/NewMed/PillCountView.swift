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
    /// nil = mỗi ngày.
    var rule: DayRule?
    var note = ""
    /// Câu đã nói, để bước 2 so số ngày với số viên và nhắc lại điều chưa rõ.
    var spoken: SpokenMed?
    /// Thuốc nhiều hơn số ngày đã nói: true là chỉ nhắc đủ số ngày, false là uống hết. nil khi chưa chọn.
    var onlySpokenDays: Bool?

    var count: Int { PillStrip.total(strips, packOf7: packOf7) }
    /// JPEG đã thu nhỏ. Khi lưu chỉ giữ ảnh đầu tiên; các vỉ sau chỉ góp vào số viên.
    var photo: Data? { strips.first?.photo }
    /// Đếm chưa xong thì tổng còn thiếu, chưa được đi tiếp.
    var ready: Bool { count > 0 && !strips.contains(where: \.detecting) }

    /// Số viên dư (âm là thiếu) so với số ngày đã nói; nil khi không nói số ngày hoặc chưa chọn cữ.
    /// ponytail: lịch cách ngày hay theo thứ thì không so, vì "10 ngày" không rõ là 10 ngày lịch hay 10 ngày uống.
    var spare: Int? {
        guard let days = spoken?.days, rule == nil, !doses.isEmpty else { return nil }
        return count - SpokenMed.pillsNeeded(days: days, doses: doses)
    }

    /// ponytail: "chỉ nhắc đủ số ngày" là lưu đúng số viên cần, nên viên dư không nằm trong Tủ thuốc và thuốc gần hết ngày
    /// vẫn báo "sắp hết". Cần tách hai số thì thêm trường riêng cho số ngày.
    var pillsToTake: Int {
        if let spare, spare > 0, onlySpokenDays == true { count - spare } else { count }
    }

    /// Lời nói mới thay hẳn cữ và lời dặn cũ; tên thì chỉ thay khi nghe được.
    mutating func apply(_ spoken: SpokenMed) {
        self.spoken = spoken
        name = spoken.name ?? name
        doses = spoken.doses
        note = spoken.note ?? ""
        onlySpokenDays = nil
    }

    /// "Chụp lại": bỏ ảnh và số viên; quay về màn chọn nguồn ảnh.
    mutating func reset() {
        strips = []
        packOf7 = false
        generation += 1
    }
}

enum PillCountMode { case new, restock }

/// Thu nhỏ về cạnh dài `maxPixel`, đã xoay đúng chiều. Chạy ngoài luồng chính.
private nonisolated func downscaled(_ data: Data, maxPixel: Int) -> CGImage? {
    guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
    let options: [CFString: Any] = [
        kCGImageSourceCreateThumbnailFromImageAlways: true,
        kCGImageSourceCreateThumbnailWithTransform: true,
        kCGImageSourceThumbnailMaxPixelSize: maxPixel,
    ]
    return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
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
    @State private var speaking = false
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
        .sheet(isPresented: $speaking) { SpokenMedView { draft.apply($0) } }
        .onChange(of: pickedItem) { _, item in load(item) }
        .onChange(of: addItem) { _, item in load(item) }
        .alert("Không mở được ảnh này", isPresented: $loadFailed) { Button("Đóng", role: .cancel) {} }
    }

    // MARK: - Chọn nguồn ảnh

    private var chooser: some View {
        VStack(alignment: .leading, spacing: 14) {
            // `SpokenMed` chỉ hiểu câu tiếng Việt: hiểu sai câu tiếng Anh là sai liều.
            if mode == .new, !AppLanguage.isEnglish { speech }
            Text("Chụp vỉ thuốc để dễ nhận ra thuốc nhé").font(.title2.weight(.semibold))
            Text("Hộp còn nguyên thì chụp mặt hộp có ghi số viên, ví dụ “Hộp 3 vỉ x 10 viên”.")
                .font(.title3).foregroundStyle(Color.ink2)
            if cameraAvailable {
                Button { showCamera = true } label: { ChoiceLabel(title: tr("Chụp ảnh vỉ thuốc"), primary: true) }
                    .buttonStyle(.plain)
            }
            PhotosPicker(selection: $pickedItem, matching: .images) {
                ChoiceLabel(title: tr("Chọn ảnh có sẵn"), primary: !cameraAvailable)
            }
            Button { draft.strips = [PillStrip()] } label: { ChoiceLabel(title: tr("Không chụp, nhập tay"), primary: false) }
                .buttonStyle(.plain)
        }
    }

    /// Nói cách uống trước rồi chụp; không bắt buộc.
    @ViewBuilder private var speech: some View {
        if let spoken = draft.spoken {
            Card {
                Label("Đã ghi cách uống", systemImage: "checkmark.circle").font(.title3.weight(.bold)).foregroundStyle(Color.okGreen)
                Text([spoken.name, spoken.doses.isEmpty ? nil : spoken.doses.sorted { $0.key < $1.key }
                    .map { "\($0.key.title.lowercased()) \($0.value) viên" }.joined(separator: ", "),
                      spoken.days.map { "\($0) ngày" }, spoken.note?.lowercased()].compactMap(\.self).joined(separator: ", "))
                    .font(.title2.weight(.semibold))
                LinkButton(title: "Nói lại") { speaking = true }
            }
        } else {
            SecondaryButton(title: "Nói cách uống", color: .accent, icon: "mic.fill") { speaking = true }
            Text("Nói tên thuốc, cữ uống và số ngày, app điền giúp.").font(.title3).foregroundStyle(Color.ink2).padding(.bottom, 8)
        }
    }

    // MARK: - Ảnh và số viên

    private var counter: some View {
        VStack(alignment: .leading, spacing: 16) {
            ForEach($draft.strips) { $strip in
                if draft.strips.count > 1, let i = draft.strips.firstIndex(where: { $0.id == strip.id }) {
                    Text("Ảnh thứ \(i + 1)").font(.title2.weight(.bold)).accessibilityAddTraits(.isHeader)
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
            BigButton(title: mode == .new ? tr("Tiếp tục") : tr("Cộng vào"), action: onDone).disabled(!draft.ready || busy)
            LinkButton(title: draft.photo == nil ? tr("Chọn cách khác") : tr("Chụp lại")) { draft.reset() }
        }
    }

    /// Có camera thì chụp tiếp, không thì chọn thêm từ thư viện. Số đếm của ảnh thêm cộng dồn vào số viên.
    @ViewBuilder
    private var addMoreButton: some View {
        if cameraAvailable {
            Button { showCamera = true } label: { ChoiceLabel(title: tr("Chụp thêm vỉ khác"), primary: false) }.buttonStyle(.plain)
        } else {
            PhotosPicker(selection: $addItem, matching: .images) { ChoiceLabel(title: tr("Chụp thêm vỉ khác"), primary: false) }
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
        let small = await Task.detached { downscaled(data, maxPixel: 1200).flatMap { UIImage(cgImage: $0).jpegData(compressionQuality: 0.8) } }.value
        guard let jpeg = small else { loadFailed = true; return }
        guard draft.generation == generation else { return }
        let strip = PillStrip(photo: jpeg)
        draft.strips.append(strip)
        // Chữ trên hộp nhỏ hơn viên thuốc nhiều: đọc trên ảnh lớn hơn ảnh lưu.
        async let text = Task.detached { () -> (lines: [TextLine], size: CGSize) in
            guard let cg = downscaled(data, maxPixel: 2400) else { return ([], .zero) }
            return (await PillCounter.readText(in: cg), CGSize(width: cg.width, height: cg.height))
        }.value
        async let marks = try? Task.detached { () -> [CGRect] in
            guard let cg = CGImageSourceCreateWithData(jpeg as CFData, nil).flatMap({ CGImageSourceCreateImageAtIndex($0, 0, nil) })
            else { return [] }
            return try await PillCounter.detect(in: cg)
        }.value
        let (found, read) = await (marks ?? [], text)
        let boxes = TextLine.removeLetters(from: found, lines: read.lines, in: read.size)
        // "Chụp lại" trong lúc đang đếm thì bỏ kết quả.
        guard let index = draft.strips.firstIndex(where: { $0.id == strip.id }) else { return }
        draft.strips[index].finishDetecting(boxes, pack: PackLabel.read(read.lines.map(\.string)))
    }
}

/// Một vỉ: ảnh có khung đánh dấu (chạm để thêm, bỏ), số viên của vỉ và số vỉ giống vậy.
/// Ảnh vỏ hộp đọc được quy cách thì lấy số viên ghi trên hộp, và hỏi theo hộp.
private struct StripEditor: View {
    @Binding var strip: PillStrip
    let packOf7: Bool
    /// Tổng của mọi vỉ, để chặn ở mức tối đa.
    let total: Int

    var body: some View {
        if let data = strip.photo, let image = UIImage(data: data) {
            Image(uiImage: image).resizable().scaledToFit().accessibilityLabel(strip.pack == nil ? "Ảnh vỉ thuốc" : "Ảnh vỏ hộp thuốc")
                .overlay { if !packOf7 && strip.pack == nil { PillMarks(strip: $strip) } }
                .frame(maxWidth: .infinity, maxHeight: 420)
                .background(Color.field)
                .clipShape(RoundedRectangle(cornerRadius: 24))
            if !packOf7 { status }
        }
        Card {
            if !packOf7 {
                stepper(strip.photo == nil ? tr("Mỗi vỉ có mấy viên?") : strip.pack == nil ? tr("Vỉ này có mấy viên?") : tr("\(unitStart) này còn mấy viên?"), value: tr("\(strip.count) viên"), unit: tr("viên"),
                        canLess: strip.count > 0, canMore: total + strip.copies <= PillStrip.maxTotal) { strip.change(by: $0) }
                    .disabled(strip.detecting)
            }
            stepper(strip.photo == nil || packOf7 ? tr("Có mấy \(unit)?") : tr("Có mấy \(unit) giống vậy?"), value: counted(strip.copies, unit), unit: unit,
                    canLess: strip.copies > 1, canMore: total + (packOf7 ? 7 : strip.count) <= PillStrip.maxTotal) { strip.copies += $0 }
            if strip.photo != nil && !packOf7 {
                Text(strip.pack == nil ? tr("Tính cả vỉ trong ảnh. Vỉ đang uống dở thì chụp riêng.")
                    : strip.copies == 1 ? tr("Thuốc bên trong đã tính rồi, không cần chụp thêm. \(unitStart) đang uống dở thì bấm dấu trừ cho đúng số còn lại.")
                    : tr("Thuốc bên trong đã tính rồi, không cần chụp thêm. \(unitStart) đang uống dở thì chụp riêng.")).font(.title3).foregroundStyle(Color.ink2)
            }
        }
    }

    /// Đứng đầu câu tiếng Việt, giữa câu tiếng Anh.
    private var unitStart: String { AppLanguage.isEnglish ? unit : unit.capitalized }

    private var unit: String { packOf7 ? tr("gói") : strip.pack?.container ?? tr("vỉ") }

    @ViewBuilder private var status: some View {
        if strip.detecting {
            LoadingLine(text: tr("Đang đếm..."))
        } else if let pack = strip.pack {
            Text("Trên \(pack.container) ghi \(pack.summary). Hãy xem lại có đúng không.").font(.title3.weight(.semibold))
            LinkButton(title: tr("Không phải, đếm viên trong ảnh")) { strip.countPillsInstead() }
        } else if strip.marks.isEmpty {
            WarningLine(text: tr("Không đếm được. Hãy chạm vào từng viên trên ảnh, hoặc nhập số viên."))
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
                StepSquare(icon: "minus", label: tr("Bớt một \(unit)"), enabled: canLess) { change(-1) }
                Text(value).font(.title.weight(.bold)).frame(maxWidth: .infinity).minimumScaleFactor(0.6).lineLimit(1)
                StepSquare(icon: "plus", label: tr("Thêm một \(unit)"), enabled: canMore) { change(1) }
            }
            .buttonRepeatBehavior(.enabled) // giữ để chạy số: lọ 90 viên khỏi bấm 90 lần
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
            PillCountView(mode: .restock, draft: $draft, closeTitle: tr("Huỷ"), onClose: { dismiss() }, busy: done) {
                guard !done else { return }
                done = true
                DoseService(context: modelContext).restock(med, pills: draft.count)
                dismiss()
            }
        }
    }
}
