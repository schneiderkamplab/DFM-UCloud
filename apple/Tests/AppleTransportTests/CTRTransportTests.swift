import CryptoKit
import NIOCore
import NIOSSH
import XCTest
@testable import AppleTransport

final class CTRTransportTests: XCTestCase {
    // Loop back into the opposite direction using disposable matching keys.
    private func keys() -> NIOSSHSessionKeys {
        let key = SymmetricKey(size: .bits128)
        let mac = SymmetricKey(size: .bits256)
        let iv = Array(repeating: UInt8(0), count: 16)
        return .init(initialInboundIV: iv, initialOutboundIV: iv,
                     inboundEncryptionKey: key, outboundEncryptionKey: key,
                     inboundMACKey: mac, outboundMACKey: mac)
    }

    private func packet() -> ByteBuffer {
        var buffer = ByteBuffer()
        buffer.writeInteger(UInt32(16))
        buffer.writeInteger(UInt8(8))
        buffer.writeString("fixture")
        buffer.writeRepeatingByte(0, count: 8)
        return buffer
    }

    func testStreamAndRekey() throws {
        let transport = try CTRTransport(initialKeys: keys())
        for seq: UInt32 in 0..<4 {
            if seq == 2 { try transport.updateKeys(keys()) }
            var buffer = packet()
            try transport.encryptPacket(&buffer, sequenceNumber: seq)
            XCTAssertEqual(buffer.readableBytes, 52)
            let payload = try transport.decryptAndVerifyRemainingPacket(&buffer, sequenceNumber: seq)
            XCTAssertEqual(payload, ByteBuffer(string: "fixture"))
            XCTAssertEqual(buffer.readableBytes, 0)
        }
    }

    func testRejectsUnauthenticatedPacket() throws {
        let transport = try CTRTransport(initialKeys: keys())
        var buffer = packet()
        try transport.encryptPacket(&buffer, sequenceNumber: 7)
        var wrongSequence = buffer
        XCTAssertThrowsError(try transport.decryptAndVerifyRemainingPacket(&wrongSequence, sequenceNumber: 8))
        var damaged = buffer
        damaged.setInteger(damaged.getInteger(at: 6, as: UInt8.self)! ^ 1, at: 6)
        XCTAssertThrowsError(try transport.decryptAndVerifyRemainingPacket(&damaged, sequenceNumber: 7))
        XCTAssertNoThrow(try transport.decryptAndVerifyRemainingPacket(&buffer, sequenceNumber: 7))
    }
}
