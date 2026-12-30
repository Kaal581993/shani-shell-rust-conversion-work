"""bridge/crash-report.py: the crash details window's content, from a
systemd-coredump journal entry. Run for real (pacman lookups may find nothing)."""
import importlib.util
import json
import pathlib
import subprocess
import sys

ROOT = pathlib.Path(__file__).resolve().parents[1]
TOOL = ROOT / "bridge/crash-report.py"
ENTRY = {
    "COREDUMP_COMM": "demo", "COREDUMP_EXE": "/nonexistent/demo", "COREDUMP_SIGNAL_NAME": "SIGSEGV",
    "COREDUMP_TIMESTAMP": "1798700000000000",
    "MESSAGE": "Process 1 (demo) dumped core.\n\nStack trace of thread 1:\n#0  0x1 crash_here (demo + 0x10)",
    "COREDUMP_PACKAGE_JSON": json.dumps({"name": "demo-pkg", "version": "1.2-3"}),
}


def load():
    spec = importlib.util.spec_from_file_location("crash_report", TOOL)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


def test_the_report_has_the_trace_package_and_signal():
    r = load().build(ENTRY)
    assert r["trace"].startswith("Stack trace of thread 1:")
    assert (r["package"], r["version"]) == ("demo-pkg", "1.2-3")
    assert "Signal: SIGSEGV" in r["report"] and "Package: demo-pkg 1.2-3" in r["report"]
    assert "crash_here" in r["report"]


def test_no_trace_is_said_not_left_blank():
    e = dict(ENTRY, MESSAGE="Process 1 (demo) dumped core.")
    assert "(no stack trace was recorded)" in load().build(e)["report"]


def test_bytes_message_from_the_journal():
    e = dict(ENTRY, MESSAGE=list(ENTRY["MESSAGE"].encode()))
    assert load().build(e)["trace"].startswith("Stack trace")


def test_the_bug_tracker_comes_from_metainfo(tmp_path, monkeypatch):
    mi = tmp_path / "metainfo"
    mi.mkdir()
    (mi / "org.example.Demo.metainfo.xml").write_text(
        '<component><id>org.example.Demo</id><url type="homepage">https://example.org</url>'
        '<url type="bugtracker">https://example.org/issues</url></component>')
    mod = load()
    monkeypatch.setattr(mod, "METAINFO_DIRS", [str(mi)])
    assert mod.bugtracker_of("org.example.Demo.desktop") == "https://example.org/issues"
    assert mod.bugtracker_of("org.example.Other.desktop") == ""


def test_cli_reads_stdin_and_refuses_odd_ids():
    out = subprocess.run([sys.executable, str(TOOL), "../../etc/passwd"], input=json.dumps(ENTRY),
                         capture_output=True, text=True, timeout=30)
    r = json.loads(out.stdout)
    assert out.returncode == 0 and r["bugtracker"] == "" and r["app"] == "demo"
    bad = subprocess.run([sys.executable, str(TOOL)], input="not json", capture_output=True, text=True, timeout=30)
    assert bad.returncode == 1 and "error" in json.loads(bad.stdout)
