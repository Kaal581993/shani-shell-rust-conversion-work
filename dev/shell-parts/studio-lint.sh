# sourced by dev/shell-test.sh (or alone: sh dev/check.sh shell=studio-lint)
# ---- Studio's syntax check runs the real qmllint ----
# On Arch qmllint lives in /usr/lib/qt6/bin, off PATH; it reports on stderr
# and its verdict is the exit code. A sound file passes, a broken one fails
# with qmllint's own words.
mkdir -p /tmp/lint
printf 'import QtQuick\nItem { width: 10 }\n' > /tmp/lint/good.qml
printf 'import QtQuick\nItem { width: \n' > /tmp/lint/bad.qml
ipc studioLint /tmp/lint/good.qml
waitfor "d['studioLint']['ok'] is True" 10 \
    && result studio-lint-passes-sound-file PASS || result studio-lint-passes-sound-file FAIL "$(q "['studioLint']")"
ipc studioLint /tmp/lint/bad.qml
waitfor "d['studioLint']['ok'] is False and 'bad.qml' in d['studioLint']['errors']" 10 \
    && result studio-lint-fails-broken-file PASS || result studio-lint-fails-broken-file FAIL "$(q "['studioLint']")"
