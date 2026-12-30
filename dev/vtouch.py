#!/usr/bin/env python3
"""A finger for the nested session, through weston's test plugin.

niri offers no virtual touch device (dev/vpointer.py's note), so swipes and
drags a finger makes were never run: the control centre's swipe-to-close, a
popup's swipe, edge swipes. The session's niri runs as a window of a
headless weston (dev/session.sh); the image carries weston's own test plugin
(built from the same weston, dev/Containerfile), whose weston_test.send_touch
puts a touch on weston's test seat - weston hands it to niri's window, and
niri sees a touch screen. The image's niri is rebuilt to pass it on whole
(dev/niri-touch-frames.sh: frames, and no flip). Never in an image a person
uses: dev only.

    vtouch.py STEP [STEP ...]
      tap X Y                 down and up at X,Y (layout pixels)
      swipe X1 Y1 X2 Y2 [MS]  down at X1,Y1, move there over MS (300), up
      down X Y | move X Y | up
      wait MS

    vtouch.py swipe 1700 400 1900 400 250
"""
import os
import socket
import struct
import sys
import time

DOWN, UP, MOTION = 0, 1, 2


def fixed(v):
    return int(round(v * 256)) & 0xFFFFFFFF


class Wire:
    def __init__(self, display):
        path = os.path.join(os.environ["XDG_RUNTIME_DIR"], display)
        self.s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        self.s.connect(path)
        self.next_id = 2
        self.buf = b""

    def new_id(self):
        i = self.next_id
        self.next_id += 1
        return i

    def send(self, obj, opcode, payload=b""):
        self.s.sendall(struct.pack("<II", obj, ((8 + len(payload)) << 16) | opcode) + payload)

    @staticmethod
    def string(t):
        b = t.encode() + b"\0"
        return struct.pack("<I", len(b)) + b + b"\0" * (-len(b) % 4)

    def roundtrip(self):
        cb = self.new_id()
        self.send(1, 0, struct.pack("<I", cb))       # wl_display.sync
        while True:
            while len(self.buf) >= 8:
                obj, so = struct.unpack("<II", self.buf[:8])
                size = so >> 16
                if len(self.buf) < size:
                    break
                body, self.buf = self.buf[8:size], self.buf[size:]
                if obj == cb:
                    return
                if obj == 1 and so & 0xFFFF == 0:
                    raise SystemExit("wayland error: %r" % body)
                yield obj, so & 0xFFFF, body
            chunk = self.s.recv(65536)
            if not chunk:
                raise SystemExit("weston closed the connection")
            self.buf += chunk


class Finger:
    def __init__(self):
        # weston's socket: the parent of the nested niri
        self.c = Wire(os.environ.get("SHANI_WESTON_DISPLAY", "wayland-parent"))
        reg = self.c.new_id()
        self.c.send(1, 1, struct.pack("<I", reg))     # wl_display.get_registry
        self.t = None
        for obj, op, body in self.c.roundtrip():
            if obj == reg and op == 0:
                name, n = struct.unpack("<II", body[:8])
                if body[8:8 + n - 1].decode() == "weston_test":
                    self.t = self.c.new_id()
                    self.c.send(reg, 0, struct.pack("<I", name) + Wire.string("weston_test") + struct.pack("<II", 1, self.t))
        if self.t is None:
            raise SystemExit("weston offers no weston_test: the image lacks /usr/lib/weston/test-plugin.so (dev/Containerfile)")
        self.c.send(self.t, 7, Wire.string("touch"))  # device_add("touch"): the test seat gains a touch screen
        self.sync()

    def sync(self):
        for _ in self.c.roundtrip():
            pass

    def touch(self, kind, x=0.0, y=0.0):          # an up carries no coordinate (0, 0)
        ns = time.monotonic_ns()
        sec, nsec = divmod(ns, 1_000_000_000)
        self.c.send(self.t, 8, struct.pack("<IIIiIII", sec >> 32, sec & 0xFFFFFFFF, nsec, 0, fixed(x), fixed(y), kind))
        self.sync()


def main(argv):
    f = Finger()
    i = 0
    while i < len(argv):
        a = argv[i]
        if a == "tap":
            x, y = float(argv[i + 1]), float(argv[i + 2]); i += 3
            f.touch(DOWN, x, y); time.sleep(0.05); f.touch(UP)
        elif a == "swipe":
            x1, y1, x2, y2 = map(float, argv[i + 1:i + 5]); i += 5
            ms = 300
            if i < len(argv) and argv[i].isdigit():
                ms = int(argv[i]); i += 1
            steps = max(4, ms // 16)
            f.touch(DOWN, x1, y1)
            for s in range(1, steps + 1):
                time.sleep(ms / 1000 / steps)
                f.touch(MOTION, x1 + (x2 - x1) * s / steps, y1 + (y2 - y1) * s / steps)
            f.touch(UP)
        elif a == "down":
            f.touch(DOWN, float(argv[i + 1]), float(argv[i + 2])); i += 3
        elif a == "move":
            f.touch(MOTION, float(argv[i + 1]), float(argv[i + 2])); i += 3
        elif a == "up":
            f.touch(UP); i += 1
        elif a == "wait":
            time.sleep(int(argv[i + 1]) / 1000); i += 2
        else:
            raise SystemExit("unknown step %r" % a)


if __name__ == "__main__":
    main(sys.argv[1:])
