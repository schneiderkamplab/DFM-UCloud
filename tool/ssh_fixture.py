"""Loopback-only SSH fixture for ssh_fixture_test.dart. Requires asyncssh and tmux."""

import asyncio
import base64
import fcntl
import struct
import termios
import os
from pathlib import Path
import pty
import shutil
import subprocess
import sys
import tempfile

import asyncssh


async def _run(home: str) -> None:
    binary = shutil.which("tmux")
    if not binary:
        raise RuntimeError("Install tmux to run this fixture")
    env = dict(HOME=home, PATH="/usr/bin:/bin", TERM="xterm-256color", SHELL="/bin/sh")
    base = [binary, "-S", str(Path(home) / "server"), "-f", "/dev/null"]

    def tmux(*args: str) -> None:
        subprocess.run(base + list(args), env=env, cwd=home, check=True)

    fmt = "uc-session #{session_id} #{session_activity} #{session_windows} #{session_attached} #{session_name}"

    async def attach(stream):
        # No client-provided text is evaluated as a command.
        if stream.command == f"tmux list-sessions -F '{fmt}'":
            stream.stdout.write(subprocess.check_output(
                base + ["list-sessions", "-F", fmt], env=env, cwd=home))
            stream.exit(0)
            return
        if stream.command is None:
            # A restricted prompt echoes fixture input and recognizes only tmux.
            while True:
                try:
                    line = await stream.stdin.read(4096)
                except asyncssh.TerminalSizeChanged:
                    continue
                if not line:
                    return
                if line.strip() == b"tmux":
                    break
                stream.stdout.write(line)
            command = base + ["attach-session", "-t", "manual"]
        elif stream.command == "tmux new-session -A -s fixture":
            command = base + ["attach-session", "-t", "standard"]
        elif stream.command == "tmux -CC attach-session -t '$0'":
            command = base + ["-CC", "attach-session", "-t", "$0"]
        elif stream.command == "tmux -CC new-session -A -s fixture":
            command = base + ["-CC", "attach-session", "-t", "fixture"]
        else:
            stream.exit(1)
            return
        master, slave = pty.openpty()

        def resize(cols, rows):
            fcntl.ioctl(master, termios.TIOCSWINSZ, struct.pack("HHHH", rows, cols, 0, 0))

        resize(*stream.term_size[:2])
        process = subprocess.Popen(
            command,
            env=env, cwd=home, stdin=slave, stdout=slave, stderr=slave,
        )
        os.close(slave)
        loop = asyncio.get_running_loop()

        def forward():
            try:
                data = os.read(master, 65536)
                if data:
                    stream.stdout.write(data)
                    return
            except OSError:
                pass
            loop.remove_reader(master)
            # Propagate PTY EOF so a detached tmux client ends its SSH channel.
            stream.exit(process.wait(timeout=3))

        loop.add_reader(master, forward)
        try:
            while True:
                try:
                    data = await stream.stdin.read(4096)
                except asyncssh.TerminalSizeChanged as change:
                    resize(change.width, change.height)
                    continue
                if not data:
                    break
                os.write(master, data)
        finally:
            loop.remove_reader(master)
            os.close(master)
            process.terminate()
            process.wait(timeout=3)

    client = (asyncssh.generate_private_key("ssh-rsa", key_size=4096)
              if "--rsa" in sys.argv else asyncssh.generate_private_key("ssh-ed25519"))
    host = asyncssh.generate_private_key("ssh-ed25519")

    class FixtureServer(asyncssh.SSHServer):
        def public_key_auth_supported(self):
            return True

        def validate_public_key(self, username, public_key):
            return username == "fixture" and public_key == client.convert_to_public()

    # Each window echoes synthetic input. Never run shell commands from the client.
    tmux("new-session", "-ds", "fixture", "/bin/cat")
    try:
        tmux("set-option", "-t", "fixture", "default-command", "/bin/cat")
        tmux("new-window", "-t", "fixture", "/bin/cat")
        for name in ("standard", "manual"):
            tmux("new-session", "-ds", name, "/bin/cat")
            tmux("set-option", "-t", name, "default-command", "/bin/cat")
            tmux("set-option", "-t", name, "status-left", "#{session_name}-#{window_index}")
            tmux("set-option", "-t", name, "status-left-length", "24")
        algorithms = {}
        if "--ctr-etm" in sys.argv:
            algorithms = dict(
                encryption_algs=["aes256-ctr", "aes192-ctr", "aes128-ctr"],
                mac_algs=["hmac-sha2-512-etm@openssh.com", "hmac-sha2-256-etm@openssh.com",
                          "hmac-sha2-512", "hmac-sha2-256"],
            )
        async with await asyncssh.create_server(
            FixtureServer, "127.0.0.1", 0, server_host_keys=[host],
            process_factory=attach, encoding=None, line_editor=False, **algorithms,
        ) as server:
            # One ephemeral identity, transferred only over an anonymous pipe.
            if sys.stdout.isatty():
                raise RuntimeError("Launch via the Flutter fixture test")
            identity = base64.b64encode(client.export_private_key()).decode("ascii")
            print(server.sockets[0].getsockname()[1], host.get_fingerprint(), identity, flush=True)
            await asyncio.get_running_loop().run_in_executor(None, sys.stdin.readline)
    finally:
        tmux("kill-server")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory(dir="/tmp") as directory:
        asyncio.run(_run(directory))
