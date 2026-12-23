import CryptoKit
import Foundation

// Only the receiving device retains the ephemeral private key. No network,
// clipboard or persistent pairing state. Both public keys bind the AES key.
struct KeyReceiver {
    typealias Agreement = Curve25519.KeyAgreement
    private let secret = Agreement.PrivateKey()
    private let started = ProcessInfo.processInfo.systemUptime
    static let request = "DFM-SSH-PAIR-1:"
    static let response = "DFM-SSH-BOX-1:"
    var pairing: String { Self.request + secret.publicKey.rawRepresentation.base64EncodedString() }

    private static func derive(_ local: Agreement.PrivateKey, _ remote: Agreement.PublicKey,
                               sender: Data, recipient: Data) throws -> SymmetricKey {
        try local.sharedSecretFromKeyAgreement(with: remote).hkdfDerivedSymmetricKey(
            using: SHA256.self, salt: Data(response.utf8), sharedInfo: sender + recipient,
            outputByteCount: 32)
    }

    static func seal(_ pem: String, for pairing: String) throws -> String {
        guard pairing.hasPrefix(request), pairing.utf8.count == request.count + 44,
              let recipient = Data(base64Encoded: String(pairing.dropFirst(request.count))),
              recipient.count == 32, recipient.base64EncodedString() == pairing.dropFirst(request.count),
              pem.utf8.count <= 8192 else { throw TransportError.key }
        _ = try identity(pem)
        let local = Agreement.PrivateKey()
        let sender = local.publicKey.rawRepresentation
        let key = try derive(local, Agreement.PublicKey(rawRepresentation: recipient),
                             sender: sender, recipient: recipient)
        let sealed = try AES.GCM.seal(Data(pem.utf8), using: key)
        guard let combined = sealed.combined else { throw TransportError.key }
        return response + (sender + combined).base64EncodedString()
    }

    func open(_ box: String) throws -> String {
        guard ProcessInfo.processInfo.systemUptime - started < 180,
              box.hasPrefix(Self.response), box.utf8.count <= 11018,
              let data = Data(base64Encoded: String(box.dropFirst(Self.response.count))),
              data.count > 60, data.count <= 8252 else { throw TransportError.key }
        let sender = data.prefix(32)
        let key = try Self.derive(secret, Agreement.PublicKey(rawRepresentation: sender),
                                  sender: sender, recipient: secret.publicKey.rawRepresentation)
        let bytes = try AES.GCM.open(AES.GCM.SealedBox(combined: data.dropFirst(32)), using: key)
        guard let pem = String(data: bytes, encoding: .utf8) else { throw TransportError.key }
        _ = try identity(pem)
        return pem
    }
}
