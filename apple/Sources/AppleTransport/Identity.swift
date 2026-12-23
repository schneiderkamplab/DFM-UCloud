import CryptoKit
import Foundation
import NIOSSH

enum TransportError: Error { case key, host, auth, invalid }

struct SSHIdentity {
    let publicLine: String
    let offer: NIOSSHUserAuthenticationOffer.Offer
    static func native(_ key: NIOSSHPrivateKey) -> Self {
        .init(publicLine: String(openSSHPublicKey: key.publicKey), offer: .privateKey(.init(privateKey: key)))
    }
}

/// Decode a single unencrypted OpenSSH identity. Never accept a
/// different public key, encrypted envelope, or partially parsed key.
struct Envelope {
    var bytes: Data
    mutating func take(_ n: Int) throws -> Data {
        guard bytes.count >= n else { throw TransportError.key }
        defer { bytes.removeFirst(n) }
        return bytes.prefix(n)
    }
    mutating func number() throws -> Int {
        try take(4).reduce(0) { ($0 << 8) | Int($1) }
    }
    mutating func field() throws -> Data {
        let n = try number()
        return try take(n)
    }

    mutating func read() throws -> SSHIdentity {
        guard try take(15) == Data("openssh-key-v1\0".utf8),
              try field() == Data("none".utf8), try field() == Data("none".utf8),
              try field().isEmpty, try number() == 1 else { throw TransportError.key }
        let blob = try field()
        var pub = Envelope(bytes: blob)
        var body = Envelope(bytes: try field())
        let name = try pub.field()
        guard bytes.isEmpty, body.bytes.count % 8 == 0,
              try body.number() == body.number(), try body.field() == name else { throw TransportError.key }
        let result: SSHIdentity
        if name == Data("ssh-rsa".utf8) {
            result = try body.rsa(blob: blob, pub: &pub)
        } else if name == Data("ssh-ed25519".utf8) {
            result = try body.ed25519(pub: &pub)
        } else { throw TransportError.key }
        _ = try body.field() // comment
        guard body.bytes.count <= 8,
              body.bytes.enumerated().allSatisfy({ $0.offset + 1 == Int($0.element) })
        else { throw TransportError.key }
        return result
    }

    private mutating func ed25519(pub: inout Envelope) throws -> SSHIdentity {
        let expected = try pub.field()
        guard pub.bytes.isEmpty, try field() == expected else { throw TransportError.key }
        let raw = try field()
        guard raw.count == 64, raw.suffix(32) == expected else { throw TransportError.key }
        let key = try Curve25519.Signing.PrivateKey(rawRepresentation: raw.prefix(32))
        guard key.publicKey.rawRepresentation == expected else { throw TransportError.key }
        return .native(.init(ed25519Key: key))
    }
}

func identity(_ pem: String) throws -> SSHIdentity {
    guard pem.utf8.count <= 16384 else { throw TransportError.key }
    let lines = pem.split(whereSeparator: { $0.isNewline })
    if lines.first == "-----BEGIN OPENSSH PRIVATE KEY-----",
       lines.last == "-----END OPENSSH PRIVATE KEY-----",
       let bytes = Data(base64Encoded: lines.dropFirst().dropLast().joined()) {
        var envelope = Envelope(bytes: bytes)
        return try envelope.read()
    }
    if let key = try? P256.Signing.PrivateKey(pemRepresentation: pem) { return .native(.init(p256Key: key)) }
    if let key = try? P384.Signing.PrivateKey(pemRepresentation: pem) { return .native(.init(p384Key: key)) }
    if let key = try? P521.Signing.PrivateKey(pemRepresentation: pem) { return .native(.init(p521Key: key)) }
    throw TransportError.key
}
