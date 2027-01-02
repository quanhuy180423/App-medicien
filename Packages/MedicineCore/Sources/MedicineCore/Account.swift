import Foundation

/// Chế độ tài khoản trên máy: một nguồn cho cổng đăng nhập, Cài đặt và nút hành động.
public enum AccountMode: Equatable, Sendable {
    case signedOut      // chưaĐăngNhập
    case signedIn       // đãĐăngNhập
    case expired        // hếtHạn
    case noServer       // khôngCóMáyChủ
    case localOnly      // dùngTrênMáyNày
}

public enum AccountProvider: String, Codable, Sendable {
    case apple, google, email

    /// Tên hiện trong hộp "Tài khoản khác" và dòng tài khoản (AC-80, AC-82).
    public var displayName: String {
        switch self {
        case .apple: "Apple"
        case .google: "Google"
        case .email: "Email"
        }
    }
}

public enum EmailAddress {
    /// Email chuẩn hoá = bỏ khoảng trắng đầu/cuối, chữ thường (khớp backend, Q-29 điểm 2).
    public static func normalized(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }
}

/// Cặp (nhà cung cấp, định danh): Apple/Google là `sub`, Email là email chuẩn hoá. Không bao giờ gộp giữa các nhà cung cấp.
public struct AccountIdentity: Equatable, Sendable {
    public let provider: AccountProvider
    public let id: String

    public static func apple(sub: String) -> Self { .init(provider: .apple, id: sub) }
    public static func google(sub: String) -> Self { .init(provider: .google, id: sub) }
    public static func email(_ raw: String) -> Self { .init(provider: .email, id: EmailAddress.normalized(raw)) }

    /// Phần che bớt của AC-82: "····XXXX" (4 ký tự cuối, ngắn hơn thì toàn bộ) hoặc "h····@gmail.com".
    public var masked: String {
        switch provider {
        case .apple, .google: return "····" + id.suffix(4)
        case .email:
            guard let at = id.lastIndex(of: "@") else { return id.prefix(1) + "····" }
            return id[..<at].prefix(1) + "····" + id[at...]
        }
    }

    /// Cho VoiceOver: không đọc "chấm chấm" (design.md, Trợ năng).
    public var spoken: String {
        switch provider {
        case .apple, .google: return tr("Tài khoản \(provider.displayName), kết thúc bằng \(id.suffix(4))")
        case .email:
            guard let at = id.lastIndex(of: "@") else { return tr("Tài khoản Email, bắt đầu bằng \(id.prefix(1))") }
            return tr("Tài khoản Email, bắt đầu bằng \(id[..<at].prefix(1)), tên miền \(id[id.index(after: at)...])")
        }
    }
}

/// Phần không bí mật của trạng thái tài khoản (token phiên nằm ở Keychain, không ở đây).
public struct AccountRecord: Codable, Equatable, Sendable {
    /// Định danh đã gắn máy (Apple/Google `sub`, hoặc email chuẩn hoá); giữ nguyên sau Đăng xuất.
    /// Tên `sub` giữ nguyên từ GĐ1 để bản ghi cũ đọc được tại chỗ.
    public private(set) var sub: String?
    /// Thiếu (bản ghi GĐ1/GĐ2) = Apple, để nâng cấp tại chỗ không mất liên kết (AC-84).
    public private(set) var provider: AccountProvider?
    /// Hạn của token phiên đang giữ; nil = không có token.
    public private(set) var sessionExpiresAt: Date?
    /// Đã qua cổng mà không có token (Apple xong nhưng backend không liên lạc được).
    public private(set) var entered = false
    public private(set) var localOnly = false

    public init() {}

    public enum Decision: Equatable, Sendable {
        case proceed
        /// Apple khác Apple: hộp "Apple ID khác" (AC-40, AC-80a).
        case otherAppleID
        /// Mọi cặp khác: hộp "Tài khoản khác" kèm nhà cung cấp đã gắn (AC-80b).
        case otherAccount(AccountProvider)
    }

    /// Cặp đã gắn máy; `sub` có mà `provider` thiếu = Apple.
    public var identity: AccountIdentity? { sub.map { .init(provider: provider ?? .apple, id: $0) } }

    public func mode(now: Date) -> AccountMode {
        if localOnly { return .localOnly }
        if let exp = sessionExpiresAt { return exp > now ? .signedIn : .expired }
        return entered ? .noServer : .signedOut
    }

    /// Cặp khác cặp đã gắn thì phải dừng trước khi gửi gì lên server (AC-40, AC-80).
    public func decision(for incoming: AccountIdentity) -> Decision {
        guard let bound = identity, bound != incoming else { return .proceed }
        return bound.provider == .apple && incoming.provider == .apple ? .otherAppleID : .otherAccount(bound.provider)
    }

