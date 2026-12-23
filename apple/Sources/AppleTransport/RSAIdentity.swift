import BigInt
import Foundation
import NIOSSH
import Security

// Import the components of an existing OpenSSH private key into Security.
// Only format conversion uses BigUInt. Security performs all signing.
private struct RSASigner: @unchecked Sendable {
    let key: SecKey
    func sign(_ message: [UInt8]) throws -> [UInt8] {
        guard let bytes = SecKeyCreateSignature(key, .rsaSignatureMessagePKCS1v15SHA512,
                                                 Data(message) as CFData, nil) as Data?,
              bytes.count == 512 else { throw TransportError.key }
        return Array(bytes)
    }
}

private func der(_ tag: UInt8, _ bytes: Data) -> Data {
    let n = bytes.count
    let size: [UInt8] = n < 128 ? [UInt8(n)] : n < 256 ? [129, UInt8(n)] : [130, UInt8(n >> 8), UInt8(n & 255)]
    return Data([tag] + size) + bytes
}

private func integer(_ value: BigUInt) -> Data {
    var bytes = value.serialize()
    if bytes.isEmpty || bytes.first! >= 128 { bytes.insert(0, at: bytes.startIndex) }
    return der(2, bytes)
}

extension Envelope {
    private mutating func positive() throws -> BigUInt {
        let data = try field()
        guard let first = data.first, first < 128, data.count <= 513,
              first != 0 || (data.dropFirst().first ?? 0) >= 128 else { throw TransportError.key }
        return BigUInt(Data(data))
    }

    mutating func rsa(blob: Data, pub: inout Envelope) throws -> SSHIdentity {
        let n = try positive(), e = try positive(), d = try positive()
        let coefficient = try positive(), p = try positive(), q = try positive()
        guard try pub.positive() == e, try pub.positive() == n, pub.bytes.isEmpty,
              n.bitWidth == 4096, e > 1, e.bitWidth <= 32, d < n,
              p > 2, q > 2, p != q, p * q == n, coefficient < p,
              (q * coefficient) % p == 1 else { throw TransportError.key }
        // PKCS#1 also stores the reduced private exponents omitted by OpenSSH.
        let fields: [BigUInt] = [0, n, e, d, p, q, d % (p - 1), d % (q - 1), coefficient]
        let bytes = der(48, fields.reduce(into: Data()) { $0.append(integer($1)) })
        let attributes: [CFString: Any] = [kSecAttrKeyType: kSecAttrKeyTypeRSA,
                                          kSecAttrKeyClass: kSecAttrKeyClassPrivate]
        guard let key = SecKeyCreateWithData(bytes as CFData, attributes as CFDictionary, nil),
              SecKeyGetBlockSize(key) == 512, let publicKey = SecKeyCopyPublicKey(key),
              SecKeyCopyExternalRepresentation(publicKey, nil) as Data? == der(48, integer(n) + integer(e))
        else { throw TransportError.key }
        let signer = RSASigner(key: key)
        let check = Data(UUID().uuidString.utf8)
        let signature = try signer.sign(Array(check))
        guard SecKeyVerifySignature(publicKey, .rsaSignatureMessagePKCS1v15SHA512,
                                    check as CFData, Data(signature) as CFData, nil)
        else { throw TransportError.key }
        return SSHIdentity(publicLine: "ssh-rsa " + blob.base64EncodedString(),
                           offer: .rsaSHA512(publicBlob: Array(blob), sign: { try signer.sign($0) }))
    }
}
