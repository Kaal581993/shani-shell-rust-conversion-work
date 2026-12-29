#!/bin/sh
# usage: sh dev/admin-test.sh <shani-desktop-niri dir>   (from the repo root)
# bridge/shani-admin.py for real, as pkexec would run it (root, PKEXEC_UID =
# the asking account), in a systemd-booted dev container: real useradd,
# userdel, gpasswd, chpasswd; greetd's autologin copy + drop-in with a
# daemon-reload systemd accepts; logind's drop-in, read back from logind.
set -e
. "$(dirname "$0")/systemd-box.sh"
DESK=$(cd "${1:?shani-desktop-niri dir}" && pwd)
box_up -v "$REPO":/work:ro -v "$DESK":/desk:ro
docker exec -i "$cid" sh -s <<'IN'
fail=0
# result: the helpers every harness shares (dev/harness.sh)
. /work/dev/harness.sh
install -Dm644 /desk/etc/greetd/shani-niri.toml /etc/greetd/shani-niri.toml
useradd -m -G wheel asha && echo asha:pw | chpasswd
A() { PKEXEC_UID=$(id -u asha) python3 /work/bridge/shani-admin.py "$@"; }

out=$(echo '{"username": "meera", "fullname": "Meera K", "password": "m-pw", "admin": false}' | A user-add)
getent passwd meera | grep -q ':Meera K:/home/meera:/bin/bash$' && [ -d /home/meera ] && ! id -nG meera | grep -qw wheel \
    && result add-standard-user PASS || result add-standard-user FAIL "$out"
out=$(echo '{"username": "meera", "admin": true}' | A user-admin)
id -nG meera | grep -qw wheel && result make-admin PASS || result make-admin FAIL "$out"
out=$(echo '{"username": "meera", "admin": false}' | A user-admin)
id -nG meera | grep -qw wheel && result unmake-admin FAIL "$out" || result unmake-admin PASS
old=$(getent shadow meera | cut -d: -f2)
out=$(echo '{"username": "meera", "password": "new-pw"}' | A user-password)
[ "$(getent shadow meera | cut -d: -f2)" != "$old" ] && result reset-password PASS || result reset-password FAIL "$out"
out=$(echo '{"username": "asha"}' | A user-remove); getent passwd asha >/dev/null && echo "$out" | grep -q 'your own' \
    && result cannot-remove-self PASS || result cannot-remove-self FAIL "$out"
out=$(echo '{"username": "root", "password": "x"}' | A user-password); echo "$out" | grep -q 'system account' \
    && result root-off-limits PASS || result root-off-limits FAIL "$out"

out=$(echo '{"username": "meera"}' | A autologin)
systemctl show -p ExecStart greetd.service | grep -q 'shani-niri-autologin.toml' && grep -q 'user = "meera"' /etc/greetd/shani-niri-autologin.toml \
    && result autologin-on PASS || result autologin-on FAIL "$out $(systemctl cat greetd.service 2>&1 | tail -3)"
out=$(echo '{"username": "meera", "deleteHome": true}' | A user-remove)
! getent passwd meera >/dev/null && [ ! -d /home/meera ] && result remove-with-files PASS || result remove-with-files FAIL "$out"
[ ! -e /etc/systemd/system/greetd.service.d/20-shani-autologin.conf ] && result removing-autologin-user-turns-it-off PASS || result removing-autologin-user-turns-it-off FAIL

out=$(echo '{"lid": "lock", "lidOnPower": "ignore", "powerKey": "suspend"}' | A power-keys)
sleep 1
p() { busctl get-property org.freedesktop.login1 /org/freedesktop/login1 org.freedesktop.login1.Manager "$1"; }
[ "$(p HandleLidSwitch)" = 's "lock"' ] && [ "$(p HandleLidSwitchExternalPower)" = 's "ignore"' ] && [ "$(p HandlePowerKey)" = 's "suspend"' ] \
    && result power-keys-reach-logind PASS || result power-keys-reach-logind FAIL "$out $(p HandleLidSwitch) $(p HandlePowerKey)"

# ---- how it sleeps: MemorySleepMode= in systemd-sleep's own drop-in, only a mode the kernel offers ----
offered=$(tr -d '[]' < /sys/power/mem_sleep)
out=$(echo '{"settings": {"HibernateDelaySec": 1800}}' | A sleep-set)
if echo " $offered " | grep -q ' deep '; then
    out=$(echo '{"settings": {"MemorySleepMode": "deep"}}' | A sleep-set)
    systemd-analyze cat-config systemd/sleep.conf 2>/dev/null | grep -qx 'MemorySleepMode=deep' \
        && grep -qx 'HibernateDelaySec=1800' /etc/systemd/sleep.conf.d/50-shani-shell.conf \
        && result sleep-mode-reaches-systemd PASS || result sleep-mode-reaches-systemd FAIL "$out $(cat /etc/systemd/sleep.conf.d/50-shani-shell.conf 2>&1)"
