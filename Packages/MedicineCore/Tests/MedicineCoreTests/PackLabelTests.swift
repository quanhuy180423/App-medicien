import CoreGraphics
import Foundation
import Testing
@testable import MedicineCore

@Suite struct PackLabelTests {
    @Test(arguments: [
        ("Hộp 3 vỉ x 10 viên nén", 30, "3 vỉ x 10 viên", "hộp"),
        ("HỘP 10 VỈ X 10 VIÊN NANG CỨNG", 100, "10 vỉ x 10 viên", "hộp"),
        ("Hộp 02 vĩ × 14 vien", 28, "2 vỉ x 14 viên", "hộp"),
        ("3vỉx10viên", 30, "3 vỉ x 10 viên", "hộp"),
        ("Hộp 2 túi x 5 vỉ x 10 viên", 100, "2 túi x 5 vỉ x 10 viên", "hộp"),
        ("Hộp 2túi x5vỉ x10viên", 100, "2 túi x 5 vỉ x 10 viên", "hộp"),
        ("Hộp 3 vỉ, mỗi vỉ 10 viên", 30, "3 vỉ x 10 viên", "hộp"),
        ("10 viên/vỉ x 3 vỉ", 30, "3 vỉ x 10 viên", "hộp"),
        ("Hộp 30 viên", 30, "30 viên", "hộp"),
        ("Chai 100 viên nén bao phim", 100, "100 viên", "chai"),
        ("Hộp 1 lọ x 60 viên", 60, "1 lọ x 60 viên", "hộp"),
        ("Box of 3 blisters x 10 film-coated tablets", 30, "3 vỉ x 10 viên", "hộp"),
        ("Thùng 50 hộp x 3 vỉ x 10 viên", 30, "3 vỉ x 10 viên", "hộp"),
    ])
    func readsPackSize(text: String, pills: Int, summary: String, container: String) {
        #expect(PackLabel.read([text]) == PackLabel(container: container, summary: summary, pills: pills))
    }

    /// Đoán bừa nguy hiểm hơn là không đọc được.
    @Test(arguments: [
        "Uống 1 viên x 2 lần/ngày", "Vỉ 10 viên", "Paracetamol 500mg", "Số lô: 0123 HD: 12/2028",
        "Hộp 3 vỉ x 1O viên", "Hộp 1 tuýp 20 g", "Ngày uống 3 viên, chia 3 lần", "Hộp 0 vỉ x 10 viên",
        "Hộp 100 vỉ x 100 viên", "",
    ])
    func ignoresTextThatIsNotPackSize(text: String) {
        #expect(PackLabel.read([text]) == nil)
    }

    @Test func joinsLinesAndAcceptsRepeats() {
        #expect(PackLabel.read(["Paracetamol 500mg", "Hộp 3 vỉ", "x 10 viên nén", "Uống 1 viên x 2 lần/ngày"])?.pills == 30)
        #expect(PackLabel.read(["Hộp 3 vỉ x 10 viên", "30 tablets (3 blisters x 10 tablets)", "Hộp 30 viên"])?.pills == 30)
    }

    @Test func conflictingNumbersAreNotGuessed() {
        #expect(PackLabel.read(["Hộp 3 vỉ x 10 viên", "Hộp 8 vỉ x 10 viên"]) == nil)
    }
}

@Suite struct TextLineTests {
    private let size = CGSize(width: 1000, height: 1000)
    private func mark(_ x: CGFloat, _ y: CGFloat, _ side: CGFloat) -> CGRect { CGRect(x: x - side / 2, y: y - side / 2, width: side, height: side) }
    /// Dòng chữ cao 0.05 ở giữa ảnh.
    private func line(_ s: String) -> TextLine {
        TextLine(string: s, corners: [CGPoint(x: 0.1, y: 0.5), CGPoint(x: 0.9, y: 0.5), CGPoint(x: 0.9, y: 0.55), CGPoint(x: 0.1, y: 0.55)])
    }

    @Test func lettersOnTheBoxAreNotPills() {
        let letters = [mark(0.2, 0.52, 0.04), mark(0.3, 0.52, 0.04)], pill = mark(0.3, 0.8, 0.04)
        #expect(TextLine.removeLetters(from: letters + [pill], lines: [line("VITAMIN C")], in: size) == [pill])
    }

    @Test func pillsWithPrintedTextStay() {
        let pills = [mark(0.2, 0.52, 0.1), mark(0.4, 0.52, 0.1)]
        #expect(TextLine.removeLetters(from: pills, lines: [line("PARA PARA")], in: size) == pills)
    }

    @Test func rowOfRoundPillsReadAsLettersStays() {
        let pills = [mark(0.2, 0.52, 0.04), mark(0.4, 0.52, 0.04)]
        #expect(TextLine.removeLetters(from: pills, lines: [line("OOO0")], in: size) == pills)
    }

    /// Hộp chụp nghiêng: chỉ bỏ trong đúng dải chữ, không bỏ cả khung chữ nhật bao quanh.
    @Test func tiltedTextOnlyRemovesItsOwnBand() {
        let tilted = TextLine(string: "Paracetamol", corners: [CGPoint(x: 0.1, y: 0.1), CGPoint(x: 0.9, y: 0.9), CGPoint(x: 0.86, y: 0.94), CGPoint(x: 0.06, y: 0.14)])
        let letter = mark(0.48, 0.52, 0.03), pill = mark(0.8, 0.3, 0.03)
        #expect(TextLine.removeLetters(from: [letter, pill], lines: [tilted], in: size) == [pill])
    }
}

@Suite struct PackStripTests {
    private let mark = CGRect(x: 0.1, y: 0.1, width: 0.1, height: 0.1)
    private var box: PillStrip {
        var s = PillStrip(photo: Data([1]))
        s.finishDetecting([mark, mark], pack: PackLabel(container: "hộp", summary: "3 vỉ x 10 viên", pills: 30))
        return s
    }

    /// Hộp uống dở: bớt được; hai hộp thì nhân. Chạm lên ảnh hộp không đổi số viên.
    @Test func packNumberWinsAndStaysEditable() {
        var s = box
        #expect(s.count == 30)
        s.tap(at: CGPoint(x: 200, y: 200), in: CGSize(width: 300, height: 400))
        #expect(s.count == 30)
        s.change(by: -4)
        s.copies = 2
        #expect(PillStrip.total([s], packOf7: false) == 52)
    }

    @Test func canGoBackToCountingPills() {
        var s = box
        s.change(by: -4)
        s.countPillsInstead()
        #expect(s.count == 2)
        #expect(s.pack == nil)
    }
}
