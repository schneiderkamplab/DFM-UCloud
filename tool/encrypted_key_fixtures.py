"""Ephemeral interoperability input for encrypted_key_test.dart, via a pipe only."""

import json
import secrets
import sys

from cryptography.hazmat.primitives import serialization as encoding
from cryptography.hazmat.primitives.asymmetric import ec, ed25519, rsa


def _fixtures():
    password = secrets.token_hex(12) + " ø "
    for key in (ed25519.Ed25519PrivateKey.generate(),
                ec.generate_private_key(ec.SECP256R1()),
                ec.generate_private_key(ec.SECP384R1()),
                ec.generate_private_key(ec.SECP521R1()),
                rsa.generate_private_key(65537, 4096)):
        public = key.public_key().public_bytes(encoding.Encoding.OpenSSH,
                                              encoding.PublicFormat.OpenSSH)
        for fmt in (encoding.PrivateFormat.OpenSSH, encoding.PrivateFormat.PKCS8,
                    encoding.PrivateFormat.TraditionalOpenSSL):
            if fmt == encoding.PrivateFormat.TraditionalOpenSSL and isinstance(key, ed25519.Ed25519PrivateKey):
                continue
            protected = key.private_bytes(encoding.Encoding.PEM, fmt,
                                          encoding.BestAvailableEncryption(password.encode()))
            yield [public.decode(), str(fmt), protected.decode(), password]


if __name__ == "__main__":
    if sys.stdout.isatty():
        sys.exit("Run this only through the Dart fixture test")
    json.dump(list(_fixtures()), sys.stdout)
