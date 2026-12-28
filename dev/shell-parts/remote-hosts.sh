# sourced by dev/shell-test.sh (or alone: sh dev/check.sh shell=remote-hosts)
# ---- Remote Hosts: SSH in a terminal, another computer's desktop over RDP ----
# Launched for real: an SSH host opens the desktop's terminal (xdg-terminal-exec)
# running ssh, where it used to start ssh with no terminal at all; an RDP host
# starts freerdp's viewer against a listening port; a VNC host without its
# viewer says which package to install; Test reports whether the port answers.
python3 -c '
import socket, time
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(("127.0.0.1", 47389)); s.listen(4)
conns = []
end = time.time() + 120
s.settimeout(1)
while time.time() < end:
    try: conns.append(s.accept()[0])     # hold each one open: the viewer waits on it
    except OSError: pass
' &
LISTENER=$!
sleep 0.5
mv -f "$HOME/.ssh/shani-terminal-hosts.json" /tmp/hosts-before.json 2>/dev/null || true
ipc remoteHostAdd rdp 127.0.0.1 47389
ipc remoteHostAdd rdp 127.0.0.1 47390
ipc remoteHostAdd ssh 127.0.0.1 47389     # the listener: ssh waits there for a banner, its terminal stays
ipc remoteHostAdd vnc 127.0.0.1 5901
waitfor "len(d['remoteHosts']) == 4" 4
sleep 1.5     # saved after a short pause
python3 -c 'import json,sys; sys.exit(0 if len(json.load(open(sys.argv[1]))) == 4 else 1)' "$HOME/.ssh/shani-terminal-hosts.json" 2>/dev/null \
    && result remote-hosts-saved-to-disk PASS || result remote-hosts-saved-to-disk FAIL "$(cat "$HOME/.ssh/shani-terminal-hosts.json" 2>&1 | head -c 200)"
waitfor "[h['port'] for h in d['remoteHosts'] if h['type'] == 'rdp'] == [47389, 47390] and [h['user'] for h in d['remoteHosts'] if h['type'] != 'ssh'] == ['', '', '']" 2 \
    && result remote-desktop-host-saved PASS || result remote-desktop-host-saved FAIL "$(q "['remoteHosts']")"

ipc remoteHostTest rdp-127.0.0.1-47389
waitfor "[h['status'] for h in d['remoteHosts'] if h['name'] == 'rdp-127.0.0.1-47389'] == ['ok']" 8 \
    && result remote-desktop-test-open-port PASS || result remote-desktop-test-open-port FAIL "$(q "['remoteHosts']")"
sleep 0.5
ipc remoteHostTest rdp-127.0.0.1-47390
waitfor "[h['status'] for h in d['remoteHosts'] if h['name'] == 'rdp-127.0.0.1-47390'] == ['failed']" 10 \
    && result remote-desktop-test-closed-port PASS || result remote-desktop-test-closed-port FAIL "$(q "['remoteHosts']")"

ipc remoteHostConnect rdp-127.0.0.1-47389
i=0; until pgrep -f 'sdl-freerdp3 /v:127.0.0.1:47389' >/dev/null || [ $i -ge 40 ]; do sleep 0.25; i=$((i+1)); done
pgrep -af 'sdl-freerdp3 /v:127.0.0.1:47389' | grep -q '/cert:tofu' \
    && result remote-desktop-rdp-launches PASS || result remote-desktop-rdp-launches FAIL "argv $(q "['remoteLast']"); err $(q "['remoteError']"); log $(tail -c 400 "$XDG_RUNTIME_DIR/shani-remote-desktop.log" 2>/dev/null)"
pkill -f 'sdl-freerdp3 /v:127.0.0.1' 2>/dev/null || true

w0=$(niri msg -j windows | python3 -c 'import json,sys; print(len(json.load(sys.stdin)))')
ipc remoteHostConnect ssh-127.0.0.1-47389
i=0; until pgrep -f 'ssh -o StrictHostKeyChecking=accept-new' >/dev/null || [ $i -ge 40 ]; do sleep 0.25; i=$((i+1)); done
sleep 1
w1=$(niri msg -j windows | python3 -c 'import json,sys; print(len(json.load(sys.stdin)))')
pgrep -f 'ssh -o StrictHostKeyChecking=accept-new' >/dev/null && [ "$w1" -gt "$w0" ] \
    && result remote-ssh-opens-in-terminal PASS || result remote-ssh-opens-in-terminal FAIL "windows $w0 -> $w1; argv $(q "['remoteLast']")"
pkill -f 'ssh -o StrictHostKeyChecking=accept-new' 2>/dev/null || true

ipc remoteHostConnect vnc-127.0.0.1-5901
waitfor "'tigervnc' in d['remoteError']" 5 \
    && result remote-vnc-missing-viewer-says-package PASS || result remote-vnc-missing-viewer-says-package FAIL "$(q "['remoteError']")"

# the form: picking "Remote desktop (RDP)" by its accessible name hides the
# SSH-only fields (key, ProxyJump, -o options) and offers 3389 as the port
A11Y=${A11Y:-/testbed/lib/a11y_client.py}
ipc terminalAppOpen; sleep 1.5
timeout 20 python3 "$A11Y" press "button:^Add host" >/dev/null 2>&1; sleep 0.8
for role in "radio button" "check box" "push button" "button" "toggle button"; do
    timeout 20 python3 "$A11Y" press "$role:^Remote desktop \\(RDP\\)" >/dev/null 2>&1 && break
done
sleep 0.8
shot remote-hosts-rdp-form
# what is on screen, not the tree (a hidden field stays in the tree): the form's
# lower half of the window, read back
form=$(magick /work/out/shots/remote-hosts-rdp-form.png -crop 700x260+550+740 -resize 200% -colorspace Gray png:- | tesseract - - --psm 6 2>/dev/null | tr '\n' ' ')
case "$form" in *"SSH key"*|*ProxyJump*) ok=0 ;; *3389*"viewer asks"*) ok=1 ;; *) ok=0 ;; esac
[ "$ok" = 1 ] && result remote-desktop-form-hides-ssh-fields PASS \
    || result remote-desktop-form-hides-ssh-fields FAIL "read: $(echo "$form" | head -c 200)"
ipc terminalAppClose

kill $LISTENER 2>/dev/null || true
rm -f "$HOME/.ssh/shani-terminal-hosts.json"
mv -f /tmp/hosts-before.json "$HOME/.ssh/shani-terminal-hosts.json" 2>/dev/null || true
