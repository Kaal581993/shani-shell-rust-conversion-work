# sourced by dev/shell-test.sh (or alone: sh dev/check.sh shell=plurals)
# ---- a count says its word in the singular for one: "%1 files" through
#      Tr.t showed "1 files, 0 folders" in a folder's Properties. The real
#      Common/Tr.qml runs in its own offscreen Quickshell per language (the
#      rule: French says 0 in the singular too; the catalog's own words are
#      checked in the started shell, languages.sh lang-german-plural).
PL=/tmp/plurals-check
rm -rf $PL; mkdir -p $PL/cfg $PL/home
ln -s /work/shani/Common $PL/cfg/Common; ln -s /work/shani/Services $PL/cfg/Services; ln -s /work/shani/i18n $PL/cfg/i18n
cat > $PL/cfg/shell.qml <<'Q'
import QtQuick
import Quickshell
import qs.Common
ShellRoot {
    Timer { interval: 1500; running: true; onTriggered: {
        console.log("PLURAL " + [0, 1, 2].map(n => Tr.p(n, "%1 file", "%1 files") + ", " + Tr.p(n, "%1 folder", "%1 folders")).join(" | ")
            + " | " + Tr.p(1, "%1 notification", "%1 notifications") + " | " + Tr.p(3, "%1 notification", "%1 notifications"));
        Qt.quit(); } }
}
Q
pl_run() {
    HOME=$PL/home XDG_CACHE_HOME=$PL/home/cache XDG_STATE_HOME=$PL/home/state XDG_CONFIG_HOME=$PL/home/config \
    SHANI_SHELL_LANG=$1 QT_QPA_PLATFORM=offscreen timeout 20 quickshell -p $PL/cfg 2>&1 | grep -oE 'PLURAL .*' | tail -1
}
for want in \
    "en|PLURAL 0 files, 0 folders | 1 file, 1 folder | 2 files, 2 folders | 1 notification | 3 notifications" \
    "fr|PLURAL 0 file, 0 folder | 1 file, 1 folder | 2 files, 2 folders | 1 notification | 3 notifications"; do
    lang=${want%%|*}; want=${want#*|}
    got=$(pl_run $lang)
    echo "  $lang: $got"
    [ "$got" = "$want" ] && result plurals-say-one-$lang PASS || result plurals-say-one-$lang FAIL "${got:-no answer}"
done
