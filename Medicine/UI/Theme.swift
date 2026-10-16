import MedicineCore
import SwiftUI

extension Color {
    init(hex: UInt) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
    static let bg = Color(hex: 0xF7F1E8)
    static let ink = Color(hex: 0x241C16)
    static let ink2 = Color(hex: 0x5E5148)
    static let accent = Color(hex: 0xB4532A)
    static let accentPressed = Color(hex: 0x96431F)
    static let okGreen = Color(hex: 0x2E7D4F)
    static let okGreenBg = Color(hex: 0xE3F1E7)
    static let danger = Color(hex: 0x9E2119)
    static let dangerBg = Color(hex: 0xF9E0DD)
    /// Nền ô nhập giờ và nút chọn trong Cài đặt.
    static let field = Color(hex: 0xF1E9DE)
    static let waitAmber = Color(hex: 0x8A5300)
    /// Hộp sắp hết thuốc trong Tủ thuốc.
    static let lowBg = Color(hex: 0xFBEBCF)
    static let lowInk = Color(hex: 0x7A4A00)
    static let divider = Color(hex: 0xEDE4D8)
}

private struct PressedAccentStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(configuration.isPressed ? Color.accentPressed : Color.accent, in: Capsule())
            .opacity(isEnabled ? 1 : 0.4)
    }
}

struct BigButton: View {
    let title: String
    var icon: String?
    let action: () -> Void

    init(title: String, icon: String? = nil, action: @escaping () -> Void) {
        self.title = title
        self.icon = icon
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                if let icon { Image(systemName: icon) }
                Text(title)
            }
            .font(.title2.weight(.bold))
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, minHeight: 68)
        }
        .buttonStyle(PressedAccentStyle())
    }
}

struct LinkButton: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.title2.weight(.semibold))
                .foregroundStyle(Color.accent)
                .frame(maxWidth: .infinity, minHeight: 56)
                .contentShape(Rectangle())
        }
    }
}

/// Hàng nút capsule cao ≥ 56pt, chọn một trong vài giá trị; nút đang chọn tô màu nhấn.
struct CapsuleChoice<T: Equatable>: View {
    let options: [(String, T)]
    @Binding var selection: T

    var body: some View {
        HStack(spacing: 8) {
            ForEach(options, id: \.0) { title, tag in
                let selected = selection == tag
                Button { selection = tag } label: {
                    Text(title).font(.title3.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7).padding(.horizontal, 8)
                        .foregroundStyle(selected ? Color.white : Color.accent)
                        .frame(maxWidth: .infinity, minHeight: 56)
                        .background(selected ? Color.accent : Color.field, in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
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

/// Ảnh thuốc; chưa có ảnh thì hiện ô màu cố định theo nhãn kèm biểu tượng và nhãn.
struct MedPhoto: View {
    let data: Data?
    let label: String
    var radius: CGFloat = 18
    /// Ô nhỏ (hàng ảnh trên thẻ nhóm): chỉ biểu tượng, nhãn đọc bằng VoiceOver.
    var compact = false

    private static let tints = [0xD9C7E8, 0xF3D9B1, 0xC9E2D3, 0xC8D8EC].map { Color(hex: UInt($0)) }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius)
        if let data, let image = UIImage(data: data) {
            Color.clear.overlay { Image(uiImage: image).resizable().scaledToFill() }
                .clipShape(shape)
                .accessibilityLabel(label)
        } else {
            let tint = Self.tints[label.unicodeScalars.reduce(0) { $0 + Int($1.value) } % Self.tints.count]
            shape.fill(tint.gradient)
                .overlay {
                    if compact {
                        Image(systemName: "pills.fill").font(.title3).foregroundStyle(Color.ink.opacity(0.55)).accessibilityLabel(label)
                    } else {
                        VStack(spacing: 6) {
                            Image(systemName: "pills.fill").font(.largeTitle)
                            Text(label).font(.title3.weight(.semibold)).multilineTextAlignment(.center)
                        }
                        .foregroundStyle(Color.ink.opacity(0.55))
                        .padding(8)
                    }
                }
        }
    }
}

struct StatusLabel: View {
    let status: DoseStatus
    let slot: Slot
    /// Nhãn ngắn cho dòng trong bảng; mặc định là nhãn đầy đủ của thẻ nổi bật.
    var short = false
    /// Cữ vẫn `.due` nhưng đang nhắc lại (lần nhắc ≥ 2, kể cả khi chuỗi nhắc đã hết): nhãn ngắn đọc "Chưa uống".
    var retrying = false
    /// Lịch sử: cữ đã uống đủ mà có thuốc uống trễ thì đọc "Uống trễ 12:20".
    var late = false

    var body: some View {
        let (icon, text, color): (String, String, Color) = switch status {
        case .taken(let at) where late: ("clock", "Uống trễ \(hmm(at))", .waitAmber)
        case .taken(let at): ("checkmark.circle", short ? "Đã uống \(hmm(at))" : "Đã uống lúc \(hmm(at))", .okGreen)
        case .due where short && retrying: ("clock", "Chưa uống", .waitAmber)
        case .due: short ? ("bell", "Đến giờ", .accent) : ("bell", "Đến giờ uống", .accent)
        case .snoozed(let until): ("clock", short ? "Chưa uống" : "Nhắc lại lúc \(hmm(until))", .waitAmber)
        case .partial(let taken, let of):
            short ? ("clock", "Uống \(taken) trên \(of)", .waitAmber)
                  : ("circle.lefthalf.filled", "Đã uống \(taken) trên \(of) loại", .waitAmber)
        case .skipped: ("xmark.circle", "Bỏ qua", .danger)
        case .missed: ("xmark.circle", "Bỏ lỡ", .danger)
        case .notYet: ("circle", short ? AppSettings.load().times[slot].text : "Chưa đến giờ", .ink2)
        }
        Label(text, systemImage: icon)
            .font(.title3.weight(.bold))
            .foregroundStyle(color)
    }
}

/// "8:05", không đệm số 0 ở giờ.
func hmm(_ date: Date) -> String {
    let c = Calendar.current.dateComponents([.hour, .minute], from: date)
    return TimeOfDay(hour: c.hour!, minute: c.minute!).text
}

/// "16 tháng 10"
func dayText(_ day: DayStamp) -> String { "\(day.day) tháng \(day.month)" }

/// "Thứ Ba, 13 tháng 10"
func weekdayDayText(_ day: DayStamp, calendar: Calendar) -> String {
    let weekdays = ["Chủ Nhật", "Thứ Hai", "Thứ Ba", "Thứ Tư", "Thứ Năm", "Thứ Sáu", "Thứ Bảy"]
    let weekday = calendar.component(.weekday, from: day.date(at: TimeOfDay(hour: 12, minute: 0), calendar: calendar))
    return weekdays[weekday - 1] + ", " + dayText(day)
}

/// "17/10/2026"
func dmy(_ date: Date) -> String {
    let c = Calendar.current.dateComponents([.day, .month, .year], from: date)
    return "\(c.day!)/\(c.month!)/\(c.year!)"
}
