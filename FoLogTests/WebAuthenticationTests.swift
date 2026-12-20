import XCTest
import CryptoKit
@testable import FoLog

final class WebAuthenticationTests: XCTestCase {
    private func challenge() throws -> WebAuthenticationChallenge {
        try WebAuthenticationChallenge(privateKey: P256.KeyAgreement.PrivateKey(rawRepresentation: Data(repeating: 0, count: 31) + Data([1])), state: "11111111-1111-1111-1111-11111111111122222222-2222-2222-2222-222222222222")
    }
    private let callback = "folog://auth/callback?state=11111111-1111-1111-1111-11111111111122222222-2222-2222-2222-222222222222#eyJrZXkiOiJCSGFDY1hrRmZWOVIyLVpiUXBwRTdoX1o1RDlNZDU1RU0zcVRjTTFyLXJsRkp4ak1ObEo5ZVJvWlJUMmJUZUZGNmtjemlKZ0VKekNmZklXdEVEcG9zN1EiLCJib3giOiJNNGlNaHNjZHk4Yl9yS21nWkc3SEZfQjFKd2hJcXA1U2Q2azZJeW1KZGxxV1plWnFmZlBRRnVjSmVzMEIxT2VUUDQwSGVWRURSS2hQYlBnOEN2RkppNEV0Vlg0Sm5vLTQxTkpzdllfRTFsb3JpZk8zRm9oSXpkcUYzbF9kMjduLWxWLXppd2MtaXEySXhKMzkxV25saVpVdFkxTTdoOEI2Nm44cE96enZQamtEeGJ3S1JLcTVJdS1jUlBHdV81TnZZd1ZvWVpsclB4a1FjTk9SSlRrVG5weEdIbl93eHR4ZjJhOHVva2NZSHFybTF3In0"
    func testDecryptsBrowserWebCryptoFixture() throws {
        let data = try challenge().decrypt(XCTUnwrap(URL(string: callback)))
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(object["access_token"] as? String, "fixture-access-token")
        XCTAssertEqual(object["refresh_token"] as? String, "fixture-refresh-token")
        XCTAssertFalse(callback.contains("fixture-access-token"))
        XCTAssertFalse(callback.contains("fixture-refresh-token"))
    }
    func testRejectsWrongAttemptRouteAndExpiredCallback() throws {
        let challenge = try challenge()
        for invalid in [callback.replacingOccurrences(of: "folog:", with: "https:"), callback.replacingOccurrences(of: "auth/callback", with: "invite/callback"), callback.replacingOccurrences(of: "?state=", with: "?state=other&state="), callback.replacingOccurrences(of: "?state=", with: "?extra=x&state="), callback.replacingOccurrences(of: "auth/callback", with: "attacker@auth/callback")] {
            XCTAssertThrowsError(try challenge.decrypt(XCTUnwrap(URL(string: invalid))))
        }
        XCTAssertThrowsError(try WebAuthenticationChallenge().decrypt(XCTUnwrap(URL(string: callback))))
        XCTAssertThrowsError(try challenge.decrypt(XCTUnwrap(URL(string: callback)), now: challenge.createdAt.addingTimeInterval(601)))
    }
    func testTamperedCiphertextIsRejected() throws {
        var parts = try XCTUnwrap(URLComponents(string: callback))
        let envelopeData = try XCTUnwrap(Data(base64URL: try XCTUnwrap(parts.fragment)))
        var envelope = try XCTUnwrap(JSONSerialization.jsonObject(with: envelopeData) as? [String: String])
        var box = try XCTUnwrap(Data(base64URL: try XCTUnwrap(envelope["box"])))
        box[13] ^= 1; envelope["box"] = box.base64URL
        parts.fragment = try JSONSerialization.data(withJSONObject: envelope).base64URL
        XCTAssertThrowsError(try challenge().decrypt(XCTUnwrap(parts.url)))
    }
    func testLoginURLContainsOnlyPublicAttemptValues() throws {
        let challenge = try challenge()
        let url = try challenge.url(base: XCTUnwrap(URL(string: "https://folog-auth-itaru372s-projects.vercel.app/")), reauthenticating: true)
        let parts = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false))
        XCTAssertEqual(Set(parts.queryItems?.map(\.name) ?? []), ["state", "key", "mode", "lang"])
        XCTAssertEqual(parts.queryItems?.first(where: { $0.name == "mode" })?.value, "reauth")
        XCTAssertTrue(["en", "ja"].contains(parts.queryItems?.first(where: { $0.name == "lang" })?.value ?? ""))
        let jaURL = try challenge.url(base: XCTUnwrap(URL(string: "https://folog-auth-itaru372s-projects.vercel.app/")), reauthenticating: false, language: "ja")
        XCTAssertEqual(URLComponents(url: jaURL, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "lang" })?.value, "ja")
        let frFallback = try challenge.url(base: XCTUnwrap(URL(string: "https://folog-auth-itaru372s-projects.vercel.app/")), reauthenticating: false, language: "fr")
        XCTAssertEqual(URLComponents(url: frFallback, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "lang" })?.value, "en")
        XCTAssertThrowsError(try challenge.url(base: XCTUnwrap(URL(string: "http://example.com")), reauthenticating: false))
        XCTAssertThrowsError(try challenge.url(base: XCTUnwrap(URL(string: "https://example.com/?redirect=evil")), reauthenticating: false))
    }
}
