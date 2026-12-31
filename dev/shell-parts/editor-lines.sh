# sourced by dev/shell-test.sh (or alone: sh dev/check.sh shell=editor-lines)
# ---- the Text Editor with wrapped lines: counted as lines, not as rows; no file
#      column without a folder, and one that can be put away with it ----
A11Y=/testbed/lib/a11y_client.py
seen() { timeout 20 python3 $A11Y find "$1" >/dev/null 2>&1; }
python3 -c "print('\n'.join(['short one', 'a long line ' * 60, 'third line', 'b long line ' * 40, 'fifth line']), end='')" > /tmp/wrapped.txt
python3 -c "print('\n'.join('def f%d(x): return x * %d  # %s' % (i, i, 'word ' * (i % 9)) for i in range(400)), end='')" > /tmp/long.py
ipc closeAll; sleep 0.4
ipc textEditorOpen /tmp/wrapped.txt; sleep 2
[ "${SHANI_WIDTH:-1920}" -lt 600 ] || { seen "[^0-9]5 lines" && result editor-counts-lines PASS || result editor-counts-lines FAIL "$(timeout 20 python3 $A11Y find 'lines|Line 1' 2>&1 | head -3)"; }
seen "Filter files" && result editor-no-files-column-without-folder FAIL || result editor-no-files-column-without-folder PASS
shot editor-wrapped 0.3
ipc textEditorOpen "+300 /tmp/long.py"; sleep 1.5
seen "Line 300, column 1" && result editor-opens-at-line PASS || result editor-opens-at-line FAIL "$(timeout 20 python3 $A11Y find 'Line [0-9]' 2>&1 | head -3)"
shot editor-long 0.3
ipc closeAll; sleep 0.4
