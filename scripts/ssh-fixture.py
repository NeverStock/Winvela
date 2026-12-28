"""Disposable loopback SSH/SFTP fixture. Echo bytes without running a shell."""
import asyncio
import os
from pathlib import Path
import sys

import asyncssh

sandbox = Path(sys.argv[1])
root = sandbox / "remote"
client_keys = set()
echo_delay = float(os.environ.get("WINVELA_TEST_SSH_ECHO_MS", "0")) / 1000


def client_key(name, passphrase=None, algorithm="ssh-ed25519"):
    key = asyncssh.generate_private_key(algorithm)
    client_keys.add(key.public_data)
    # Generate fresh OpenSSH keys for this fixture, outside the SFTP root.
    data = key.export_private_key("openssh", passphrase, cipher_name="aes256-ctr")
    fd = os.open(sandbox / name, os.O_WRONLY | os.O_EXCL | os.O_CREAT, 0o600)
    with os.fdopen(fd, "wb") as stream:
        stream.write(data)


class Server(asyncssh.SSHServer):
    def connection_requested(self, dest_host, dest_port, orig_host, orig_port):
        target = sandbox / "vnc-port"
        if dest_host != "127.0.0.1" or not target.is_file() or str(dest_port) != target.read_text():
            return False
        (sandbox / "vnc-forwarded").touch()
        return True

    def begin_auth(self, username):
        if username == "vnc-unit":
            return True
        # No login or password is recorded. An early call indicates the client
        # attempted authentication before the test accepted the host key.
        with (sandbox / "auth").open("ab") as counter:
            counter.write(b"+")
        return True

    def password_auth_supported(self):
        return True

    def validate_password(self, username, password):
        return username in ("unit", "vnc-unit") and password == "sample"

    def public_key_auth_supported(self):
        return True

    def validate_public_key(self, username, key):
        return username == "unit" and key.public_data in client_keys


async def echo(process):
    if process.command or process.term_type != "xterm-256color":
        process.exit(1)
        return
    process.stdout.write(b"Winvela SSH ready\r\n")
    while True:
        try:
            data = await process.stdin.read(8192)
        except asyncssh.TerminalSizeChanged as size:
            process.stdout.write(f"{size.width}x{size.height}\r\n".encode())
            continue
        if not data:
            break
        if echo_delay:
            await asyncio.sleep(echo_delay)
        process.stdout.write(data)
        await process.stdout.drain()
    process.exit(0)


class Files(asyncssh.SFTPServer):
    def __init__(self, channel):
        super().__init__(channel, chroot=os.fsencode(root))

    def symlink(self, oldpath, newpath):
        raise asyncssh.SFTPPermissionDenied("Test files only")

    async def write(self, file_obj, offset, data):
        await asyncio.sleep(0.002)
        return super().write(file_obj, offset, data)

    async def read(self, file_obj, offset, size):
        # Keep the cancellation case in progress long enough to observe it.
        if os.path.basename(os.fsdecode(file_obj.name)) == "cancel.bin":
            await asyncio.sleep(0.01)
        return super().read(file_obj, offset, size)


async def main():
    root.mkdir()
    (root / "folder").mkdir()
    (root / "hello.txt").write_bytes(b"Welcome to Winvela!\n")
    (sandbox / "auth").touch()
    client_key("client")
    client_key("client-locked", "fixture phrase")
    client_key("client-rsa", algorithm="ssh-rsa")
    client_key("client-ecdsa", algorithm="ecdsa-sha2-nistp256")
    key = asyncssh.generate_private_key("ssh-ed25519")
    # Keep the host key in memory only. Neither system SSH nor user SSH
    # configuration participates in this test.
    async with asyncssh.listen("127.0.0.1", 0, server_factory=Server, config=None,
                               server_host_keys=[key], process_factory=echo,
                               sftp_factory=Files, encoding=None, line_editor=False,
                               allow_scp=False, login_timeout=30) as listener:
        (sandbox / "info.tmp").write_text(
            f"{listener.get_port()} {key.get_fingerprint('sha256')}\n")
        (sandbox / "info.tmp").rename(sandbox / "info")
        await listener.wait_closed()


asyncio.run(main())
