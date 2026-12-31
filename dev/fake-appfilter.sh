#!/bin/sh
# appfilter.py, for the tests: the ids in /tmp/appfilter-blocked (one a line) are
# blocked; `get` lists three apps, `set` keeps what it was sent in
# /tmp/appfilter-set, or is refused while /tmp/appfilter-refuse is there
ids=$(sed 's/.*/"&"/' /tmp/appfilter-blocked 2>/dev/null | paste -sd, -)
case "$1" in
get)
    printf '{"ok": true, "error": "", "installs": true, "apps": ['
    printf '{"id": "writer", "name": "Letters", "icon": "", "blocked": false, "with": ["Sums"]},'
    printf '{"id": "calc", "name": "Sums", "icon": "", "blocked": false, "with": ["Letters"]},'
    printf '{"id": "web", "name": "Web", "icon": "", "blocked": false, "with": []}]}\n'; exit ;;
set)
    cat > /tmp/appfilter-got
    [ -e /tmp/appfilter-refuse ] && { echo '{"ok": false, "error": "denied"}'; exit 1; }
    mv /tmp/appfilter-got /tmp/appfilter-set; echo '{"ok": true, "error": ""}'; exit ;;
esac
printf '{"available": true, "blocked": [%s]}\n' "$ids"
exec sleep infinity
