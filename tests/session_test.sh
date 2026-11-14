#!/bin/bash
# Regression: "ns-mode floating says floating but you stay in tiling". lightdm prefers the user's REMEMBERED session and
# autologin-session over the system default; ns-mode also logged out even when the switch had failed.
HERE=$(cd "$(dirname "$0")/.." && pwd); T=$(mktemp -d); trap 'rm -rf "$T"' EXIT; f=0
ok(){ if [ "$2" = 0 ]; then echo "PASS  $1"; else echo "FAIL  $1"; f=$((f+1)); fi; }
B="$HERE/overlay/usr/local/bin"; R="$T/root"
setup() { rm -rf "$R"; mkdir -p "$R/etc/lightdm/lightdm.conf.d" "$R/var/lib/AccountsService/users" "$R/root"
  cp "$HERE/overlay/etc/lightdm/lightdm.conf.d/99-nullsec.conf" "$R/etc/lightdm/lightdm.conf.d/"
  sed -i '/^autologin-user/d' "$R/etc/lightdm/lightdm.conf.d/99-nullsec.conf"   # as on an installed system (the installer removes the live auto-login)
  printf '[Seat:*]\nautologin-user=bob\nautologin-user-timeout=0\nautologin-session=i3\n' > "$R/etc/lightdm/lightdm.conf"      # what "log in automatically" writes
  printf '[User]\nIcon=/home/bob/.face\nLanguage=en_US.UTF-8\nXSession=i3\nSystemAccount=false\n' > "$R/var/lib/AccountsService/users/root"
  printf '[Desktop]\nSession=i3\n' > "$R/root/.dmrc"; }
