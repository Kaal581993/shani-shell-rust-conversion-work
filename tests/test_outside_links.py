"""Links from somebody else's data open as the web or mail, and open at all.

Feeds: relative links ("/2026/post-1", "audio/ep1.mp3") were kept as they
were, and xdg-open read them as missing files - the article's Open and a
podcast episode did nothing. Links from a PDF, a feed, a map, an app's
metadata went to the opener with any scheme (file:, smb:, an app's own
handler); notifications, the text editor and Help each had their own check.
One opener now: Ui.openLink.
"""
import json
import re
import shutil
import subprocess
import sys
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "bridge"))
import feeds  # noqa: E402

ATOM = b'''<?xml version="1.0"?><feed xmlns="http://www.w3.org/2005/Atom" xml:base="https://blog.example.org/">
<title>B</title>
<entry><title>Post</title><id>tag:1</id><link rel="alternate" href="/2026/post-1"/>
<link rel="enclosure" href="audio/ep1.mp3" type="audio/mpeg"/></entry>
<entry xml:base="/sub/"><title>P2</title><id>tag:2</id><link href="p2"/></entry>
<entry><title>Bad</title><id>tag:3</id><link href="javascript:alert(1)"/>
<link rel="enclosure" href="file:///etc/passwd"/></entry></feed>'''

RSS = b'''<?xml version="1.0"?><rss version="2.0"><channel><title>R</title>
<item><title>P</title><link>posts/2</link></item>
<item><title>G</title><guid>https://news.example.com/g/9</guid></item></channel></rss>'''


def links(data, url):
    _title, items = feeds.parse_feed(data, url)
    return [(i["link"], (i.get("enclosure") or {}).get("url")) for i in items]


def test_relative_feed_links_are_made_whole():
    assert links(ATOM, "https://blog.example.org/feed.xml") == [
        ("https://blog.example.org/2026/post-1", "https://blog.example.org/audio/ep1.mp3"),
        ("https://blog.example.org/sub/p2", None),            # an entry's own xml:base
        ("https://blog.example.org/feed.xml", None),          # javascript:, file: dropped
    ]
    assert links(RSS, "https://news.example.com/rss") == [
        ("https://news.example.com/posts/2", None),
        ("https://news.example.com/g/9", None),
    ]


def _link_for():
    ui = (ROOT / "shani/Common/Ui.qml").read_text()
    m = re.search(r"    function linkFor\(url, bare\) \{.*?\n    \}\n", ui, re.S)
    assert m
    return m.group(0)


@pytest.mark.skipif(not shutil.which("node"), reason="needs node")
def test_only_the_web_and_mail_open():
    cases = [
        ("https://ex.org/a", False, "https://ex.org/a"),
        ("mailto:a@b.c", False, "mailto:a@b.c"),
        (" https://ex.org ", False, "https://ex.org"),
        ("www.example.com", True, "https://www.example.com"),   # a map's website
        ("www.example.com", False, ""),
        ("notes.md", False, ""),                                # a document's file link
        ("file:///etc/passwd", False, ""),
        ("smb://host/share", False, ""),
        ("javascript:alert(1)", False, ""),
        ("steam://run/1", False, ""),
        ("http://", False, ""),
    ]
    js = _link_for() + "\nconsole.log(JSON.stringify(%s.map(c => linkFor(c[0], c[1]))))" % json.dumps(
        [[u, b] for u, b, _ in cases])
    r = subprocess.run(["node", "-e", js], capture_output=True, text=True, timeout=30)
    assert r.returncode == 0, r.stderr
    assert json.loads(r.stdout) == [want for _, _, want in cases]


# a value named like a link, handed to the opener directly
RAW = re.compile(r'(?:Qt\.openUrlExternally\(|"xdg-open",\s*)([\w.\[\]()]*?(?:link|uri|homepage|website|enclosure|url)\w*)\s*[)\]]', re.I)
ALLOWED = {
    "shani/Common/Ui.qml",                      # the opener itself
    "shani/Modules/Contacts/ContactsWindow.qml",  # openExternal: tel:/mailto:/its own map search
    "shani/Modules/Maps/MapsPanel.qml",         # routeUrl: built here from coordinates
}


def test_links_from_outside_go_through_the_one_opener():
    bad = []
    for p in sorted((ROOT / "shani").rglob("*.qml")):
        rel = str(p.relative_to(ROOT))
        if rel in ALLOWED:
            continue
        for n, line in enumerate(p.read_text().split("\n"), 1):
            for m in RAW.finditer(line):
                if "fileUrl" in m.group(1) or "siteUrl" in m.group(1) or "webSearchUrl" in m.group(1):
                    continue
                bad.append(f"{rel}:{n}: {m.group(0)}")
    assert bad == [], "open a link from outside with Ui.openLink:\n" + "\n".join(bad)
    for rel in ("shani/Services/PdfViewer.qml", "shani/Modules/Feeds/FeedsWindow.qml",
                "shani/Modules/Software/SoftwareWindow.qml", "shani/Modules/Notes/NotesPanel.qml",
                "shani/Modules/Notifications/NotificationCard.qml", "shani/Services/Help.qml",
                "shani/Modules/TextEditor/TextEditorPanel.qml"):
        assert "Ui.openLink(" in (ROOT / rel).read_text(), rel
    assert "Ui.openLink(win.placeWebsite, true)" in (ROOT / "shani/Modules/Maps/MapsPanel.qml").read_text()
