import Foundation
import Testing
@testable import MedicineCore

@Suite struct EmailFlowTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func emailSyntaxFollowsAC57() {
        for ok in ["huy@example.com", "  HuY@Example.COM  ", "a@b.c", "a.b+c@sub.example.vn", "é@ex.com"] {
            #expect(EmailAddress.isValid(ok), "\(ok)")
        }
        for bad in ["", "   ", "abc", "a@b", "a@.com", "a@b.", "a@b..c", "@b.com", "a@", "a@@b.com", "a@b@c.com", "a b@example.com", "a@exa mple.com", "a\t@b.com", "a@b.c\u{7}d"] {
            #expect(!EmailAddress.isValid(bad), "\(bad)")
        }
    }

    @Test func emailLengthLimitsCountUnicodeScalarsOfNormalizedForm() {
        let local64 = String(repeating: "a", count: 64)
        #expect(EmailAddress.isValid("\(local64)@b.co"))
        #expect(!EmailAddress.isValid("\(local64)a@b.co"))
        // 254 ký tự sau chuẩn hoá (thô có khoảng trắng đầu/cuối thì 256) hợp lệ; 255 thì không.
        let domain = String(repeating: "b", count: 254 - 2 - 3) + ".co"  // "a@" + domain = 254
        #expect("a@\(domain)".count == 254)
        #expect(EmailAddress.isValid("  a@\(domain)  "))
        #expect(!EmailAddress.isValid("a@b\(domain)"))
        // Đếm ký tự, không đếm byte: 249 chữ "é" ở phần sau + "a@" + ".c"... giữ 254 ký tự nhưng hơn 254 byte.
        let accented = "a@" + String(repeating: "é", count: 249) + ".co"
        #expect(accented.count == 254 && accented.utf8.count > 254)
        #expect(EmailAddress.isValid(accented))
        #expect(!EmailAddress.isValid(accented + "é"))
    }

    @Test func codeKeepsOnlyFirstSixAsciiDigits() {
        #expect(OTPCode.sanitized("12a 3-4") == "1234")
        #expect(OTPCode.sanitized("123 456") == "123456")
        #expect(OTPCode.sanitized("1234567890") == "123456")
        #expect(OTPCode.sanitized("12-34-56") == "123456")
        #expect(OTPCode.sanitized("١٢٣٤٥٦") == "")
        #expect(OTPCode.sanitized("") == "")
        #expect(OTPCode.isComplete("012345") && !OTPCode.isComplete("12345") && !OTPCode.isComplete(""))
    }

    @Test func walksChooseEmailCodeAndBack() {
        var f = EmailFlow()
        #expect(f.step == .choose)
        f.openEmail()
        #expect(f.step == .email)
        f.back()
        #expect(f.step == .choose)
        f.openEmail()
        f.emailInput = "  Huy@Example.COM "
        f.codeSent(now: now)
        #expect(f.step == .code)
        #expect(f.sentEmail == "huy@example.com")
        #expect(f.sentDisplay == "Huy@Example.COM")
        // "Quay lại" không có ở màn mã.
        f.back()
        #expect(f.step == .code)
        f.changeEmail()
        #expect(f.step == .email && f.emailInput == "  Huy@Example.COM ")
    }

    @Test func countdownIsAbsoluteTimeNotATicker() {
        var f = EmailFlow(step: .email, emailInput: "a@b.co")
        #expect(f.secondsUntilResend(now: now) == 0)
        f.codeSent(now: now)
        #expect(f.secondsUntilResend(now: now) == 60)
        #expect(f.secondsUntilResend(now: now.addingTimeInterval(0.2)) == 60)
        #expect(f.secondsUntilResend(now: now.addingTimeInterval(20)) == 40)
        #expect(f.secondsUntilResend(now: now.addingTimeInterval(59.5)) == 1)
        #expect(f.secondsUntilResend(now: now.addingTimeInterval(60)) == 0)
        #expect(f.secondsUntilResend(now: now.addingTimeInterval(500)) == 0)
    }

    @Test func resumeCodeKeepsCountdownAndNeedsSameEmailAfterNormalizing() {
        var f = EmailFlow(step: .email, emailInput: "huy@example.com")
        #expect(!f.canResumeCode)
        f.codeSent(now: now)
        f.setCode("123")
        f.changeEmail()
        #expect(f.canResumeCode)
        f.emailInput = " HUY@example.com "
        #expect(f.canResumeCode)
        f.emailInput = "khac@example.com"
        #expect(!f.canResumeCode)
        f.resumeCode()
        #expect(f.step == .email)
        f.emailInput = "HUY@example.com"
        f.resumeCode()
        #expect(f.step == .code)
        #expect(f.secondsUntilResend(now: now.addingTimeInterval(10)) == 50)
        #expect(f.codeInput == "123")
    }

    @Test func resendClearsCodeAndRestartsCountdown() {
        var f = EmailFlow(step: .email, emailInput: "a@b.co")
        f.codeSent(now: now)
        f.setCode("12ab34")
        #expect(f.codeInput == "1234")
        f.codeResent(now: now.addingTimeInterval(61))
        #expect(f.codeInput == "")
        #expect(f.secondsUntilResend(now: now.addingTimeInterval(61)) == 60)
        #expect(f.step == .code)
    }

    @Test func retryHintSwitchesToMinutesAbove90Seconds() {
        #expect(EmailText.retryHint(seconds: 1) == "Thử lại sau 1 giây.")
        #expect(EmailText.retryHint(seconds: 0) == "Thử lại sau 1 giây.")
        #expect(EmailText.retryHint(seconds: 90) == "Thử lại sau 90 giây.")
        #expect(EmailText.retryHint(seconds: 91) == "Thử lại sau khoảng 2 phút.")
        #expect(EmailText.retryHint(seconds: 100) == "Thử lại sau khoảng 2 phút.")
        #expect(EmailText.retryHint(seconds: 3600) == "Thử lại sau khoảng 60 phút.")
        #expect(EmailText.retryHint(seconds: 3601) == "Thử lại sau khoảng 61 phút.")
    }

    @Test func failuresMapToDesignText() {
        #expect(AuthFailure.unavailable.sendLines == ["Chưa gửi được mã. Hãy kiểm tra kết nối rồi thử lại."])
        #expect(AuthFailure.rejected.sendLines == ["Email chưa đúng. Hãy kiểm tra lại."])
        #expect(AuthFailure.rateLimited(retryAfter: 42).sendLines == ["Bạn thử quá nhiều lần. Hãy đợi một lúc rồi thử lại.", "Thử lại sau 42 giây."])
        #expect(AuthFailure.otpInvalid.verifyLine == "Mã chưa đúng. Hãy kiểm tra lại.")
        #expect(AuthFailure.rejected.verifyLine == "Mã chưa đúng. Hãy kiểm tra lại.")
        #expect(AuthFailure.otpExpired.verifyLine == "Mã đã hết hạn hoặc không còn dùng được. Hãy bấm Gửi lại mã.")
        #expect(AuthFailure.unavailable.verifyLine == "Chưa xác nhận được. Hãy kiểm tra kết nối rồi thử lại.")
    }
}
