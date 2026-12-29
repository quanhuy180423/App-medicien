#if DEBUG
import Foundation
import MedicineCore
import Security

/// Đăng nhập thử Debug (-fakeAppleSub): ký identity token bằng khoá thử của backend/tests/keys/k1.pem.
/// Backend phải chạy APP_ENV=dev với JWKS của khoá này (xem backend/README.md). Không có trong Release.
enum FakeApple {
    static let sub: String? = LaunchArgument.value("-fakeAppleSub", in: ProcessInfo.processInfo.arguments)

    private static let keyBase64 = "MIIEpQIBAAKCAQEAsz3GNfz1vdxT0znWo7k4pvD0W3k7wGQegY8MywpcCAXPcz+1Quw7o3SnNBKGuu3otab7a7FUWoZagdpfcp5ir7dKMD3loaiCmSPgVSFvFKXkn/SnTWSeF13U3OXalzedF2VUMwUjVmpTaUsV432DS44AeCZ7sApl7DyeRY//t1pcyvFudlSYwm/BmcRI0MwWnrF3adHkknoFHrY1WZNV6eRnVW4OLm5/zQL0Xtr+53PoYKVOt4s9AOXv833uP30zvyBqFc63GZKt01O5X4cVf5ynUeHs+Y5MI2Mfx9NAh/32IEeBFuTW05MIf5X2rlLa7Vt7iC/z2ejbXsFswuyAOQIDAQABAoIBAQCHnxI+/2whgHictoLF1vwatO7v18dyR08d0NNpPilsmJjjJy1LudtWTonFSM9Q2XrfF73dOowNAuOwpT7bRyR8uD8WSX9a1loa7Z5sS6P1B6D5tvBwCtXj8EeD7Rd8m8PtU+plwFmApWr/nKSvQOT7YjLQtq2YAgYkvak0EUT3wc6I9STWa2k8k0LYOfMp1oRrA2sj+qZDB346qMYqmLq4XGdz72sTW438InD8nv6z0iqMNBEkEOvb6oOjFAi7hXLnibv+8vaalUCPZLk6/XJv0hj9z6gAURmNqcnPtS5sWFoVbrgUBgnLGHBUvvcXbTlcjVTUAQKsEwupMqftmEQBAoGBAOgJmClQcJCUCEK8m9Aukj/JOLR7xD47MQPcuN2hn13kyNXHACGgsj11meHcXAlL6L4p9otmZ6wC+MAO769qom6QP3f1yBnAy5RrYAIljhMda66fPBvS9hOBCyyjvk//DVqZ8RC0gqyWz3dNthOAP4VPmffgVuZrjjalN4ciS9dZAoGBAMXAZoSrjtTIePf1hWu1MdtJUehKBRbLBS7swDwM9GqU1lmnlkzaBi4F9sneCcX0ASCENeQBZeUjEFtKjGiWn9fDXuS9gmI3p9beMC0ZWi58Wi9b+cVr7qHqQDRt1CYnzs+y0F7RSNapCrW9Tty5i4jxf8HORLAbfyzJkmYnGbPhAoGBAKzy+cdRfZVFwSJ9EmYJUFja0rkzxwHbfJ00V1ZasT562Hb+7MojzLaigSAn7zG+squK+4jLu1oqnN4KQ/yrroZaXfQ77fnECfmGTvlKpKr6sthlN5hFlcTT2lBbe+6EXJ+7PkMFSKD7h4eVFLFUVgQ3YLuxKxRz9nwkiU7f8UeBAoGAFuDBe4vVhGyFAjrXarSVxgbfgP4/RHnMabdeLhRZmpMJkWnAC7gVivGJsaUMgGhQURC6o1w+C5pY5Bbl05vJdk7WBaSfFvnVYxhlfnI2arZcQKplZR+thfHx557lMlzcok7PqIiR4rO/13LFUufsarV10Fgqvi0QM4BGfab8ZEECgYEAr/wE3vDUQ3aHVprvRK29iLa2jU2lb8It9CKgOW8tILVG+GcMTOWFQtBomWnLsa4ChAjCy+b2WrF34BX6IgsBtkX7JzfCiDWMEeIQh+UjjC+Up5WLReiQLVcA8k5itiFqCxbrKXO81MQXwi3sp2JtG2tHrekRnY+rG2JsYH1nNAw="

    static func identityToken(sub: String, nonce: String) -> String {
        signedToken(issuer: "https://appleid.apple.com", audience: Bundle.main.bundleIdentifier ?? "", sub: sub, nonce: nonce)
    }

    fileprivate static func signedToken(issuer: String, audience: String, sub: String, nonce: String) -> String {
        let header: [String: Any] = ["alg": "RS256", "kid": "k1", "typ": "JWT"]
        let claims: [String: Any] = [
            "iss": issuer,
            "aud": audience,
            "exp": Int(Date().timeIntervalSince1970) + 600,
            "sub": sub,
            "nonce": nonce,
        ]
        let signingInput = b64url(json(header)) + "." + b64url(json(claims))
        return signingInput + "." + b64url(sign(Data(signingInput.utf8)))
    }

    private static func json(_ object: [String: Any]) -> Data {
        try! JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
    }

    private static func sign(_ data: Data) -> Data {
        let attrs: [String: Any] = [kSecAttrKeyType as String: kSecAttrKeyTypeRSA, kSecAttrKeyClass as String: kSecAttrKeyClassPrivate]
        var error: Unmanaged<CFError>?
        guard let key = SecKeyCreateWithData(Data(base64Encoded: keyBase64)! as CFData, attrs as CFDictionary, &error),
              let sig = SecKeyCreateSignature(key, .rsaSignatureMessagePKCS1v15SHA256, data as CFData, &error) else {
            fatalError("Ký token thử thất bại: \(String(describing: error))")
        }
        return sig as Data
    }

    private static func b64url(_ data: Data) -> String {
        data.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }
}

/// Đăng nhập Google thử Debug (-fakeGoogleSub, AC-77): cùng khoá thử. `aud` = client ID trong cấu hình build;
/// chưa cấu hình thì dùng giá trị thử dưới đây (backend dev đặt GOOGLE_CLIENT_ID giống vậy).
enum FakeGoogle {
    static let sub: String? = LaunchArgument.value("-fakeGoogleSub", in: ProcessInfo.processInfo.arguments)

    static func identityToken(sub: String, nonce: String) -> String {
        let audience = GoogleSignIn.clientID.isEmpty ? "medicine-dev.apps.googleusercontent.com" : GoogleSignIn.clientID
        return FakeApple.signedToken(issuer: "https://accounts.google.com", audience: audience, sub: sub, nonce: nonce)
    }
}
#endif
