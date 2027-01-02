import AuthenticationServices
import CryptoKit
import MedicineCore
import Observation
import SwiftUI

/// Danh tính do Apple hoặc Google trả về (`sub` + ID token để đổi lấy phiên).
struct IdentityCredential {
    let sub: String
    let identityToken: String
}

enum SignInOutcome {
    case success
    /// Apple/Google xong nhưng backend không liên lạc được: vào app, không có phiên (AC-25, AC-79).
    case noServer
    case cancelled
    case failed
    /// Google chưa có client ID trên bản này (AC-78).
    case notConfigured
    /// Cặp khác cặp đã gắn máy: chưa lưu, chưa gửi gì (AC-40, AC-80).
    case differentAccount(AccountRecord.Decision)
}

/// Kết quả một bước của luồng Email (gửi mã hoặc xác nhận mã). `success` của bước xác nhận = đã vào phiên.
enum EmailOutcome {
    case success
    /// Email khác email đã gắn (so sau chuẩn hoá): chưa gửi gì, không có thư (AC-80).
    case differentAccount(AccountRecord.Decision)
    case failed(AuthFailure)
}

/// Nguồn duy nhất của chế độ tài khoản; đọc đồng bộ lúc khởi tạo để không nháy màn đăng nhập (AC-19, AC-20).
@Observable
final class AccountStore {
    static let shared = AccountStore()

    private static let defaultsKey = "accountRecord"
    private(set) var record: AccountRecord

    init() {
        record = UserDefaults.standard.data(forKey: Self.defaultsKey).flatMap { try? JSONDecoder().decode(AccountRecord.self, from: $0) } ?? AccountRecord()
    }

    var mode: AccountMode { record.mode(now: .now) }

    /// Đang chờ server xoá tài khoản: Cài đặt khoá các nút.
    private(set) var deletingAccount = false

    /// Chạy Apple (hoặc đăng nhập thử Debug) rồi đổi lấy phiên. Nonce mới mỗi lần; lỗi mạng thì lần sau xin token mới.
    func signIn(authorize: @escaping (String) async throws -> IdentityCredential) async -> SignInOutcome {
        await signIn(.apple) { try await Self.credential(nonce: $0, authorize: authorize) }
    }

    /// Google: `authorize` (hộp thoại Google; Debug có thể thay bằng đăng nhập thử) trả `sub` + ID token cho đúng nonce được đưa vào.
    func signInGoogle(authorize: @escaping (String) async throws -> IdentityCredential) async -> SignInOutcome {
        await signIn(.google) { nonce in
            #if DEBUG
            if let sub = FakeGoogle.sub { return IdentityCredential(sub: sub, identityToken: FakeGoogle.identityToken(sub: sub, nonce: nonce)) }
            #endif
            return try await authorize(nonce)
        }
    }

    private func signIn(_ provider: AccountProvider, authorize: (String) async throws -> IdentityCredential) async -> SignInOutcome {
        let nonce = Self.makeNonce()
        let credential: IdentityCredential
        do { credential = try await authorize(nonce) } catch {
            if error is GoogleSignIn.NotConfigured { return .notConfigured }
            let cancelled = error is CancellationError || (error as? ASAuthorizationError)?.code == .canceled
                || (error as? ASWebAuthenticationSessionError)?.code == .canceledLogin
            return cancelled ? .cancelled : .failed
        }
        let identity: AccountIdentity = provider == .apple ? .apple(sub: credential.sub) : .google(sub: credential.sub)
        let decision = record.decision(for: identity)
        guard decision == .proceed else { return .differentAccount(decision) }
        do {
            let session = provider == .apple
                ? try await AccountAPI.login(identityToken: credential.identityToken, nonce: nonce)
                : try await AccountAPI.loginGoogle(identityToken: credential.identityToken, nonce: nonce)
            enter(identity, session)
            return .success
        } catch {
            // 400/401 của Google = token bị từ chối: ở lại màn đăng nhập, không gắn máy (AC-78). Còn lại (và mọi lỗi Apple) = không liên lạc được.
            // ponytail: Apple chưa tách mã lỗi, mọi lỗi từ backend đều coi là chưa liên lạc được.
            if provider == .google, [.rejected, .invalidToken].contains(AccountAPI.failure(of: error)) { return .failed }
            SessionKeychain.delete()
            update { $0.loggedIn(identity, expiresAt: nil) }
            return .noServer
        }
    }

