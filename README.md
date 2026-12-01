<h1 align="center">RedStrike 1.0</h1>

<p align="center"><b>A small, dark, security-focused Linux desktop on Ubuntu 24.04.<br>
Default-deny firewall, a security service that <i>verifies</i> its own protections, a built-in sandbox and lab,<br>
and a desktop you can flip between tiling and floating without logging out.</b></p>

<p align="center">Open source · amd64 + arm64 · live ISO + installer · unmodified Ubuntu kernel</p>

---

## What it is, in one paragraph

RedStrike is an **Ubuntu 24.04 remix** for security work (learning, labs, research, authorised testing). It is not a new kernel and not a
new distribution from scratch: it takes Ubuntu's own packages and kernel, then adds a hardened default configuration, a small
privileged security service with an honest status model, a curated tool launcher and package manager (`rs`), a sandbox, an isolated-lab
network builder, and a two-in-one desktop (i3 tiling or Openbox floating) with a consistent look. Everything we added is plain scripts
and config you can read in an afternoon.

## Why it exists

Most security distros are very large tool collections on top of a full desktop. RedStrike goes the other way:

* **Small and legible.** About 2,700 lines of Python for the security service and about 1,200 lines of shell/Python for the commands. No
  hidden binaries, no custom kernel.
* **Safe by default, and it proves it.** Hardening is not "we ran a command". The service checks the real system afterwards and tells you
  `VERIFIED`, `ACTIVE`, `FAILED`... and means it.
* **Your tools, on demand.** A core set ships ready; everything else is one `rs install <name>` away, so the base stays light.

---

## What you get

### 1. The `rs` command (tools and package manager)

```text
rs                       browse and run security tools (fuzzy search)
rs install <name>        install a tool, a profile (recon, web, ...) or apt:<package>
rs remove <pkg>          remove a package
rs search <term>         search the tool list and the Ubuntu archive
rs info <name>           details, and whether it is installed
rs list | profiles       what can be installed
rs update | upgrade      refresh the index | update the whole system
rs mode floating         switch desktop layout live      rs theme blue     rs dpi 144
rs lab | sandbox | net   isolated networks, sandboxed apps, network status
```

37 curated tools in 10 categories (recon 5 · web 7 · network 5 · AD 4 · passwords 3 · wireless 3 · reverse engineering 4 · forensics 3 ·
exploitation 2 · data 1). A core set (for example nmap, masscan, ffuf, gobuster, sqlmap, hydra, john, aircrack-ng, bettercap, tcpdump) is
preinstalled; larger tools (for example Ghidra, Metasploit, nuclei) install on demand. Every `rs-<name>` program is also `rs <name>`, with
bash and zsh completion.

### 2. Security Center: a service that checks its own work

A small root service (`redstrike-secd`, Python standard library only) applies a **documented, versioned profile** and then **inspects the system
to see whether it really worked**.

| Profile | What it does |
|---|---|
| **Standard** | The normal baseline: default-deny inbound firewall, Wi-Fi MAC randomisation, kernel hardening sysctls |
| **Restricted Network** | Adds outbound default-deny: only web (80/443), NTP, and DNS to resolvers you allow |
| **Privacy-Focused** | Restricted Network + DNS pinned to Quad9 (editable) + random MAC addresses on Wi-Fi |
| **Isolated Lab** | No internet; the host is separated from the outside world while you work in a lab |

How it avoids lying to you:

1. **Reference comparison**: the intended ruleset is loaded in a throw-away network namespace; what the real nft parser/kernel produced
   there is compared with what the live kernel enforces.
2. **Invariants** on the effective rules: default-deny policy, no unconditional accept, DNS only to configured resolvers.
3. **Behavioural probe**: one UDP packet to a documentation-range address. If policy forbids it the kernel must refuse it (`EPERM`);
   if it leaves, the control is reported `FAILED`.
4. A **monitor** repeats this (default every 30 s), logs drift, and re-applies the profile if something silently reverted it.

