"""Run native Apple SSH against an isolated, one-shot loopback fixture."""

import socket
import subprocess
import sys
import threading
from pathlib import Path


def main():
    with socket.socket() as listener:
        listener.bind(("127.0.0.1", 0))
        listener.listen(1)
        port = listener.getsockname()[1]
        with subprocess.Popen(
            [sys.executable, Path(__file__).with_name("ssh_fixture.py"),
             *(flag for flag in ("--rsa", "--ctr-etm") if flag in sys.argv[2:])],
            stdin=subprocess.PIPE, stdout=subprocess.PIPE,
        ) as server:
            try:
                line = server.stdout.readline()
                if not line:
                    raise RuntimeError("SSH fixture unavailable")

                def provide():
                    with listener.accept()[0] as client:
                        client.sendall(line)

                threading.Thread(target=provide, daemon=True).start()
                subprocess.run([
                    "flutter", "test", "-d", sys.argv[1],
                    f"--dart-define=FIXTURE_PORT={port}",
                    *(["--dart-define=FIXTURE_RSA=true"] if "--rsa" in sys.argv[2:] else []),
                    *(["--dart-define=UCLOUD_DISPOSABLE_DEVICE=true"]
                      if "--disposable" in sys.argv[2:] else []),
                    "integration_test/apple_ssh_test.dart", "-r", "expanded"
                ], check=True, timeout=900)
            finally:
                server.stdin.close()


if __name__ == "__main__":
    main()