ns() { NS_ROOT="$R" SUDO_USER=root bash "$B/ns-session" "$@" 2>&1; }
v() { grep -h "^$1=" "$2" | head -1 | cut -d= -f2; }
# ---- the installed-system situation: every source says i3
setup
[ "$(v XSession "$R/var/lib/AccountsService/users/root")" = i3 ] && [ "$(v autologin-session "$R/etc/lightdm/lightdm.conf")" = i3 ]; ok "(precondition) remembered session, autologin-session and default all say i3" $?
out=$(ns openbox); echo "$out" | sed 's/^/   /'
[ "$(v user-session "$R/etc/lightdm/lightdm.conf.d/99-nullsec.conf")" = openbox ]; ok "switch to floating: system default is openbox" $?
[ "$(v autologin-session "$R/etc/lightdm/lightdm.conf")" = openbox ]; ok "…the auto-login session (which overrides the default) is openbox" $?
[ "$(v XSession "$R/var/lib/AccountsService/users/root")" = openbox ]; ok "…the user's REMEMBERED session (what the login screen pre-selects) is openbox: this was the missing piece" $?
[ "$(v Session "$R/root/.dmrc")" = openbox ]; ok "…~/.dmrc says openbox" $?
grep -q "^Icon=/home/bob/.face" "$R/var/lib/AccountsService/users/root" && grep -q "^Language=en_US.UTF-8" "$R/var/lib/AccountsService/users/root" && grep -q "^SystemAccount=false" "$R/var/lib/AccountsService/users/root"; ok "…the user's other AccountsService settings (icon, language) are preserved" $?
grep -q "^autologin-user=bob" "$R/etc/lightdm/lightdm.conf" && grep -q "^greeter-session=lightdm-gtk-greeter" "$R/etc/lightdm/lightdm.conf.d/99-nullsec.conf"; ok "…unrelated lightdm settings (auto-login user, greeter) are preserved" $?
[ "$(stat -c %a "$R/var/lib/AccountsService/users/root")" = 600 ]; ok "…AccountsService file stays private (0600)" $?
ns i3 >/dev/null
[ "$(v user-session "$R/etc/lightdm/lightdm.conf.d/99-nullsec.conf")" = i3 ] && [ "$(v autologin-session "$R/etc/lightdm/lightdm.conf")" = i3 ] && [ "$(v XSession "$R/var/lib/AccountsService/users/root")" = i3 ] && [ "$(v Session "$R/root/.dmrc")" = i3 ]; ok "switching back to tiling flips all four" $?
ns openbox >/dev/null; a=$(cat "$R/var/lib/AccountsService/users/root"); ns openbox >/dev/null; [ "$a" = "$(cat "$R/var/lib/AccountsService/users/root")" ] && [ "$(grep -c '^XSession=' "$R/var/lib/AccountsService/users/root")" = 1 ]; ok "idempotent: running twice leaves one XSession line and no changes" $?
# ---- user without an AccountsService file yet / without autologin
setup; rm -f "$R/var/lib/AccountsService/users/root" "$R/root/.dmrc"; printf '[Seat:*]\n' > "$R/etc/lightdm/lightdm.conf"; ns openbox >/dev/null
[ "$(v XSession "$R/var/lib/AccountsService/users/root")" = openbox ] && grep -q '^\[User\]' "$R/var/lib/AccountsService/users/root" && [ ! -s /dev/null ] && ! grep -q autologin-session "$R/etc/lightdm/lightdm.conf"; ok "no AccountsService file / no autologin: creates the [User] file, adds no autologin-session" $?
# ---- bad input
setup; before=$(cat "$R/etc/lightdm/lightdm.conf.d/99-nullsec.conf" "$R/var/lib/AccountsService/users/root"); bash "$B/ns-session" gnome >/dev/null 2>&1; rc=$?
[ $rc -ne 0 ] && [ "$before" = "$(cat "$R/etc/lightdm/lightdm.conf.d/99-nullsec.conf" "$R/var/lib/AccountsService/users/root")" ]; ok "an unknown session name is rejected and changes nothing" $?
for bad in '../../etc/passwd' 'a;touch /tmp/pwn2' '$(touch /tmp/pwn2)' '-rf'; do NS_ROOT="$R" SUDO_USER="$bad" bash "$B/ns-session" openbox >/dev/null 2>&1; done
[ ! -e /tmp/pwn2 ] && ! ls "$R"/var/lib/AccountsService/users/ | grep -q "passwd\|touch"; ok "hostile SUDO_USER values are ignored (no path traversal, no command execution)" $?
setup; out=$(NS_ROOT="$R" bash "$B/ns-session" openbox 2>&1); [ "$(v user-session "$R/etc/lightdm/lightdm.conf.d/99-nullsec.conf")" = openbox ] && echo "$out" | grep -q "from your own account"; ok "run as plain root (no SUDO_USER): sets the defaults and says how to set your own session" $?
# ---- ns-mode: must not claim success, nor log out, when the switch failed
mkdir -p "$T/bin" "$T/home"; for n in notify-send sleep; do printf '#!/bin/sh\nexit 0\n' > "$T/bin/$n"; done
printf '#!/bin/sh\necho "loginctl $*" >> "%s/calls"\n' "$T" > "$T/bin/loginctl"
printf '#!/bin/sh\nif [ "$SUDO_FAIL" = 1 ]; then echo "sudo: a password is required" >&2; exit 1; fi\necho "sudo $*" >> "%s/calls"; exit 0\n' "$T" > "$T/bin/sudo"; chmod +x "$T/bin/"*
: > "$T/calls"; out=$(HOME="$T/home" PATH="$T/bin:$PATH" SUDO_FAIL=1 XDG_SESSION_ID=c2 bash "$B/ns-mode" floating 2>&1); rc=$?
[ $rc -ne 0 ] && ! grep -q loginctl "$T/calls" && [ ! -f "$T/home/.config/nullsec/mode" ] && echo "$out" | grep -q "sudo ns-session openbox"; ok "sudo fails (e.g. password needed): ns-mode does NOT log out, does not record the mode, and tells you the manual command" $?
: > "$T/calls"; HOME="$T/home" PATH="$T/bin:$PATH" XDG_SESSION_ID=c2 bash "$B/ns-mode" floating >/dev/null 2>&1; rc=$?
[ $rc -eq 0 ] && grep -q "sudo -n ns-session openbox" "$T/calls" && grep -q "loginctl terminate-session c2" "$T/calls" && [ "$(cat "$T/home/.config/nullsec/mode")" = floating ]; ok "success: sudo -n ns-session openbox, mode recorded, then logs out the session" $?
HOME="$T/home" PATH="$T/bin:$PATH" bash "$B/ns-mode" sideways >/dev/null 2>&1; [ $? -ne 0 ]; ok "ns-mode rejects an unknown layout" $?
grep -q "NOPASSWD: /usr/local/bin/ns-session" "$HERE/overlay/etc/sudoers.d/90-nullos-session"; ok "the sudoers rule that lets ns-mode run ns-session without a password exists (and the installer rewrites it for your account)" $?
grep -q "~session" "$HERE/overlay/etc/lightdm/lightdm-gtk-greeter.conf"; ok "the login screen also has a session menu (you can pick the layout there too)" $?
[ $f -eq 0 ] && echo "SESSION: ALL PASSED" || echo "SESSION: $f FAILED"; exit $f
