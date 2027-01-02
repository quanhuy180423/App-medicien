import Foundation

extension EmailAddress {
    /// Cùng quy tắc AC-57 của backend (kiểm sau khi chuẩn hoá): đúng một "@", có phần trước (<= 64) và phần sau,
    /// phần sau có dấu chấm và không bắt đầu/kết thúc bằng dấu chấm hay chứa "..", không khoảng trắng/ký tự điều khiển,
    /// tổng <= 254 ký tự Unicode.
    public static func isValid(_ raw: String) -> Bool {
        let email = normalized(raw)
        guard !email.isEmpty, email.unicodeScalars.count <= 254 else { return false }
        let bad = CharacterSet.whitespacesAndNewlines.union(.controlCharacters)
        guard email.unicodeScalars.allSatisfy({ !bad.contains($0) }) else { return false }
        let parts = email.components(separatedBy: "@")
        guard parts.count == 2, !parts[0].isEmpty, parts[0].unicodeScalars.count <= 64 else { return false }
        let domain = parts[1]
        return domain.contains(".") && !domain.hasPrefix(".") && !domain.hasSuffix(".") && !domain.contains("..")
    }
}

/// Mã OTP: chỉ chữ số ASCII, tối đa 6 (gõ, dán và tự điền cùng một đường, AC-74).
public enum OTPCode {
    public static let length = 6

    public static func sanitized(_ raw: String) -> String {
        String(raw.unicodeScalars.filter { ("0"..."9").contains($0) }.prefix(length).map(Character.init))
    }

    public static func isComplete(_ code: String) -> Bool { code.unicodeScalars.count == length && sanitized(code) == code }
}

public enum EmailStep: Equatable, Sendable { case choose, email, code }

/// Máy trạng thái các bước đăng nhập bằng Email (chỉ trong bộ nhớ, AC-83). Không biết gì về mạng.
public struct EmailFlow: Equatable, Sendable {
    /// Khớp `OTP_RESEND_SECONDS` mặc định của backend.
    public static let resendSeconds = 60

    public private(set) var step: EmailStep
    public var emailInput: String
    public private(set) var codeInput = ""
    /// Email chuẩn hoá của mã đã gửi THÀNH CÔNG trong lần chạy này; nil = chưa có.
    public private(set) var sentEmail: String?
    /// Cùng email đó đúng như người dùng gõ (đã cắt khoảng trắng), để hiện "Mã 6 số đã được gửi tới ...".
    public private(set) var sentDisplay: String?
    /// Thời điểm hết giãn cách gửi lại (lưu `Date`, không đếm bằng bộ đếm riêng).
    public private(set) var resendAt: Date?

    public init(step: EmailStep = .choose, emailInput: String = "") {
        self.step = step
        self.emailInput = emailInput
    }

    public mutating func openEmail() { if step == .choose { step = .email } }
    /// "Quay lại" ở màn email: về màn chọn.
    public mutating func back() { if step == .email { step = .choose } }
    /// "Đổi email": về màn email, giữ chữ đã gõ và mã đã gửi trong bộ nhớ.
    public mutating func changeEmail() { if step == .code { step = .email } }

    /// "Nhập mã đã nhận": chỉ khi email đang gõ trùng email của mã đã gửi; giữ nguyên đếm ngược.
    public var canResumeCode: Bool { sentEmail != nil && sentEmail == EmailAddress.normalized(emailInput) }
    public mutating func resumeCode() { if step == .email && canResumeCode { step = .code } }

    /// Gửi mã thành công từ màn email.
    public mutating func codeSent(now: Date) {
        sentEmail = EmailAddress.normalized(emailInput)
        sentDisplay = emailInput.trimmingCharacters(in: .whitespacesAndNewlines)
        codeInput = ""
        resendAt = now.addingTimeInterval(TimeInterval(Self.resendSeconds))
        step = .code
    }

    /// "Gửi lại mã" thành công: xoá ô mã, đếm ngược lại từ đầu.
    public mutating func codeResent(now: Date) {
        codeInput = ""
        resendAt = now.addingTimeInterval(TimeInterval(Self.resendSeconds))
    }

    public mutating func setCode(_ raw: String) { codeInput = OTPCode.sanitized(raw) }

    public func secondsUntilResend(now: Date) -> Int {
        guard let resendAt else { return 0 }
        return max(0, Int(resendAt.timeIntervalSince(now).rounded(.up)))
    }
}

/// Chữ hiển thị của luồng Email (nguyên văn design.md [GĐ3]).
public enum EmailText {
    public static let invalidEmail = tr("Email chưa đúng. Hãy kiểm tra lại.")
    public static let invalidCode = tr("Mã chưa đúng. Hãy kiểm tra lại.")
    public static let expiredCode = tr("Mã đã hết hạn hoặc không còn dùng được. Hãy bấm Gửi lại mã.")
    public static let sendFailed = tr("Chưa gửi được mã. Hãy kiểm tra kết nối rồi thử lại.")
    public static let verifyFailed = tr("Chưa xác nhận được. Hãy kiểm tra kết nối rồi thử lại.")
    public static let tooMany = tr("Bạn thử quá nhiều lần. Hãy đợi một lúc rồi thử lại.")
    public static let resent = tr("Đã gửi mã mới.")

    /// `Retry-After` <= 90 giây thì tính giây, lớn hơn thì tính phút làm tròn lên (AC-75).
    public static func retryHint(seconds: Int) -> String {
        let s = max(1, seconds)
        return s <= 90 ? tr("Thử lại sau \(s) giây.") : tr("Thử lại sau khoảng \((s + 59) / 60) phút.")
    }
}

extension AuthFailure {
    /// Các dòng lỗi khi gửi mã (màn email và "Gửi lại mã").
    public var sendLines: [String] {
        switch self {
        case .rateLimited(let n): [EmailText.tooMany, EmailText.retryHint(seconds: n)]
        case .rejected: [EmailText.invalidEmail]
        case .otpInvalid, .otpExpired, .invalidToken, .unavailable: [EmailText.sendFailed]
        }
    }

    /// Dòng lỗi khi xác nhận mã.
    public var verifyLine: String {
        switch self {
        case .otpInvalid, .rejected: EmailText.invalidCode
        case .otpExpired: EmailText.expiredCode
        case .rateLimited, .invalidToken, .unavailable: EmailText.verifyFailed
        }
    }
}
