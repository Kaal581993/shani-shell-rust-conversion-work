#!/usr/bin/env python3
"""A minimal VNC (RFB 3.8) client for the harness: what a remote viewer does,
without a display of its own.

    vnc-client.py grab HOST PORT OUT.ppm [--seconds N]
        ask for whole frames for N seconds (default 4) and save the last one
    vnc-client.py click HOST PORT X Y
        move the remote pointer to X,Y and click the left button
    vnc-client.py key HOST PORT KEYSYM
        press and release one key (an X keysym number, e.g. 0xff1b Escape)

Security type None only: the harness starts the server without a password on
127.0.0.1. Raw encoding only, 32-bit true colour. Exit 0 on success, 1 with a
message on stderr otherwise.
"""
import socket
import struct
import sys
import time


def _recv(sock, n):
    buf = b""
    while len(buf) < n:
        chunk = sock.recv(n - len(buf))
        if not chunk:
            raise ConnectionError("the server closed the connection")
        buf += chunk
    return buf


def connect(host, port):
    sock = socket.create_connection((host, port), timeout=10)
    version = _recv(sock, 12)
    if not version.startswith(b"RFB "):
        raise ConnectionError(f"not a VNC server: {version!r}")
    sock.sendall(b"RFB 003.008\n")
    count = _recv(sock, 1)[0]
    if count == 0:
        (n,) = struct.unpack(">I", _recv(sock, 4))
        raise ConnectionError("refused: " + _recv(sock, n).decode(errors="replace"))
    types = list(_recv(sock, count))
    if 1 not in types:
        raise ConnectionError(f"the server wants a password (security types {types})")
    sock.sendall(b"\x01")
    (result,) = struct.unpack(">I", _recv(sock, 4))
    if result != 0:
        raise ConnectionError("security handshake failed")
    sock.sendall(b"\x01")  # ClientInit: shared
    width, height = struct.unpack(">HH", _recv(sock, 4))
    _recv(sock, 16)  # the server's pixel format: we set our own
    (name_len,) = struct.unpack(">I", _recv(sock, 4))
    _recv(sock, name_len)
    # SetPixelFormat: 32 bpp, depth 24, little endian, true colour, r16 g8 b0
    sock.sendall(struct.pack(">BxxxBBBBHHHBBBxxx", 0, 32, 24, 0, 1, 255, 255, 255, 16, 8, 0))
    # SetEncodings: Raw only
    sock.sendall(struct.pack(">BxHi", 2, 1, 0))
    return sock, width, height


def grab(host, port, out, seconds=4.0):
    sock, width, height = connect(host, port)
    frame = bytearray(width * height * 4)
    end = time.monotonic() + seconds
    updates = 0
    while time.monotonic() < end:
        sock.sendall(struct.pack(">BBHHHH", 3, 0, 0, 0, width, height))
        kind = _recv(sock, 1)[0]
        if kind == 2:  # Bell
            continue
        if kind == 3:  # ServerCutText
            _recv(sock, 3)
            (n,) = struct.unpack(">I", _recv(sock, 4))
            _recv(sock, n)
            continue
        if kind == 1:  # SetColourMapEntries (not asked for)
            _first, n = struct.unpack(">xHH", _recv(sock, 5))
            _recv(sock, n * 6)
            continue
        if kind != 0:
            raise ConnectionError(f"unexpected message {kind}")
        _recv(sock, 1)
        (rects,) = struct.unpack(">H", _recv(sock, 2))
        for _ in range(rects):
            x, y, w, h, enc = struct.unpack(">HHHHi", _recv(sock, 12))
            if enc != 0:
                if enc == -223:  # DesktopSize: the screen changed size
                    width, height = w, h
                    frame = bytearray(width * height * 4)
                    continue
                raise ConnectionError(f"unexpected encoding {enc}")
            data = _recv(sock, w * h * 4)
            for row in range(h):
                start = ((y + row) * width + x) * 4
                frame[start:start + w * 4] = data[row * w * 4:(row + 1) * w * 4]
        updates += 1
    sock.close()
    with open(out, "wb") as f:
        f.write(b"P6 %d %d 255\n" % (width, height))
        rgb = bytearray(width * height * 3)
        rgb[0::3] = frame[2::4]
        rgb[1::3] = frame[1::4]
        rgb[2::3] = frame[0::4]
        f.write(rgb)
    print(f"{width}x{height} {updates} updates -> {out}")


def click(host, port, x, y):
    sock, _w, _h = connect(host, port)
    for mask in (0, 1, 0):
        sock.sendall(struct.pack(">BBHH", 5, mask, x, y))
        time.sleep(0.08)
    sock.close()


def key(host, port, keysym):
    sock, _w, _h = connect(host, port)
    for down in (1, 0):
        sock.sendall(struct.pack(">BBxxI", 4, down, keysym))
        time.sleep(0.08)
    sock.close()


def main(argv):
    try:
        if len(argv) >= 5 and argv[1] == "grab":
            secs = float(argv[argv.index("--seconds") + 1]) if "--seconds" in argv else 4.0
            grab(argv[2], int(argv[3]), argv[4], secs)
        elif len(argv) == 6 and argv[1] == "click":
            click(argv[2], int(argv[3]), int(argv[4]), int(argv[5]))
        elif len(argv) == 5 and argv[1] == "key":
            key(argv[2], int(argv[3]), int(argv[4], 0))
        else:
            print(__doc__, file=sys.stderr)
            return 2
    except (OSError, ConnectionError) as exc:
        print(f"vnc-client: {exc}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
