"""Tables for Quick Look (shani/Common/Csv.js), run in node."""
import json
import shutil
import subprocess
from pathlib import Path

import pytest

JS = Path(__file__).resolve().parent.parent / "shani/Common/Csv.js"
pytestmark = pytest.mark.skipif(shutil.which("node") is None, reason="node is not installed")


def run(expr):
    src = JS.read_text().replace(".pragma library", "")
    return json.loads(subprocess.run(["node", "-e", f"{src}\nprocess.stdout.write(JSON.stringify({expr}))"],
                                     capture_output=True, text=True, check=True).stdout)


def parse(text, cut=False):
    return run(f"parse({json.dumps(text)}, {json.dumps(cut)})")


def test_quotes_hold_separators_breaks_and_quotes():
    t = parse('\ufeffname,note\r\n"Rao, Asha","said ""yes""\nthen left"\r\nBo,\r\n')
    assert t["rows"] == [["name", "note"], ["Rao, Asha", 'said "yes"\nthen left'], ["Bo", ""]]


@pytest.mark.parametrize("sep", [",", ";", "\t", "|"])
def test_the_separator_is_found(sep):
    assert parse(sep.join("abc") + "\n" + sep.join("123"))["rows"] == [list("abc"), list("123")]


def test_half_a_last_line_is_left_out_of_a_cut_file():
    assert len(parse("a,b\n1,2\n3", True)["rows"]) == 2
    assert len(parse("a,b\n1,2\n3,4")["rows"]) == 3


def test_short_lines_and_empty_files():
    assert parse("a,b,c\n1\n\n2,3")["columns"] == 3
    assert parse("") == {"rows": [], "columns": 0}


def test_number_columns_and_widths():
    got = run('layout(parse("item,price\\nTea,1 200.50\\n' + "x" * 90 + ',-3%\\n", false))')
    assert got == [{"chars": 40, "number": False}, {"chars": 8, "number": True}]