    /// Đăng nhập xong. `expiresAt` nil = backend không liên lạc được: vào app, không có phiên.
    /// Email không có ca này (không xác nhận được mã thì không vào app, AC-76): bỏ qua, không đổi gì.
    public mutating func loggedIn(_ identity: AccountIdentity, expiresAt: Date?) {
        if identity.provider == .email && expiresAt == nil { return }
        sub = identity.id
        provider = identity.provider
        sessionExpiresAt = expiresAt
        entered = true
        localOnly = false
    }

    /// "Dùng tiếp trên máy này": không đổi `sub`, không có phiên.
    public mutating func continueLocally() {
        sessionExpiresAt = nil
        localOnly = true
    }

    /// Server trả 401 cho token đang giữ: coi như hết hạn từ `now` (Cài đặt hiện "Cần đăng nhập lại", AC-30).
    public mutating func sessionRejected(now: Date) {
        if let exp = sessionExpiresAt, exp > now { sessionExpiresAt = now }
    }

    /// Tài khoản đã xoá: máy hết gắn, vẫn ở trong app như "Để sau" (AC-96).
    public mutating func unbound() {
        self = AccountRecord()
        continueLocally()
    }

    /// Xoá phiên và cờ chế độ, giữ `sub` gắn máy.
    public mutating func signedOut() {
        sessionExpiresAt = nil
        entered = false
        localOnly = false
    }

    /// Dòng tài khoản ở Cài đặt: "Tài khoản Apple ····XXXX" / "Tài khoản Google ····XXXX" / "Tài khoản Email h····@gmail.com" (AC-82).
    public var accountLine: String? { identity.map { tr("Tài khoản \($0.provider.displayName) \($0.masked)") } }

    /// Có "Đăng xuất" khi máy đã gắn một tài khoản, trừ chế độ dùngTrênMáyNày.
    public func showsSignOut(now: Date) -> Bool {
        let m = mode(now: now)
        return sub != nil && m != .signedOut && m != .localOnly
    }

    /// Có "Đăng nhập lại" khi không có phiên còn hạn.
    public func showsReLogin(now: Date) -> Bool {
        switch mode(now: now) {
        case .expired, .noServer, .localOnly: true
        case .signedIn, .signedOut: false
        }
    }
}

/// Kết quả nghiệp vụ của một lệnh đăng nhập thất bại (Email OTP, Google), ánh xạ từ mã HTTP và `code` của backend.
public enum AuthFailure: Equatable, Sendable {
    case otpInvalid             // 401 otp_invalid: mã sai nhưng còn dùng được
    case otpExpired             // 401 otp_expired: mã không còn dùng được, phải xin mã mới
    case rateLimited(retryAfter: Int)  // 429 rate_limited, giây >= 1
    /// Không liên lạc được: mất mạng, quá giờ, mọi 5xx (email_unavailable, google_unavailable, db_unavailable...).
    case unavailable
    /// Chỉ 400 invalid_request: màn gọi dùng dòng "sai dữ liệu" của bước đó (AC-74).
    case rejected
    /// 401 invalid_token: ID token Google bị từ chối (AC-78).
    case invalidToken

    /// `status` nil = không có phản hồi HTTP. Chỉ dựa vào mã HTTP và `code`, không dựa vào `message`.
    public static func classify(status: Int?, code: String?, retryAfter: Int?) -> AuthFailure {
        guard let status else { return .unavailable }
        switch status {
        case 401 where code == "otp_invalid": return .otpInvalid
        case 401 where code == "otp_expired": return .otpExpired
        // ponytail: thiếu/hỏng `Retry-After` thì giả định giãn cách mặc định 60 giây (OTP_RESEND_SECONDS).
        case 429: return .rateLimited(retryAfter: max(1, retryAfter ?? 60))
        case 400 where code == "invalid_request": return .rejected
        case 401 where code == "invalid_token": return .invalidToken
        // Mã bất ngờ (kể cả 4xx lạ) dùng dòng lỗi chung (AC-76).
        default: return .unavailable
        }
    }
}

public enum LaunchArgument {
    /// Giá trị đứng ngay sau `name`; thiếu, rỗng hoặc chỉ khoảng trắng thì nil, còn lại giữ nguyên văn.
    public static func value(_ name: String, in arguments: [String]) -> String? {
        guard let i = arguments.firstIndex(of: name), i + 1 < arguments.count else { return nil }
        let v = arguments[i + 1]
        return v.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : v
    }
}
