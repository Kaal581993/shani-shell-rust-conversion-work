# sourced by dev/shell-test.sh (or alone: sh dev/check.sh shell=search-providers)
# ---- apps' search providers are asked together: two that take 0.9 s each
#      answer together in under 2 s with start-up, not 2.4+ (they were asked one
#      after another) ----
D=/tmp/sp; rm -rf $D; mkdir -p $D/gnome-shell/search-providers $D/applications
for n in one two; do
    printf '[Desktop Entry]\nType=Application\nName=Slow %s\nExec=true\n' $n > $D/applications/slow-$n.desktop
    printf '[Shell Search Provider]\nDesktopId=slow-%s.desktop\nBusName=org.shani.Slow%s\nObjectPath=/fake/Search\nVersion=2\n' $n $n > $D/gnome-shell/search-providers/slow-$n.ini
done
python3 /work/dev/fake-search-provider.py org.shani.Slowone 900 "Answer one" >/dev/null 2>&1 & sp1=$!
python3 /work/dev/fake-search-provider.py org.shani.Slowtwo 900 "Answer two" >/dev/null 2>&1 & sp2=$!
sleep 1
out=$(XDG_DATA_DIRS=$D python3 - <<'PY'
import json, subprocess, time
t = time.time()
r = subprocess.run(["python3", "/work/bridge/search-providers.py", "query", "anything"], capture_output=True, text=True)
print("%.2f %s" % (time.time() - t, " | ".join(x["name"] for x in json.loads(r.stdout or "[]"))))
PY
)
secs=${out%% *}; names=${out#* }
python3 -c "import sys; sys.exit(0 if float('$secs') < 2.0 else 1)" && [ "$names" = "Answer one | Answer two" ] \
    && result search-providers-asked-together PASS "$secs s: $names" || result search-providers-asked-together FAIL "$secs s: $names"
kill $sp1 $sp2 2>/dev/null
