"""macOS fixture only. Exercise the real sandbox and ssh-keygen without a keychain."""
import json
from pathlib import Path
import plistlib
import subprocess
import tempfile
import unittest

from cryptography.hazmat.primitives import serialization
from encrypted_key_fixtures import _fixtures

_ROOT = Path(__file__).resolve().parents[1]
_DRIVER = """
import Foundation
enum TransportError: Error { case key }
let rows = try JSONDecoder().decode([[String]].self, from: FileHandle.standardInput.readDataToEndOfFile())
var result = [String]()
for row in rows {
    let pem = row[0].trimmingCharacters(in: .newlines)
    guard (try? SystemOpenSSH.unlock(pem, password: "wrong-" + row[1])) == nil else { exit(1) }
    result.append(try SystemOpenSSH.unlock(pem, password: row[1]))
}
FileHandle.standardOutput.write(try JSONEncoder().encode(result))
"""


class SystemImportTest(unittest.TestCase):
    def test_protected_openssh(self):
        rows = [row for row in _fixtures() if "OpenSSH" in row[1]]
        self.assertEqual(len(rows), 5)
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            app = root / "Probe.app"
            exe = app / "Contents/MacOS/Probe"
            exe.parent.mkdir(parents=True)
            (app / "Contents/Info.plist").write_bytes(plistlib.dumps({
                "CFBundleExecutable": exe.name, "CFBundlePackageType": "APPL",
                "CFBundleIdentifier": "dk.sdu.ucloudFixture.probe"}))
            driver = root / "main.swift"
            driver.write_text(_DRIVER)
            subprocess.run(["swiftc", driver, _ROOT / "apple/Sources/AppleTransport/SystemOpenSSH.swift",
                            "-o", exe], check=True)
            subprocess.run(["codesign", "--sign", "-", "--entitlements",
                            _ROOT / "macos/Runner/Release.entitlements", app], check=True)
            result = subprocess.run([exe], input=json.dumps([row[2:] for row in rows]).encode(),
                                    capture_output=True, check=True, timeout=60, start_new_session=True)
            keys = json.loads(result.stdout)
            self.assertEqual(len(keys), len(rows))
            for row, key in zip(rows, keys):
                identity = serialization.load_ssh_private_key(key.encode(), password=None)
                public = identity.public_key().public_bytes(serialization.Encoding.OpenSSH,
                                                            serialization.PublicFormat.OpenSSH)
                self.assertTrue(public.decode() == row[0])


if __name__ == "__main__":
    unittest.main()
