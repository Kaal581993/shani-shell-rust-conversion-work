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

  several fingers at once (each has its own id, as on a real screen):
      pinch X Y FROM TO [MS]     two fingers about X,Y, FROM px apart to TO px (300):
                                 wider zooms in, closer zooms out
      twist X Y APART DEG [MS]   two fingers turning about X,Y (clockwise)
      swipes N X1 Y1 X2 Y2 [MS]  N fingers side by side, moving together
      palm X Y [MS]              a resting hand, as a board that gives no contact size
                                 shows one: five contacts close together landing within
                                 40 ms, held for MS (300)
      wipe X1 Y1 X2 Y2 [MS]      the same hand moved across
      down@ID X Y | move@ID X Y | up@ID     one named finger (plain ones are finger 0)

    vtouch.py swipe 1700 400 1900 400 250
    vtouch.py pinch 206 400 80 240
    vtouch.py down@0 100 400 down@1 300 400 move@1 350 400 up@1 up@0
Fingers still down at the end stay down for the next call, as a held finger
does (each call says which it lifts); a step that fails lifts them all.
"""
import math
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

    def touch(self, kind, x=0.0, y=0.0, finger=0):          # an up carries no coordinate (0, 0)
        ns = time.monotonic_ns()
        sec, nsec = divmod(ns, 1_000_000_000)
        self.c.send(self.t, 8, struct.pack("<IIIiIII", sec >> 32, sec & 0xFFFFFFFF, nsec, finger, fixed(x), fixed(y), kind))
        self.sync()


def glide(paths, ms):
    """Fingers going down together, along their paths, and up: the events of it.
    paths: one function per finger, from 0..1 to (x, y)."""
    steps = max(4, ms // 16)
    out = [(0, DOWN, n, *p(0)) for n, p in enumerate(paths)]
    for s in range(1, steps + 1):
        for n, p in enumerate(paths):
            out.append((ms / 1000 / steps if n == 0 else 0, MOTION, n, *p(s / steps)))
    return out + [(0, UP, n, 0.0, 0.0) for n in range(len(paths))]


HAND = [(0, 0), (22, -14), (-20, -12), (14, 20), (-16, 18)]     # px about the middle of it


def hand(path, ms):
    """glide() for a hand: its contacts land one after another, not in one instant"""
    ev = glide([lambda t, o=o: (path(t)[0] + o[0], path(t)[1] + o[1]) for o in HAND], ms)
    return [(0.01 if kind == DOWN and f else wait, kind, f, x, y) for wait, kind, f, x, y in ev]


def line(x1, y1, x2, y2):
    return lambda t: (x1 + (x2 - x1) * t, y1 + (y2 - y1) * t)


def around(x, y, side, apart, degrees):
    """a finger half `apart` from x,y on one side (1 or -1); both may change"""
    def at(t):
        a, r = math.radians(degrees(t)), side * apart(t) / 2
        return x + r * math.cos(a), y + r * math.sin(a)
    return at


def plan(argv):
    """The steps as [(seconds to wait first, kind, finger, x, y)]; kind None only waits."""
    out, i = [], 0

    def numbers(n):
        nonlocal i
        got = argv[i + 1:i + 1 + n]
        if len(got) < n:
            raise SystemExit("%s wants %d numbers" % (argv[i], n))
        i += 1 + n
        return [float(v) for v in got]

    def duration():
        nonlocal i
        if i < len(argv) and argv[i].isdigit():
            i += 1
            return int(argv[i - 1])
        return 300

    while i < len(argv):
        a, _, finger = argv[i].partition("@")
        if finger and not (a in ("down", "move", "up") and finger.isdigit()):
            raise SystemExit("unknown step %r" % argv[i])
        n = int(finger or 0)
        if a == "tap":
            x, y = numbers(2)
            out += [(0, DOWN, 0, x, y), (0.05, UP, 0, 0.0, 0.0)]
        elif a == "swipe":
            p = numbers(4)
            out += glide([line(*p)], duration())
        elif a == "swipes":
            k, x1, y1, x2, y2 = numbers(5)
            # side by side across the way they go, 60 px between them
            length = math.hypot(x2 - x1, y2 - y1) or 1
            ux, uy = -(y2 - y1) / length, (x2 - x1) / length
            offs = [(f - (k - 1) / 2) * 60 for f in range(int(k))]
            out += glide([line(x1 + ux * o, y1 + uy * o, x2 + ux * o, y2 + uy * o) for o in offs], duration())
        elif a == "palm":
            x, y = numbers(2)
            out += hand(line(x, y, x + 2, y + 1), duration())       # never perfectly still
        elif a == "wipe":
            p = numbers(4)
            out += hand(line(*p), duration())
        elif a == "pinch":
            x, y, start, end = numbers(4)
            apart = lambda t, a=start, b=end: a + (b - a) * t          # noqa: E731
            out += glide([around(x, y, side, apart, lambda t: 0) for side in (-1, 1)], duration())
        elif a == "twist":
            x, y, gap, deg = numbers(4)
            out += glide([around(x, y, side, lambda t, g=gap: g, lambda t, d=deg: d * t) for side in (-1, 1)], duration())
        elif a in ("down", "move"):
            x, y = numbers(2)
            out.append((0, DOWN if a == "down" else MOTION, n, x, y))
        elif a == "up":
            i += 1
            out.append((0, UP, n, 0.0, 0.0))
        elif a == "wait":
            out.append((numbers(1)[0] / 1000, None, 0, 0.0, 0.0))
        else:
            raise SystemExit("unknown step %r" % argv[i])
    return out


def main(argv):
    events = plan(argv)          # read whole first: a mistyped step puts no finger down
    f = Finger()
    down = set()
    try:
        for wait, kind, finger, x, y in events:
            if wait:
                time.sleep(wait)
            if kind is None:
                continue
            f.touch(kind, x, y, finger)
            (down.discard if kind == UP else down.add)(finger)
    except BaseException:
        for finger in down:
            f.touch(UP, finger=finger)
        raise


if __name__ == "__main__":
    main(sys.argv[1:])
