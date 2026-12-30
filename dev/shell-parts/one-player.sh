# sourced by dev/shell-test.sh (or alone: sh dev/check.sh shell=one-player)
# ---- one player at a time: a player that starts pauses the one playing
#      (two played over each other); the switch in Sound turns it off ----
mp() { gdbus call --session -d "org.mpris.MediaPlayer2.$1" -o /org/mpris/MediaPlayer2 -m "org.mpris.MediaPlayer2.Player.$2" >/dev/null 2>&1; }
settings '{}'
python3 /work/dev/fake-mpris.py "Song" "Artist" >/dev/null 2>&1 & OP1=$!
waitfor "'Shani Player' in d['playersPlaying']" 5
FAKE_MPRIS_NAME="Video" FAKE_MPRIS_BUS=video python3 /work/dev/fake-mpris.py "Clip" "Someone" >/dev/null 2>&1 & OP2=$!
waitfor "'Video' in d['playersPlaying']" 5
mp video Pause; waitfor "'Video' not in d['playersPlaying']" 3
p0=$(q "['pausedForOthers']")
mp video Play
waitfor "d['playersPlaying'] == ['Video']" 3 && result one-player-pauses-the-other PASS \
    || result one-player-pauses-the-other FAIL "playing $(q "['playersPlaying']") (paused $p0 -> $(q "['pausedForOthers']"))"
settings '{"onePlayer": false}'; sleep 0.5
mp shani Play
waitfor "sorted(d['playersPlaying']) == ['Shani Player', 'Video']" 3 && result one-player-switch-off PASS \
    || result one-player-switch-off FAIL "playing $(q "['playersPlaying']")"
settings '{}'
kill $OP1 $OP2 2>/dev/null; sleep 0.5
