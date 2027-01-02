import MedicineCore
import SwiftData
import SwiftUI

/// Tủ thuốc: mỗi nhóm đang dùng một thẻ; chạm thẻ mở chi tiết nhóm.
struct CabinetView: View {
    @Environment(\.modelContext) private var modelContext
    // Các @Query / @AppStorage này làm view dựng lại khi nhóm, thuốc, đợt, ghi nhận hoặc Cài đặt đổi.
    @Query private var groups: [Prescription]
    @Query private var meds: [Medication]
    @Query private var courses: [Course]
    @Query private var records: [IntakeRecord]
    @AppStorage("appSettings") private var settingsBlob: Data?
    @State private var path: [GroupRoute] = []
    @State private var creating = false
    @State private var shopping = false
    @State private var printFailed = false
    @State private var choosingPrint = false

    var body: some View {
        _ = (meds.count, courses.count, records.count, settingsBlob)
        let now = Date.now
        let service = DoseService(context: modelContext)
        let snap = service.snapshot()
        let lowIDs = Set(service.lowStockMeds(snap, now: now).map(\.id))
        let active = groups.filter { !$0.isGone && $0.isActive }.sorted { $0.currentCourse!.startDate > $1.currentCourse!.startDate }
        return NavigationStack(path: $path) {
            ScrollView {
                VStack(spacing: 16) {
                    Text("\(active.count) nhóm thuốc").font(.title3).foregroundStyle(Color.ink2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    SameNameWarnings()
                    if active.isEmpty {
                        VStack(spacing: 20) {
                            Text("Chưa có nhóm thuốc nào").font(.title2).foregroundStyle(Color.ink2)
                            BigButton(title: tr("Tạo nhóm mới")) { creating = true }
                        }
                        .padding(.top, 40)
                    }
                    ForEach(active) { group in
                        NavigationLink(value: GroupRoute(group: group)) {
                            groupCard(group, snap: snap, now: now, lowIDs: lowIDs)
                        }
                        .buttonStyle(.plain)
                    }
                    if !meds.isEmpty { SecondaryButton(title: tr("Danh sách mua thuốc"), icon: "cart") { shopping = true } }
                    if !active.isEmpty {
                        SecondaryButton(title: tr("In lịch uống thuốc"), icon: "printer") {
                            if people(active).count > 1 { choosingPrint = true } else { printSchedule(people(active).first ?? "") }
                        }
                        // Gắn vào nút, không gắn vào cả màn: iOS 26 hiện ô hỏi ngay chỗ gắn.
                        .confirmationDialog("In lịch của ai?", isPresented: $choosingPrint, titleVisibility: .visible) {
                            ForEach(people(active), id: \.self) { who in Button(People.label(who)) { printSchedule(who) } }
                        }
                    }
                }
                .padding(16)
            }
            .background(Color.bg)
            #if DEBUG
            // `-stressSync` (DebugStress): luôn mở lại chi tiết nhóm đầu tiên để thử xoá lúc màn chi tiết đang mở.
            .task {
                guard ProcessInfo.processInfo.arguments.contains("-stressSync") else { return }
                while !Task.isCancelled {
                    try? await Task.sleep(for: .milliseconds(100))
                    if path.isEmpty, let g = groups.first(where: { !$0.isGone && $0.isActive }) { path = [GroupRoute(group: g)] }
                }
            }
            #endif
            .navigationTitle("Tủ thuốc")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("+ Tạo nhóm mới") { creating = true }.font(.title3.weight(.semibold))
                }
            }
            .navigationDestination(for: GroupRoute.self) { GroupDetailView(group: $0.group, startAdding: $0.startAdding) }
            .alert("Chưa tạo được tờ lịch", isPresented: $printFailed) { Button("Đóng", role: .cancel) {} } message: { Text("Hãy thử lại.") }
            .sheet(isPresented: $shopping) { ShoppingListView() }
            .sheet(isPresented: $creating) {
                NewGroupView { path.append(GroupRoute(group: $0, startAdding: true)) }
            }
        }
    }

    private func people(_ groups: [Prescription]) -> [String] { People.sorted(groups.map(\.person)) }

    /// Mỗi người một tờ: dán chung dễ uống nhầm. Đọc lỗi thì báo, không in tờ thiếu thuốc.
    private func printSchedule(_ who: String) {
        do {
            let service = DoseService(context: modelContext), snap = try service.loadSnapshot().of(who)
            let names = Dictionary(meds.filter { !$0.isGone }.map { ($0.id, $0.shownName) }, uniquingKeysWith: { a, _ in a })
            let sheet = WallSchedule(snap, names: names, relief: service.care(ReliefMed.self).map(\.value).filter { $0.belongs(to: who) },
                                     courseOnly: service.refillFreeMedIDs(), now: .now)
            printFailed = !ReportFile.share(try ReportFile.write(ReportPDF.data(sheet, of: who, now: .now), name: tr("lich-uong-thuoc") + ".pdf"))
        } catch {
            DoseService.log("schedule print failed", error)
            printFailed = true
        }
    }

    /// ForEach dựng dòng sau khi `body` đã chạy: nhóm có thể vừa bị xoá (đồng bộ về) nên đọc lại, không dùng `!`.
    @ViewBuilder
    private func groupCard(_ group: Prescription, snap: Snapshot, now: Date, lowIDs: Set<UUID>) -> some View {
        if !group.isGone, let course = group.currentCourse { groupCard(group, course, snap: snap, now: now, lowIDs: lowIDs) }
    }

    private func groupCard(_ group: Prescription, _ course: Course, snap: Snapshot, now: Date, lowIDs: Set<UUID>) -> some View {
        let covered = course.liveMeds.compactMap { snap.lastCoveredDay($0.plan(calendar: snap.calendar, times: snap.times), now: now) }.max()
        return Card {
            Text(group.name).font(.title.weight(.bold))
            if let person = group.person { Text(People.title(tr("Thuốc"), of: person)).font(.title3.weight(.bold)).foregroundStyle(Color.accent) }
            Text("\(course.liveMeds.count) loại thuốc · bắt đầu \(dayText(DayStamp(course.startDate, calendar: snap.calendar)))")
                .font(.title3).foregroundStyle(Color.ink2)
            HStack(spacing: 8) {
                ForEach(course.liveMeds.prefix(4)) { MedPhoto(data: $0.photo, label: $0.shownName, compact: true).frame(width: 56, height: 56) }
                if course.liveMeds.count > 4 { Text("+\(course.liveMeds.count - 4)").font(.title3.weight(.bold)).foregroundStyle(Color.ink2) }
            }
            if let covered {
                Text("Đủ đến ngày \(dayText(covered))").font(.title3.weight(.semibold))
            }
            OverlapWarning(group: group)
            if course.liveMeds.contains(where: { lowIDs.contains($0.id) }) {
                Label("Có thuốc sắp hết", systemImage: "exclamationmark.triangle.fill")
                    .font(.title3.weight(.bold)).foregroundStyle(Color.lowInk)
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.lowBg, in: RoundedRectangle(cornerRadius: 18))
            }
        }
    }
}
