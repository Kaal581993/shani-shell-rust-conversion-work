# sourced by dev/shell-test.sh (or alone: sh dev/check.sh shell=irc-real)
# ---- IRC against a real server (UnrealIRCd), not a fake socket --------------
# A second client, alice, sits in the channel and records every line the
# server hands her: what crossed the wire is checked, not the shell's idea of it.
#   - the nick asked for is taken: the shell signs in as nick_
#   - a pasted line break is two messages, never a raw command (it once sent QUIT)
#   - a private message is a conversation, and the reply goes to the person,
#     not to a public channel named after them
#   - text in any script arrives whole
IRC_PORT=${SHANI_IRC_PORT:-16667}
PEER=/tmp/irc-peer

if ! command -v unrealircd >/dev/null; then
    result irc-real SKIP "unrealircd is not in this shani-shell-dev image (sh dev/check.sh --build shell=irc-real)"
else
id ircd >/dev/null 2>&1 || useradd -r -m ircd
cat > /etc/unrealircd/unrealircd.conf <<CONFEOF
include "modules.default.conf";
include "operclass.default.conf";
include "snomasks.default.conf";
loadmodule "cloak_none";
me { name "irc.test"; info "shani harness"; sid "001"; }
admin { "harness"; }
class clients { pingfreq 90; maxclients 100; sendq 200k; recvq 8000; }
allow { mask *; class clients; maxperip 100; }
listen { ip 127.0.0.1; port $IRC_PORT; }
listen { ip 127.0.0.1; port $((IRC_PORT + 30)); options { tls; } }
set {
    network-name "ShaniTest";
    default-server "irc.test";
    services-server "services.test";
    help-channel "#help";
    kline-address "harness@example.com";
    anti-flood { everyone { connect-flood 100:1; } }
    handshake-delay 0;
};
CONFEOF
[ -f /etc/unrealircd/tls/server.cert.pem ] || (cd /etc/unrealircd/tls && openssl req -new -x509 -days 30 -nodes -subj /CN=irc.test \
    -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -keyout server.key.pem -out server.cert.pem >/dev/null 2>&1)
mkdir -p /var/lib/unrealircd /var/log/unrealircd /run/unrealircd
chown -R ircd /etc/unrealircd /var/lib/unrealircd /var/log/unrealircd /run/unrealircd
setpriv --reuid=ircd --regid=ircd --init-groups unrealircd -F >/tmp/unrealircd.log 2>&1 &
IRCD_PID=$!
# the server says when it listens; it took 40 s on a busy machine, and a refused
# connection returns at once, so a count of tries was over in 10 s
i=0; until grep -q 'now listening' /tmp/unrealircd.log 2>/dev/null && python3 -c "import socket; socket.create_connection(('127.0.0.1', $IRC_PORT), 1)" 2>/dev/null || [ $i -ge 240 ]; do sleep 0.25; i=$((i+1)); done

# a plain client: NICK $1, joins $2 if given, logs every line to $PEER.$1.log,
# and sends whatever is written to the FIFO $PEER.$1.in
cat > $PEER.py <<'PY'
import os, select, socket, sys
nick, chan, port = sys.argv[1], sys.argv[2], int(sys.argv[3])
fifo, log = "/tmp/irc-peer.%s.in" % nick, open("/tmp/irc-peer.%s.log" % nick, "ab", buffering=0)
if not os.path.exists(fifo):
    os.mkfifo(fifo)
ctl = os.open(fifo, os.O_RDWR | os.O_NONBLOCK)
s = socket.create_connection(("127.0.0.1", port))
s.sendall(("NICK %s\r\nUSER %s 0 * :%s\r\n" % (nick, nick, nick)).encode())
buf, joined = b"", False
while True:
    r, _, _ = select.select([s, ctl], [], [])
    if ctl in r:
        data = os.read(ctl, 65536)
        for line in data.split(b"\n"):
            if line.strip():
                s.sendall(line.strip() + b"\r\n")
    if s in r:
        d = s.recv(65536)
        if not d:
            break
        buf += d
        while b"\r\n" in buf:
            line, buf = buf.split(b"\r\n", 1)
            log.write(line + b"\n")
            if line.startswith(b"PING "):
                s.sendall(b"PONG " + line[5:] + b"\r\n")
            if b" 001 " in line and chan and not joined:
                s.sendall(("JOIN %s\r\n" % chan).encode())
                joined = True
