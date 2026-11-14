#!/bin/bash
# Bluetooth: packaged, enabled in the build (it used to be MASKED), a safe tool, menu integration, and a security audit.
HERE=$(cd "$(dirname "$0")/.." && pwd); T=$(mktemp -d); trap 'rm -rf "$T"' EXIT; f=0
ok(){ if [ "$2" = 0 ]; then echo "PASS  $1"; else echo "FAIL  $1"; f=$((f+1)); fi; }
B="$HERE/overlay/usr/local/bin"
# --- packaging and build
pk=$(sed 's/#.*//' "$HERE/packages.txt" | tr -s ' \n' '\n\n')
for p in bluez bluez-obexd blueman libspa-0.2-bluetooth; do grep -qx "$p" <<<"$pk"; ok "package $p is in packages.txt" $?; done
mask=$(grep -E "^for s in .*systemctl mask" "$HERE/build-iso.sh")
! grep -qw bluetooth <<<"$mask"; ok "the build no longer disables+masks bluetooth.service (it did before: Bluetooth could never work)" $?
grep -q "systemctl unmask bluetooth" "$HERE/build-iso.sh" && grep -q "systemctl enable bluetooth" "$HERE/build-iso.sh"; ok "the build unmasks and enables bluetooth.service" $?
grep -q "bluetoothctl blueman-manager" "$HERE/build-iso.sh"; ok "the build's sanity check requires bluetoothctl and blueman-manager" $?
# --- the tool, driven by a fake bluetoothctl / rfkill
mkdir -p "$T/bin" "$T/sys/hci0"; : > "$T/calls"
cat > "$T/bin/bluetoothctl" <<'STUB'
#!/bin/bash
echo "bluetoothctl $*" >> "$CALLS"
args="$*"
case "$args" in
  show) printf 'Controller AA:BB:CC:00:11:22 (public)\n\tName: nullos\n\tAlias: nullos\n\tPowered: %s\n\tDiscoverable: %s\n\tPairable: yes\n' "${BT_POWERED:-yes}" "${BT_DISC:-no}";;
  "devices Paired") printf 'Device 00:11:22:33:44:55 My Headphones\nDevice 66:77:88:99:AA:BB Old Mouse\n';;
  devices) printf 'Device 00:11:22:33:44:55 My Headphones\nDevice DE:AD:BE:EF:00:01 Strange; speaker $(id)\n';;
  "info 00:11:22:33:44:55") echo "	Connected: yes";;
  "info "*) echo "	Connected: no";;
