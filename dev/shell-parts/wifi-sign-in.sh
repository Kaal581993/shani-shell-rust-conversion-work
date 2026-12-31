# sourced by dev/shell-test.sh (or alone: sh dev/check.sh shell=wifi-sign-in)
# ---- a work or university network (WPA Enterprise): the form filled by click and
#      typing, from an .eap-config profile too, and the real NetworkManager of the
#      session keeping it; the box has no Wi-Fi card, so it is saved for later;
#      a refused sign-in is tests/test_wifi_enterprise.py's (a stand-in service) ----
A11Y=${A11Y:-/testbed/lib/a11y_client.py}
press() { timeout 20 python3 "$A11Y" press "$1" >/dev/null 2>&1; }
nmcli connection delete Campus >/dev/null 2>&1
# every sign-in this makes is one NetworkManager's own library calls valid
python3 - <<'PY' && result wifi-sign-in-valid PASS || result wifi-sign-in-valid FAIL
import sys, gi
gi.require_version("NM", "1.0")
from gi.repository import NM, GLib
sys.path.insert(0, "/work/bridge")
import wifi_enterprise as we
open("/tmp/we-ca.pem", "w").write("x"); open("/tmp/we-me.p12", "w").write("x")
base = {"ssid": "Campus", "username": "asha@uni.example", "password": "pw", "domain": "uni.example"}
for more in ({}, {"method": "ttls", "inner": "pap"}, {"method": "ttls", "inner": "gtc", "anonymous": "a@uni.example"},
             {"check": "none"}, {"hidden": True}, {"domain": "a.uni.example;b.uni.example"}):
    c = NM.SimpleConnection.new_from_dbus(GLib.Variant("a{sa{sv}}", we.settings_for({**base, **more})))
    c.verify(); assert c.get_setting_802_1x().verify_secrets(c)
PY
ipc closeAll; ipc netWifi true; ipc controlCenter wifi; sleep 1.5
if [ "$(q "['controlCenter']")" != True ]; then result wifi-sign-in-panel FAIL; fi
press "list item:^Hidden network" || press "button:^Hidden network" || press "^Hidden network"; sleep 0.8; shot wifi-hidden 0.3
press "^Work or university account" || press "button:^Work or university account"; sleep 0.8
[ "$(q "['wifiSignInHidden']")" = True ] && result wifi-sign-in-opens PASS || result wifi-sign-in-opens FAIL "$(q "['wifiSignIn'], d['expanded']")"
shot wifi-sign-in 0.4
wtype 'asha@uni.example'; sleep 0.3; wtype -k Return; sleep 0.3; wtype 'pw-Campus-7'; sleep 0.4
[ "$(q "['wifiSignInForm']['username']")" = "asha@uni.example" ] && [ "$(q "['wifiSignInForm']['password']")" = True ] \
    && result wifi-sign-in-typed PASS || result wifi-sign-in-typed FAIL "$(q "['wifiSignInForm']")"
# a profile fills the rest and keeps what was typed
cat > /tmp/campus.eap-config <<'XML'
<?xml version="1.0"?><EAPIdentityProviderList><EAPIdentityProvider ID="uni.example"><AuthenticationMethods><AuthenticationMethod>
<EAPMethod><Type>21</Type></EAPMethod><ServerSideCredential><ServerID>radius.uni.example</ServerID></ServerSideCredential>
<ClientSideCredential><OuterIdentity>anonymous@uni.example</OuterIdentity></ClientSideCredential>
<InnerAuthenticationMethod><NonEAPAuthMethod><Type>1</Type></NonEAPAuthMethod></InnerAuthenticationMethod>
</AuthenticationMethod></AuthenticationMethods><CredentialApplicability><IEEE80211><SSID>Campus</SSID></IEEE80211></CredentialApplicability>
</EAPIdentityProvider></EAPIdentityProviderList>
XML
ipc wifiProfile /tmp/campus.eap-config
waitfor "d['wifiSignIn'] == 'Campus' and d['wifiSignInForm']['method'] == 'ttls' and d['wifiSignInForm']['domain'] == 'radius.uni.example' and d['wifiSignInForm']['username'] == 'asha@uni.example'" 5 \
    && result wifi-sign-in-profile PASS || result wifi-sign-in-profile FAIL "$(q "['wifiSignIn'], d['wifiSignInForm']")"
sleep 0.4; shot wifi-sign-in-filled 0.3
press "button:^Connect$"
waitfor "d['wifiSignInStatus'] == 'saved'" 12 && result wifi-sign-in-saved PASS || result wifi-sign-in-saved FAIL "$(q "['wifiSignInStatus'], d['wifiSignInForm']")"
got=$(nmcli -s -t -f 802-11-wireless-security.key-mgmt,802-1x.eap,802-1x.phase2-auth,802-1x.identity,802-1x.password,802-1x.domain-suffix-match connection show Campus 2>&1 | tr '\n' ' ')
case "$got" in *key-mgmt:wpa-eap*eap:ttls*identity:asha@uni.example*suffix-match:radius.uni.example*auth:pap*password:pw-Campus-7*|*wpa-eap*ttls*pap*asha*pw-Campus-7*radius*) result wifi-sign-in-in-networkmanager PASS ;; *) result wifi-sign-in-in-networkmanager FAIL "$got" ;; esac
grep -rq 'pw-Campus-7' /work/out/logs/*.log 2>/dev/null && result wifi-password-not-logged FAIL || result wifi-password-not-logged PASS
nmcli connection delete Campus >/dev/null 2>&1; rm -f /tmp/we-ca.pem /tmp/we-me.p12 /tmp/campus.eap-config; ipc netWifi false; ipc closeAll
