# sourced by dev/shell-test.sh (or alone: sh dev/check.sh shell=launcher-typos)
# ---- the launcher forgives a typo: apps and actions, below every real match ----------------
ipc launcher "calcualtor"
waitfor "d['topResult'] == 'Calculator'" 4 && result launcher-typo-app PASS || result launcher-typo-app FAIL "$(q "['topResult']")"
ipc closeAll; ipc launcher "settngs"
waitfor "'settings' in (d['topResult'] or '').lower()" 4 && result launcher-typo-action PASS || result launcher-typo-action FAIL "$(q "['topResult']")"
# what was typed exactly still comes first
ipc closeAll; ipc launcher "text edi"
waitfor "d['topResult'] == 'Text Editor'" 4 && result launcher-exact-before-typo PASS || result launcher-exact-before-typo FAIL "$(q "['topResult']")"
ipc closeAll
# another system's name, and a problem in a sentence (Common/Synonyms.js)
finds() { ipc closeAll; ipc launcher "$2"; waitfor "d['topResult'] == '$3'" 8 && result "$1" PASS || result "$1" FAIL "$(qq "d['topResult'], d['launcherSections'], d.get('launcherText')")"; }
finds launcher-another-systems-name "task manager" "System Monitor"
shot launcher-another-systems-name 1.5
finds launcher-undo-an-update "undo update" "Updates"
finds launcher-a-problem "my wifi is not working" "Network settings"
waitfor "'Guide' in d['launcherSections']" 3 && result launcher-a-problem-has-its-guide PASS || result launcher-a-problem-has-its-guide FAIL "$(q "['launcherSections']")"
shot launcher-a-problem 1.5
finds launcher-an-exact-app-stays-first "calculator" "Calculator"
ipc closeAll
