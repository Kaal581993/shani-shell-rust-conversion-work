"""atomicfile - replace a file whole or not at all.

open(path, "w") empties the file before writing it: when the disk is full (or
the program is stopped) partway, what was there is gone and what was meant to
be there is not - on btrfs a 27 KB note was left cut short. Here the new text
goes to a temp file in the same directory, is flushed to disk, takes the old
file's permissions, and is renamed over it: a reader sees the old file or the
new one, never half of either.
"""

from __future__ import annotations

import os
import tempfile


def write_text(path, text: str, mode: int | None = None, encoding: str = "utf-8") -> None:
    """Replace `path` with `text`. `mode`: the new file's permissions; by
    default the old file's, or 0o644 for a new file (umask applied)."""
    path = os.fspath(path)
    folder = os.path.dirname(path) or "."
    if mode is None:
        try:
            mode = os.stat(path).st_mode & 0o7777
        except FileNotFoundError:
            umask = os.umask(0)
            os.umask(umask)
            mode = 0o666 & ~umask
    fd, tmp = tempfile.mkstemp(prefix="." + os.path.basename(path) + ".", suffix=".tmp", dir=folder)
    try:
        with os.fdopen(fd, "w", encoding=encoding) as fh:
            fh.write(text)
            fh.flush()
            os.fsync(fh.fileno())
        os.chmod(tmp, mode)
        os.replace(tmp, path)
    except BaseException:
        try:
            os.unlink(tmp)
        except OSError:
            pass
        raise
