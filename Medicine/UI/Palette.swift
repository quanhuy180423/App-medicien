import SwiftUI

// Dùng chung cho app và widget (file này thuộc cả hai target).
extension Color {
    init(hex: UInt) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
    static let bg = Color(hex: 0xF7F1E8)
    static let ink = Color(hex: 0x241C16)
    static let ink2 = Color(hex: 0x4A3F37)
    static let accent = Color(hex: 0x0B5462)
    static let accentPressed = Color(hex: 0x083F4A)
    static let okGreen = Color(hex: 0x1A5936)
    static let okGreenBg = Color(hex: 0xE3F1E7)
    static let danger = Color(hex: 0x8F1D16)
    static let dangerBg = Color(hex: 0xF9E0DD)
    /// Nền ô nhập giờ và nút chọn trong Cài đặt.
    static let field = Color(hex: 0xF1E9DE)
    static let waitAmber = Color(hex: 0x6B4000)
    /// Hộp sắp hết thuốc trong Tủ thuốc.
    static let lowBg = Color(hex: 0xFBEBCF)
    static let lowInk = Color(hex: 0x6B4000)
    static let divider = Color(hex: 0xEDE4D8)
    /// Viền nút phụ, ô chọn, thẻ chưa chọn.
    static let outline = Color(hex: 0x85766A)
    /// Chấm báo trên thanh tab.
    static let badge = Color(hex: 0xC77700)
    /// Nền ô thuốc chưa có ảnh.
    static let photoTints = [Color(hex: 0xD9C7E8), Color(hex: 0xF3D9B1), Color(hex: 0xC9E2D3), Color(hex: 0xC8D8EC)]
}