    /// Email bước 1: gửi mã. Email khác email đã gắn thì dừng trước khi gọi mạng, không có thư (AC-80).
    func requestEmailCode(_ email: String) async -> EmailOutcome {
        let decision = record.decision(for: .email(email))
        guard decision == .proceed else { return .differentAccount(decision) }
        do { try await AccountAPI.requestEmailCode(email: EmailAddress.normalized(email)) } catch { return .failed(AccountAPI.failure(of: error)) }
        return .success
    }

    /// Email bước 2: xác nhận mã. Không xác nhận được (kể cả mất mạng) thì không vào app, không gắn máy (AC-76).
    func verifyEmailCode(_ email: String, code: String) async -> EmailOutcome {
        let identity = AccountIdentity.email(email)
        let decision = record.decision(for: identity)
        guard decision == .proceed else { return .differentAccount(decision) }
        do {
            let session = try await AccountAPI.verifyEmailCode(email: identity.id, code: code)
            enter(identity, session)
            return .success
        } catch {
            return .failed(AccountAPI.failure(of: error))
        }
    }

    /// Đổi mốc đồng bộ (nếu sang tài khoản khác) TRƯỚC khi chế độ đổi, vì đổi chế độ là đồng bộ ngay.
    private func enter(_ identity: AccountIdentity, _ session: SessionInfo) {
        SyncEngine.shared.adopt(accountID: session.accountID)
        SessionKeychain.save(session.token)
        update { $0.loggedIn(identity, expiresAt: session.expiresAt) }
    }

    /// Xoá tài khoản trên server rồi mới gỡ gắn máy; lỗi thì giữ nguyên mọi thứ. Dữ liệu và báo thức trên máy không đổi
    /// (AC-96, AC-97). Trả dòng lỗi để hiện, nil = xong.
    func deleteAccount() async -> String? {
        let needLogin = tr("Hãy đăng nhập lại rồi xoá tài khoản.")
        guard !deletingAccount else { return nil }
        guard mode == .signedIn, let token = SessionKeychain.read() else { return needLogin }
        deletingAccount = true
        await SyncEngine.shared.pause()
        defer {
            deletingAccount = false
            SyncEngine.shared.resume()
        }
        do { try await AccountAPI.deleteAccount(token: token) } catch {
            if case AccountAPI.Failure.status(401, _, _) = error {
                sessionRejected()
                return needLogin
            }
            return tr("Chưa xoá được tài khoản. Hãy kiểm tra kết nối rồi thử lại.")
        }
        SyncEngine.shared.reset()
        SessionKeychain.delete()
        update { $0.unbound() }
        return nil
    }

    /// Xoá token và cờ chế độ, giữ `sub` và dữ liệu; thu hồi phía server nếu có mạng, không thử lại (AC-22, AC-23).
    func signOut() {
        let token = SessionKeychain.read()
        SessionKeychain.delete()
        update { $0.signedOut() }
        if let token { Task { await AccountAPI.logout(token: token) } }
    }

    /// Server trả 401 khi đồng bộ: dừng đồng bộ, Cài đặt hiện "Cần đăng nhập lại", không chặn app (AC-30).
    func sessionRejected() {
        update { $0.sessionRejected(now: .now) }
    }

    /// "Dùng tiếp trên máy này" (AC-52).
    func continueLocally() {
        SessionKeychain.delete()
        update { $0.continueLocally() }
    }

    private func update(_ change: (inout AccountRecord) -> Void) {
        change(&record)
        if let data = try? JSONEncoder().encode(record) { UserDefaults.standard.set(data, forKey: Self.defaultsKey) }
    }

    private static func credential(nonce: String, authorize: (String) async throws -> IdentityCredential) async throws -> IdentityCredential {
        #if DEBUG
        if let sub = FakeApple.sub { return IdentityCredential(sub: sub, identityToken: FakeApple.identityToken(sub: sub, nonce: nonce)) }
        #endif
        return try await authorize(nonce)
    }

    /// SHA-256 hex của 32 byte ngẫu nhiên; chính chuỗi này gán cho Apple và gửi lại backend.
    private static func makeNonce() -> String {
        let raw = (0..<32).map { _ in UInt8.random(in: .min ... .max) }
        return SHA256.hash(data: raw).map { String(format: "%02x", $0) }.joined()
    }
}

extension AuthorizationController {
    /// Hộp thoại Apple thật; không xin tên/email vì app không lưu.
    func appleCredential(nonce: String) async throws -> IdentityCredential {
        let request = ASAuthorizationAppleIDProvider().createRequest()
        request.nonce = nonce
        let result = try await performRequests([request])
        guard case .appleID(let credential) = result, let data = credential.identityToken, let token = String(data: data, encoding: .utf8) else {
            throw ASAuthorizationError(.failed)
        }
        return IdentityCredential(sub: credential.user, identityToken: token)
    }
}
