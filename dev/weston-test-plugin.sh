#!/bin/sh
# Builds weston's own test plugin (tests/harness/weston-test.c) from the source
# of the weston pacman installs, for dev/vtouch.py: its weston_test.send_touch
# puts a finger on the headless weston the session's niri runs inside, so the
# shell's touch gestures can be run (niri offers no virtual touch device).
# Run by dev/Containerfile's builder stage; only the plugin reaches the image.
# Arch builds weston without its tests, so the plugin is not packaged.
set -e
OUT=${1:-/out}
pacman -S --noconfirm --needed base-devel meson ninja git wayland-protocols libxkbcommon pixman cairo libinput libdrm mesa libevdev pango libdisplay-info seatd lcms2 >/dev/null
v=$(pacman -Q weston | awk '{print $2}' | cut -d- -f1)
git clone -q --depth 1 -c advice.detachedHead=false -b "$v" https://gitlab.freedesktop.org/wayland/weston.git /src
cd /src
# outside weston's own test runner there is no test data: the breakpoint
# listeners (every output repaint) and the destroy handler read it unchecked
python3 - <<'PY'
p = "tests/harness/weston-test.c"
s = open(p).read()
helper = """
/* shani-shell's harness loads this outside weston's test runner, where there
 * is no test data: an empty stand-in instead of a NULL read */
static struct wet_testsuite_data *
test_data_of(struct weston_test *test)
{
	static struct wet_testsuite_data none;
	static bool ready;
	struct wet_testsuite_data *d = weston_compositor_get_test_data(test->compositor);

	if (d)
		return d;
	if (!ready) {
		wl_list_init(&none.breakpoints.list);
		ready = true;
	}
	return &none;
}

"""
k = s.index("static void\nmaybe_breakpoint(")
s = s[:k] + helper + s[k:]
n = s.count("*tsd = weston_compositor_get_test_data(test->compositor);")
s = s.replace("*tsd = weston_compositor_get_test_data(test->compositor);", "*tsd = test_data_of(test);")
s = s.replace("\tdata->wl_client = NULL;\n", "\tif (data)\n\t\tdata->wl_client = NULL;\n", 1)
# a real touch screen ends each batch with a frame; clients (Qt) hold the
# points until it comes, so without one no touch ever reached the shell
s = s.replace("\t\tnotify_touch(&event);\n", "\t\tnotify_touch(&event);\n\t\tnotify_touch_frame(device);\n")
n2 = s.count("notify_touch_frame(device);")
assert n2 >= 2, n2
open(p, "w").write(s)
print("patched", n)
PY
opts=""
for o in backend-drm=false backend-rdp=false backend-vnc=false backend-pipewire=false backend-x11=false backend-wayland=false \
         renderer-gl=false renderer-vulkan=false xwayland=false shell-ivi=false shell-lua=false shell-kiosk=false systemd=false remoting=false pipewire=false \
         color-management-lcms=false image-jpeg=false image-webp=false demo-clients=false simple-clients= tools= backend-drm-screencast-vaapi=false \
         test-junit-xml=false doc=false perfetto=false backend-default=headless; do
  n=${o%%=*}; grep -qsF "'$n'" meson_options.txt meson.options && opts="$opts -D$o"
done
echo "opts:$opts"
meson setup build $opts >/tmp/setup.log 2>&1 || { tail -30 /tmp/setup.log; exit 1; }
ninja -C build -t targets all 2>/dev/null | grep -E 'test-plugin' | head -3
t=$(ninja -C build -t targets all 2>/dev/null | grep -oE '^tests/(harness/)?test-plugin\.so' | head -1)
ninja -C build "$t" >/tmp/build.log 2>&1 || { tail -30 /tmp/build.log; exit 1; }
ls -la build/$t; ldd build/$t | grep -E 'weston|not found'; echo "version $v"
mkdir -p "$OUT" && cp build/$t "$OUT/test-plugin.so"
