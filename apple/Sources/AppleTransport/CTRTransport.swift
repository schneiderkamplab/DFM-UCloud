import CommonCrypto
import CryptoKit
import Foundation
import NIOCore
import NIOSSH

/// OpenSSH AES-128-CTR with HMAC-SHA-256 Encrypt-then-MAC. Only used
/// when neither of the preferred AES-GCM schemes can be negotiated.
final class CTRTransport: NIOSSHTransportProtection {
    static let cipherName = "aes128-ctr"
    static let macName: String? = "hmac-sha2-256-etm@openssh.com"
    static let cipherBlockSize = kCCBlockSizeAES128
    static let keySizes = ExpectedKeySizes(ivSize: 16, encryptionKeySize: 16, macKeySize: 32)
    let macBytes = SHA256.byteCount
    let lengthEncrypted = false
    private var inbound: Direction
    private var outbound: Direction

    init(initialKeys keys: NIOSSHSessionKeys) throws {
        inbound = try Direction(keys.inboundEncryptionKey, keys.initialInboundIV, keys.inboundMACKey)
        outbound = try Direction(keys.outboundEncryptionKey, keys.initialOutboundIV, keys.outboundMACKey)
    }

    func updateKeys(_ newKeys: NIOSSHSessionKeys) throws {
        let next = try CTRTransport(initialKeys: newKeys)
        inbound = next.inbound
        outbound = next.outbound
    }

    // OpenSSH EtM keeps the packet length in cleartext.
    func decryptFirstBlock(_ source: inout ByteBuffer) throws {}

    func decryptAndVerifyRemainingPacket(_ source: inout ByteBuffer, sequenceNumber: UInt32) throws -> ByteBuffer {
        let bodySize = source.readableBytes - 4 - macBytes
        guard bodySize >= Self.cipherBlockSize, bodySize.isMultiple(of: Self.cipherBlockSize),
              source.getInteger(at: source.readerIndex, as: UInt32.self) == UInt32(bodySize),
              let packet = source.readSlice(length: bodySize + 4),
              let tag = source.readBytes(length: macBytes),
              HMAC<SHA256>.isValidAuthenticationCode(tag, authenticating: authenticatedBytes(packet, sequenceNumber),
                                                       using: inbound.macKey)
        else { throw TransportError.invalid }

        let plain = try inbound.transform(packet)
        guard let padding = plain.first, padding >= 4, Int(padding) + 1 < bodySize
        else { throw TransportError.invalid }
        return ByteBuffer(bytes: plain.dropFirst().dropLast(Int(padding)))
    }

    func encryptPacket(_ destination: inout ByteBuffer, sequenceNumber: UInt32) throws {
        let encrypted = try outbound.transform(destination)
        destination.setBytes(encrypted, at: destination.readerIndex + 4)
        let tag = HMAC<SHA256>.authenticationCode(for: authenticatedBytes(destination, sequenceNumber),
                                                   using: outbound.macKey)
        destination.writeBytes(tag)
    }

    private func authenticatedBytes(_ packet: ByteBuffer, _ sequenceNumber: UInt32) -> Data {
        var bytes = withUnsafeBytes(of: sequenceNumber.bigEndian) { Data($0) }
        bytes.append(contentsOf: packet.readableBytesView)
        return bytes
    }

    // The CTR stream continues across packets until SSH rekeys.
    private final class Direction {
        let macKey: SymmetricKey
        private let cryptor: CCCryptorRef

        init(_ key: SymmetricKey, _ iv: [UInt8], _ macKey: SymmetricKey) throws {
            guard iv.count == 16, key.bitCount == 128, macKey.bitCount == 256 else { throw TransportError.invalid }
            self.macKey = macKey
            var ref: CCCryptorRef?
            let status = key.withUnsafeBytes { bytes in
                CCCryptorCreateWithMode(CCOperation(kCCEncrypt), CCMode(kCCModeCTR), CCAlgorithm(kCCAlgorithmAES),
                                        CCPadding(ccNoPadding), iv, bytes.baseAddress, bytes.count, nil, 0, 0,
                                        CCModeOptions(kCCModeOptionCTR_BE), &ref)
            }
            guard status == kCCSuccess, let ref else { throw TransportError.invalid }
            cryptor = ref
        }

        deinit { CCCryptorRelease(cryptor) }

        func transform(_ packet: ByteBuffer) throws -> [UInt8] {
            let size = packet.readableBytes - 4
            guard size >= 16, size.isMultiple(of: 16) else { throw TransportError.invalid }
            var output = [UInt8](repeating: 0, count: size)
            var written = 0
            let status = packet.withUnsafeReadableBytes { bytes in
                CCCryptorUpdate(cryptor, bytes.baseAddress?.advanced(by: 4), size, &output, size, &written)
            }
            guard status == kCCSuccess, written == size else { throw TransportError.invalid }
            return output
        }
    }
}
