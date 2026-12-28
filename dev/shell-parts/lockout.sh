# sourced by dev/shell-test.sh (or alone: sh dev/check.sh shell=lockout)
# ---- locked out: the lock screen says so, not "Wrong password" ----
# A PAM stack with faillock (deny=1, even for root) under the lock screen: one
# wrong password locks the account, and the next attempt - even with the right
# password - is refused by faillock with its own message ("The account is locked
# due to 1 failed logins ... left to unlock"). That message used to be replaced
# by a plain "Wrong password", so a locked-out person kept typing.
fl=/tmp/shani-lockpam
rm -rf "$fl"; mkdir -p "$fl/tally"
opts="deny=1 unlock_time=600 even_deny_root root_unlock_time=600 dir=$fl/tally"
cat > "$fl/shani-lock" <<PAM
auth required pam_faillock.so preauth $opts
auth [success=1 default=ignore] pam_unix.so
auth [default=die] pam_faillock.so authfail $opts
auth sufficient pam_faillock.so authsucc $opts
auth required pam_deny.so
account required pam_permit.so
PAM
echo 'root:shani-test' | chpasswd
lockout_shell() {
    stopshell "$(pgrep -o -x qs)"
    SHANI_PAM_DIR="$1" QS_ICON_THEME=$QS_ICON_THEME QT_LINUX_ACCESSIBILITY_ALWAYS_ON=1 qs -p /work/shani >>/work/out/logs/qs.log 2>&1 &
    i=0; until st >/dev/null 2>&1 || [ $i -ge 300 ]; do sleep 0.05; i=$((i+1)); done
}
lockout_shell "$fl"
ipc lock
waitfor "d['locked'] and d['lockSecure']" 5 || result lockout-locks FAIL "$(q "['locked']")"
sleep 1    # the password field has focus once the lock surface is up
wtype "wrong-password" -k Return; sleep 0.5
waitfor "not d['lockBusy']" 8
[ -s "$fl/tally/root" ] && result lockout-failure-recorded PASS \
    || result lockout-failure-recorded FAIL "no tally: $(q "['lockMessage']")"
wtype "shani-test" -k Return; sleep 0.5
waitfor "not d['lockBusy']" 8
waitfor "'locked' in d['lockMessage'].lower() and d['locked']" 4 \
    && result lockout-says-locked PASS || result lockout-says-locked FAIL "$(q "['lockMessage']") locked=$(q "['locked']")"
shot lockout-message 0.3
# back to the shell as it runs everywhere else: the tally cleared, the real stack
rm -rf "$fl/tally"
lockout_shell ""
unlock 2>/dev/null || true
