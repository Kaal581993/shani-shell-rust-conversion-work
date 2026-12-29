"""Per-account state does not go through /tmp, where every account shares it.

Measured with two accounts: one "Forget this phone" in /tmp hid that phone
from the other account too, and the other's own forget silently failed; the
call-answer test log was always on and readable by everyone.
dev/admin-test.sh runs the two-account case for real.
"""

import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "bridge"))
import android_tools  # noqa: E402
import link  # noqa: E402


def test_forgotten_phone_is_in_the_persons_state(tmp_path, monkeypatch):
    monkeypatch.delenv("SHANI_ADB_FORGOTTEN", raising=False)
    monkeypatch.setenv("XDG_STATE_HOME", str(tmp_path))
    f = android_tools._forgotten_file()
    assert f == tmp_path / "shani-shell" / "android-forgotten"
    android_tools._write_if_changed(f, "SERIAL1\n")
    assert android_tools._is_forgotten("SERIAL1") and not android_tools._is_forgotten("OTHER")


def test_call_actions_are_logged_only_when_a_check_asks(tmp_path, monkeypatch):
    monkeypatch.delenv("SHANI_PHONE_CALL_LOG", raising=False)
    monkeypatch.chdir(tmp_path)
    before = set(Path("/tmp").glob("phone-call-actions*"))
    link._log_call_action("call-1", "answer")
    assert set(Path("/tmp").glob("phone-call-actions*")) == before
    log = tmp_path / "actions"
    monkeypatch.setenv("SHANI_PHONE_CALL_LOG", str(log))
    link._log_call_action("call-1", "answer")
    assert log.read_text() == "call-1 answer\n"


def test_whiteboard_pages_wait_in_the_runtime_folder():
    qml = (ROOT / "shani/Modules/Whiteboard/Whiteboard.qml").read_text()
    assert '"/tmp/shani-whiteboard-' not in qml
    assert 'Quickshell.env("XDG_RUNTIME_DIR")' in qml and '"-m", "700", saveDir' in qml
