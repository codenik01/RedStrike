#!/bin/bash
# Boot menu on an INSTALLED system: stock Ubuntu hides the menu; the firmware may try a stale ISO entry first.
HERE=$(cd "$(dirname "$0")/.." && pwd); T=$(mktemp -d); trap 'rm -rf "$T"' EXIT; f=0
ok(){ if [ "$2" = 0 ]; then echo "PASS  $1"; else echo "FAIL  $1"; f=$((f+1)); fi; }
BM="$HERE/overlay/usr/local/bin/ns-bootmenu"; mkdir -p "$T/bin" "$T/root/etc/default" "$T/root/boot"
cat > "$T/bin/efibootmgr" <<'STUB'
#!/bin/bash
if [ "$1" = -o ]; then echo "$2" >> "$CALLS"; exit 0; fi
cat "$EFIOUT"
STUB
cat > "$T/bin/update-grub" <<'STUB'
#!/bin/bash
echo "update-grub" >> "$CALLS"; echo "Generating grub configuration file ..."; echo done
STUB
chmod +x "$T/bin/"*
export PATH="$T/bin:$PATH" CALLS="$T/calls" EFIOUT="$T/efi.out" NS_ROOT="$T/root" NS_SHARE="$HERE/overlay/usr/share/nullos" NS_EFI_DIR="$T/efi"
mkdir -p "$T/efi"
# --- the situation from the screenshot: firmware tries the removed ISO (0001) before NullOS (0005)
printf 'BootCurrent: 0001\nTimeout: 3 seconds\nBootOrder: 0001,0005,0000\nBoot0000* UiApp\tFvVol(...)\nBoot0001* UEFI QEMU QEMU USB HARDDRIVE 1-0000:00:04.0-4.1\tPciRoot(0x0)/Pci(0x4,0x0)\nBoot0005* NullOS\tHD(1,GPT,6AE76C20-D53D-42AB-8996-E147866A225D,0x1000,0x100000)/File(\\EFI\\NullOS\\shimaa64.efi)\n' > "$EFIOUT"
: > "$CALLS"; out=$(bash "$BM" efi-first); echo "   $out"
[ "$(cat "$CALLS")" = "0005,0001,0000" ]; ok "screenshot case: NullOS (0005) moved ahead of the stale USB entry -> 0005,0001,0000" $?
printf 'BootOrder: 0005,0001,0000\nBoot0001* USB\nBoot0005* NullOS\tHD(1)\n' > "$EFIOUT"; : > "$CALLS"; bash "$BM" efi-first >/dev/null
[ ! -s "$CALLS" ]; ok "already first: nothing is changed" $?
printf 'BootOrder: 0001,0000\nBoot0000* Windows Boot Manager\nBoot0001* UEFI USB\n' > "$EFIOUT"; : > "$CALLS"; bash "$BM" efi-first >/dev/null
[ ! -s "$CALLS" ]; ok "no NullOS entry (e.g. other OS only): boot order is not touched" $?
printf 'BootOrder: 0001,0005\nBoot0001* USB\nBoot0005* NullOS; reboot\tHD(1)\nBoot00ZZ* NullOS\n' > "$EFIOUT"; : > "$CALLS"; bash "$BM" efi-first >/dev/null
[ ! -s "$CALLS" ]; ok "labels that merely look like NullOS, or non-hex entry numbers, are ignored (no injection into efibootmgr)" $?
printf 'BootOrder: 0001,0005\nBoot0001* USB\nBoot0005* NullOS 1.0\tHD(1)\n' > "$EFIOUT"; : > "$CALLS"; bash "$BM" efi-first >/dev/null
[ "$(cat "$CALLS")" = "0005,0001" ]; ok "a label like 'NullOS 1.0' is recognised" $?
rmdir "$T/efi"; printf 'BootOrder: 0001,0005\nBoot0005* NullOS\n' > "$EFIOUT"; : > "$CALLS"; bash "$BM" efi-first >/dev/null
[ ! -s "$CALLS" ]; ok "BIOS (legacy) boot: efi-first does nothing and succeeds" $?; mkdir "$T/efi"
# --- fix: an installed system that still has Ubuntu's hidden menu
printf 'GRUB_DEFAULT=0\nGRUB_TIMEOUT_STYLE=hidden\nGRUB_TIMEOUT=0\nGRUB_CMDLINE_LINUX_DEFAULT="quiet splash"\n' > "$T/root/etc/default/grub"
bash "$BM" status | grep -q "menu is HIDDEN"; ok "status detects the hidden menu on a stock Ubuntu config" $?
printf 'BootOrder: 0001,0005\nBoot0001* USB\nBoot0005* NullOS\tHD(1)\n' > "$EFIOUT"; : > "$CALLS"; out=$(bash "$BM" fix)
bash "$BM" status | grep -q "boot menu will be shown"; ok "after 'fix' the menu is shown (stock hidden/0 overridden by the drop-in)" $?
cmp -s "$T/root/etc/default/grub.d/99-nullos.cfg" "$HERE/overlay/etc/default/grub.d/99-nullos.cfg"; ok "the drop-in 'fix' writes is identical to the one the image ships" $?
[ -f "$T/root/boot/grub/themes/nullos/theme.txt" ] && [ -f "$T/root/boot/grub/themes/nullos/jbmono-16.pf2" ] && [ -f "$T/root/boot/grub/themes/nullos/background.png" ]; ok "'fix' installs the theme (theme.txt, font, background) into /boot/grub/themes/nullos" $?
grep -q "^update-grub" "$CALLS" && grep -q "^0005,0001" "$CALLS"; ok "'fix' regenerates grub.cfg and puts NullOS first in the boot order" $?
grep -q "^GRUB_TIMEOUT_STYLE=hidden" "$T/root/etc/default/grub"; ok "(Ubuntu's own /etc/default/grub is left untouched; the drop-in simply wins)" $?
: > "$CALLS"; bash "$BM" fix >/dev/null; [ "$(grep -c '^update-grub' "$CALLS")" = 1 ]; ok "'fix' is idempotent (safe to run twice)" $?
# --- the installer wiring
S="$HERE/overlay/etc/calamares"; python3 - "$S" <<'PY'
import sys, yaml
s=yaml.safe_load(open(sys.argv[1]+"/settings.conf")); seq=[m for b in s["sequence"] for m in list(b.values())[0]]
inst={i["id"]:i for i in s["instances"]}; f=yaml.safe_load(open(sys.argv[1]+"/modules/shellprocess_finalize.conf")); g=yaml.safe_load(open(sys.argv[1]+"/modules/grubcfg.conf"))
checks=[("finalize runs after the bootloader is installed and before unmount", seq.index("shellprocess@bootloader".replace("bootloader","finalize"))>seq.index("bootloader") and seq.index("shellprocess@finalize")<seq.index("umount")),
 ("finalize instance points at its config", inst["finalize"]["config"]=="shellprocess_finalize.conf"),
 ("finalize runs inside the target (needs the target's efibootmgr and efivars)", f["dontChroot"] is False and any("ns-bootmenu efi-first" in c["command"] for c in f["script"])),
 ("grubcfg applies its defaults even though /etc/default/grub already exists (always_use_defaults)", g.get("always_use_defaults") is True),
 ("grubcfg no longer asks for the plain console terminal", g["defaults"]["GRUB_TERMINAL_OUTPUT"]=="gfxterm" and g["defaults"]["GRUB_TIMEOUT_STYLE"]=="menu")]
bad=0
for t,c in checks:
    print(("PASS  " if c else "FAIL  ")+t); bad+=0 if c else 1
sys.exit(1 if bad else 0)
PY
[ $? = 0 ] || f=$((f+1))
[ -x "$HERE/overlay/etc/default/grub.d/99-nullos.cfg" ] || [ -f "$HERE/overlay/etc/default/grub.d/99-nullos.cfg" ]; ok "the drop-in ships in the image (/etc/default/grub.d/99-nullos.cfg)" $?
[ $f -eq 0 ] && echo "BOOTMENU: ALL PASSED" || echo "BOOTMENU: $f FAILED"; exit $f