esac
exit 0
STUB
cat > "$T/bin/rfkill" <<'STUB'
#!/bin/bash
echo "rfkill $*" >> "$CALLS"; [ "$1" = list ] && printf '0: hci0: Bluetooth\n\tSoft blocked: no\n\tHard blocked: no\n'; exit 0
STUB
chmod +x "$T/bin/"*; export CALLS="$T/calls" PATH="$T/bin:$PATH" NS_BT_SYS="$T/sys"
nb() { bash "$B/ns-bluetooth" "$@"; }
out=$(nb status); echo "$out" | sed 's/^/   /'
echo "$out" | grep -q "powered      yes" && echo "$out" | grep -q "paired       2 device(s), 1 connected"; ok "status: powered, 2 paired, 1 connected (parsed from bluetoothctl)" $?
BT_DISC=yes nb status | grep -q "visible to every device nearby"; ok "status warns when the computer is discoverable" $?
: > "$CALLS"; nb on >/dev/null; grep -q "rfkill unblock bluetooth" "$CALLS" && grep -q "bluetoothctl power on" "$CALLS"; ok "'on' unblocks the radio switch and powers the adapter" $?
: > "$CALLS"; nb off >/dev/null; grep -q "bluetoothctl power off" "$CALLS" && grep -q "rfkill block bluetooth" "$CALLS"; ok "'off' powers down AND blocks the radio" $?
: > "$CALLS"; nb discoverable on >/dev/null; grep -q "bluetoothctl discoverable on" "$CALLS"; ok "discoverable on" $?
nb discoverable maybe >/dev/null 2>&1; [ $? -ne 0 ]; ok "discoverable rejects anything but on/off" $?
: > "$CALLS"; nb scan 12 >/dev/null; grep -q "bluetoothctl --timeout 12 scan on" "$CALLS"; ok "scan uses a bounded timeout (12 s)" $?
for bad in 0 2 61 999 abc "5;reboot" '$(id)' -1; do nb scan "$bad" >/dev/null 2>&1; [ $? -ne 0 ] || { echo "   scan accepted: $bad"; f=$((f+1)); }; done; ok "scan rejects timeouts outside 3-60 and non-numbers" 0
: > "$CALLS"; nb pair 00:11:22:33:44:55 >/dev/null; grep -q "bluetoothctl --timeout 45 --agent NoInputNoOutput pair 00:11:22:33:44:55" "$CALLS" && grep -q "trust 00:11:22:33:44:55" "$CALLS" && grep -q "connect 00:11:22:33:44:55" "$CALLS"; ok "pair: pairs with a simple-pairing agent, then trusts and connects" $?
: > "$CALLS"; nb remove 66:77:88:99:AA:BB >/dev/null; grep -q "bluetoothctl remove 66:77:88:99:AA:BB" "$CALLS"; ok "remove (forget) a device" $?
: > "$CALLS"
for bad in "zz:zz:zz:zz:zz:zz" "00:11:22:33:44" "00:11:22:33:44:55;reboot" '$(touch /tmp/btpwn)' "00:11:22:33:44:55 --help" "" "../../etc/passwd" "00-11-22-33-44-55"; do nb pair "$bad" >/dev/null 2>&1; [ $? -ne 0 ] || { echo "   pair accepted: $bad"; f=$((f+1)); }; done
[ ! -e /tmp/btpwn ] && ! grep -qE "pair .*(zz|reboot|passwd|help)" "$CALLS"; ok "hostile or malformed MAC addresses are rejected and never reach bluetoothctl" $?
nb devices | grep -q "^DE:AD:BE:EF:00:01  Strange; speaker"; ok "device names with shell characters are shown as plain text, never executed" $?
rmdir "$T/sys/hci0"; out=$(nb status 2>&1); rc=$?; [ $rc -eq 3 ] && echo "$out" | grep -q "No Bluetooth adapter found"; ok "no adapter (typical VM): clear message and exit code 3, no crash" $?
mkdir "$T/sys/hci0"; PATH="/usr/bin:/bin" NS_BT_SYS="$T/sys" bash "$B/ns-bluetooth" status >/dev/null 2>&1; [ $? -eq 127 ] || [ -x /usr/bin/bluetoothctl ]; ok "bluetoothctl missing: reports it instead of failing silently" $?
# --- menu / key / autostart integration
grep -q '"Bluetooth") exec ns-bluetooth' "$B/ns-start" && grep -q '"Network / Wi-Fi" "Bluetooth"' "$B/ns-start"; ok "start menu has Bluetooth" $?
grep -q "Bluetooth\*) exec ns-bluetooth" "$B/ns-settings"; ok "Settings menu has Bluetooth" $?
grep -q "<command>ns-bluetooth</command>" "$B/ns-genmenu"; ok "right-click menu has Bluetooth" $?
grep -q 'bindsym $mod+Shift+b exec --no-startup-id ns-bluetooth' "$HERE/overlay/etc/skel/.config/i3/config"; ok "Super+Shift+B opens Bluetooth" $?
[ "$(grep -c 'mod+Shift+b ' "$HERE/overlay/etc/skel/.config/i3/config")" = 1 ]; ok "…and that key was not already used for something else" $?
grep -q "run blueman-applet" "$B/ns-autostart" && grep -q "/sys/class/bluetooth" "$B/ns-autostart"; ok "the tray applet (pairing agent) starts only when an adapter exists" $?
# --- Security Center audit
python3 - "$HERE" <<'PY'
import os, sys, tempfile
here = sys.argv[1]; tmp = tempfile.mkdtemp(); os.environ["NULLOS_ROOT"] = tmp
sys.path.insert(0, here + "/overlay/usr/lib/nullos")
from secd import sysmon
bad = 0
def chk(c, m):
    global bad; print(("PASS  " if c else "FAIL  ") + m); bad += 0 if c else 1
sysmon.BT_SYS = tmp + "/nobt"; chk(sysmon.bluetooth()["status"] == "unsupported", "audit: no adapter -> unsupported (VM), not a failure")
os.makedirs(tmp + "/bt/hci0"); sysmon.BT_SYS = tmp + "/bt"
def fake(powered, disc, rc=0):
    show = "Controller AA (public)\n\tPowered: %s\n\tDiscoverable: %s\n\tPairable: yes\n" % (powered, disc)
    return lambda cmd, **k: (rc, show if cmd[1] == "show" else "Device 00:11:22:33:44:55 A\nDevice 66:77:88:99:AA:BB B\n", "")
for (p, d, st, why) in (("yes", "no", "active", "on, not discoverable"), ("yes", "yes", "degraded", "discoverable is a finding"), ("no", "no", "inactive", "switched off")):
    sysmon.run = fake(p, d); r = sysmon.bluetooth(); chk(r["status"] == st, "audit: powered=%s discoverable=%s -> %s (%s)" % (p, d, r["status"], why))
sysmon.run = fake("yes", "no"); chk("2 paired" in sysmon.bluetooth()["detail"], "audit counts paired devices")
sysmon.run = lambda cmd, **k: (1, "", "no bluetoothd"); chk(sysmon.bluetooth()["status"] == "unknown", "audit: bluetoothd not answering -> unknown (never 'ok')")
sys.exit(1 if bad else 0)
PY
[ $? = 0 ] || f=$((f+1))
grep -q '"bluetooth": sysmon.bluetooth' "$HERE/overlay/usr/lib/nullos/secd/service.py" && grep -q "bluetooth | all\|apparmor|bluetooth" "$B/ns-secure"; ok "ns-secure audit bluetooth is wired in" $?
[ $f -eq 0 ] && echo "BLUETOOTH: ALL PASSED" || echo "BLUETOOTH: $f FAILED"; exit $f
