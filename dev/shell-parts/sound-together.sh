# sourced by dev/shell-test.sh (or alone: sh dev/check.sh shell=sound-together)
# ---- several outputs at once, and an app muted for a while (Services/Audio) ----
A11Y=/testbed/lib/a11y_client.py
seen() { timeout 20 python3 $A11Y find "$1" >/dev/null 2>&1; }
until_ok() { i=0; until eval "$1" || [ $i -ge 30 ]; do sleep 0.2; i=$((i+1)); done; eval "$1"; }
mute() { pactl -f json list sink-inputs 2>/dev/null | python3 -c "import json,sys; print([x['mute'] for x in json.load(sys.stdin) if x['properties'].get('application.name')=='$1'])"; }
level() { timeout 4 parecord -d "$1.monitor" --raw --format=s16le --channels=1 --rate=8000 2>/dev/null | head -c 12000 | python3 -c "import sys,array; a=array.array('h',sys.stdin.buffer.read(12000)); print('loud' if a and max(map(abs,a))>300 else 'silent')"; }
python3 -c "
import math,struct,wave
w=wave.open('/tmp/tone.wav','wb'); w.setnchannels(2); w.setsampwidth(2); w.setframerate(48000)
w.writeframes(b''.join(struct.pack('<hh',*(int(9000*math.sin(i*2*math.pi*440/48000)),)*2) for i in range(48000*60)))"
pactl set-default-sink speakers; sleep 0.5
paplay --client-name=Tone --property=application.name=Tone /tmp/tone.wav & TONE=$!
until_ok '[ "$(mute Tone)" = "[False]" ]'
settings '{"togetherSinks": ["speakers", "hdmi"]}'
until_ok '[ "$(pactl get-default-sink)" = shani_together ]' && result together-is-the-output PASS || result together-is-the-output FAIL "$(pactl get-default-sink) $(cat "${XDG_RUNTIME_DIR:-/tmp}/shani-together.conf" 2>&1 | head -c 200)"
sleep 1.5
a=$(level speakers); b=$(level hdmi)
[ "$a $b" = "loud loud" ] && result together-both-play PASS || result together-both-play FAIL "speakers $a, hdmi $b"
ipc controlCenter audio; sleep 1.5
timeout 20 python3 $A11Y press "list item:^Several at once" >/dev/null 2>&1; sleep 0.8
timeout 20 python3 $A11Y press "button:^More: Tone" >/dev/null 2>&1; sleep 0.8
shot sound-together 0.4
timeout 20 python3 $A11Y find "Tone|together|combine" 2>&1 | sed 's/^/INFO /' | head -8
# for a while: 15 minutes from the button
timeout 20 python3 $A11Y press "Mute Tone for 15 min" >/dev/null 2>&1
until_ok '[ "$(mute Tone)" = "[True]" ]' && seen "Muted for 15 more minutes" && result mute-for-a-while PASS || result mute-for-a-while FAIL "$(mute Tone)"
shot sound-muted 0.4
# time up in two seconds: the sound is back by itself
settings "{\"mutedApps\": {\"Tone\": $(( $(date +%s) * 1000 + 2500 ))}}"
until_ok '[ "$(mute Tone)" = "[False]" ]' && result mute-ends-by-itself PASS || result mute-ends-by-itself FAIL "$(mute Tone)"
# one output picked again: the other goes quiet
timeout 20 python3 $A11Y press "list item:^Speakers$" >/dev/null 2>&1
until_ok '[ "$(pactl get-default-sink)" = speakers ]'; sleep 1.5
a=$(level speakers); b=$(level hdmi)
[ "$a $b" = "loud silent" ] && ! pgrep -f shani-together.conf >/dev/null && result together-ends PASS || result together-ends FAIL "speakers $a, hdmi $b, default $(pactl get-default-sink)"
# with the sound effects on, they play into the several outputs
settings '{"fxEnabled": true, "togetherSinks": ["speakers", "hdmi"]}'
until_ok 'pgrep -f shani-together.conf >/dev/null && [ "$(pactl get-default-sink)" = effect_input.shani ] && grep -q "target.object = .shani_together" "${XDG_RUNTIME_DIR:-/tmp}/shani-effects.conf"'; sleep 2.5
a=$(level speakers); b=$(level hdmi)
[ "$a $b" = "loud loud" ] && result together-with-effects PASS || result together-with-effects FAIL "speakers $a, hdmi $b, default $(pactl get-default-sink), $(grep -o 'target.object[^}]*' "${XDG_RUNTIME_DIR:-/tmp}/shani-effects.conf")"
settings '{"fxEnabled": false}'
kill $TONE 2>/dev/null; ipc closeAll; settings '{"togetherSinks": [], "mutedApps": {}}'
