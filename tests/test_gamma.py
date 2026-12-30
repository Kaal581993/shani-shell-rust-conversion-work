"""bridge/gamma.py: the ramps set for inverted colours (and night light's warmth).
The wire part needs a compositor with real gamma (the testbed); the harness
checks it connects and reports honestly when nested (dev/shell-parts/invert-colours.sh)."""
import array
import importlib.util
import pathlib

ROOT = pathlib.Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location("gamma", ROOT / "bridge/gamma.py")
gamma = importlib.util.module_from_spec(spec)
spec.loader.exec_module(gamma)


def channels(raw, size):
    a = array.array("H")
    a.frombytes(raw)
    return a[:size], a[size:2 * size], a[2 * size:]


def test_plain_is_the_identity():
    r, g, b = channels(gamma.ramps(256, False, 6500), 256)
    assert r[0] == g[0] == b[0] == 0 and r[-1] == g[-1] == b[-1] == 65535
    assert list(r) == list(g) == list(b)


def test_inverted_runs_bright_to_dark():
    r, g, b = channels(gamma.ramps(256, True, 6500), 256)
    assert r[0] == 65535 and r[-1] == 0
    assert all(r[i] >= r[i + 1] for i in range(255))


def test_warm_cuts_blue_most_and_keeps_red():
    r, g, b = channels(gamma.ramps(256, False, 3500), 256)
    assert r[-1] == 65535 and g[-1] < r[-1] and b[-1] < g[-1]


def test_inverted_and_warm_together():
    r, g, b = channels(gamma.ramps(256, True, 3500), 256)
    assert r[0] == 65535 and b[0] < g[0] < r[0] and r[-1] == g[-1] == b[-1] == 0


def test_a_bad_temperature_is_refused():
    assert gamma.main(["--temp", "warm"]) == 2
