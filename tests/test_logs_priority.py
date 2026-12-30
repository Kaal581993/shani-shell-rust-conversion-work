"""Logs (Modules/Logs/LogsPanel.qml): journal priorities named as syslog names
them. 3 is err and 4 warning; they were shown as a warning and a notice, so
every real error looked like a warning. The functions are run in node."""
import json
import pathlib
import re
import shutil
import subprocess

import pytest

QML = (pathlib.Path(__file__).resolve().parents[1] / "shani/Modules/Logs/LogsPanel.qml").read_text()
pytestmark = pytest.mark.skipif(shutil.which("node") is None, reason="node is not installed")


def test_syslog_priorities():
    fn = re.search(r"function priLabel\(p\) \{.*?\n    \}", QML, re.S).group(0)
    out = subprocess.run(["node", "-e", fn + "\nconsole.log(JSON.stringify(['0','1','2','3','4','5','6','7'].map(priLabel)))"],
                         capture_output=True, text=True, timeout=30, check=True)
    assert json.loads(out.stdout) == ["error", "error", "error", "error", "warning", "notice", "info", "debug"]
