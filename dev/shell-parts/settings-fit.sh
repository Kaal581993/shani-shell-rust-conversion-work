# sourced by dev/shell-test.sh (or alone: sh dev/check.sh shell=settings-fit)
# ---- every Settings page fits at every shell size: at 1, 1.5 and 2 (1920x1080
#      down to 960x540 logical), each of the categories is opened and asked what
#      does not fit (Ui.fitAudit: text cut with no ellipsis, a control past the
#      side of the page it scrolls in, a button label in an ellipsis, anything
#      past the window). feel.sh asks this of one page; a page's own row of
#      buttons running off the side showed only on that page.
fit() { qs -p /work/shani ipc call shani fitAuditAll 2>/dev/null; }
CATS=$(python3 - <<'PY'
import re
s = open("/work/shani/Modules/Settings/SettingsPage.qml").read()
i = s.index("readonly property var cats: [")
print(" ".join(dict.fromkeys(re.findall(r'\{ ?id: "([a-z-]+)"', s[i:i + 40000]))))
PY
)
for size in 1 1.5 2; do
    settings "{\"formFactorScales\": {\"winit\": $size}}"
    waitfor "abs(d['uiScale'] - $size) < 0.01" 5 || { result "settings-fit-at-$size" FAIL "shell size never became $size"; continue; }
    bad=""; n=0
    for cat in $CATS; do
        ipc settingsCategory "$cat"; sleep 0.9
        out=$(fit)
        k=$(printf '%s' "$out" | python3 -c "import json,sys; print(len(json.load(sys.stdin)))" 2>/dev/null || echo -1)
        n=$((n + 1))
        if [ "$k" != 0 ]; then
            bad="$bad | $cat: $(printf '%s' "$out" | python3 -c "import json,sys; print('; '.join(json.load(sys.stdin)[:3]))" 2>/dev/null | head -c 300)"
            shot "settings-fit-$size-$cat" 0.1
        fi
    done
    [ -z "$bad" ] && result "settings-fit-at-$size" PASS "$n pages" || result "settings-fit-at-$size" FAIL "$(printf '%s' "$bad" | head -c 3000)"
    ipc closeAll
done
settings '{}'; sleep 0.8