Every control records *requested → applied → verified* separately, using seven fixed status words (`VERIFIED · ACTIVE · INACTIVE ·
UNSUPPORTED · FAILED · UNKNOWN · DEGRADED`). Restricted mode lives in its own nftables table, so turning it off cleanly restores the
baseline byte for byte. Open it with **Super+S**, or from the CLI: `rs secure help`.

### 3. Sandbox and lab

* **`rs sandbox <cmd>`**: runs a program in a bubblewrap sandbox: read-only system, empty home, optional no-network.
* **`rs lab`**: creates isolated virtual networks (Linux network namespaces joined by a private bridge) so you can practise attacks and
  defences without touching a real network; the lab shows up in the Security Center as verified.

### 3b. Hardened defaults (kernel is stock Ubuntu; we only tune it)

`kernel.kptr_restrict=2`, `kernel.dmesg_restrict=1`, `kernel.unprivileged_bpf_disabled=1`, `net.core.bpf_jit_harden=2`,
`kernel.yama.ptrace_scope=1`, reverse-path filtering, no ICMP redirects, SYN cookies, protected symlinks/hardlinks, no SUID core dumps;
default-deny inbound firewall (nftables); AppArmor enabled.

### 4. One desktop, two layouts

LightDM always starts a single RedStrike session. `~/.config/redstrike/mode` decides whether it runs **i3** (tiling, gaps, auto-dwindle) or
**Openbox** (floating, title bars, free windows). `rs mode toggle` (or **Super+Shift+M**) switches **live, without logging out**, and your open
windows stay open. If a window manager keeps crashing, the session falls back to the other layout instead of leaving you on a dead screen.

### 5. A crisp, themeable look

* HD-sized panel that scales with your screen (`rs dpi auto` at login; `rs dpi 144` for a Retina display), Inter + JetBrains Mono,
  Papirus icons, grayscale anti-aliasing so text stays sharp when a VM display is scaled.
* **8 original 4K wallpapers** (eclipse, grid, topo, strike, hex, nebula, waves, minimal) in 4 theme colours (red, blue, green, mono) that follow
  `rs theme`. They are generated by `tools/make-wallpapers.py`, so you can regenerate or restyle them.
* Live ISO with a graphical installer (Calamares) for both architectures.

---

## How it works

```text
 UEFI ─► shim ─► GRUB ─► Ubuntu 24.04 kernel (6.8, unmodified) ─► systemd
                                                                    │
        ┌───────────────────────────────────────────────────────────┤
        │ nftables (default-deny)   AppArmor   sysctl hardening     │  Ubuntu components, configured
        │ NetworkManager (MAC randomisation, DNS)                   │
        └───────────────────────────────────────────────────────────┤
        redstrike-secd (root service) ◄── Unix socket ──► rs secure / Security Center
        profiles/*.json · verify · monitor · event log              │  ◄── RedStrike layer
        rs · rs-pack · rs-sandbox · rs-lab · rs-theme · rs-dpi ...  │
                                                                    ▼
        LightDM ─► rs-xsession ─► i3 (tiling)  ⇄  Openbox (floating)  + tint2 · rofi · dunst · picom
```

**Build.** `build-iso.sh` runs `debootstrap` (Ubuntu noble), installs `packages.txt`, copies `overlay/` onto the system, runs a finalize step
(including a self-test of the security service and sanity checks), compresses with `mksquashfs`, and writes a UEFI/BIOS bootable ISO with
`grub-mkrescue`. It builds natively per architecture (`sudo bash build-iso.sh arm64`).

**Where things live.**

| Path | What |
|---|---|
| `build-iso.sh`, `packages.txt` | ISO builder and package list |
| `overlay/etc`, `overlay/usr` | everything we add to the system (config, services, themes, wallpapers) |
| `overlay/usr/local/bin/rs*` | the commands |
| `overlay/usr/lib/redstrike/secd/` | the security service: `net.py` firewall/DNS/MAC · `service.py` loop and verification · `sysmon.py` integrity checks · `apps.py` · `labs.py` · `core.py` |
| `overlay/usr/share/redstrike/profiles/` | the four JSON profiles |
| `tests/` | unit, network-namespace, UI, installer, session and package-list tests |
| `tools/` | asset and wallpaper generators |

---