PY
rm -f $PEER.*.log $PEER.*.in
python3 $PEER.py alice "#shani" $IRC_PORT & ALICE=$!
python3 $PEER.py tester "" $IRC_PORT & SQUAT=$!
# a dead peer leaves its FIFO with no reader: a plain write would wait forever
# (it hung the whole suite once), so the write gives up after 3 s
peer() { timeout 3 sh -c 'printf "%s\n" "$2" > "$1"' sh "$PEER.$1.in" "$2" || echo "peer $1 is gone: '$2' not sent" >&2; }
heard() { grep -aqF -- "$1" $PEER.alice.log 2>/dev/null; }
until_heard() { i=0; until heard "$1" || [ $i -ge 40 ]; do sleep 0.25; i=$((i+1)); done; heard "$1"; }
sleep 1

# ---- the nick is taken (a squatter holds "tester"): the shell takes tester_ --
ipc ircOpen
ipc ircConnect 127.0.0.1 $IRC_PORT tester
waitfor "d['ircStatus'] == 'connected'" 15 && waitfor "d['ircNick'] == 'tester_'" 5 \
    && result irc-real-signs-in-with-a-free-nick PASS "$(q "['ircNick']")" \
    || result irc-real-signs-in-with-a-free-nick FAIL "status $(q "['ircStatus']") nick $(q "['ircNick']") error $(q "['ircError']")"

ipc ircJoin "#shani"
until_heard ":tester_!" && result irc-real-joins PASS || result irc-real-joins FAIL "$(tail -3 $PEER.alice.log)"

# ---- a pasted line break: two messages, and the shell is still there --------
ipc ircSay "#shani" "$(printf 'line one\nQUIT :pasted by accident')"
until_heard "PRIVMSG #shani :QUIT :pasted by accident"
if heard "PRIVMSG #shani :line one" && heard "PRIVMSG #shani :QUIT :pasted by accident" && ! grep -aq "tester_!.* QUIT" $PEER.alice.log; then
    result irc-real-a-line-break-is-a-second-message PASS
else
    result irc-real-a-line-break-is-a-second-message FAIL "$(grep -a 'tester_' $PEER.alice.log | tail -4 | tr '\n' ';')"
fi
[ "$(q "['ircStatus']")" = connected ] && result irc-real-still-connected PASS || result irc-real-still-connected FAIL "$(q "['ircStatus']")"

# ---- a private message: a conversation named alice; the reply is private ----
peer alice "PRIVMSG tester_ :hi, just you"
waitfor "d['ircChannels'] == ['#shani', 'alice'] and d['ircLast'] and d['ircLast']['text'] == 'hi, just you'" 10 \
    && result irc-real-private-message-is-a-conversation PASS "$(q "['ircChannels']")" \
    || result irc-real-private-message-is-a-conversation FAIL "$(q "['ircChannels']") $(q "['ircLast']")"
ipc ircSay alice "back to you"
until_heard "PRIVMSG alice :back to you" && result irc-real-reply-stays-private PASS \
    || result irc-real-reply-stays-private FAIL "$(grep -a 'back to you' $PEER.alice.log | tail -2 | tr '\n' ';')"

# ---- text in another script arrives whole -----------------------------------
peer alice "PRIVMSG #shani :नमस्ते, こんにちは"
waitfor "d['ircLast'] and d['ircLast']['text'] == 'नमस्ते, こんにちは'" 10 \
    && result irc-real-text-arrives-whole PASS || result irc-real-text-arrives-whole FAIL "$(q "['ircLast']")"

ipc ircClose
kill $ALICE $SQUAT 2>/dev/null
kill $IRCD_PID 2>/dev/null; pkill -u ircd unrealircd 2>/dev/null
rm -f $PEER.*.in
fi
