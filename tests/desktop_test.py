#!/usr/bin/env python3
"""static + light behavioural checks: rs command, session files, panel sizes, wallpapers, fonts."""
import os, re, subprocess, sys, glob
HERE = os.path.dirname(os.path.abspath(__file__)); OVL = os.path.join(HERE, "..", "overlay"); BIN = OVL + "/usr/local/bin"
bad = []; skipped = []
def ok(c, m):
    print(("PASS  " if c else "FAIL  ") + m)
    if not c: bad.append(m)
rd = lambda p: open(p, errors="ignore").read()
env = dict(os.environ, PATH=BIN + ":" + os.environ["PATH"])
def run(*a): return subprocess.run(list(a), capture_output=True, text=True, env=env)

# the rs command
ok(os.access(BIN + "/rs", os.X_OK), "rs exists and is executable")
r = run(BIN + "/rs", "help"); ok(r.returncode == 0 and "install" in r.stdout and "mode" in r.stdout, "rs help lists the package manager and the layout switch")
r = run(BIN + "/rs", "bogus-cmd"); ok(r.returncode == 1 and "unknown command" in r.stderr, "rs with an unknown command fails with a hint")
r = run(BIN + "/rs", "version"); ok(r.returncode == 0 and "RedStrike" in r.stdout, "rs version")
r = run(BIN + "/rs", "list"); ok(r.returncode == 0 and "installers:" in r.stdout, "rs list reaches the package manager (rs-pack)")
r = run(BIN + "/rs", "info", "nmap"); ok(r.returncode == 0 and "name:" in r.stdout and "nmap" in r.stdout, "rs info <tool> reaches rs-pack")
r = run(BIN + "/rs", "install"); ok(r.returncode == 2 and "usage" in r.stdout, "rs install without a name prints usage (not a crash)")
sub = re.search(r'subs="([^"]+)"', rd(OVL + "/etc/bash_completion.d/rs")).group(1).split()
special = {"tools", "install", "add", "remove", "rm", "search", "info", "list", "profiles", "update", "upgrade", "pack", "version", "help"}
ok(all(os.path.exists(BIN + "/rs-" + s) for s in sub if s not in special), "every completion entry is a real command: " + ", ".join(s for s in sub if s not in special and not os.path.exists(BIN + "/rs-" + s)))
ok(os.path.exists(OVL + "/usr/share/zsh/vendor-completions/_rs"), "zsh completion ships")
ok(not [f for f in os.listdir(BIN) if f.startswith("ns")], "no leftover ns* commands")

# one session, live switching
d = rd(OVL + "/usr/share/xsessions/redstrike.desktop")
ok("Exec=/usr/local/bin/rs-xsession" in d and os.access(BIN + "/rs-xsession", os.X_OK), "redstrike.desktop starts rs-xsession")
ld = rd(OVL + "/etc/lightdm/lightdm.conf.d/99-redstrike.conf"); ok("user-session=redstrike" in ld and "autologin-session=redstrike" in ld, "lightdm uses the RedStrike session for login and auto-login")
xs = rd(BIN + "/rs-xsession"); ok("openbox" in xs and "i3" in xs and ".switch" in xs, "rs-xsession runs both window managers and honours the switch flag")
ok("fails" in xs and "forced" in xs, "rs-xsession falls back to the other layout when one keeps crashing (never a dead screen)")
ok("rs-session" not in rd(BIN + "/rs-mode") and "sudo" not in rd(BIN + "/rs-mode"), "rs-mode needs no sudo or login-manager state")
au = rd(BIN + "/rs-autostart"); ok("9>&-" in au, "rs-autostart children do not inherit its lock (a second run after a switch cannot hang)")
ok(au.index("run tint2") < au.index("rs-wallpaper restore"), "the panel is started before the slow steps")
ok("unset DESKTOP_STARTUP_ID" not in rd(BIN + "/rs-autotile").split("\n", 2)[1], "rs-autotile has no stray shell line (it never ran before)")
for k in ("i3/config", "openbox/rc.xml"): ok("rs-mode toggle" in rd(OVL + "/etc/skel/.config/" + k), "layout toggle key bound in " + k)

# panel + fonts
tr = rd(OVL + "/etc/skel/.config/tint2/tint2rc"); h = int(re.search(r"^panel_size = 100% (\d+)", tr, re.M).group(1))
ok(h >= 40, "panel is HD-sized (%d px, was 28)" % h)
sizes = [float(x) for x in re.findall(r"^(?:task|taskbar_name|time1|button|execp)_font = .* (\d+(?:\.\d+)?)$", tr, re.M)]
ok(sizes and min(sizes) >= 11, "panel fonts are >= 11pt (%s)" % sorted(set(sizes)))
ok("button_icon = /usr/share/icons/hicolor/scalable/apps/redstrike.svg" in tr, "panel logo is the scalable SVG (was a scaled-up 48px bitmap)")
xr = rd(OVL + "/etc/skel/.Xresources"); ok("Xft.hintstyle: hintslight" in xr and "Xft.antialias: 1" in xr and "Xft.lcdfilter" in xr, "Xft text rendering is tuned")
ok("fonts-inter" in rd(HERE + "/../packages.txt") and "papirus-icon-theme" in rd(HERE + "/../packages.txt"), "UI font and icon theme are installed")
ok(os.access(BIN + "/rs-dpi", os.X_OK) and "auto" in rd(BIN + "/rs-dpi") and "rs-dpi auto" in au, "rs-dpi auto picks a scale and runs at login")

# wallpapers
BG = OVL + "/usr/share/backgrounds/redstrike"
designs = "eclipse grid topo strike hex nebula waves minimal crimson".split(); colors = "red blue green mono".split()
miss = [f"{d}-{c}.jpg" for d in designs for c in colors if not os.path.exists(f"{BG}/{d}-{c}.jpg")]
ok(not miss, "9 designs x 4 colours exist" + (": missing " + ", ".join(miss) if miss else ""))
ok(all(os.path.exists(f"{BG}/{c}.jpg") for c in colors), "the four default wallpapers (red/blue/green/mono.jpg) exist")
try:
    from PIL import Image
    dims = {f: Image.open(f).size for f in glob.glob(BG + "/*.jpg") if not os.path.basename(f).startswith("crimson")}
    ok(dims and all(s == (3840, 2160) for s in dims.values()), "all new wallpapers are 3840x2160 (%d files)" % len(dims))
except ImportError: skipped.append("wallpaper dimensions (Pillow missing)")
r = run(BIN + "/rs-wallpaper", "list"); ok(r.returncode == 0 and len(r.stdout.split()) == len(designs), "rs wallpaper list names every design")
ok("design:" in rd(BIN + "/rs-wallpaper") and "colname" in rd(BIN + "/rs-wallpaper"), "wallpaper designs follow the theme colour")

print("SKIPPED: " + "; ".join(skipped) if skipped else ""); print("RESULT: %s" % ("ALL PASSED" if not bad else "%d FAILED" % len(bad))); sys.exit(1 if bad else 0)
