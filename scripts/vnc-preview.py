"""A single synthetic desktop on loopback for the isolated macOS UI test."""
import socket
import struct
import sys
from pathlib import Path

with socket.socket() as listener:
    listener.bind(("127.0.0.1", 0))
    listener.listen(1)
    listener.settimeout(180)
    Path(sys.argv[1]).write_text(str(listener.getsockname()[1]))
    client, _ = listener.accept()

with client, client.makefile("rb") as stream:
    client.settimeout(15)
    banner = b"RFB 003.008\n"
    client.sendall(banner)
    assert stream.read(12) == banner
    client.sendall(bytes([1, 2]))
    assert stream.read(1) == b"\x02"
    client.sendall(bytes(range(16)))
    assert stream.read(16) == bytes.fromhex("f35af7d084395d2d628b50d1a94b55f7")
    client.sendall(bytes(4))
    assert stream.read(1) == b"\x01"  # shared
    width, height = 960, 600
    pixel = struct.pack(">4B3H3B3x", 32, 24, 0, 1, 255, 255, 255, 0, 8, 16)
    client.sendall(struct.pack(">HH", width, height) + pixel + bytes(4))
    assert stream.read(20) == bytes(4) + pixel
    msg, count = struct.unpack(">BxH", stream.read(4))
    assert msg == 2 and 0 in struct.unpack(f">{count}i", stream.read(4 * count))
    request = struct.pack(">BBHHHH", 3, 0, 0, 0, width, height)
    assert stream.read(10) == request
    header = struct.pack(">BxHHHHHi", 0, 1, 0, 0, width, height, 0)
    row = b"".join(bytes([20 + x // 6, 90, 172, 0]) for x in range(width))
    client.sendall(header + row * height)
    typed = []
    while True:
        kind = stream.read(1)
        if not kind:
            break
        if kind == b"\x03":
            assert stream.read(9) == b"\x01" + request[2:]
        elif kind == b"\x04":
            down, symbol = struct.unpack(">BxxI", stream.read(7))
            if symbol == ord("x"):
                typed.append(down)
                if not down:
                    break
        elif kind == b"\x05":
            assert len(stream.read(5)) == 5
        else:
            raise AssertionError("Unexpected VNC message")
    assert typed == [1, 0]
    print("Verified VNC frame, shared login, input and server-initiated disconnect")
