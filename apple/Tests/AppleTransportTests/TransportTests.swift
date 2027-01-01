import CryptoKit
import XCTest
@testable import AppleTransport

final class TransportTests: XCTestCase {
    func testScanCheckpoint() {
        let transport = Transport { _, _, _ in XCTFail("Unexpected event") }
        let done = expectation(description: "Scan checkpoint round trip")
        let key = Data(repeating: 3, count: 32).base64EncodedString()
        let input = Data("synthetic folder".utf8).base64EncodedString()
        transport.handle("sealScan", ["id": 1, "key": key, "data": input]) { box in
            guard let box = box as? String else { XCTFail("Missing checkpoint"); done.fulfill(); return }
            XCTAssertNotEqual(box, input)
            transport.handle("openScan", ["id": 2, "key": key, "data": box]) { data in
                XCTAssertEqual(data as? String, input)
                done.fulfill()
            }
        }
        wait(for: [done], timeout: 5)
    }

    func testDeviceTransfer() throws {
        let pem = P256.Signing.PrivateKey().pemRepresentation
        let receiver = KeyReceiver()
        let box = try KeyReceiver.seal(pem, for: receiver.pairing)
        XCTAssertTrue(try receiver.open(box) == pem)
        XCTAssertThrowsError(try KeyReceiver().open(box))
        XCTAssertThrowsError(try receiver.open(String(box.dropLast(8)) + "AAAAAAAA"))
        XCTAssertThrowsError(try KeyReceiver.seal("invalid", for: receiver.pairing))
        XCTAssertThrowsError(try KeyReceiver.seal(pem, for: "wrong"))
        XCTAssertThrowsError(try KeyReceiver.seal(pem, for: KeyReceiver.request + Data(count: 32).base64EncodedString()))
    }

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

    func testModelTransportRejectsUnsafeRequests() {
        let transport = Transport { _, _, _ in XCTFail("Unexpected event") }
        for (url, headers) in [("http://example.invalid/v1/models", [:]),
                                ("https://example.invalid/api/jobs", [:]),
                                ("https://example.invalid/v1/models?key=fixture", [:]),
                                ("https://example.invalid/v1/models", ["Project": "test"])] {
            var rejected = false
            transport.handle("model", ["id": 1, "url": url, "headers": headers]) { rejected = $0 == nil }
            XCTAssertTrue(rejected)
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
