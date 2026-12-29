"""A path becomes a URL through FilePaths.fileUrl, and a URL becomes a path
through FilePaths.fromUrl - never by hand.

"file://" + path cut a name at "#" (a URL's fragment) or "?" (its query):
"beach #2.png" as the wallpaper left the screen as it was, and Downloads'
Open went to the wrong file (dev/shell-parts/odd-names.sh). The other way,
stripping "file://" from what a file dialog chose kept Qt's escapes - Qt
writes "Trip #2.png" as "Trip %232.png" - so the chosen file did not exist.
"""
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
QML = sorted(p for d in ("shani", "greeter", "setup") for p in (ROOT / d).rglob("*.qml")
             if "Common" not in p.relative_to(ROOT).parts[1:] or d == "shani")

BY_HAND = re.compile(r'"file://"\s*\+')
STRIPPED = re.compile(r'replace\(/\^file:\\/\\//,\s*""\)')


def _lines():
    for p in QML:
        rel = str(p.relative_to(ROOT))
        for n, line in enumerate(p.read_text(encoding="utf-8").split("\n"), 1):
            if not line.strip().startswith("//"):
                yield rel, n, line


def test_no_file_url_is_built_by_hand():
    bad = [f"{rel}:{n}: {line.strip()[:100]}" for rel, n, line in _lines() if BY_HAND.search(line)]
    assert bad == [], "FilePaths.fileUrl(path):\n" + "\n".join(bad)


def test_no_file_url_is_stripped_without_decoding():
    bad = [f"{rel}:{n}: {line.strip()[:100]}" for rel, n, line in _lines()
           if STRIPPED.search(line) and "decodeURIComponent(" not in line]
    assert bad == [], "FilePaths.fromUrl(url):\n" + "\n".join(bad)


def test_every_user_imports_the_helpers():
    bad = []
    for p in QML:
        text = p.read_text(encoding="utf-8")
        if re.search(r"\bFilePaths\.(fileUrl|fromUrl)\(", text) and not re.search(
                r'import "[^"]*FilePaths\.js" as FilePaths', text):
            bad.append(str(p.relative_to(ROOT)))
    assert bad == []


def test_the_wallpaper_compares_paths_not_url_text():
    """Qt writes a space back unescaped: the new picture loaded but never
    faded in when its name had a space and a # together."""
    w = (ROOT / "shani/Modules/Background/Wallpaper.qml").read_text()
    assert "String(source) === want" not in w
    assert w.count("FilePaths.fromUrl(String(source)) === wallpaperWin.wanted") == 2
