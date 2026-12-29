import Foundation
import Testing
@testable import MedicineCore

@Suite struct AccountTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    var future: Date { now.addingTimeInterval(60) }
    var past: Date { now.addingTimeInterval(-60) }

    @Test func freshInstallIsSignedOut() {
        let r = AccountRecord()
        #expect(r.mode(now: now) == .signedOut)
        #expect(!r.showsSignOut(now: now))
        #expect(r.decision(for: .apple(sub: "anyone")) == .proceed)
    }

    @Test func loginWithSessionThenExpiry() {
        var r = AccountRecord()
        r.loggedIn(.apple(sub: "userAB12"), expiresAt: future)
        #expect(r.mode(now: now) == .signedIn)
        #expect(r.accountLine == "Tài khoản Apple ····AB12")
        #expect(r.showsSignOut(now: now) && !r.showsReLogin(now: now))
        #expect(r.mode(now: future) == .expired)
        #expect(r.showsSignOut(now: future) && r.showsReLogin(now: future))
    }

    @Test func noServerKeepsEnteringAfterReopen() throws {
        var r = AccountRecord()
        r.loggedIn(.apple(sub: "a"), expiresAt: nil)
        let reopened = try JSONDecoder().decode(AccountRecord.self, from: JSONEncoder().encode(r))
        #expect(reopened.mode(now: now) == .noServer)
        #expect(reopened.showsSignOut(now: now) && reopened.showsReLogin(now: now))
    }

    @Test func differentAccountIsRejectedEvenAfterSignOut() {
        var r = AccountRecord()
        r.loggedIn(.apple(sub: "userA"), expiresAt: future)
        #expect(r.decision(for: .apple(sub: "userB")) == .otherAppleID)
        r.signedOut()
        #expect(r.mode(now: now) == .signedOut)
        #expect(r.sub == "userA")
        #expect(r.decision(for: .apple(sub: "userB")) == .otherAppleID)
        #expect(r.decision(for: .apple(sub: "userA")) == .proceed)
    }

    @Test func localOnlyHasNoSignOutAndExitsWithAppleIDOfA() {
        var r = AccountRecord()
        r.loggedIn(.apple(sub: "userA"), expiresAt: future)
        r.signedOut()
        r.continueLocally()
        #expect(r.mode(now: now) == .localOnly)
        #expect(!r.showsSignOut(now: now) && r.showsReLogin(now: now))
        r.loggedIn(.apple(sub: "userA"), expiresAt: future)
        #expect(r.mode(now: now) == .signedIn)
        #expect(r.showsSignOut(now: now))
    }

    @Test func deletedAccountUnbindsAndStaysInApp() {
        var r = AccountRecord()
        r.loggedIn(.apple(sub: "userA"), expiresAt: future)
        r.unbound()
        #expect(r.mode(now: now) == .localOnly)
        #expect(r.identity == nil && !r.showsSignOut(now: now))
        #expect(r.decision(for: .google(sub: "userB")) == .proceed)
    }

    @Test func shortSubShowsWholeAndLastFourCharacters() {
        for (sub, suffix) in [("ab", "ab"), ("x", "x"), ("abcd", "abcd"), ("a b@#é", "b@#é")] {
            var r = AccountRecord()
            r.loggedIn(.apple(sub: sub), expiresAt: nil)
            #expect(r.accountLine == "Tài khoản Apple ····\(suffix)")
        }
    }

    @Test func launchArgumentRules() {
        let flag = "-flag"
        #expect(LaunchArgument.value(flag, in: ["app", flag, "userA"]) == "userA")
        #expect(LaunchArgument.value(flag, in: ["app", flag]) == nil)
        #expect(LaunchArgument.value(flag, in: ["app", flag, ""]) == nil)
        #expect(LaunchArgument.value(flag, in: ["app", flag, "   "]) == nil)
        #expect(LaunchArgument.value(flag, in: ["app", flag, "a b@#é"]) == "a b@#é")
        #expect(LaunchArgument.value(flag, in: ["app"]) == nil)
    }

    // MARK: GĐ3: gắn máy theo cặp (nhà cung cấp, định danh), AC-80, 84, 87

    private func bound(_ id: AccountIdentity) -> AccountRecord {
        var r = AccountRecord()
        r.loggedIn(id, expiresAt: future)
        return r
    }

    @Test func samePairProceeds() {
        for id in [AccountIdentity.apple(sub: "S"), .google(sub: "S"), .email("a@x.com")] {
            #expect(bound(id).decision(for: id) == .proceed)
        }
    }

    @Test func differentIdentitySameProviderIsRejected() {
        #expect(bound(.apple(sub: "A")).decision(for: .apple(sub: "B")) == .otherAppleID)
        #expect(bound(.google(sub: "A")).decision(for: .google(sub: "B")) == .otherAccount(.google))
        #expect(bound(.email("a@x.com")).decision(for: .email("b@x.com")) == .otherAccount(.email))
    }

    @Test func sameStringDifferentProviderIsRejected() {
        #expect(bound(.apple(sub: "S")).decision(for: .google(sub: "S")) == .otherAccount(.apple))
        #expect(bound(.google(sub: "S")).decision(for: .apple(sub: "S")) == .otherAccount(.google))
        #expect(bound(.apple(sub: "a@x.com")).decision(for: .email("a@x.com")) == .otherAccount(.apple))
        #expect(bound(.email("a@x.com")).decision(for: .google(sub: "a@x.com")) == .otherAccount(.email))
    }

    @Test func emailCaseAndSurroundingWhitespaceAreTheSame() {
        let r = bound(.email("  Huy@Gmail.COM \n"))
        #expect(r.sub == "huy@gmail.com")
        #expect(r.decision(for: .email("huy@gmail.com")) == .proceed)
        #expect(r.decision(for: .email(" HUY@gmail.com ")) == .proceed)
        #expect(r.decision(for: .email("huy @gmail.com")) == .otherAccount(.email))
    }

    @Test func mismatchHoldsAfterSignOutAndInLocalOnly() {
        var r = bound(.google(sub: "G1"))
        r.signedOut()
        #expect(r.decision(for: .email("a@x.com")) == .otherAccount(.google))
        r.continueLocally()
        #expect(r.decision(for: .apple(sub: "G1")) == .otherAccount(.google))
        r.loggedIn(.google(sub: "G1"), expiresAt: future)
        #expect(r.mode(now: now) == .signedIn)
    }

    @Test func legacyRecordWithoutProviderReadsAsApple() throws {
        // Đúng dạng JSON GĐ1/GĐ2 ghi ra: không có khoá "provider".
        let json = #"{"sub":"001234.abcd","sessionExpiresAt":790000000,"entered":true,"localOnly":false}"#
        let r = try JSONDecoder().decode(AccountRecord.self, from: Data(json.utf8))
        #expect(r.provider == nil)
        #expect(r.identity == .apple(sub: "001234.abcd"))
        #expect(r.accountLine == "Tài khoản Apple ····abcd")
        #expect(r.decision(for: .apple(sub: "001234.abcd")) == .proceed)
        #expect(r.decision(for: .apple(sub: "other")) == .otherAppleID)
        #expect(r.decision(for: .email("a@x.com")) == .otherAccount(.apple))
        // Ghi lại rồi đọc lại không mất gì.
        let again = try JSONDecoder().decode(AccountRecord.self, from: JSONEncoder().encode(r))
        #expect(again == r)
    }

    @Test func providerSurvivesReopen() throws {
        let r = bound(.email("Huy@gmail.com"))
        let again = try JSONDecoder().decode(AccountRecord.self, from: JSONEncoder().encode(r))
        #expect(again.identity == .email("huy@gmail.com"))
        #expect(again.accountLine == "Tài khoản Email h····@gmail.com")
    }

    @Test func maskingRules() {
        #expect(AccountIdentity.apple(sub: "001234.abcd").masked == "····abcd")
        #expect(AccountIdentity.google(sub: "1234567890").masked == "····7890")
        #expect(AccountIdentity.google(sub: "ab").masked == "····ab")
        #expect(AccountIdentity.email("huy@gmail.com").masked == "h····@gmail.com")
        #expect(AccountIdentity.email("a@x.com").masked == "a····@x.com")
        #expect(AccountIdentity.email("Huy@Gmail.com").masked == "h····@gmail.com")
        #expect(AccountIdentity.email("huy@gmail.com").spoken == "Tài khoản Email, bắt đầu bằng h, tên miền gmail.com")
        #expect(AccountIdentity.google(sub: "1234567890").spoken == "Tài khoản Google, kết thúc bằng 7890")
    }

    @Test func emailNeverEntersWithoutSession() {
        var r = AccountRecord()
        r.loggedIn(.email("a@x.com"), expiresAt: nil)
        #expect(r.mode(now: now) == .signedOut && r.identity == nil)
        // Google thì được vào không phiên (AC-79) và giữ gắn máy sau khi mở lại.
        r.loggedIn(.google(sub: "G"), expiresAt: nil)
        #expect(r.mode(now: now) == .noServer && r.identity == .google(sub: "G"))
        #expect(r.showsSignOut(now: now) && r.showsReLogin(now: now))
    }

    @Test func expiredAndLocalOnlyBehaveTheSameForEveryProvider() {
        for id in [AccountIdentity.apple(sub: "S"), .google(sub: "S"), .email("a@x.com")] {
            var r = bound(id)
            #expect(r.mode(now: future) == .expired)
            #expect(r.showsSignOut(now: future) && r.showsReLogin(now: future))
            r.continueLocally()
            #expect(r.mode(now: now) == .localOnly)
            #expect(!r.showsSignOut(now: now) && r.showsReLogin(now: now))
        }
    }

    @Test func authFailureMapping() {
        #expect(AuthFailure.classify(status: nil, code: nil, retryAfter: nil) == .unavailable)
        #expect(AuthFailure.classify(status: 401, code: "otp_invalid", retryAfter: nil) == .otpInvalid)
        #expect(AuthFailure.classify(status: 401, code: "otp_expired", retryAfter: nil) == .otpExpired)
        #expect(AuthFailure.classify(status: 429, code: "rate_limited", retryAfter: 42) == .rateLimited(retryAfter: 42))
        #expect(AuthFailure.classify(status: 429, code: "rate_limited", retryAfter: 0) == .rateLimited(retryAfter: 1))
        #expect(AuthFailure.classify(status: 429, code: "rate_limited", retryAfter: nil) == .rateLimited(retryAfter: 60))
        #expect(AuthFailure.classify(status: 400, code: "invalid_request", retryAfter: nil) == .rejected)
        #expect(AuthFailure.classify(status: 401, code: "invalid_token", retryAfter: nil) == .invalidToken)
        // 4xx lạ không được thành "sai dữ liệu".
        for (status, code) in [(400, "validation_failed"), (400, nil), (401, "unauthorized"), (403, nil), (404, "not_found"), (413, nil)] as [(Int, String?)] {
            let failure = AuthFailure.classify(status: status, code: code, retryAfter: nil)
            #expect(failure == .unavailable)
            #expect(failure.sendLines == [EmailText.sendFailed])
            #expect(failure.verifyLine == EmailText.verifyFailed)
        }
        for code in ["email_unavailable", "google_unavailable", "db_unavailable"] {
            #expect(AuthFailure.classify(status: 503, code: code, retryAfter: nil) == .unavailable)
        }
        #expect(AuthFailure.classify(status: 500, code: nil, retryAfter: nil) == .unavailable)
    }
}
