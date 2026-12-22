import CryptoKit
import Foundation
import NIOSSH

enum TransportError: Error { case key, host, auth, invalid }

/// Decode a single unencrypted OpenSSH Ed25519 identity. Never accept a
/// different public key, encrypted envelope, or partially parsed key.
private struct Envelope {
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

    mutating func read() throws -> NIOSSHPrivateKey {
        let name = Data("ssh-ed25519".utf8)
        guard try take(15) == Data("openssh-key-v1\0".utf8),
              try field() == Data("none".utf8), try field() == Data("none".utf8),
              try field().isEmpty, try number() == 1 else { throw TransportError.key }
        var pub = Envelope(bytes: try field())
        var body = Envelope(bytes: try field())
        guard bytes.isEmpty, try pub.field() == name,
              try body.number() == body.number(), try body.field() == name else { throw TransportError.key }
        let expected = try pub.field()
        guard pub.bytes.isEmpty, try body.field() == expected else { throw TransportError.key }
        let raw = try body.field()
        _ = try body.field() // comment
        guard raw.count == 64, raw.suffix(32) == expected, body.bytes.count <= 8,
              body.bytes.enumerated().allSatisfy({ $0.offset + 1 == Int($0.element) })
        else { throw TransportError.key }
        let key = try Curve25519.Signing.PrivateKey(rawRepresentation: raw.prefix(32))
        guard key.publicKey.rawRepresentation == expected else { throw TransportError.key }
        return NIOSSHPrivateKey(ed25519Key: key)
    }
}

func identity(_ pem: String) throws -> NIOSSHPrivateKey {
    let lines = pem.split(whereSeparator: { $0.isNewline })
    if lines.first == "-----BEGIN OPENSSH PRIVATE KEY-----",
       lines.last == "-----END OPENSSH PRIVATE KEY-----",
       let bytes = Data(base64Encoded: lines.dropFirst().dropLast().joined()) {
        var envelope = Envelope(bytes: bytes)
        return try envelope.read()
    }
    if let key = try? P256.Signing.PrivateKey(pemRepresentation: pem) { return .init(p256Key: key) }
    if let key = try? P384.Signing.PrivateKey(pemRepresentation: pem) { return .init(p384Key: key) }
    if let key = try? P521.Signing.PrivateKey(pemRepresentation: pem) { return .init(p521Key: key) }
    throw TransportError.key
}
