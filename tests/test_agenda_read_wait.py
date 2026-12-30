"""A calendar read must not stall on a remote calendar that is offline.

agenda.py waited 10 s per online account for it to come online on every read:
with the network down (or slow) each read took 10 s+, a 60-day window 20 s,
and the shell's read queue froze behind them (an imported invitation never
showed). Measured in the dev image with a Radicale account: 10.2 s -> 1.2 s.
"""
import ast
import pathlib

ROOT = pathlib.Path(__file__).resolve().parents[1]


def _default(fn: str, arg: str):
    tree = ast.parse((ROOT / "bridge/agenda.py").read_text())
    for node in ast.walk(tree):
        if isinstance(node, ast.FunctionDef) and node.name == fn:
            names = [a.arg for a in node.args.args]
            defaults = dict(zip(names[len(names) - len(node.args.defaults):], node.args.defaults))
            return ast.literal_eval(defaults[arg])
    raise AssertionError(fn + " not found")


def test_reads_wait_briefly_for_remote_calendars():
    t = _default("events", "timeout")
    # not 0 either: 0 is not "do not wait" - a read then never returned
    assert 0 < t <= 2, t


def test_a_hung_read_does_not_freeze_the_agenda():
    qml = (ROOT / "shani/Services/Agenda.qml").read_text()
    assert "running: read.running" in qml and "read.running = false" in qml
    assert "readsStopped++" in qml
