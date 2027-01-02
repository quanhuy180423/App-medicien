import MedicineCore
import UIKit

/// Vẽ `DoctorReport` thành PDF A4 dọc bằng chữ thật. Dàn trang trước, vẽ sau để biết tổng số trang.
enum ReportPDF {
    static func data(_ report: DoctorReport, of who: String) -> Data {
        var layout = Layout()
        layout.paragraph(who.isEmpty ? tr("Báo cáo uống thuốc") : People.title(tr("Báo cáo uống thuốc"), of: who), size: 20, bold: true, gap: 8)
        layout.paragraph(report.period, size: 12, gap: 2)
        layout.paragraph(report.created, size: 12, gap: 10)
        layout.paragraph(report.adherence, size: 14, bold: true, gap: 16)

        let slots = Slot.allCases.map(\.title)
        layout.paragraph(tr("Thuốc đang uống"), size: 14, bold: true, gap: 6, keep: 60)
        if report.meds.isEmpty {
            layout.paragraph(tr("Chưa có thuốc"), size: 12, gap: 16)
        } else {
            layout.table(header: [tr("Thuốc")] + slots, widths: [335, 60, 60, 60], rows: report.meds)
        }
        layout.paragraph(tr("Nhật ký uống thuốc"), size: 14, bold: true, gap: 6, keep: 60)
        layout.table(header: [tr("Ngày")] + slots, widths: [95, 140, 140, 140], rows: report.diary)
        if !report.health.isEmpty {
            layout.paragraph(tr("Sổ sức khoẻ"), size: 14, bold: true, gap: 6, keep: 60)
            if let pressure = report.pressure { layout.paragraph(pressure, size: 12, gap: 6, keep: 60) }
            layout.table(header: [tr("Ngày giờ"), tr("Loại"), tr("Kết quả")], widths: [125, 110, 280], rows: report.health)
        }

        return render(layout, title: tr("Báo cáo uống thuốc"), footer: tr("Chỉ ghi lại việc uống thuốc, không phải lời khuyên y tế."))
    }

    /// Tờ lịch chữ to để dán tường. Chỉ ghi tên khi là thuốc của người khác chủ máy, để hai tờ không bị lẫn.
    static func data(_ schedule: WallSchedule, of who: String, now: Date) -> Data {
        var layout = Layout()
        layout.paragraph(who.isEmpty ? tr("Lịch uống thuốc") : People.title(tr("Lịch uống thuốc"), of: who), size: 34, bold: true, gap: 4)
        layout.paragraph(tr("In ngày \(dmy(now)). Đổi thuốc hay đổi giờ thì in tờ mới, bỏ tờ này."), size: 16, gap: 20)
        for section in schedule.sections {
            layout.paragraph(section.title, size: 28, bold: true, gap: 6, keep: 40)
            for line in section.lines { layout.paragraph("• " + line, size: 22, gap: 8) }
            layout.y += 16
        }
        return render(layout, title: tr("Lịch uống thuốc"), footer: tr("Làm theo toa của bác sĩ khi tờ này khác với toa."))
    }

    private static func render(_ layout: Layout, title: String, footer: String) -> Data {
        let format = UIGraphicsPDFRendererFormat()
        format.documentInfo = [kCGPDFContextTitle as String: title]
        return UIGraphicsPDFRenderer(bounds: Layout.page, format: format).pdfData { context in
            for (i, page) in layout.pages.enumerated() {
                context.beginPage()
                page.forEach { $0() }
                let y = Layout.page.height - Layout.margin - 14
                Layout.text(footer, size: 11)
                    .draw(at: CGPoint(x: Layout.margin, y: y))
                let number = Layout.text(tr("Trang \(i + 1)/\(layout.pages.count)"), size: 11)
                number.draw(at: CGPoint(x: Layout.page.width - Layout.margin - number.size().width, y: y))
            }
        }
    }

    private struct Layout {
        static let page = CGRect(x: 0, y: 0, width: 595, height: 842)
        static let margin: CGFloat = 40
        /// Chừa chỗ cho chân trang.
        static let bottom = page.height - margin - 24
        static let width = page.width - margin * 2

        var pages: [[() -> Void]] = [[]]
        var y = margin

        static func text(_ string: String, size: CGFloat, bold: Bool = false) -> NSAttributedString {
            NSAttributedString(string: string, attributes: [
                .font: UIFont.systemFont(ofSize: size, weight: bold ? .bold : .regular),
                .foregroundColor: UIColor.black,
            ])
        }

        private static func height(_ text: NSAttributedString, width: CGFloat) -> CGFloat {
            ceil(text.boundingRect(with: CGSize(width: width, height: .greatestFiniteMagnitude),
                                   options: .usesLineFragmentOrigin, context: nil).height)
        }

        private mutating func newPage() {
            pages.append([])
            y = Self.margin
        }

        private mutating func put(_ text: NSAttributedString, in rect: CGRect) {
            pages[pages.count - 1].append { text.draw(with: rect, options: .usesLineFragmentOrigin, context: nil) }
        }

        /// `keep`: chỗ phải còn bên dưới để tiêu đề mục không đứng lẻ cuối trang.
        mutating func paragraph(_ string: String, size: CGFloat, bold: Bool = false, gap: CGFloat, keep: CGFloat = 0) {
            let text = Self.text(string, size: size, bold: bold)
            let h = Self.height(text, width: Self.width)
            if y + h + keep > Self.bottom { newPage() }
            put(text, in: CGRect(x: Self.margin, y: y, width: Self.width, height: h))
            y += h + gap
        }

        // ponytail: một hàng cao hơn cả trang (tên thuốc hàng nghìn ký tự) sẽ bị cắt; khi cần thì tách hàng.
        mutating func table(header: [String], widths: [CGFloat], rows: [DoctorReport.Row]) {
            func measure(_ cells: [String], bold: Bool) -> (texts: [NSAttributedString], height: CGFloat) {
                let texts = cells.map { Self.text($0, size: 11, bold: bold) }
                let h = zip(texts, widths).map { Self.height($0, width: $1 - 8) }.max() ?? 0
                return (texts, h + 8)
            }
            func draw(_ row: (texts: [NSAttributedString], height: CGFloat), line: CGFloat) {
                var x = Self.margin
                for (text, w) in zip(row.texts, widths) {
                    put(text, in: CGRect(x: x + 4, y: y + 4, width: w - 8, height: row.height - 8))
                    x += w
                }
                y += row.height
                let lineY = y
                pages[pages.count - 1].append {
                    UIColor.black.setFill()
                    UIRectFill(CGRect(x: Self.margin, y: lineY, width: Self.width, height: line))
                }
            }
            let head = measure(header, bold: true)
            var headed = false
            for row in rows {
                let next = measure([row.label] + row.cells, bold: false)
                if y + next.height + (headed ? 0 : head.height) > Self.bottom {
                    newPage()
                    headed = false
                }
                if !headed { draw(head, line: 1); headed = true }
                draw(next, line: 0.25)
            }
            y += 16
        }
    }
}
