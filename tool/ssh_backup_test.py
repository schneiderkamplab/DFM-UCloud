"""Synthetic backup recovery tests. No disk keys or network access."""

import base64
import hashlib
import secrets
import unittest

from cryptography.exceptions import InvalidTag
from cryptography.hazmat.primitives import serialization as encoding
from cryptography.hazmat.primitives.asymmetric import ec, ed25519, rsa
from cryptography.hazmat.primitives.ciphers.aead import AESGCM

import ssh_backup


class Recovery(unittest.TestCase):
    def test_roundtrip(self):
        phrase = secrets.token_hex(16).encode()
        for identity, fmt in (
            (ec.generate_private_key(ec.SECP256R1()), encoding.PrivateFormat.PKCS8),
            (ed25519.Ed25519PrivateKey.generate(), encoding.PrivateFormat.OpenSSH),
            (rsa.generate_private_key(65537, 4096), encoding.PrivateFormat.OpenSSH),
        ):
            pem = identity.private_bytes(encoding.Encoding.PEM, fmt, encoding.NoEncryption()).strip()
            salt, nonce = secrets.token_bytes(16), secrets.token_bytes(12)
            key = hashlib.pbkdf2_hmac("sha256", phrase, salt, 600_000)
            prefix = b"DFM-SSH-BACKUP-1:"
            box = AESGCM(key).encrypt(nonce, pem, prefix)
            backup = prefix + base64.b64encode(salt + nonce + box)
            result = ssh_backup._convert(backup, phrase)
            with self.assertRaises((ValueError, TypeError)):
                encoding.load_ssh_private_key(result, None)
            self.assertEqual(encoding.load_ssh_private_key(result, phrase).public_key(),
                             identity.public_key())
            with self.assertRaises(InvalidTag):
                ssh_backup._convert(backup, phrase + b"!")


if __name__ == "__main__":
    unittest.main()
