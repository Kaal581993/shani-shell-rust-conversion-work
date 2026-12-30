"""Common/EmergencyNumbers.js: the emergency card's numbers. Run in node."""
import json
import pathlib
import shutil
import subprocess

import pytest

JS = (pathlib.Path(__file__).resolve().parents[1] / "shani/Common/EmergencyNumbers.js").read_text().replace(".pragma library", "")
pytestmark = pytest.mark.skipif(shutil.which("node") is None, reason="node is not installed")


def run(expr):
    out = subprocess.run(["node", "-e", JS + f"\nconsole.log(JSON.stringify({expr}));"],
                         capture_output=True, text=True, timeout=30, check=True)
    return json.loads(out.stdout)


def test_every_country_has_digits_and_a_purpose():
    table = run("byCountry")
    assert len(table) >= 20
    for code, nums in table.items():
        assert len(code) == 2 and code.isupper() and nums, code
        for n in nums:
            assert n["number"].isdigit() and 2 <= len(n["number"]) <= 5 and n["what"], (code, n)


def test_well_known_numbers():
    assert run("forCountry('IN')[0].number") == "112"
    assert run("forCountry('us')[0].number") == "911"
    assert run("forCountry('GB')[0].number") == "999"
    assert run("forCountry('AU')[0].number") == "000"


def test_an_unknown_country_falls_back_to_112():
    assert run("forCountry('')") == [{"number": "112", "what": "Emergency"}]
    assert run("forCountry('XX')[0].number") == "112"


def test_country_from_locale():
    assert run("[countryOf('en_IN'), countryOf('mr_IN.UTF-8'), countryOf('C'), countryOf('')]") == ["IN", "IN", "", ""]