fi
missing=""; for m in deep s2idle shallow; do echo " $offered " | grep -q " $m " || missing=$m; done
if [ -n "$missing" ]; then
    out=$(echo "{\"settings\": {\"MemorySleepMode\": \"$missing\"}}" | A sleep-set)
    echo "$out" | grep -q 'does not offer' && ! grep -q "MemorySleepMode=$missing" /etc/systemd/sleep.conf.d/50-shani-shell.conf \
        && result sleep-mode-refuses-what-the-kernel-lacks PASS || result sleep-mode-refuses-what-the-kernel-lacks FAIL "$out"
fi
out=$(echo '{"settings": {"MemorySleepMode": "", "HibernateDelaySec": ""}}' | A sleep-set)
[ ! -e /etc/systemd/sleep.conf.d/50-shani-shell.conf ] && result sleep-mode-system-default-removes-file PASS \
    || result sleep-mode-system-default-removes-file FAIL "$out"

# ---- the guest account: no password, never an admin, its home new before and after each session ----
install -Dm755 /desk/usr/lib/shani-desktop-niri/guest-reset /usr/lib/shani-desktop-niri/guest-reset
install -Dm644 /desk/usr/lib/systemd/system/user-runtime-dir@.service.d/50-shani-guest.conf /usr/lib/systemd/system/user-runtime-dir@.service.d/50-shani-guest.conf
install -Dm644 /desk/usr/lib/systemd/logind.conf.d/50-shani-guest.conf /usr/lib/systemd/logind.conf.d/50-shani-guest.conf
systemctl daemon-reload
systemctl kill -s HUP systemd-logind   # logind reads its drop-ins at start and on a reload (the package's is there from boot)
out=$(echo '{"on": true}' | A guest)
getent passwd guest | grep -q ':Guest:/home/guest:/bin/bash$' && [ "$(passwd -S guest | awk '{print $2}')" = NP ] && ! id -nG guest | grep -qw wheel \
    && [ "$(cat /etc/shani/guest)" = guest ] && result guest-on-no-password-no-admin PASS || result guest-on-no-password-no-admin FAIL "$out $(passwd -S guest 2>&1)"
g=$(id -u guest)
touch /home/guest/left-by-the-last-lesson; echo 'a note' > /etc/skel/.from-skel
systemctl start "user-runtime-dir@$g.service"
[ ! -e /home/guest/left-by-the-last-lesson ] && [ -e /home/guest/.from-skel ] && [ "$(stat -c %U /home/guest/.from-skel)" = guest ] \
    && result guest-home-new-before-a-session PASS || result guest-home-new-before-a-session FAIL "$(ls -la /home/guest | tail -3)"
touch /home/guest/written-this-lesson
systemctl stop "user-runtime-dir@$g.service"
[ ! -e /home/guest/written-this-lesson ] && [ -d /home/guest ] && [ "$(stat -c %a /home/guest)" = 700 ] \
    && result guest-home-new-after-a-session PASS || result guest-home-new-after-a-session FAIL "$(ls -la /home/guest | tail -3)"
# anyone else's start and stop leaves their home alone
a=$(id -u asha); touch /home/asha/keep-me
systemctl start "user-runtime-dir@$a.service"; systemctl stop "user-runtime-dir@$a.service"
[ -e /home/asha/keep-me ] && result guest-reset-leaves-others-alone PASS || result guest-reset-leaves-others-alone FAIL
sleep 1
[ "$(busctl get-property org.freedesktop.login1 /org/freedesktop/login1 org.freedesktop.login1.Manager KillOnlyUsers)" = 'as 1 "guest"' ] \
    && result guest-programs-end-with-the-session PASS || result guest-programs-end-with-the-session FAIL "$(busctl get-property org.freedesktop.login1 /org/freedesktop/login1 org.freedesktop.login1.Manager KillOnlyUsers 2>&1)"
