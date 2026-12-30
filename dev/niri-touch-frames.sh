#!/bin/sh
# The session's niri, with touch frames: niri runs nested (its winit backend)
# and the Smithay it pins sends touch down/motion/up but never a frame - Qt
# holds the points until a frame comes, so no finger drag ever reached the
# shell (a lone tap only, on release). A press also came down in the wrong
# place, and every touch upside down (both below). Smithay fixed it upstream on
# 2026-12-29 (9de40c4d74, "backend/winit: emit TouchFrame after touch
# events"); until niri pins that, the dev image's niri - and only it - sends
# the frame itself after each touch event. Same version as the image's niri
# package, same features as Arch builds it; skipped once the pinned Smithay
# has the fix. Run by dev/Containerfile.
set -e
v=$(pacman -Q niri | awk '{print $2}' | cut -d- -f1)
pacman -S --noconfirm --needed rust clang git pkgconf >/dev/null
git clone -q --depth 1 -c advice.detachedHead=false -b "v$v" https://github.com/niri-wm/niri.git /src-niri
cd /src-niri
cargo fetch --locked >/dev/null 2>&1
# the same Smithay puts a press's y in the wrong place (it divides by the
# window's width, not its height - fixed upstream in 0bb29c0e67), so a finger
# went down far from where it then moved: the fix, in the fetched source
for f in "${CARGO_HOME:-$HOME/.cargo}"/git/checkouts/smithay-*/*/src/backend/winit/mod.rs; do
    if grep -q 'position.y / size.width' "$f"; then
        sed -i 's#position\.y / size\.width#position.y / size.height#g' "$f"
        echo "smithay patched: a press's y by the height ($f)"
    fi
done
if grep -rqs "WinitTouchFrameEvent" "${CARGO_HOME:-$HOME/.cargo}"/git/checkouts/smithay-*/*/src/backend/winit/; then
    echo "niri $v's Smithay sends touch frames: the package's niri is kept"
    exit 0
fi
python3 - <<'PY'
p = "src/input/mod.rs"
s = open(p).read()
for kind, ev in (("down", "TouchDownEvent"), ("up", "TouchUpEvent"), ("motion", "TouchMotionEvent")):
    head = "    fn on_touch_%s<I: InputBackend>(&mut self, evt: I::%s) {\n" % (kind, ev)
    assert s.count(head) == 1, kind
    s = s.replace(head, head + "        self.on_touch_%s_inner::<I>(evt);\n        self.harness_touch_frame();\n    }\n"
                  "    fn on_touch_%s_inner<I: InputBackend>(&mut self, evt: I::%s) {\n" % (kind, kind, ev))
# the nested output draws flipped (its transform is Flipped180, how winit
# renders). niri maps the nested window's own input to no output for that
# reason, but touch then falls back to the output - and turned by its flip: a
# finger at the top came down at the bottom. Only that fallback skips the flip;
# a device that names its output (wayvnc's virtual pointer) corrects for the
# flip itself, and skipping it there mirrored a screen-share viewer's clicks.
old = "        let output = output.as_ref().or(fallback_output)?;\n"
assert s.count(old) == 1, "fallback"
s = s.replace(old, "        let from_fallback = output.is_none();\n" + old)
old = "        let transform = output.current_transform();\n"
assert s.count(old) == 1, "transform"
s = s.replace(old, "        // dev/niri-touch-frames.sh: the nested output's flip is how it draws, not where a finger is\n"
              "        let transform = if from_fallback && output.name() == \"winit\" { Transform::Normal } else { output.current_transform() };\n")
frame = "    fn on_touch_frame<I: InputBackend>(&mut self, _evt: I::TouchFrameEvent) {\n"
assert s.count(frame) == 1
s = s.replace(frame, "    // dev/niri-touch-frames.sh: the nested backend sends no frames\n"
              "    fn harness_touch_frame(&mut self) {\n        if let Some(handle) = self.niri.seat.get_touch() {\n            handle.frame(self);\n        }\n    }\n" + frame)
open(p, "w").write(s)
print("niri patched: a frame after each touch event, touch not flipped")
PY
cargo build --frozen --release --features default
install -m755 target/release/niri /usr/bin/niri
echo "niri $v with touch frames installed"
