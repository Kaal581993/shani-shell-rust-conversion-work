# sourced by dev/shell-test.sh (or alone: sh dev/check.sh shell=invert-colours)
# ---- Invert colours (Settings > Accessibility): bridge/gamma.py takes the
#      outputs' gamma (wlsunset steps aside). Nested niri has no real gamma, so
#      this checks the plumbing - it runs, connects, and says why it cannot -
#      the ramps themselves are tests/test_gamma.py's; on a real output the testbed's ----
settings '{"invertColours": true}'
waitfor "d['invertColours'] and d['gammaSaid'] != ''" 8 \
    && result invert-colours-runs-the-gamma-client PASS "$(q "['gammaSaid']" | head -c 120)" \
    || result invert-colours-runs-the-gamma-client FAIL "on $(q "['invertColours']"), said '$(q "['gammaSaid']")'"
pgrep -x wlsunset >/dev/null && result invert-colours-wlsunset-steps-aside FAIL "wlsunset still running" || result invert-colours-wlsunset-steps-aside PASS
python3 /work/bridge/gamma.py --check | sed 's/^/  gamma check: /'
settings '{}'
waitfor "not d['invertColours']" 3 >/dev/null