# ---- sudo grants: a page left open must not undo a hand edit ---------------
# /etc/sudoers.d is root-only, so the person reads the grants through
# shani-admin's copy; every save carries the base the page read.
P() { setpriv --reuid=asha --regid="$(id -g asha)" --init-groups env HOME=/home/asha python3 /work/bridge/system_access.py sudoers; }
field() { python3 -c 'import json, sys; d = json.load(sys.stdin); print(d.get(sys.argv[1]) if not isinstance(d.get(sys.argv[1]), list) else len(d[sys.argv[1]]))' "$1"; }
[ "$(stat -c %a /etc/sudoers.d)" = 750 ] && result sudoers-dir-root-only PASS || result sudoers-dir-root-only FAIL "$(stat -c %a /etc/sudoers.d)"
out=$(printf '%s' '{"text": "asha ALL=(ALL) /usr/bin/true\n", "base": ""}' | A sudoers-set)
seen=$(P)
[ "$(echo "$seen" | field rows)" = 1 ] && [ "$(stat -c '%a %U:%G' /var/lib/shani-shell/sudoers-50-shani-shell)" = "640 root:wheel" ] \
    && result sudoers-person-reads-the-grants PASS || result sudoers-person-reads-the-grants FAIL "$out / $seen"
base=$(echo "$seen" | field base)
printf 'asha ALL=(ALL) /usr/bin/id\n' > /etc/sudoers.d/50-shani-shell      # by hand, the page still open
out=$(printf '{"text": "asha ALL=(ALL) /usr/bin/true\\nmeera ALL=(ALL) ALL\\n", "base": "%s"}' "$base" | A sudoers-set || true)
echo "$out" | grep -q '"error": "changed"' && ! grep -q meera /etc/sudoers.d/50-shani-shell \
    && result sudoers-stale-page-refused PASS || result sudoers-stale-page-refused FAIL "$out $(cat /etc/sudoers.d/50-shani-shell)"
P | grep -q '/usr/bin/id' && result sudoers-reload-shows-the-hand-edit PASS || result sudoers-reload-shows-the-hand-edit FAIL "$(P)"
base=$(P | field base)
out=$(printf '{"text": "asha ALL=(ALL) /usr/bin/id\\nmeera ALL=(ALL) /usr/bin/true\\n", "base": "%s"}' "$base" | A sudoers-set)
grep -q meera /etc/sudoers.d/50-shani-shell && visudo -c >/dev/null \
    && result sudoers-current-page-saves PASS || result sudoers-current-page-saves FAIL "$out"

out=$(echo '{"on": false}' | A guest)
! getent passwd guest >/dev/null && [ ! -e /etc/shani/guest ] && [ ! -d /home/guest ] \
    && result guest-off-gone PASS || result guest-off-gone FAIL "$out"
# ---- per-account state stays per account: nothing shared through /tmp ----
getent passwd ravi >/dev/null || useradd -m ravi
AS() { u=$1; shift; setpriv --reuid="$u" --regid="$(id -g "$u")" --init-groups env -u SHANI_PHONE_CALL_LOG -u SHANI_ADB_FORGOTTEN -u XDG_STATE_HOME HOME="/home/$u" "$@"; }
FORGET='import sys; sys.path.insert(0, "/work/bridge"); import android_tools as a; a._write_if_changed(a._forgotten_file(), sys.argv[1] + "\n")'
ASK='import sys; sys.path.insert(0, "/work/bridge"); import android_tools as a; print(a._is_forgotten(sys.argv[1]))'
AS asha python3 -c "$FORGET" ASHA-PHONE
AS ravi python3 -c "$FORGET" RAVI-PHONE
[ "$(AS ravi python3 -c "$ASK" RAVI-PHONE)" = True ] && [ "$(AS ravi python3 -c "$ASK" ASHA-PHONE)" = False ] \
    && [ "$(AS asha python3 -c "$ASK" ASHA-PHONE)" = True ] && [ ! -e /tmp/shani-android-forgotten ] \
    && result phone-forget-is-per-account PASS \
    || result phone-forget-is-per-account FAIL "ravi own=$(AS ravi python3 -c "$ASK" RAVI-PHONE) ravi sees asha's=$(AS ravi python3 -c "$ASK" ASHA-PHONE); $(ls -l /tmp/shani-android-forgotten 2>&1)"
rm -f /tmp/phone-call-actions
AS asha python3 -c 'import sys; sys.path.insert(0, "/work/bridge"); import link; link._log_call_action("call-42", "decline")'
[ ! -e /tmp/phone-call-actions ] && result call-actions-not-logged-for-everyone PASS \
    || result call-actions-not-logged-for-everyone FAIL "$(ls -l /tmp/phone-call-actions)"
exit $fail
IN
