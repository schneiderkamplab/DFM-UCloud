"""Regression cases for Apple release checks, including stripped Mach-O data."""
import struct
import unittest
from pathlib import Path
from tempfile import TemporaryDirectory
from unittest.mock import Mock, patch

from apple_engine import audit_app, audit_binary


class PackagingTest(unittest.TestCase):
    def test_python_script_in_ios_assets(self):
        with TemporaryDirectory() as directory:
            app = Path(directory)
            assets = app / "Frameworks/App.framework/flutter_assets/assets"
            assets.mkdir(parents=True)
            for name in ("drive_index.py", "drive_index.py.txt"):
                with self.subTest(name=name):
                    script = assets / name
                    script.touch()
                    with self.assertRaisesRegex(ValueError, "Python script"):
                        audit_app(app, "ios")
                    script.unlink()


class CryptoAuditTest(unittest.TestCase):
    @patch("apple_engine.subprocess.check_output", return_value="")
    def test_stripped(self, nm):
        binary = Mock()
        for marker in (b"OxychromaticBlowfishSwatDynamite", b"OrpheanBeholderScryDoubt",
                       b"bcrypt_pbkdf", b"Blowfish_encipher",
                       struct.pack("<4I", 0xd1310ba6, 0x98dfb5ac, 0x2ffd72db, 0xd01adfb7)):
            with self.subTest(marker=marker):
                binary.read_bytes.return_value = b"before" + marker + b"after"
                with self.assertRaisesRegex(ValueError, "Blowfish"):
                    audit_binary(binary)
        nm.assert_not_called()

    @patch("apple_engine.subprocess.check_output")
    def test_parser_label_and_implementation_symbols(self, nm):
        binary = Mock()
        binary.read_bytes.return_value = b"openssh-key-v1\0bcrypt\0"
        nm.return_value = "_CCCryptorUpdate"
        audit_binary(binary)
        for symbol in ("_Blowfish_initstate", "_blf_enc", "_bcrypt_hash", "_BF_encrypt"):
            nm.return_value = symbol
            with self.assertRaisesRegex(ValueError, "Bundled crypto"):
                audit_binary(binary)


if __name__ == "__main__":
    unittest.main()
