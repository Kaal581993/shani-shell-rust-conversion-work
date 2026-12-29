#!/usr/bin/env python3
"""The feeds bridge as Services/Podcasts sees it: `list` and `items <url>`,
for dev/shell-parts/podcasts.sh. Three shows; FAKE_PODCAST_FAIL names a feed
whose `items` exits 1 (a feed that is down). Each call is logged to
FAKE_PODCAST_LOG; `items` waits a little so the next asks queue up behind it.

    python3 dev/fake-podcast-feeds.py list | items <url>
"""
import json
import os
import sys
import time

cmd = sys.argv[1] if len(sys.argv) > 1 else ""
with open(os.environ.get("FAKE_PODCAST_LOG", "/tmp/fake-podcast.log"), "a") as log:
    log.write(" ".join(sys.argv[1:]) + "\n")
if cmd == "list":
    print(json.dumps([{"url": f"https://ex.org/feed{i}", "title": f"Show {i}"} for i in (1, 2, 3)]))
elif cmd == "items":
    url = sys.argv[2]
    time.sleep(0.3)
    if url == os.environ.get("FAKE_PODCAST_FAIL"):
        sys.exit(1)
    print(json.dumps([{"id": "ep", "url": url, "title": "Episode of " + url, "date": "2026-12-01"}]))
else:
    print("{}")
