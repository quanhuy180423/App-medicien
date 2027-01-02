import MedicineCore
import SwiftData
import SwiftUI

/// Đích điều hướng tới một nhóm; `startAdding` mở luôn luồng "Thêm thuốc" (nhóm vừa tạo).
struct GroupRoute: Hashable {
    let group: Prescription
    var startAdding = false
}

/// Chi tiết nhóm đang dùng: tên, ngày, các thẻ thuốc của đợt đang mở, "+ Thêm thuốc".
struct GroupDetailView: View {
    let group: Prescription
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    // Các @Query / @AppStorage này làm view dựng lại khi thuốc, đợt, ghi nhận hoặc Cài đặt đổi.
    @Query private var meds: [Medication]
    @Query private var courses: [Course]
    @Query private var records: [IntakeRecord]
    @AppStorage("appSettings") private var settingsBlob: Data?
    @State private var adding: Bool
    @State private var restocking: Medication?
    @State private var renaming = false
    @State private var changingPerson = false
    @State private var newName = ""
    @State private var changingStart = false
    @State private var newStart = Date.now
    @State private var startRefused = false
    @State private var ending: CourseEnd?
    @Environment(AppRouter.self) private var router

    init(group: Prescription, startAdding: Bool = false) {
        self.group = group
        _adding = State(initialValue: startAdding)
    }

    var body: some View {
        _ = (meds.count, courses.count, records.count, settingsBlob)
        // Nhóm bị xoá ở máy khác (đồng bộ về): tự đóng, không đọc gì từ nhóm.
        return GoneGuard(model: group) { content }
    }

    private var content: some View {
        let now = Date.now
        let course = group.currentCourse
        let courseMeds = course?.liveMeds ?? []
        let service = DoseService(context: modelContext)
        let snap = service.snapshot(meds: courseMeds)
        let lowIDs = Set(service.lowStockMeds(snap, now: now).map(\.id))
        let ids = Set(courseMeds.map(\.id))
        let hasIntakes = records.contains { ids.contains($0.medID) }
        return ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                OverlapWarning(group: group, detailed: true)
                // Chữ cỡ trợ năng: nút "Sửa tên" xuống dưới tên thay vì bị ép cạnh chữ lớn.
                let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout(alignment: .firstTextBaseline))
                layout {
                    Text(group.name).font(.largeTitle.weight(.bold))
                    if !typeSize.isAccessibilitySize { Spacer(minLength: 8) }
                    Button { newName = group.name; renaming = true } label: {
                        Text("Sửa tên").font(.title3.weight(.semibold)).foregroundStyle(Color.accent)
                            .frame(minHeight: 56)
                            .contentShape(Rectangle())
                    }
                }
                Text("Tạo ngày \(dmy(group.createdAt)) · Bắt đầu \(dmy(course?.startDate ?? group.startDate))")
                    .font(.title3).foregroundStyle(Color.ink2)
                LinkButton(title: tr("\(People.title(tr("Thuốc"), of: group.person ?? "")) · Đổi người")) { changingPerson = true }
                if let course, group.isActive, !hasIntakes {
                    LinkButton(title: tr("Đổi ngày bắt đầu")) { newStart = max(course.startDate, .now); changingStart = true }
                }
                if courseMeds.isEmpty {
                    Text("Nhóm này chưa có thuốc").font(.title2).foregroundStyle(Color.ink2).padding(.vertical, 12)
                }
                ForEach(courseMeds) { med in
                    MedCard(med: med, snap: snap, now: now, low: lowIDs.contains(med.id)) { restocking = med }
                }
                if group.isActive { BigButton(title: tr("+ Thêm thuốc")) { adding = true } }
                if group.isActive {
                    SecondaryButton(title: tr("Hết bệnh")) { ending = .cured }
                    LinkButton(title: tr("button.stop", "Ngưng thuốc")) { ending = .stopped }
                }
            }
            .padding(16)
        }
        .background(Color.bg)
        // Đợt đã đóng (tự đóng khi hết thuốc, hay bấm kết thúc): không còn thêm thuốc được, về danh sách.
        .onChange(of: group.isActive, initial: true) { _, active in if !active { dismiss() } }
        .navigationBarBackButtonHidden()
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button { dismiss() } label: {
                    HStack(spacing: 4) { Image(systemName: "chevron.left"); Text("Tủ thuốc") }.font(.title3.weight(.semibold))
                }
            }
        }
        // Hộp thoại (không phải confirmationDialog): iOS 26 hiện confirmationDialog dạng popover không có nút "Huỷ" nhìn thấy.
        .alert(confirmText(ending ?? .cured), isPresented: Binding(get: { ending != nil }, set: { if !$0 { ending = nil } }), presenting: ending) { reason in
            Button("Huỷ", role: .cancel) {}
            Button(reason == .stopped ? tr("button.stop", "Ngưng thuốc") : tr("Cất vào Lịch sử")) {
                if let course = group.currentCourse { end(course, reason) }
            }
        }
        .sheet(item: $restocking) { RestockView(med: $0) }
        .sheet(isPresented: $changingPerson) { PersonSheet(group: group) }
        .fullScreenCover(isPresented: $adding) {
            if let course = group.currentCourse { NewMedFlow(course: course) }
        }
        .sheet(isPresented: $changingStart) { startSheet }
        .alert("Sửa tên nhóm", isPresented: $renaming) {
            TextField("Tên nhóm", text: $newName)
            Button("Lưu") {
                let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty { DoseService(context: modelContext).rename(group, to: trimmed) }
            }
            Button("Huỷ", role: .cancel) {}
        }
        .alert("Nhóm đã có lần uống, không đổi ngày được.", isPresented: $startRefused) {
            Button("Đóng", role: .cancel) {}
        }
    }

    private var startSheet: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 20) {
                AdaptiveRow(alignment: .leading) {
                    Text("Bắt đầu từ").font(.title2.weight(.semibold)).accessibilityHidden(true)
                    Spacer(minLength: 0)
                    DatePicker("Bắt đầu từ", selection: $newStart, in: Calendar.current.startOfDay(for: .now)..., displayedComponents: .date)
                        .labelsHidden()
                        .dynamicTypeSize(...DynamicTypeSize.accessibility2) // xem NewGroupView
                }
                .fixedSize(horizontal: false, vertical: true)
                BigButton(title: tr("Lưu")) {
                    changingStart = false
                    if let course = group.currentCourse,
                       !DoseService(context: modelContext).setStart(course, to: newStart) { startRefused = true }
                }
                Spacer(minLength: 0)
            }
            .padding(16)
            .background(Color.bg)
            .navigationTitle("Đổi ngày bắt đầu")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Huỷ") { changingStart = false }.font(.title3.weight(.semibold))
                }
            }
        }
        .presentationDetents([.medium])
    }

    private func confirmText(_ reason: CourseEnd) -> String {
        reason == .cured ? tr("Đã khỏi bệnh, cất nhóm \(group.name) vào Lịch sử?") : tr("Ngưng uống nhóm \(group.name) và cất vào Lịch sử?")
    }

    /// Đóng đợt rồi mở Chấm điểm ở gốc (Chi tiết nhóm tự quay về khi nhóm không còn đang dùng); đợt chưa bắt đầu thì không chấm.
    private func end(_ course: Course, _ reason: CourseEnd) {
        guard course.isOpen else { return }
        DoseService(context: modelContext).endCourse(course, reason: reason)
        if !course.isOpen, !course.ratingDismissed { router.ratingCourse = course }
    }
}
