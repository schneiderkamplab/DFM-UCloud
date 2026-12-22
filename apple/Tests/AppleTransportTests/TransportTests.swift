import CryptoKit
import XCTest
@testable import AppleTransport

final class TransportTests: XCTestCase {
    func testInvalidEnvelope() {
        for data in [Data(), Data("openssh-key-v1\0".utf8) + Data(repeating: 255, count: 4)] {
            let pem = "-----BEGIN OPENSSH PRIVATE KEY-----\n\(data.base64EncodedString())\n-----END OPENSSH PRIVATE KEY-----"
            XCTAssertThrowsError(try identity(pem))
        }
    }

    func testEphemeralECDSA() throws {
        for pem in [P256.Signing.PrivateKey().pemRepresentation,
                    P384.Signing.PrivateKey().pemRepresentation,
                    P521.Signing.PrivateKey().pemRepresentation] {
            XCTAssertNoThrow(try identity(pem))
        }
    }

    func testRejectsForeignOriginsBeforeCreatingTasks() {
        let transport = Transport { _, _, _ in XCTFail("Unexpected event") }
        for (method, url) in [("http", "https://example.invalid/api/jobs"),
                              ("http", "http://cloud.sdu.dk/api/jobs"),
                              ("follow", "wss://example.invalid/api/jobs"),
                              ("follow", "wss://cloud.sdu.dk:1234/api/jobs")] {
            var rejected = false
            transport.handle(method, ["id": 1, "url": url, "text": "fixture"]) { rejected = $0 == nil }
            XCTAssertTrue(rejected)
        }
    }
}
