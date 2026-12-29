import MedicineCore
import SwiftData
import SwiftUI

extension View {
    /// Viền của nút phụ, ô chọn và thẻ chưa chọn.
    func outlined(_ shape: some InsettableShape, color: Color = .outline, width: CGFloat = 1.5) -> some View {
        overlay(shape.strokeBorder(color, lineWidth: width))
    }

    /// Ô chọn một trong nhiều. Đang chọn: nền trắng, viền nhấn dày, dấu tích ở góc (không chiếm chỗ của chữ);
    /// không tô đặc để khỏi lẫn với nút chính (AC-134).
    func chip(on: Bool, ink: Color, in shape: some InsettableShape = Capsule()) -> some View {
        foregroundStyle(on ? Color.accent : ink)
            .background(on ? Color.white : Color.field, in: shape)
            .outlined(shape, color: on ? .accent : .outline, width: on ? 3 : 1.5)
            .overlay(alignment: .topTrailing) {
                if on {
                    Image(systemName: "checkmark.circle.fill").font(.system(size: 22, weight: .bold))
                        .foregroundStyle(.white, Color.accent).offset(x: 2, y: -6).accessibilityHidden(true)
                }
            }
    }
}

private struct PressedAccentStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(configuration.isPressed ? Color.accentPressed : Color.accent, in: RoundedRectangle(cornerRadius: 34))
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
            .multilineTextAlignment(.center)
            // Chữ cỡ lớn xuống dòng vẫn nằm trong viên nút.
            .padding(.horizontal, 24).padding(.vertical, 8)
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

/// Nút phụ: nền `field` bo góc 34 có viền, cao 68.
struct SecondaryButton: View {
    let title: String
    var color = Color.ink
    var icon: String?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                if let icon { Image(systemName: icon) }
                Text(title)
            }
                .font(.title2.weight(.semibold))
                .foregroundStyle(color)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24).padding(.vertical, 8)
                .frame(maxWidth: .infinity, minHeight: 68)
                .background(Color.field, in: RoundedRectangle(cornerRadius: 34))
                .outlined(RoundedRectangle(cornerRadius: 34))
                .contentShape(RoundedRectangle(cornerRadius: 34))
        }
        .buttonStyle(.plain)
    }
}

/// Hàng ngang; chữ cỡ trợ năng thì xếp dọc để nút không bị cắt chữ.
struct AdaptiveRow<Content: View>: View {
    var alignment = HorizontalAlignment.center
    var spacing: CGFloat = 8
    @ViewBuilder let content: () -> Content
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: alignment, spacing: 12))
            : AnyLayout(HStackLayout(spacing: spacing))
        layout { content() }
    }
}

/// Hàng nút capsule cao ≥ 56pt, chọn một trong vài giá trị; nút đang chọn có viền nhấn dày và dấu tích.
struct CapsuleChoice<T: Equatable>: View {
    let options: [(String, T)]
    @Binding var selection: T

    var body: some View {
        AdaptiveRow {
            ForEach(options, id: \.0) { title, tag in
                let selected = selection == tag
                Button { selection = tag } label: {
                    Text(title).font(.title3.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7).padding(.horizontal, 8)
                        .frame(maxWidth: .infinity, minHeight: 56)
                        .chip(on: selected, ink: .accent)
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
    }
}

/// Màn giữ một model qua lần xoá (máy khác xoá, đồng bộ về): model đã xoá thì không chạy `content`
/// (đọc thuộc tính của nó sẽ văng app) mà hiện nền trống và tự đóng màn.
struct GoneGuard<Content: View>: View {
    let model: any PersistentModel
    @ViewBuilder let content: () -> Content
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        if model.isGone { Color.bg.onAppear { dismiss() } } else { content() }
    }
}

struct Card<Content: View>: View {
    var tint: Color = .white
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) { content }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(tint, in: RoundedRectangle(cornerRadius: 24))
    }
}

/// Ảnh thuốc; chưa có ảnh thì hiện ô màu cố định theo nhãn kèm biểu tượng và nhãn.
struct MedPhoto: View {
    let data: Data?
    let label: String
    var radius: CGFloat = 18
    /// Ô nhỏ (hàng ảnh trên thẻ nhóm, ô cạnh tên thuốc): chỉ biểu tượng, nhãn đọc bằng VoiceOver.
    var compact = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius)
        if let data, let image = UIImage(data: data) {
            Color.clear.overlay { Image(uiImage: image).resizable().scaledToFill() }
                .clipShape(shape)
                .accessibilityLabel(label)
        } else {
            let tint = Color.photoTints[label.unicodeScalars.reduce(0) { $0 + Int($1.value) } % Color.photoTints.count]
            shape.fill(tint.gradient)
                .overlay {
                    if compact {
                        Image(systemName: "pills.fill").font(.title3).foregroundStyle(Color.ink.opacity(0.55)).accessibilityLabel(label)
                    } else {
                        VStack(spacing: 6) {
                            Image(systemName: "pills.fill").font(.largeTitle).foregroundStyle(Color.ink.opacity(0.55))
                            // Ô ảnh cao cố định: chữ cỡ lớn thì thu lại thay vì bị cắt (AC-138).
                            // Chữ `ink` đậm: ở Hôm nay đây là chỗ duy nhất ghi tên thuốc (AC-133).
                            Text(label).font(.title3.weight(.semibold)).multilineTextAlignment(.center).minimumScaleFactor(0.4)
                                .foregroundStyle(Color.ink)
                        }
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
