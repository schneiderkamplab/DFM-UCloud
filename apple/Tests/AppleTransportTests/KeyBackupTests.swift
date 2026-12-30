import XCTest
@testable import AppleTransport

final class KeyBackupTests: XCTestCase {
    func testBackup() throws {
        let phrase = "fixture-only 🦊"
        let input = "synthetic input"
        let reference = "DFM-SSH-BACKUP-1:AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaG0Rt16PY8iqOZDfUyezz70w5DdTWQtrmARaB07QApLo="
        XCTAssertEqual(try KeyBackup.process(reference, passphrase: phrase, decrypt: true), input)
        let backup = try KeyBackup.process(input, passphrase: phrase, decrypt: false)
        XCTAssertFalse(backup.contains(input))
        XCTAssertEqual(try KeyBackup.process(backup, passphrase: phrase, decrypt: true), input)
        XCTAssertThrowsError(try KeyBackup.process(backup, passphrase: phrase + "!", decrypt: true))
    }
}
