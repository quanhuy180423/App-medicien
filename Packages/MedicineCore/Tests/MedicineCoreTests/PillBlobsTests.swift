import CoreGraphics
import Foundation
import ImageIO
import Testing
@testable import MedicineCore

/// Ảnh vỉ 13 viên nang đỏ mẹ chụp (cắt từ ảnh chụp màn hình), có cả tay, thùng giấy và vòng đánh dấu cam.
private func fixtureRGBA(_ name: String) throws -> (bytes: [UInt8], width: Int, height: Int) {
    let url = try #require(Bundle.module.url(forResource: name, withExtension: "png", subdirectory: "Fixtures"))
    let source = try #require(CGImageSourceCreateWithURL(url as CFURL, nil))
    let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
    let w = image.width, h = image.height
    var bytes = [UInt8](repeating: 0, count: w * h * 4)
    let ctx = try #require(CGContext(data: &bytes, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                     space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
    return (bytes, w, h)
}

@Test func countsColoredCapsulesInBlister() throws {
    let img = try fixtureRGBA("blister-13")
    #expect(PillBlobs.find(rgba: img.bytes, width: img.width, height: img.height).count == 13)
}

@Test func plainGreyImageHasNoPills() {
    let bytes = [UInt8](repeating: 180, count: 40 * 40 * 4)
    #expect(PillBlobs.find(rgba: bytes, width: 40, height: 40).isEmpty)
}

/// Vỉ 8 viên trắng vuông trên giấy bạc có vân chấm, nền trắng.
@Test func countsWhiteTabletsOnFoil() throws {
    let img = try fixtureRGBA("blister-white-8")
    #expect(PillBlobs.find(rgba: img.bytes, width: img.width, height: img.height).count == 8)
}
