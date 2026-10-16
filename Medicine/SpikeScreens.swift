// ponytail: THROWAWAY spike — fake data, no persistence, no AlarmKit. Delete before real build.
import SwiftUI

// MARK: - Palette (from Claude Design v2)

extension Color {
    init(hex: UInt) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
    static let bg = Color(hex: 0xF7F1E8)
    static let ink = Color(hex: 0x241C16)
    static let ink2 = Color(hex: 0x5E5148)
    static let accent = Color(hex: 0xB4532A)
    static let okGreen = Color(hex: 0x2E7D4F)
    static let waitAmber = Color(hex: 0x8A5300)
    static let divider = Color(hex: 0xEDE4D8)
}

// MARK: - Fake data

struct FakeMed: Identifiable {
    let id = UUID()
    let name: String
    let perDose: String
    let slots: String
    let remaining: Int
    let until: String
    let tint: Color
    var lowStock = false
}

struct FakeRx: Identifiable {
    let id = UUID()
    let name: String
    let start: String
    let meds: [FakeMed]
}

let metformin = FakeMed(name: "Metformin 500mg", perDose: "1 viên", slots: "Sáng, Trưa, Tối", remaining: 41, until: "28 tháng 10", tint: Color(hex: 0xD9C7E8))
let canxi = FakeMed(name: "Canxi D3", perDose: "1 viên", slots: "Trưa", remaining: 2, until: "17 tháng 10", tint: Color(hex: 0xF3D9B1), lowStock: true)
let omeprazol = FakeMed(name: "Omeprazol 20mg", perDose: "1 viên", slots: "Sáng, Tối", remaining: 26, until: "29 tháng 10", tint: Color(hex: 0xC9E2D3))
let xoang = FakeMed(name: "Thuốc xoang", perDose: "2 viên", slots: "Sáng, Tối", remaining: 28, until: "23 tháng 10", tint: Color(hex: 0xC8D8EC))

let fakeRxs = [
    FakeRx(name: "Đơn bao tử", start: "1 tháng 10", meds: [omeprazol, metformin, canxi]),
    FakeRx(name: "Đơn xoang", start: "9 tháng 10", meds: [xoang]),
]

let truaMeds = [metformin, canxi]

// MARK: - Shared bits

struct PhotoPlaceholder: View {
    let label: String
    let tint: Color
    var radius: CGFloat = 18
    var body: some View {
        RoundedRectangle(cornerRadius: radius)
            .fill(tint.gradient)
            .overlay {
                VStack(spacing: 6) {
                    Image(systemName: "pills.fill").font(.system(size: 40))
                    Text(label).font(.system(size: 17, weight: .semibold))
                }
                .foregroundStyle(Color.ink.opacity(0.55))
            }
    }
}

struct StatusLabel: View {
    enum Kind { case taken(String), due, snoozed(String), notYet(String), waiting }
    let kind: Kind
    var size: CGFloat = 21
    var body: some View {
        let (icon, text, color): (String, String, Color) = switch kind {
        case .taken(let t): ("checkmark.circle", "Đã uống lúc \(t)", .okGreen)
        case .due: ("bell", "Đến giờ uống", .accent)
        case .snoozed(let t): ("clock", "Nhắc lại lúc \(t)", .waitAmber)
        case .notYet(let t): ("circle", t, .ink2)
        case .waiting: ("clock", "Chưa uống", .waitAmber)
        }
        Label(text, systemImage: icon)
            .font(.system(size: size, weight: .bold))
            .foregroundStyle(color)
    }
}

struct BigButton: View {
    let title: String
    var icon: String? = nil
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                if let icon { Image(systemName: icon) }
                Text(title)
            }
            .font(.system(size: 24, weight: .bold))
            .frame(maxWidth: .infinity, minHeight: 68)
            .background(Color.accent, in: Capsule())
            .foregroundStyle(.white)
        }
    }
}

struct LinkButton: View {
    let title: String
    let action: () -> Void
    var body: some View {
        Button(title, action: action)
            .font(.system(size: 21, weight: .semibold))
            .foregroundStyle(Color.accent)
            .frame(maxWidth: .infinity, minHeight: 56)
    }
}

struct Card<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 12) { content }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.white, in: RoundedRectangle(cornerRadius: 24))
    }
}

func hhmm(_ d: Date) -> String { d.formatted(.dateTime.hour().minute()) }

// MARK: - Root

struct SpikeRootView: View {
    var body: some View {
        TabView {
            Tab("Hôm nay", systemImage: "calendar") { TodayView() }
            Tab("Tủ thuốc", systemImage: "cross.case") { CabinetView() }
            Tab("Lịch sử", systemImage: "clock") { HistoryView() }
        }
        .tint(.accent)
    }
}

// MARK: - Hôm nay (2b)

enum TruaState { case due, snoozed, taken }

struct TodayView: View {
    @State private var trua: TruaState = .due
    @State private var takenAt: Date?
    @State private var showAlarm = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("Thứ Sáu, 16 tháng 10").font(.system(size: 20)).foregroundStyle(Color.ink2)

