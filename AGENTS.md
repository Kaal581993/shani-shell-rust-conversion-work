# AGENTS.md - shani-shell

Shani OS's niri desktop: one Quickshell (QML) shell with its own apps, settings,
phone, system pages and Chronoa surfaces. **No GTK** anywhere in it.

## Shared architecture (all repos)

One implementation per capability, logic out of UI code, every UI and the
assistant built on the same services: the plan is
`docs/SHARED-ARCHITECTURE.md` (canonical for every Shani OS repo), and this
repo's part is `docs/SHARED-PLAN.md`. Read both before changing a backend, a
CLI, a device engine or a settings page, and do as much of this repo's part
as your task allows.

## Layout

- `shani/` the shell (`shell.qml`, `Common/` components and Theme, `Services/`
  singletons, `Modules/` apps and surfaces); `greeter/`, `setup/` share `Common`.
- `bridge/` Python commands the QML runs (argv in, JSON out); `bridge/phone/`
  the device engines (the seed copy: fix them here).
- `bin/shani` the `shani` CLI (apps table, `shani app`, software, calls/messages).
- `dev/` the harness; `tests/` pytest.

## Verify by execution

- Unit suite: `python3 -m pytest -q -p no:cacheprovider` (about 20 minutes).
- Live checks in the dev image (Docker `shani-shell-dev`, nested niri):
  `sh dev/check.sh shell=<part>` with parts in `dev/shell-parts/<part>.sh`;
  results are `RESULT name PASS|FAIL` lines in `out/logs/check-shell-<part>.log`,
  screenshots in `out/shots/` (look at them). `render=matrix[:kinds]` renders
  every screen kind. A phone: `SHANI_WIDTH=412 SHANI_SCREEN=915`;
  `SHANI_APPS=a,b` limits the apps / apps-phone parts.
- Real mouse input in the nested session: `dev/vpointer.py` (niri's
  wlr-virtual-pointer: move, click/double/right/middle, wheel, drag). IPC
  alone missed a dock edge reveal that never fired and a dock click that
  launched nothing; `shell=dock` and `shell=pointer` use it. AT-SPI centres are
  relative to each layer surface: add the surface's offset (see pointer.sh).
  Fingers: `dev/vtouch.py` (tap, swipe, down/move/up; several at once: pinch,
  twist, swipes N, `down@ID`; a resting hand: palm, wipe) through weston's test
  plugin (`dev/weston-test-plugin.sh`); niri has no virtual touch device. The
  image's niri is rebuilt (`dev/niri-touch-frames.sh`) to send touch frames and
  not to flip touch on its nested output - without both no drag reached the
  shell. `shell=touch` uses it; a touchpad still cannot be faked.
- The box has a memory ceiling (`SHANI_CHECK_MEMORY`, 6g): a layout loop once
  took qs to 12 GB and the host's OOM killer chose from the desktop.
- After adding strings: `python3 tools/i18n.py extract`. After adding a
  surface: `python3 tools/surfaces.py check` and `dev/surfaces.tsv`.
- Stand-ins come in through `SHANI_*` overrides (`dev/fake-*`); the system
  pages' harness uses `SHANI_SYSTEM_*` names so it cannot leak into a session.
  A stand-in must reject what the real command rejects;
  `tests/test_os_cli_contract.py` checks every OS-command call against the real
  parser in `../shani-deploy`.

## Rules

- Never `git stash`; never push unless asked.
- UI: every value pickable by click, typing only optional; `Common` components
  and `Theme` tokens only; every clickable has a keyboard path and an
  accessible name; plain words, no other products' names.
- Never open windows on the person's own display; the harness runs nested.
- A width computed from the row it sits in feeds back into itself (a Flow
  whose field width came from the Flow grew without end): give the column the
  width, not the content.
- Search words live in one place: `Common/Synonyms.js` (another system's name, or
  a problem, to our app, setting and guide page). Renaming an app, a setting or a
  docs heading breaks `tests/test_synonyms.py`; fix the entry, not the test.
- Qt's JavaScript is not Node's: `\p{L}` in a regex is accepted and never
  matches. Try a new pattern in the image's `qml` tool, not only in node.
- The landline media engine (`bridge/phone/landline/{ua,media,video}.py`):
  move or rename imports only, never their internals.
