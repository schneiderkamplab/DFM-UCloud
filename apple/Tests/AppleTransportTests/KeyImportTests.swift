import XCTest
@testable import AppleTransport

final class KeyImportTests: XCTestCase {
    // Independent Python cryptography vectors over 48 sequential bytes.
    func testImportCiphers() throws {
        let cases = [
            ("legacy", "cbc", "32", "EBESExQVFhc=", "EBESExQVFhcYGRobHB0eHw==",
             "74MCKfX39+7D69jjPotGboQmPmdDAqQY9RGJ8tuUpwvn1g570H+hgBTSMNzu9TODy0voEdmgOnh5UFrgvO8qpA=="),
            ("legacy", "3des", "24", "EBESExQVFhc=", "EBESExQVFhc=",
             "TIad9SN8L5pBlDpSx0YFxmiaiiHkSsu9I56p/pDZAd+BMlLPft/pjj2XOfyj7xgrMZyiDJVIgc8="),
            ("sha256", "cbc", "32", "AAECAwQFBgcICQoLDA0ODw==", "EBESExQVFhcYGRobHB0eHw==",
             "CCKPo/2anh7xhxFfQsOGFoN7ju3a0Q//vFMRvrlHozQKCGOfB2rntkeoKMzuW6w3KDMGvdXCMSJoWUr2WVUIoA=="),
            ("sha1", "cbc", "32", "AAECAwQFBgcICQoLDA0ODw==", "EBESExQVFhcYGRobHB0eHw==",
             "V0goQZrRh7gFDvg6Ila8Y5VWa3w90NO+3HG1XlHCVucODUFw8aOc+MRfahxDqAJnT1q3PeG1GQfNylhUDE6f7g=="),
            ("sha512", "cbc", "32", "AAECAwQFBgcICQoLDA0ODw==", "EBESExQVFhcYGRobHB0eHw==",
             "sNog2ye/ZF5sxRwp/Tbz/rmSA0sjCmkh3SDB9UxSW/H5iLusZy5x6t51V0XZ3HEFSbO+jVylYXWaTqHm1FAXIg==")
        ]
        for (kdf, mode, size, salt, iv, input) in cases {
            let args = ["password": "fixture ø ", "kdf": kdf, "cipher": mode, "size": size,
                        "salt": salt, "iv": iv, "rounds": "4", "input": input]
            XCTAssertEqual(try KeyImport.decrypt(args), Data(0..<48).base64EncodedString(), kdf + mode)
        }
    }
}