                    if trua == .taken {
                        Card {
                            PhotoPlaceholder(label: "Ảnh vỉ Omeprazol", tint: omeprazol.tint).frame(height: 200)
                            Text("Tiếp theo · 2 loại thuốc").font(.system(size: 19)).foregroundStyle(Color.ink2)
                            Text("Tối · 18:30").font(.system(size: 30, weight: .bold))
                            StatusLabel(kind: .notYet("Chưa đến giờ"))
                        }
                    } else {
                        Card {
                            HStack(spacing: 8) {
                                ForEach(truaMeds) { m in
                                    PhotoPlaceholder(label: m.name, tint: m.tint)
                                }
                            }
                            .frame(height: 200)
                            .onTapGesture { showAlarm = true }
                            Text("Tiếp theo · \(truaMeds.count) loại thuốc").font(.system(size: 19)).foregroundStyle(Color.ink2)
                            Text("Trưa · 12:00").font(.system(size: 30, weight: .bold))
                            StatusLabel(kind: trua == .due ? .due : .snoozed("12:10"))
                            BigButton(title: "Uống ngay") { showAlarm = true }
                        }
                    }

                    if canxi.lowStock {
                        Card {
                            Label("Canxi D3 chỉ còn đủ 1 ngày", systemImage: "exclamationmark.triangle.fill")
                                .font(.system(size: 21, weight: .bold)).foregroundStyle(Color.waitAmber)
                            Text("Hết vào 17 tháng 10. Mua thêm rồi chụp để cộng vào.")
                                .font(.system(size: 19)).foregroundStyle(Color.ink2)
                        }
                    }

                    VStack(spacing: 0) {
                        row("Sáng", .taken("8:05"))
                        Divider().overlay(Color.divider).padding(.leading, 16)
                        row("Trưa", trua == .taken ? .taken(hhmm(takenAt ?? .now)) : .waiting)
                        Divider().overlay(Color.divider).padding(.leading, 16)
                        row("Tối", .notYet("18:30"))
                    }
                    .background(.white, in: RoundedRectangle(cornerRadius: 20))
                }
                .padding(16)
            }
            .background(Color.bg)
            .navigationTitle("Hôm nay")
            .fullScreenCover(isPresented: $showAlarm) {
                AlarmFlow(trua: $trua, takenAt: $takenAt)
            }
        }
    }

    private func row(_ name: String, _ kind: StatusLabel.Kind) -> some View {
        HStack {
            Text(name).font(.system(size: 22, weight: .semibold))
            Spacer()
            StatusLabel(kind: kind, size: 19)
        }
        .padding(16)
    }
}

// MARK: - Báo thức + Đã uống (2b)

struct AlarmFlow: View {
    @Binding var trua: TruaState
    @Binding var takenAt: Date?
    @Environment(\.dismiss) private var dismiss
    @State private var done = false
    @State private var checked: Set<UUID> = Set(truaMeds.map(\.id))

    var body: some View {
        ZStack {
            Color.bg.ignoresSafeArea()
            if done { doneScreen } else { alarmScreen }
        }
        .foregroundStyle(Color.ink)
    }

    private var takenMeds: [FakeMed] { truaMeds.filter { checked.contains($0.id) } }

