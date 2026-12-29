# sourced by dev/shell-test.sh (or alone: sh dev/check.sh shell=ssh-keys)
# ---- Settings > Account > SSH keys: Remove revokes the key it shows ---------
# The page lists A, B and C. Then the file changes behind it (an editor,
# ssh-copy-id from elsewhere): A is gone. Remove on B, pressed twice (it asks),
# must revoke B - by position it once revoked C and left B able to log in.
A11Y=${A11Y:-/testbed/lib/a11y_client.py}
AK=/root/.ssh/authorized_keys
mkdir -p /root/.ssh && chmod 700 /root/.ssh
[ -f "$AK" ] && cp "$AK" /tmp/ssh-keys-saved
: > "$AK"
for n in A B C; do
    rm -f /tmp/sshk-$n /tmp/sshk-$n.pub
    ssh-keygen -q -t ed25519 -N '' -C "key-$n" -f /tmp/sshk-$n >/dev/null
    cat /tmp/sshk-$n.pub >> "$AK"
done
chmod 600 "$AK"

ipc settingsAt account ssh-keys
# the rows come once ssh-keygen has read the fingerprints
listed() { timeout 20 python3 "$A11Y" find "Remove key-B" 2>/dev/null | grep -q "Remove key-B"; }
i=0; until listed || [ $i -ge 10 ]; do sleep 1; i=$((i+1)); done
listed && result ssh-keys-listed PASS || result ssh-keys-listed FAIL "no Remove key-B: $(timeout 20 python3 "$A11Y" find "key-" 2>&1 | head -3 | tr '\n' ';')"

sed -i '/key-A$/d' "$AK"          # behind the page's back
timeout 20 python3 "$A11Y" press "button:^Remove key-B" >/dev/null 2>&1; sleep 0.5
[ "$(grep -c key- "$AK")" = 2 ] && result ssh-keys-remove-asks-first PASS || result ssh-keys-remove-asks-first FAIL "$(awk '{print $3}' "$AK" | tr '\n' ' ')"
timeout 20 python3 "$A11Y" press "button:^Remove key-B" >/dev/null 2>&1
i=0; until ! grep -q key-B "$AK" || [ $i -ge 20 ]; do sleep 0.25; i=$((i+1)); done
left=$(awk '{print $3}' "$AK" | tr '\n' ' ')
[ "$left" = "key-C " ] && result ssh-keys-remove-revokes-the-key-shown PASS || result ssh-keys-remove-revokes-the-key-shown FAIL "left: $left"

ipc settingsClose 2>/dev/null
if [ -f /tmp/ssh-keys-saved ]; then mv /tmp/ssh-keys-saved "$AK"; else rm -f "$AK"; fi
rm -f /tmp/sshk-A /tmp/sshk-A.pub /tmp/sshk-B /tmp/sshk-B.pub /tmp/sshk-C /tmp/sshk-C.pub
