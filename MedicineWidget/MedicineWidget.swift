import MedicineCore
import SwiftUI
import WidgetKit

/// Chỉ xem: không nút, không liên kết, chạm đâu cũng chỉ mở app (AC-102).
@main
struct MedicineWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "MedicineWidget", provider: Provider()) { entry in
            WidgetView(content: entry.content)
                // Lớn hơn nữa thì cảnh báo trùng đẩy trạng thái ra khỏi khung cố định.
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                .containerBackground(Color.bg, for: .widget)
        }
        .configurationDisplayName("Nhắc uống thuốc")
        .description("Xem cữ thuốc hôm nay.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular])
    }
}

struct Entry: TimelineEntry {
    var date: Date
    var content: WidgetContent
}

struct Provider: TimelineProvider {
    /// Hệ thống tự che (`.redacted`) ảnh giữ chỗ.
    func placeholder(in context: Context) -> Entry { Entry(date: .now, content: .openApp) }

    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
        completion(entries()[0])
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        // Các mốc đã đủ cho nhiều ngày; đọc lại vài giờ một lần chỉ để tự hồi phục (tệp chưa đọc được, đổi múi giờ).
        completion(Timeline(entries: entries(), policy: .after(.now.addingTimeInterval(3 * 3600))))
    }

    private func entries() -> [Entry] {
        let now = Date.now
        guard let data = WidgetData.fileURL.flatMap(WidgetData.read) else { return [Entry(date: now, content: .openApp)] }
        return data.timeline(from: now, calendar: .current).map { Entry(date: $0.date, content: $0.content) }
    }
}

struct WidgetView: View {
    let content: WidgetContent
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var mode

    var body: some View {
        if family == .systemMedium, !content.rows.isEmpty { table } else { summary }
    }

    /// Cỡ nhỏ và màn hình khoá: cữ đang nêu bật.
    private var summary: some View {
        let tight = family == .accessoryRectangular || content.duplicate
        return VStack(alignment: .leading, spacing: tight ? 0 : 8) {
            switch content.headline {
            case .dose(let row):
                Text(row.title).font(.headline).foregroundStyle(tint(.ink)).lineLimit(1)
                status(row).font(tight ? .headline : .title2.weight(.bold)).lineLimit(2).layoutPriority(1)
            case .note(let note):
                Text(note.rawValue).font(.headline).foregroundStyle(tint(.ink))
            }
            if content.duplicate { warning.lineLimit(family == .accessoryRectangular ? 1 : 2).layoutPriority(2) }
        }
        .minimumScaleFactor(0.7)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel((content.duplicate ? WidgetContent.duplicateText + ". " : "") + spokenHeadline)
    }

    /// Cỡ vừa: mỗi cữ có thuốc trong ngày một hàng.
    private var table: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(content.rows, id: \.slot) { row in
                let featured = content.headline == .dose(row)
                HStack {
                    Text(row.title).foregroundStyle(tint(.ink))
                    Spacer(minLength: 8)
                    status(row).layoutPriority(1)
                }
                .font(.body.weight(featured ? .bold : .medium))
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(featured ? Color.field : .clear, in: RoundedRectangle(cornerRadius: 10))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(row.spoken)
            }
            if content.duplicate { warning.lineLimit(1).padding(.horizontal, 8).accessibilitySortPriority(1) }
        }
        .minimumScaleFactor(0.7)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
    }

    private func status(_ row: WidgetContent.Row) -> some View {
        let (icon, color): (String, Color) = switch row.status {
        case .notYet: ("circle", .ink2)
        case .due, .missed: ("bell", .accent)
        case .snoozed: ("clock", .waitAmber)
        case .taken: ("checkmark.circle", .okGreen)
        case .skipped: ("xmark.circle", .danger)
        case .partial: ("circle.lefthalf.filled", .waitAmber)
        }
        return Text("\(Image(systemName: icon)) \(row.text)").foregroundStyle(tint(color))
    }

    private var warning: some View {
        Text("\(Image(systemName: "exclamationmark.triangle.fill")) \(WidgetContent.duplicateText)")
            .font(.caption.weight(.bold)).foregroundStyle(tint(.danger))
    }

    private var spokenHeadline: String {
        switch content.headline {
        case .dose(let row): row.spoken
        case .note(let note): note.rawValue
        }
    }

    /// Màn hình khoá và màn hình chính nhuộm màu tự tô theo độ sáng: màu đậm của app sẽ mờ gần như mất.
    private func tint(_ color: Color) -> Color { mode == .fullColor ? color : .primary }
}
