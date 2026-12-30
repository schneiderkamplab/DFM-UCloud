"""Convert a .ucssh backup to passphrase-protected OpenSSH using cryptography."""

import argparse
import base64
import getpass
import hashlib
import os
from pathlib import Path
import warnings

from cryptography.exceptions import InvalidTag, UnsupportedAlgorithm
from cryptography.hazmat.primitives import serialization
from cryptography.hazmat.primitives.ciphers.aead import AESGCM

_PREFIX = b"DFM-SSH-BACKUP-1:"


def _convert(backup: bytes, password: bytes) -> bytes:
    if not backup.startswith(_PREFIX) or len(backup) > 24576 or not password:
        raise ValueError
    data = base64.b64decode(backup[len(_PREFIX):], validate=True)
    if len(data) <= 44:
        raise ValueError
    key = hashlib.pbkdf2_hmac("sha256", password, data[:16], 600_000)
    pem = AESGCM(key).decrypt(data[16:28], data[28:], _PREFIX)
    loader = (serialization.load_ssh_private_key if pem.startswith(b"-----BEGIN OPENSSH")
              else serialization.load_pem_private_key)
    identity = loader(pem + b"\n", password=None)
    return identity.private_bytes(
        serialization.Encoding.PEM,
        serialization.PrivateFormat.OpenSSH,
        serialization.BestAvailableEncryption(password),
    )


def _main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("backup", type=Path)
    parser.add_argument("destination", type=Path)
    args = parser.parse_args()
    warnings.simplefilter("error", getpass.GetPassWarning)
    try:
        with args.backup.open("rb") as source:
            backup = source.read(24577)
        password = getpass.getpass("Backup passphrase: ").encode()
        encrypted = _convert(backup, password)
        flags = os.O_WRONLY | os.O_CREAT | os.O_EXCL | getattr(os, "O_BINARY", 0)
        with os.fdopen(os.open(args.destination, flags, 0o600), "wb") as target:
            target.write(encrypted)
    except FileExistsError:
        parser.error("Choose a new destination. Existing files are never replaced.")
    except (ValueError, TypeError, InvalidTag, UnsupportedAlgorithm, OSError,
            getpass.GetPassWarning, EOFError):
        parser.error("Check the backup, passphrase, interactive terminal and file permissions.")


if __name__ == "__main__":
    _main()
