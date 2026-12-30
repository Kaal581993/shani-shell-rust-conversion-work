# sourced by dev/shell-test.sh (or alone: sh dev/check.sh shell=crash-details)
# ---- a crashed app's notice has Details: what happened (version, signal,
#      systemd-coredump's stack trace), to copy or report - nothing sent ----
ipc dismissAll 2>/dev/null; ipc closeAll
python3 - "$(id -u)" >> /tmp/fake-coredumps.jsonl <<'PY'
import json, sys, time
print(json.dumps({"MESSAGE_ID": "fc2e22bc6ee647b6b90729ab34a250b1", "COREDUMP_COMM": "nautilus",
    "COREDUMP_EXE": "/usr/bin/nautilus", "COREDUMP_SIGNAL_NAME": "SIGSEGV", "COREDUMP_UID": sys.argv[1],
    "COREDUMP_TIMESTAMP": str(int(time.time() * 1e6)),
    "MESSAGE": "Process 4242 (nautilus) of user 0 dumped core.\n\nStack trace of thread 4242:\n#0  0x00007f00 g_type_check_instance (libgobject-2.0.so.0 + 0x1234)\n#1  0x00007f01 main (nautilus + 0x99)"}))
PY
waitfor "any(s.endswith('stopped unexpectedly') for s in d['notificationSummaries'])" 6 >/dev/null
summary=$(qq "([s for s in d['notificationSummaries'] if s.endswith('stopped unexpectedly')] or [''])[-1]")
ipc notificationAct "$summary" details
waitfor "d['crashDetails'] and 'Stack trace of thread 4242' in d['crashReport'] and 'Signal: SIGSEGV' in d['crashReport']" 8 \
    && result crash-details-shows-the-trace PASS "$summary" \
    || result crash-details-shows-the-trace FAIL "'$summary': open $(q "['crashDetails']"), $(q "['crashReport']" | head -c 160)"
shot crash-details 0.5
ipc closeAll; sleep 0.3
