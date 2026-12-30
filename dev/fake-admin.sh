#!/bin/sh
# shani-admin.py, for the shell suite: what pkexec would run is recorded instead
# (/tmp/admin-log: "<command> <the JSON request>"), and it answers ok.
# The real one runs as root in dev/admin-test.sh.
# Fan curves are written for real to the stand-in /etc/fancontrol, by the same
# builder the real one uses (bridge/fans.py): the page reads its pick back from
# that file, and with nothing written it showed the old one again.
read -r req
echo "$1 $req" >> /tmp/admin-log
case "$1" in
fan-config-set)
    python3 -c 'import json, os, sys; sys.path.insert(0, "/work/bridge"); import fans
text = fans.config(json.loads(sys.argv[1])["fans"]); open(os.environ["SHANI_FANCONTROL_CONF"], "w").write(text)' "$req" 2>/tmp/fake-admin.err \
        || { python3 -c 'import json, sys; print(json.dumps({"ok": False, "error": open("/tmp/fake-admin.err").read().strip().splitlines()[-1]}))'; exit 0; } ;;
fan-config-off) rm -f "$SHANI_FANCONTROL_CONF" ;;
esac
echo '{"ok": true}'
