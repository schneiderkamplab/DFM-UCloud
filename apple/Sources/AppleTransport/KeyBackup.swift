import CommonCrypto
import CryptoKit
import Foundation

enum KeyBackup {
    static let prefix = "DFM-SSH-BACKUP-1:"

    static func process(_ input: String, passphrase: String, decrypt: Bool) throws -> String {
        guard (12...1024).contains(passphrase.utf8.count) else { throw TransportError.key }
        var salt = [UInt8](repeating: 0, count: 16)
        let box: AES.GCM.SealedBox?
        if decrypt {
            guard input.utf8.count <= 24576, input.hasPrefix(prefix),
                  let data = Data(base64Encoded: String(input.dropFirst(prefix.count))),
                  data.count > 44 else { throw TransportError.key }
            salt = Array(data.prefix(16))
            box = try AES.GCM.SealedBox(combined: data.dropFirst(16))
        } else {
            guard input.utf8.count <= 16384,
                  SecRandomCopyBytes(kSecRandomDefault, 16, &salt) == errSecSuccess else {
                throw TransportError.key
            }
            box = nil
        }
        var raw = [UInt8](repeating: 0, count: 32)
        defer { raw.resetBytes(in: 0..<32) }
        let status = passphrase.withCString { password in
            CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), password, passphrase.utf8.count,
                                  salt, salt.count, CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256),
                                  600_000, &raw, 32)
        }
        guard status == kCCSuccess else { throw TransportError.key }
        let key = SymmetricKey(data: raw)
        let aad = Data(prefix.utf8)
        if let box {
            let bytes = try AES.GCM.open(box, using: key, authenticating: aad)
            guard let text = String(data: bytes, encoding: .utf8) else { throw TransportError.key }
            return text
        }
        guard let data = try AES.GCM.seal(Data(input.utf8), using: key, authenticating: aad).combined
        else { throw TransportError.key }
        return prefix + (Data(salt) + data).base64EncodedString()
    }
}
