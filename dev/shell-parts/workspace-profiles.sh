# sourced by dev/shell-test.sh (or alone: sh dev/check.sh shell=workspace-profiles)
# ---- Workspace profiles: an app started on a throwaway or sandboxed workspace
#      goes through bubblewrap (bridge/sandbox.py). The box has no user
#      namespaces, so bwrap cannot start here: what this checks is that the
#      profile reaches bwrap and the failure is said, not swallowed. That the
#      sandbox keeps home and the network out is tests/test_sandbox.py's, run
#      where bwrap works ----
ipc closeAll; ipc dismissAll 2>/dev/null
key=$(q "['wsKey']")
settings "{\"workspaceProfiles\": {\"$key\": {\"profile\": \"throwaway\", \"net\": true}}}"
waitfor "d['wsProfile'] == 'throwaway'" 4 \
    && result workspace-profile-follows-focus PASS "$key" || result workspace-profile-follows-focus FAIL "key '$key', profile '$(q "['wsProfile']")'"
ipc launchApp org.gnome.Calculator
waitfor "d['launchHow'] == 'throwaway'" 4 >/dev/null
waitfor "any('Could not open' in s for s in d['notificationSummaries'])" 8 \
    && q "['notificationBodies']" | grep -qi 'throwaway workspace could not start it' \
    && result workspace-profile-reaches-bwrap PASS \
    || result workspace-profile-reaches-bwrap FAIL "how '$(q "['launchHow']")', $(q "['notificationSummaries'][-3:]")"
settings '{}'