## How it is different

RedStrike is **not** trying to replace Kali Linux or Parrot OS. They are mature projects with far larger tool catalogues and communities.
The difference is the shape of the project:

| | Typical security distro | RedStrike |
|---|---|---|
| Philosophy | Large preinstalled collection | Small base, tools on demand |
| Kernel | Distribution kernel | Stock Ubuntu kernel, tuned only through sysctl |
| Hardening status | Configure it yourself | Default-deny firewall on, and a service that verifies it |
| "Is it protected?" | A toggle | `VERIFIED / FAILED` backed by a reference comparison and a live probe |
| Lab networking | Manual | `rs lab` builds isolated namespaces |
| Desktop | One desktop environment | i3 or Openbox, switched live |
| Codebase | Large | Small enough to read, with tests |

---

## Potential and performance

> **Honest status: no benchmarks have been published yet.** The numbers below are *how we will measure*, not results. We will not put
> a figure here until it has been measured on named hardware.

Why it should be light, by design (not yet measured): no full desktop environment (i3/Openbox + tint2 instead), no custom kernel patches to
maintain, the security service is a single Python process, tools are installed on demand instead of preinstalled.

How to measure it yourself:

| Metric | Command |
|---|---|
| Boot time | `systemd-analyze` |
| Idle memory | `free -m` after login, nothing open |
| ISO size | `ls -l out/redstrike-*.iso` |
| Security service overhead | `ps -o rss,pcpu -C python3` for `redstrike-secd`, plus the 30 s verification cycle |
| Switch time tiling ⇄ floating | `time rs mode toggle` |

**Where it could go:** a signed apt repository so installed systems update the RedStrike layer with `apt upgrade` (today it is baked into the
ISO), more verified controls (application firewall, credential audit), more profiles, reproducible builds, and a community tool index.

---

## Install

1. Download `redstrike-<arch>.iso` below (amd64 for PCs, arm64 for Apple Silicon VMs and ARM machines).
2. Boot it: **RedStrike (Live Mode)** to try it (user `rs`, no password), or **Install RedStrike** to install to disk.
3. In UTM on an Apple Silicon Mac: new VM → Virtualize → Linux → select the ISO.

Build it yourself on Ubuntu 24.04 (about 14 GB free disk, internet, root):

```bash
tar -xzf redstrike-build-kit.tar.gz && cd redstrike-os
chmod +x build-iso.sh overlay/usr/local/bin/*
sudo bash ./build-iso.sh amd64      # or arm64; builds natively
# result: out/redstrike-<arch>.iso
```

## What is and is not proven (read this)

* **Tested automatically:** the security service's unit tests, firewall behaviour inside network namespaces, UI/installer configuration,
  package-list validity, and a real tiling ⇄ floating switch inside an X server with i3 and Openbox (login, four switches, windows kept,
  crash fallback, logout).
* **Not independently audited.** The security claims have not had an external review. Treat Restricted mode as a seatbelt for your own lab,
  not as a guarantee against a determined attacker.
* **Known issue, being verified:** on some UEFI VMs (UTM/QEMU arm64) an *installed* system was seen to stall at the firmware logo after the
  bootloader starts. This release switches the installed GRUB to a plain text menu as a mitigation; if you still see it, please open an issue
  with a screenshot.
* **Updates:** the RedStrike layer is baked into the ISO. `apt upgrade` updates Ubuntu packages only; a new RedStrike release means a new ISO
  until the apt repository exists.
* **Independent project:** RedStrike is based on Ubuntu but is not affiliated with or endorsed by Canonical or Ubuntu.

## Responsible use

RedStrike contains tools that can harm systems and people if misused. Use them only on systems you own or are explicitly authorised to
test, and follow the law where you live. The project and its authors accept no liability for misuse.

## Contribute

Issues and pull requests are welcome: bugs, tool suggestions, new verified controls, translations, wallpapers, docs. Run the test suite
first: `sudo bash tests/run-all.sh`. A good first contribution: publish boot-time and memory numbers for your hardware using the table above.

## License

Open source. See `LICENSE` in the repository. Third-party software on the ISO keeps its own licences.
