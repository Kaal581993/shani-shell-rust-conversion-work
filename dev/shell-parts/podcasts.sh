# sourced by dev/shell-test.sh (or alone: sh dev/check.sh shell=podcasts)
# ---- every subscribed show loads: Services/Podcasts asks for each feed's
#      items in a row, and a single waiting slot kept only the last - with
#      three shows, the second never loaded. The real service runs in its own
#      offscreen Quickshell over a stand-in bridge (dev/fake-podcast-feeds.py).
PC=/tmp/podcasts-check
rm -rf $PC; mkdir -p $PC/cfg $PC/home
ln -s /work/shani/Common $PC/cfg/Common; ln -s /work/shani/Services $PC/cfg/Services
ln -s /work/shani/i18n $PC/cfg/i18n
cat > $PC/cfg/shell.qml <<'Q'
import QtQuick
import Quickshell
import qs.Services
ShellRoot {
    property var p: Podcasts
    Timer { interval: 6000; running: true; onTriggered: { console.log("EPISODES " + JSON.stringify(Podcasts.episodes.map(e => e.url).sort())); Qt.quit(); } }
}
Q
pc_run() {   # $1: a feed that fails, or ""
    rm -f $PC/calls
    HOME=$PC/home XDG_STATE_HOME=$PC/home/state XDG_CONFIG_HOME=$PC/home/config \
    SHANI_FEEDS_TOOL=/work/dev/fake-podcast-feeds.py FAKE_PODCAST_LOG=$PC/calls FAKE_PODCAST_FAIL="$1" \
    QT_QPA_PLATFORM=offscreen timeout 30 quickshell -p $PC/cfg 2>&1 | grep -oE 'EPISODES .*' | tail -1
}
got=$(pc_run "")
want='EPISODES ["https://ex.org/feed1","https://ex.org/feed2","https://ex.org/feed3"]'
[ "$got" = "$want" ] && result podcasts-every-show-loads PASS \
    || result podcasts-every-show-loads FAIL "${got:-no answer}; asked: $(tr '\n' ' ' < $PC/calls 2>/dev/null)"
got=$(pc_run https://ex.org/feed1)
want='EPISODES ["https://ex.org/feed2","https://ex.org/feed3"]'
[ "$got" = "$want" ] && result podcasts-a-dead-feed-stops-nothing PASS \
    || result podcasts-a-dead-feed-stops-nothing FAIL "${got:-no answer}; asked: $(tr '\n' ' ' < $PC/calls 2>/dev/null)"
