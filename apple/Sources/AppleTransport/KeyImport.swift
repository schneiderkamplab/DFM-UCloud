import CommonCrypto
import CryptoKit
import Foundation

/// Only called on explicit import. Key signing still uses Security/CryptoKit.
enum KeyImport {
    static func decrypt(_ args: [String: Any]) throws -> String {
        guard let password = args["password"] as? String, (1...4096).contains(password.utf8.count),
              let kdf = args["kdf"] as? String, let cipher = args["cipher"] as? String,
              let count = args["rounds"] as? String, let rounds = UInt32(count),
              let sizeText = args["size"] as? String, let size = Int(sizeText), [16,24,32].contains(size),
              let salt = decode(args, "salt"), (1...128).contains(salt.count),
              let iv = decode(args, "iv"), let input = decode(args, "input"),
              (1...16384).contains(input.count), ["cbc","3des"].contains(cipher)
        else { throw TransportError.key }
        let triple = cipher == "3des"
        guard (!triple || size == 24), iv.count == (triple ? 8 : 16) else { throw TransportError.key }
        var material = [UInt8](repeating: 0, count: size)
        defer { material.resetBytes(in: 0..<size) }
        if kdf == "legacy" {
            // Traditional OpenSSL PEM uses EVP_BytesToKey with MD5.
            var block = Data()
            var offset = 0
            while offset < size {
                block = Data(Insecure.MD5.hash(data: block + Data(password.utf8) + salt))
                let end = min(offset + block.count, size)
                material.replaceSubrange(offset..<end, with: block.prefix(end - offset))
                offset = end
            }
        } else {
            let prfs = ["sha1": kCCPRFHmacAlgSHA1, "sha224": kCCPRFHmacAlgSHA224,
                        "sha256": kCCPRFHmacAlgSHA256, "sha384": kCCPRFHmacAlgSHA384,
                        "sha512": kCCPRFHmacAlgSHA512]
            guard let prf = prfs[kdf], (1...2000000).contains(rounds),
                  CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), password, password.utf8.count,
                                       salt, salt.count, CCPseudoRandomAlgorithm(prf), rounds,
                                       &material, size) == kCCSuccess else { throw TransportError.key }
        }
        var ref: CCCryptorRef?
        let status = CCCryptorCreateWithMode(CCOperation(kCCDecrypt),
            CCMode(kCCModeCBC),
            CCAlgorithm(triple ? kCCAlgorithm3DES : kCCAlgorithmAES),
            CCPadding(ccPKCS7Padding), iv, material, size,
            nil, 0, 0, CCModeOptions(0), &ref)
        guard status == kCCSuccess, let ref else { throw TransportError.key }
        defer { CCCryptorRelease(ref) }
        let capacity = input.count + 16
        var output = [UInt8](repeating: 0, count: capacity)
        defer { output.resetBytes(in: 0..<capacity) }
        var written = 0, final = 0
        guard CCCryptorUpdate(ref, input, input.count, &output, capacity, &written) == kCCSuccess,
              output.withUnsafeMutableBytes({ ptr in
                  CCCryptorFinal(ref, ptr.baseAddress?.advanced(by: written), capacity - written, &final)
              }) == kCCSuccess else { throw TransportError.key }
        return Data(output.prefix(written + final)).base64EncodedString()
    }

    private static func decode(_ args: [String: Any], _ field: String) -> [UInt8]? {
        guard let value = args[field] as? String, value.count <= 24576,
              let bytes = Data(base64Encoded: value) else { return nil }
        return Array(bytes)
    }
}
