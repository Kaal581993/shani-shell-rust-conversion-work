#!/usr/bin/env python3
"""gamma - inverted colours (and night light's warmth with them) on every
output, through wlr-gamma-control. niri has no colour matrix, so inversion is a
reversed gamma ramp: every channel runs from bright to dark. The ramps hold
while this runs; niri puts the normal ones back when it exits.

    gamma.py [--invert] [--temp KELVIN]     runs until stopped
    gamma.py --check                        prints {"supported": bool, "outputs": N}

Only one program can hold an output's gamma: Services/NightLight runs this
instead of wlsunset while colours are inverted, passing the warmth it wants.
"""
from __future__ import annotations

import array
import json
import math
import os
import signal
import socket
import struct
import sys


def _kelvin_rgb(k: float) -> tuple[float, float, float]:
    """A colour temperature as channel factors (6500 K is white) - the usual
    black-body fit (Tanner Helland), scaled so the brightest channel is 1."""
    t = max(1000.0, min(40000.0, k)) / 100.0
    r = 255.0 if t <= 66 else 329.698727446 * ((t - 60) ** -0.1332047592)
    g = (99.4708025861 * math.log(t) - 161.1195681661) if t <= 66 else 288.1221695283 * ((t - 60) ** -0.0755148492)
    b = 255.0 if t >= 66 else (0.0 if t <= 19 else 138.5177312231 * math.log(t - 10) - 305.0447927307)
    rgb = [max(0.0, min(255.0, c)) / 255.0 for c in (r, g, b)]
    top = max(rgb) or 1.0
    return rgb[0] / top, rgb[1] / top, rgb[2] / top


def ramps(size: int, invert: bool, kelvin: float) -> bytes:
    """Three uint16 ramps (red, green, blue), as set_gamma wants them."""
    white = _kelvin_rgb(kelvin) if kelvin < 6500 else (1.0, 1.0, 1.0)
    out = array.array("H")
    for factor in white:
        for i in range(size):
            v = i / (size - 1) if size > 1 else 1.0
            if invert:
                v = 1.0 - v
            out.append(int(round(max(0.0, min(1.0, v * factor)) * 65535)))
    return out.tobytes()


class Wayland:
    """Just enough of the wire protocol: requests out, events in, one fd sent."""

    def __init__(self):
        path = os.environ.get("WAYLAND_DISPLAY", "wayland-0")
        if not path.startswith("/"):
            path = os.path.join(os.environ["XDG_RUNTIME_DIR"], path)
        self.s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        self.s.connect(path)
        self.next_id = 2
        self.buf = b""

    def new_id(self) -> int:
        self.next_id += 1
        return self.next_id - 1

    def send(self, obj: int, op: int, payload: bytes = b"", fds=()):
        msg = struct.pack("<II", obj, ((8 + len(payload)) << 16) | op) + payload
        if fds:
            self.s.sendmsg([msg], [(socket.SOL_SOCKET, socket.SCM_RIGHTS, array.array("i", fds))])
        else:
            self.s.sendall(msg)

    @staticmethod
    def string(text: str) -> bytes:
        b = text.encode() + b"\0"
        return struct.pack("<I", len(b)) + b + b"\0" * (-len(b) % 4)

    def events(self):
        """Read until a whole batch is in; yield (object, opcode, body)."""
        while True:
            while len(self.buf) >= 8:
                obj, word = struct.unpack("<II", self.buf[:8])
                size = word >> 16
                if len(self.buf) < size:
                    break
                body, self.buf = self.buf[8:size], self.buf[size:]
                yield obj, word & 0xFFFF, body
            if len(self.buf) < 8 or len(self.buf) < (struct.unpack("<II", self.buf[:8])[1] >> 16):
                data = self.s.recv(65536)
                if not data:
                    return
                self.buf += data

    def roundtrip(self):
        cb = self.new_id()
        self.send(1, 0, struct.pack("<I", cb))          # wl_display.sync
        got = []
        for obj, op, body in self.events():
            if obj == cb:
                return got
            if obj == 1 and op == 0:
                raise SystemExit("wayland error: %r" % body)
            got.append((obj, op, body))
        raise SystemExit("the compositor closed the connection")


def run(invert: bool, kelvin: float, check: bool) -> int:
    w = Wayland()
    reg = w.new_id()
    w.send(1, 1, struct.pack("<I", reg))                # wl_display.get_registry
    manager, outputs = None, []
    for obj, op, body in w.roundtrip():
        if obj == reg and op == 0:
            name, = struct.unpack("<I", body[:4])
            n, = struct.unpack("<I", body[4:8])
            iface = body[8:8 + n - 1].decode()
            if iface == "zwlr_gamma_control_manager_v1":
                manager = w.new_id()
                w.send(reg, 0, struct.pack("<I", name) + w.string(iface) + struct.pack("<II", 1, manager))
            elif iface == "wl_output":
                oid = w.new_id()
                w.send(reg, 0, struct.pack("<I", name) + w.string(iface) + struct.pack("<II", 1, oid))
                outputs.append(oid)
    if manager is None:
        if check:
            print(json.dumps({"supported": False, "outputs": len(outputs), "why": "no wlr-gamma-control"}))
            return 0
        raise SystemExit("this compositor offers no wlr-gamma-control")
    controls = {}
    for oid in outputs:
        cid = w.new_id()
        w.send(manager, 0, struct.pack("<II", cid, oid))  # get_gamma_control(id, output)
        controls[cid] = None
    for obj, op, body in w.roundtrip():
        if obj in controls:
            controls[obj] = struct.unpack("<I", body[:4])[0] if op == 0 else 0   # gamma_size / failed
    usable = {c: n for c, n in controls.items() if n}
    if check:
        print(json.dumps({"supported": bool(usable), "outputs": len(outputs)}))
        return 0
    if not usable:
        raise SystemExit("no output takes a gamma ramp here (another program may hold it)")
    for cid, size in usable.items():
        fd = os.memfd_create("shani-gamma", os.MFD_CLOEXEC)
        os.write(fd, ramps(size, invert, kelvin))
        os.lseek(fd, 0, os.SEEK_SET)
        w.send(cid, 0, fds=[fd])                         # set_gamma(fd)
        os.close(fd)
    w.roundtrip()
    print(json.dumps({"set": len(usable), "invert": invert, "temp": kelvin}), flush=True)
    # hold the ramps until stopped; leaving gives the outputs their own back
    signal.signal(signal.SIGTERM, lambda *_: sys.exit(0))
    for obj, op, _ in w.events():
        if obj in usable and op == 1:                    # failed: something took it over
            return 1
    return 0


def main(argv: list[str]) -> int:
    invert = "--invert" in argv
    check = "--check" in argv
    kelvin = 6500.0
    if "--temp" in argv:
        try:
            kelvin = float(argv[argv.index("--temp") + 1])
        except (IndexError, ValueError):
            print("--temp needs a number of kelvin", file=sys.stderr)
            return 2
    return run(invert, kelvin, check)


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