    private var alarmScreen: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Label("Đến giờ uống thuốc", systemImage: "bell")
                        .font(.system(size: 20, weight: .bold)).foregroundStyle(Color.accent)
                    Text("Cữ trưa · 12:00").font(.system(size: 34, weight: .bold))
                    Text("Uống \(truaMeds.count) loại dưới đây").font(.system(size: 21)).foregroundStyle(Color.ink2)
                    ForEach(truaMeds) { m in
                        let on = checked.contains(m.id)
                        Button {
                            if on { checked.remove(m.id) } else { checked.insert(m.id) }
                        } label: {
                            Card {
                                PhotoPlaceholder(label: "Ảnh vỉ \(m.name)", tint: m.tint, radius: 16)
                                    .frame(height: 170)
                                    .opacity(on ? 1 : 0.4)
                                HStack {
                                    Image(systemName: on ? "checkmark.circle.fill" : "circle")
                                        .font(.system(size: 28)).foregroundStyle(on ? Color.okGreen : Color.ink2)
                                    Text(m.name).font(.system(size: 23, weight: .bold))
                                    Spacer()
                                    Text(m.perDose).font(.system(size: 23, weight: .bold))
                                }
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(16)
            }
            VStack(spacing: 6) {
                BigButton(title: takenMeds.count == truaMeds.count ? "Đã uống cả \(truaMeds.count) loại" : "Đã uống \(takenMeds.count) loại đã chọn",
                          icon: "checkmark") {
                    takenAt = .now
                    trua = .taken
                    done = true
                }
                .disabled(takenMeds.isEmpty)
                LinkButton(title: "Nhắc lại sau 10 phút") {
                    trua = .snoozed
                    dismiss()
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 12)
        }
    }

    private var doneScreen: some View {
        VStack(spacing: 18) {
            Spacer()
            Image(systemName: "checkmark")
                .font(.system(size: 64, weight: .bold))
                .foregroundStyle(Color.okGreen)
                .frame(width: 132, height: 132)
                .background(Color(hex: 0xE3F1E7), in: Circle())
            Text("Đã uống lúc \(hhmm(takenAt ?? .now))").font(.system(size: 34, weight: .bold))
            Text("Cữ trưa: " + takenMeds.map { "\($0.name) \($0.perDose)" }.joined(separator: ", "))
                .font(.system(size: 22)).foregroundStyle(Color.ink2).multilineTextAlignment(.center)
            Card {
                Text("Cữ tiếp theo").font(.system(size: 18)).foregroundStyle(Color.ink2)
                Text("Tối · 18:30").font(.system(size: 24, weight: .bold))
            }
            Spacer()
            BigButton(title: "Xong") { dismiss() }
            LinkButton(title: "Bấm nhầm, chưa uống") {
                takenAt = nil
                trua = .due
                done = false
            }
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 12)
    }
}

// MARK: - Tủ thuốc (guess: đơn → thuốc trong đơn)

struct CabinetView: View {
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    ForEach(fakeRxs) { rx in
                        NavigationLink { RxDetailView(rx: rx) } label: {
                            Card {
                                HStack {
                                    Text(rx.name).font(.system(size: 26, weight: .bold))
                                    Spacer()
                                    Image(systemName: "chevron.right").foregroundStyle(Color.ink2)
                                }
                                Text("Bắt đầu \(rx.start) · \(rx.meds.count) loại thuốc")
                                    .font(.system(size: 19)).foregroundStyle(Color.ink2)
                                HStack(spacing: 8) {
                                    ForEach(rx.meds) { m in
                                        PhotoPlaceholder(label: "", tint: m.tint, radius: 12).frame(width: 64, height: 64)
                                    }
                                }
                            }
                        }
                        .buttonStyle(.plain)
                    }
                    BigButton(title: "Thêm đơn thuốc", icon: "plus") {}
                }
                .padding(16)
            }
            .background(Color.bg)
            .navigationTitle("Tủ thuốc")
        }
    }
}

struct RxDetailView: View {
    let rx: FakeRx
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Bắt đầu \(rx.start)").font(.system(size: 20)).foregroundStyle(Color.ink2)
                ForEach(rx.meds) { m in
                    Card {
                        PhotoPlaceholder(label: "Ảnh vỉ \(m.name)", tint: m.tint).frame(height: 160)
                        Text(m.name).font(.system(size: 24, weight: .bold))
                        Text("\(m.perDose) mỗi cữ · \(m.slots)").font(.system(size: 20))
                        Text("Còn \(m.remaining) viên · đủ đến \(m.until)")
                            .font(.system(size: 20, weight: .semibold))
                            .foregroundStyle(m.lowStock ? Color.waitAmber : Color.ink2)
                    }
                }
                BigButton(title: "Thêm thuốc vào đơn", icon: "camera") {}
            }
            .padding(16)
        }
        .background(Color.bg)
        .navigationTitle(rx.name)
    }
}

// MARK: - Lịch sử (guess: lịch uống của từng đơn, quá khứ + sắp tới)

struct HistoryView: View {
    @State private var rxIndex = 0
    private let days: [(String, [(String, StatusLabel.Kind)])] = [
        ("Thứ Tư, 14 tháng 10", [("Sáng", .taken("8:10")), ("Tối", .taken("18:42"))]),
        ("Thứ Năm, 15 tháng 10", [("Sáng", .taken("12:20")), ("Tối", .notYet("Bỏ lỡ"))]),
        ("Hôm nay, 16 tháng 10", [("Sáng", .taken("8:05")), ("Tối", .notYet("18:30"))]),
        ("Thứ Bảy, 17 tháng 10", [("Sáng", .notYet("8:00")), ("Tối", .notYet("18:30"))]),
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Picker("Đơn", selection: $rxIndex) {
                        ForEach(fakeRxs.indices, id: \.self) { Text(fakeRxs[$0].name).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    ForEach(days, id: \.0) { day, rows in
                        Text(day).font(.system(size: 22, weight: .bold)).padding(.top, 4)
                        VStack(spacing: 0) {
                            ForEach(rows, id: \.0) { name, kind in
                                HStack {
                                    Text(name).font(.system(size: 22, weight: .semibold))
                                    Spacer()
                                    StatusLabel(kind: kind, size: 19)
                                }
                                .padding(16)
                            }
                        }
                        .background(.white, in: RoundedRectangle(cornerRadius: 20))
                    }
                }
                .padding(16)
            }
            .background(Color.bg)
            .navigationTitle("Lịch sử")
        }
    }
}

#Preview { SpikeRootView() }
