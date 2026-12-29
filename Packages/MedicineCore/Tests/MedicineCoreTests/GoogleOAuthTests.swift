import Foundation
import Testing
@testable import MedicineCore

struct GoogleOAuthTests {
    private let oauth = GoogleOAuth(clientID: "123-abc.apps.googleusercontent.com", nonce: "n1", state: "s1", verifier: "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk")!

    @Test func unconfiguredClientIDIsRejected() {
        for id in ["", "$(GOOGLE_CLIENT_ID)", "abc", ".apps.googleusercontent.com"] {
            #expect(GoogleOAuth(clientID: id, nonce: "n", state: "s", verifier: "v") == nil)
        }
    }

    @Test func authorizationURLCarriesPKCEStateNonce() {
        let items = URLComponents(url: oauth.authorizationURL, resolvingAgainstBaseURL: false)!.queryItems!
        let q = Dictionary(uniqueKeysWithValues: items.map { ($0.name, $0.value!) })
        #expect(oauth.callbackScheme == "com.googleusercontent.apps.123-abc")
        #expect(q["redirect_uri"] == "com.googleusercontent.apps.123-abc:/oauth2redirect")
        #expect(q["state"] == "s1" && q["nonce"] == "n1" && q["code_challenge_method"] == "S256")
        // Ví dụ trong RFC 7636, phụ lục B.
        #expect(q["code_challenge"] == "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM")
    }

    @Test func callbackChecksState() {
        func result(_ query: String) -> GoogleOAuth.Callback {
            oauth.callback(URL(string: "com.googleusercontent.apps.123-abc:/oauth2redirect?\(query)")!)
        }
        #expect(result("state=s1&code=4%2Fxy") == .code("4/xy"))
        #expect(result("state=other&code=x") == .failed)
        #expect(result("code=x") == .failed)
        #expect(result("state=s1") == .failed)
        #expect(result("state=s1&error=access_denied") == .cancelled)
        #expect(result("state=s1&error=invalid_scope") == .failed)
    }

    @Test func tokenBodyIsFormEncoded() {
        let body = String(decoding: oauth.tokenBody(code: "4/x+y&z"), as: UTF8.self)
        #expect(body.contains("code=4%2Fx%2By%26z&"))
        #expect(body.contains("grant_type=authorization_code"))
    }

    @Test func subjectFromIDToken() {
        let payload = Data(#"{"sub":"g-123"}"#.utf8).base64EncodedString().replacingOccurrences(of: "=", with: "")
        #expect(GoogleOAuth.subject(ofIDToken: "h.\(payload).s") == "g-123")
        #expect(GoogleOAuth.subject(ofIDToken: "h.\(payload)") == nil)
        #expect(GoogleOAuth.subject(ofIDToken: "h.!!!.s") == nil)
    }
}
