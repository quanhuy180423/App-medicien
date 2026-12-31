import CoreGraphics
import Foundation
import Testing
@testable import MedicineCore

private let size = CGSize(width: 300, height: 400)
private func box(_ x: CGFloat, _ y: CGFloat, side: CGFloat = 30) -> CGRect {
    CGRect(x: (x - side / 2) / 300, y: (y - side / 2) / 400, width: side / 300, height: side / 400)
}
private func strip(_ boxes: [CGRect]) -> PillStrip {
    var s = PillStrip(photo: Data([1]))
    s.finishDetecting(boxes)
    return s
}

@Suite struct PillStripTests {
    @Test func tapAddsMissingPillAndRemovesWrongMark() {
        var s = strip([box(50, 50), box(100, 50)])
        s.tap(at: CGPoint(x: 150, y: 50), in: size)
        #expect(s.count == 3)
        s.tap(at: CGPoint(x: 152, y: 55), in: size)
        #expect(s.count == 2)
        #expect(s.marks == [box(50, 50), box(100, 50)])
    }

    /// Viên nang dài nằm sát nhau: chạm vào viên bị sót ở giữa thì thêm, không bỏ nhầm viên bên cạnh.
    @Test func tapBetweenLongCapsulesAddsInsteadOfRemovingNeighbor() {
        let long = { (x: CGFloat) in CGRect(x: (x - 10) / 300, y: 0.2, width: 20.0 / 300, height: 0.2) }
        var s = strip([long(50), long(130)])
        s.tap(at: CGPoint(x: 90, y: 120), in: size)
        #expect(s.count == 3)
    }

    /// Thiếu một viên: bấm + rồi mới chạm vào viên đó thì vẫn chỉ thêm một.
    @Test func markingAPillAlreadyAddedByButtonDoesNotCountTwice() {
        var s = strip([box(50, 50), box(100, 50)])
        s.change(by: 1)
        s.tap(at: CGPoint(x: 200, y: 200), in: size)
        #expect(s.count == 3)
        s.change(by: -1)
        s.tap(at: CGPoint(x: 200, y: 200), in: size)
        #expect(s.count == 2)
    }

    @Test func identicalStripsMultiplyAndOthersAdd() {
        var a = strip((0..<10).map { box(CGFloat($0) * 30, 50) }), b = PillStrip()
        a.copies = 3
        b.change(by: 4)
        #expect(PillStrip.total([a, b], packOf7: false) == 34)
        #expect(PillStrip.total([a, b], packOf7: true) == 28)
    }

    @Test func countStaysWithinBounds() {
        var s = PillStrip()
        s.change(by: -1)
        #expect(s.count == 0)
        s.change(by: 30)
        s.copies = 40
        #expect(PillStrip.total([s], packOf7: false) == 999)
    }

    @Test func tapsWaitForDetection() {
        var s = PillStrip(photo: Data([1]))
        #expect(s.detecting)
        s.tap(at: CGPoint(x: 10, y: 10), in: size)
        #expect(s.count == 0)
    }
}

@Suite struct PillCombineTests {
    private let blister = CGRect(x: 0.1, y: 0.1, width: 0.8, height: 0.8)

    @Test func unreadableBlisterIsNotOnePill() {
        #expect(PillBlobs.combine([(blister, [])]).isEmpty)
        #expect(PillBlobs.combine([(blister, []), (CGRect(x: 0, y: 0.9, width: 0.1, height: 0.1), [])]).isEmpty)
    }

    @Test func loosePillsCountOneEach() {
        let pills = (0..<5).map { CGRect(x: Double($0) * 0.2, y: 0.4, width: 0.1, height: 0.1) }
        #expect(PillBlobs.combine(pills.map { ($0, []) }) == pills)
    }

    @Test func handNextToBlisterIsIgnored() {
        let pills = [box(50, 50), box(100, 50), box(150, 50)]
        #expect(PillBlobs.combine([(blister, pills), (CGRect(x: 0, y: 0.8, width: 0.3, height: 0.2), [])]) == pills)
    }
}
