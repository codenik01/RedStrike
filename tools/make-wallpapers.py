#!/usr/bin/env python3
"""RedStrike wallpaper generator: 8 designs x 4 theme colours (red, blue, green, mono) at 3840x2160.
Fully procedural (numpy + Pillow), deterministic (fixed seeds), no external art.
  python3 tools/make-wallpapers.py [--size 3840x2160] [--only name,name] [--colors red,blue]
Output: overlay/usr/share/backgrounds/redstrike/<design>-<colour>.jpg
"""
import argparse, os, sys, math
import numpy as np
import cv2
from PIL import Image, ImageDraw, ImageFilter, ImageFont

HERE = os.path.dirname(os.path.abspath(__file__)); ROOT = os.path.join(HERE, "..")
OUT = os.path.join(ROOT, "overlay/usr/share/backgrounds/redstrike")
ICON = os.path.join(ROOT, "overlay/usr/share/icons/hicolor/256x256/apps/redstrike.png")
COLORS = {"red": (229, 72, 77), "blue": (76, 141, 255), "green": (62, 207, 142), "mono": (224, 224, 224)}
W, H = 3840, 2160


# ---------------------------------------------------------------- helpers
def rng(seed): return np.random.default_rng(seed)


def smooth(a, lo, hi):
    t = np.clip((a - lo) / (hi - lo), 0, 1); return t * t * (3 - 2 * t)


def noise(h, w, cells, seed):
    """smooth value noise, `cells` = number of lattice cells across the width."""
    ch = max(2, int(cells * h / w) + 2); cw = int(cells) + 2
    g = rng(seed).random((ch, cw)).astype(np.float32)
    return np.asarray(Image.fromarray(g).resize((w, h), Image.BICUBIC), dtype=np.float32)


def fbm(h, w, base, octaves, seed, gain=0.5):
    out = np.zeros((h, w), np.float32); amp = 1.0; tot = 0.0
    for o in range(octaves):
        out += amp * noise(h, w, base * 2 ** o, seed + o * 17); tot += amp; amp *= gain
    return out / tot


def blur(a, r):
    return cv2.GaussianBlur(np.ascontiguousarray(a, dtype=np.float32), (0, 0), float(r))


def grid(h, w):
    y, x = np.mgrid[0:h, 0:w].astype(np.float32); return x / w, y / h


def stars(h, w, n, seed, bright=1.0):
    r = rng(seed); layer = np.zeros((h, w), np.float32)
    xs = r.integers(0, w, n); ys = r.integers(0, h, n); v = r.random(n) ** 6 * bright
    layer[ys, xs] = v
    glow = blur(layer, 1.6) * 3.0 + blur(layer, 6) * 2.2
    big = r.random(n) > 0.9985
    l2 = np.zeros_like(layer); l2[ys[big], xs[big]] = 1.0
    return np.clip(layer + glow * 1.4 + blur(l2, 3) * 12, 0, 1)


def colorize(intensity, col, base=(6, 6, 8), hot=(255, 255, 255), hot_amount=0.0):
    """intensity (0..1) -> base colour fading up to the accent, optionally whitening the hottest part."""
    c = np.array(col, np.float32); b = np.array(base, np.float32)
    img = b + (c - b) * intensity[..., None]
    if hot_amount:
        t = smooth(intensity, 0.7, 1.0)[..., None] * hot_amount
        img = img * (1 - t) + np.array(hot, np.float32) * t
    return img


def finish(img, seed=1, vignette=0.35):
    """vignette + film grain (also kills banding in dark gradients) -> PIL image."""
    h, w = img.shape[:2]; x, y = grid(h, w)
    d = np.sqrt(((x - .5) * 1.1) ** 2 + (y - .5) ** 2)
    img = img * (1 - vignette * smooth(d, 0.25, 0.85))[..., None]
    img = img + rng(seed).normal(0, 1.1, img.shape[:2] + (1,)).astype(np.float32)
    return Image.fromarray(np.clip(img, 0, 255).astype(np.uint8), "RGB")


def tint_rgb(col, k):
    return np.array(col, np.float32) * k


# ---------------------------------------------------------------- designs
def d_eclipse(col, w=W, h=H):
    """huge eclipsed planet with a rim of light over layered mountains and a still lake."""
    x, y = grid(h, w); asp = w / h
    sky = colorize(np.clip(0.04 + 0.30 * smooth(y, 0.2, 0.62) ** 1.8, 0, 1), col, base=(4, 4, 6))
    sky *= 0.9
    cx, cy, R = 0.5, 0.40, 0.30
    dx = (x - cx) * asp; dy = (y - cy); dist = np.sqrt(dx * dx + dy * dy)
    disc = 1 - smooth(dist, R - 0.0012, R + 0.0012)
    # lit rim: a crescent offset toward the lower-left, plus a thin bright ring
    dist2 = np.sqrt((dx + 0.016) ** 2 + (dy - 0.012) ** 2)
    crescent = np.clip(disc - (1 - smooth(dist2, R - 0.0012, R + 0.0012)), 0, 1)
    ring = np.exp(-((dist - R) / 0.0016) ** 2) * 0.9 + np.exp(-((dist - R) / 0.02) ** 2) * 0.35
    halo = np.exp(-np.maximum(dist - R, 0) / 0.09) * 0.45
    light = np.clip(crescent * 1.2 + ring * (0.55 + 0.45 * smooth(-dx * 0.8 + dy * 0.5, -0.1, 0.25)) + halo * (1 - disc), 0, 1.6)
    img = sky * (1 - disc[..., None]) + np.array([3, 3, 4], np.float32) * disc[..., None]
    img += colorize(np.clip(light, 0, 1), col, base=(0, 0, 0), hot_amount=0.55) * (np.clip(light, 0, 1) > 0)[..., None]
    img += (stars(h, w, 2600, 11, 1.0) * (1 - disc) * (1 - smooth(y, 0.1, 0.55)))[..., None] * 215
    # mountains: three ridges with fog in between
    horizon = 0.70
    for i, (amp, base_y, dark, seed) in enumerate([(0.17, 0.60, 0.16, 21), (0.12, 0.655, 0.10, 31), (0.08, 0.70, 0.05, 41)]):
        r = rng(seed)
        prof = np.zeros(w, np.float32)
        for o in range(7):
            n = int(3 * 2 ** o); g = r.random(n + 2).astype(np.float32)
            prof += np.interp(np.linspace(0, n, w), np.arange(n + 2), g) / 2 ** (o * 0.9)
        prof = (prof - prof.min()) / (np.ptp(prof) + 1e-6)
        ridge = base_y + 0.04 - amp * prof
        mask = (y > ridge[None, :]).astype(np.float32); mask = blur(mask, 1.3)
        fog = np.exp(-np.maximum(y - ridge[None, :], 0) / 0.05) * 0.7
        shade = colorize(np.clip(dark + 0.20 * fog * (1 - i * 0.25), 0, 1), col, base=(3, 3, 4))
        img = img * (1 - mask[..., None]) + shade * mask[..., None]
    # lake: mirror the scene above the horizon, darkened, with ripples
    ly = int(horizon * h)
    top = img[:ly]; mir = top[::-1][: h - ly]
    ripple = (np.sin(np.linspace(0, 340, h - ly)[:, None] * 1.0 + noise(h - ly, w, 40, 5) * 7) * 0.5 + 0.5)[..., None]
    mir = blur(mir, 2.0) * (0.55 - 0.15 * ripple) * np.linspace(0.85, 0.3, h - ly)[:, None, None]
    img[ly:] = mir
    line = np.exp(-((y - horizon) / 0.0009) ** 2)
    img += colorize(line * 0.9, col, base=(0, 0, 0))
    return finish(img, 2)


def d_grid(col, w=W, h=H):
    """retro-future horizon: striped sun over a perspective grid."""
    x, y = grid(h, w); asp = w / h
    hor = 0.60
    sky = colorize(0.03 + 0.34 * smooth(y, 0.05, hor) ** 2.4, col, base=(4, 4, 7))
    img = sky.copy()
    # sun with horizontal cut-outs
    cx, cy, R = 0.5, 0.435, 0.2
    dist = np.sqrt(((x - cx) * asp) ** 2 + (y - cy) ** 2)
    sun = 1 - smooth(dist, R - 0.0015, R + 0.0015)
    t = smooth((y - (cy - R)) / (2 * R), 0, 1)
    bands = np.ones_like(y)
    for k in range(9):
        yb = cy + R * (0.05 + k * 0.105); th = 0.004 + k * 0.0042
        bands *= 1 - np.exp(-(((y - yb) / th) ** 8)) * (y > cy + R * 0.02)
    sun *= bands
    sun_col = colorize(0.45 + 0.55 * t, col, base=(30, 8, 10), hot_amount=0.0) * 1.0
    glow = np.exp(-np.maximum(dist - R, 0) / 0.12) * 0.5
    img += colorize(np.clip(glow * (y < hor), 0, 1), col, base=(0, 0, 0)) * 0.9
    img = img * (1 - sun[..., None]) + sun_col * sun[..., None]
    img += (stars(h, w, 1800, 3, 0.9) * (1 - smooth(y, 0.05, 0.4)) * (dist > R * 1.1))[..., None] * 200
    # ground: dark with perspective grid (drawn big, blurred for glow)
    ground = np.zeros((h, w), np.float32)
    im = Image.new("L", (w, h), 0); d = ImageDraw.Draw(im); hy = int(hor * h)
    vx = w / 2
    for i in range(-60, 61):
        xb = vx + i * w * 0.075
        d.line([(vx + i * 6, hy), (xb, h)], fill=255, width=3)
    k = 1.0
    ys = []
    yy = hy
    step = 4.0
    while yy < h:
        ys.append(yy); step *= 1.075; yy += step
    for yy in ys:
        d.line([(0, yy), (w, yy)], fill=255, width=max(2, int(2 + (yy - hy) / h * 6)))
    ground = np.asarray(im, np.float32) / 255
    fade = smooth(y, hor, hor + 0.28)
    gl = blur(ground, 5) * 1.3 + ground * 0.9
    fog = np.exp(-(y - hor) / 0.05)
    gcol = colorize(np.clip(gl * (0.25 + 0.75 * fade) , 0, 1), col, base=(3, 3, 5), hot_amount=0.25)
    gmask = (y >= hor)[..., None].astype(np.float32)
    ground_img = gcol + colorize(np.clip(fog * 0.5, 0, 1), col, base=(0, 0, 0))
    img = img * (1 - gmask) + ground_img * gmask
    img += colorize(np.exp(-((y - hor) / 0.0012) ** 2), col, base=(0, 0, 0), hot_amount=0.8)
    return finish(img, 3, 0.42)


def d_topo(col, w=W, h=H):
    """topographic contour map that fades out from the centre."""
    x, y = grid(h, w)
    f = fbm(h, w, 3.2, 6, 5, 0.52)
    f = (f - f.min()) / np.ptp(f)
    levels = 34
    v = f * levels
    fr = np.abs(v - np.round(v))
    line = 1 - smooth(fr, 0.015, 0.045)
    major = (np.round(v).astype(int) % 5 == 0).astype(np.float32)
    line = line * (0.45 + 0.55 * major)
    d = np.sqrt(((x - .5) * 1.4) ** 2 + (y - .5) ** 2)
    alpha = np.exp(-(d / 0.62) ** 2.2) * 0.95 + 0.06
    img = colorize(np.clip(line * alpha, 0, 1), col, base=(5, 5, 7), hot_amount=0.2)
    glow = blur(line * alpha, 14) * 0.9
    img += colorize(np.clip(glow, 0, 1), col, base=(0, 0, 0)) * 0.45
    img += colorize(np.exp(-(((x - .5) * 1.3) ** 2 + ((y - .55) ** 2)) / 0.12) * 0.10, col, base=(0, 0, 0))
    return finish(img, 4, 0.30)


def d_strike(col, w=W, h=H):
    """dark field cut by diagonal light streaks with drifting dust."""
    x, y = grid(h, w)
    L = np.zeros((h, w), np.float32)
    im = Image.new("L", (w, h), 0); d = ImageDraw.Draw(im)
    def streak(x0, y0, x1, y1, wd, val):
        dx, dy = x1 - x0, y1 - y0; n = math.hypot(dx, dy); nx, ny = -dy / n * wd / 2, dx / n * wd / 2
        d.polygon([(x0 + nx, y0 + ny), (x1 + nx, y1 + ny), (x1 - nx, y1 - ny), (x0 - nx, y0 - ny)], fill=val)
    streak(-200, h * .78, w * .42, -300, w * .012, 255)
    streak(w * .52, h * 1.2, w * 1.15, h * .20, w * .007, 210)
    streak(w * .70, h * 1.2, w * 1.25, h * .55, w * .0035, 150)
    streak(-100, h * .95, w * .25, h * .30, w * .0025, 130)
    s = np.asarray(im, np.float32) / 255
    core = blur(s, 2.5); glow = blur(s, w / 85); haze = blur(s, w / 22)
    L = core * 0.95 + glow * 1.25 + haze * 0.9
    dust = np.zeros((h, w), np.float32); r = rng(9)
    ys = r.integers(0, h, 5200); xs = r.integers(0, w, 5200); dust[ys, xs] = r.random(5200) ** 4
    dust = blur(dust, 2.0) * 22
    near = np.clip(L * 1.8, 0, 1)
    img = colorize(np.clip(L, 0, 1), col, base=(5, 5, 6), hot_amount=0.7)
    img += colorize(np.clip(dust * (0.12 + near), 0, 1), col, base=(0, 0, 0), hot_amount=0.4) * 0.9
    img += colorize(fbm(h, w, 2.2, 5, 8) * 0.07, col, base=(0, 0, 0))
    return finish(img, 5, 0.45)


def d_hex(col, w=W, h=H):
    """hexagon mesh lit from one corner with a few glowing cells."""
    im = Image.new("L", (w, h), 0); d = ImageDraw.Draw(im); lit = Image.new("L", (w, h), 0); dl = ImageDraw.Draw(lit)
    s = 74; dxs = s * 1.5; dys = s * math.sqrt(3); r = rng(13); cells = []
    for i in range(-1, int(w / dxs) + 2):
        for j in range(-1, int(h / dys) + 2):
            cx = i * dxs; cy = j * dys + (dys / 2 if i % 2 else 0)
            pts = [(cx + s * 0.94 * math.cos(math.pi / 3 * k), cy + s * 0.94 * math.sin(math.pi / 3 * k)) for k in range(6)]
            d.polygon(pts, outline=255, width=2)
            if r.random() < 0.035: dl.polygon(pts, fill=int(110 + r.random() * 145))
    line = np.asarray(im, np.float32) / 255; fill = np.asarray(lit, np.float32) / 255
    x, y = grid(h, w)
    focus = np.sqrt(((x - 0.82) * 1.5) ** 2 + (y - 0.2) ** 2)
    alpha = np.exp(-(focus / 0.55) ** 1.6) * 0.95 + 0.05
    wide = np.exp(-(focus / 0.35) ** 2)
    img = colorize(np.clip(line * alpha * 0.8, 0, 1), col, base=(5, 5, 7), hot_amount=0.1)
    img += colorize(np.clip(fill * alpha * 0.9, 0, 1), col, base=(0, 0, 0), hot_amount=0.2) * 0.8
    img += colorize(np.clip(blur(fill * alpha, 12) * 1.4, 0, 1), col, base=(0, 0, 0)) * 0.7
    img += colorize(wide * 0.20, col, base=(0, 0, 0))
    return finish(img, 6, 0.38)


def d_nebula(col, w=W, h=H):
    """domain-warped cloud field in the accent colour with stars."""
    x, y = grid(h, w)
    q1 = fbm(h, w, 2.0, 5, 31); q2 = fbm(h, w, 2.0, 5, 47)
    wx = x + (q1 - .5) * 0.9; wy = y + (q2 - .5) * 0.9
    # sample the noise at warped coordinates by building it on a coarse warped lattice
    base = fbm(h, w, 3.0, 6, 61)
    warp = (blur(q1, 30) + blur(q2, 30)) * 0.5
    c = np.clip(base * 1.25 + (warp - .5) * 1.1 - 0.30, 0, 1) ** 1.5
    c2 = np.clip(fbm(h, w, 5.5, 6, 83) * 1.2 - 0.45, 0, 1)
    d = np.sqrt(((x - .5) * 1.2) ** 2 + (y - .5) ** 2)
    c *= 1 - 0.55 * smooth(d, 0.15, 0.85)
    img = colorize(np.clip(c * 0.95, 0, 1), col, base=(4, 4, 7), hot_amount=0.5)
    img += colorize(np.clip(c2 * 0.30, 0, 1), col, base=(0, 0, 0)) * 0.6
    img += (stars(h, w, 3600, 17, 1.0) * (0.35 + 0.65 * (1 - c)))[..., None] * 225
    return finish(img, 7, 0.30)


def d_waves(col, w=W, h=H):
    """stacked flowing lines (signal ridges) with a bright core."""
    S = 2; ww, hh = w * S // 2, h * S // 2
    im = Image.new("L", (ww, hh), 0); d = ImageDraw.Draw(im)
    n = 95; xs = np.linspace(0, ww, 700); r = rng(19); ph = r.random(6) * 6.28
    for i in range(n):
        t = i / (n - 1); base = hh * (0.18 + 0.66 * t)
        env = np.exp(-((xs / ww - (0.5 + 0.12 * math.sin(t * 5))) / 0.26) ** 2)
        amp = hh * 0.12 * env * (0.4 + 0.6 * math.sin(t * 3.1 + 0.6) ** 2)
        yv = base - amp * (np.sin(xs / ww * 14 + ph[0] + t * 6) * 0.55 + np.sin(xs / ww * 31 + ph[1] - t * 9) * 0.28 + np.sin(xs / ww * 61 + ph[2] + t * 3) * 0.12)
        val = int(70 + 185 * (1 - abs(t - 0.5) * 1.5) ** 1.3)
        d.line(list(zip(xs, yv)), fill=max(40, val), width=int(3 * S / 2) + 1, joint="curve")
    im = im.resize((w, h), Image.LANCZOS)
    line = np.asarray(im, np.float32) / 255
    x, y = grid(h, w)
    glow = blur(line, 9) * 1.3
    img = colorize(np.clip(line * 1.0, 0, 1), col, base=(5, 5, 7), hot_amount=0.4)
    img += colorize(np.clip(glow, 0, 1), col, base=(0, 0, 0)) * 0.55
    img += colorize(np.exp(-(((x - .5) * 1.2) ** 2 + (y - .5) ** 2) / 0.1) * 0.10, col, base=(0, 0, 0))
    return finish(img, 8, 0.4)


def d_minimal(col, w=W, h=H):
    """near-black with a soft accent horizon glow and the mark."""
    x, y = grid(h, w); asp = w / h
    d = np.sqrt(((x - .5) * asp * 0.55) ** 2 + ((y - 1.12) * 1.0) ** 2)
    g = np.exp(-(d / 0.5) ** 1.8)
    img = colorize(np.clip(g * 0.62, 0, 1), col, base=(5, 5, 6), hot_amount=0.15)
    img += colorize(np.exp(-((y - 0.82) / 0.0013) ** 2) * smooth(1 - np.abs(x - .5) * 2, 0, 0.6) * 0.6, col, base=(0, 0, 0), hot_amount=0.4)
    out = finish(img, 9, 0.32)
    try:
        ic = Image.open(ICON).convert("RGBA"); s = int(h * 0.12); ic = ic.resize((s, s), Image.LANCZOS)
        out.paste(ic, ((w - s) // 2, int(h * 0.40)), ic)
        f = ImageFont.truetype("/usr/share/fonts/truetype/google-fonts/Poppins-Light.ttf", int(h * 0.022))
        dr = ImageDraw.Draw(out); txt = "R E D S T R I K E"; tw = dr.textlength(txt, font=f)
        dr.text(((w - tw) / 2, int(h * 0.40) + s + int(h * 0.03)), txt, font=f, fill=(215, 215, 220))
    except Exception:
        pass
    return out


DESIGNS = {"eclipse": d_eclipse, "grid": d_grid, "topo": d_topo, "strike": d_strike,
           "hex": d_hex, "nebula": d_nebula, "waves": d_waves, "minimal": d_minimal}


def main():
    ap = argparse.ArgumentParser(); ap.add_argument("--size", default="3840x2160"); ap.add_argument("--only", default="")
    ap.add_argument("--colors", default=",".join(COLORS)); ap.add_argument("--out", default=OUT); ap.add_argument("--quality", type=int, default=80)
    a = ap.parse_args(); w, h = map(int, a.size.lower().split("x")); os.makedirs(a.out, exist_ok=True)
    only = [s for s in a.only.split(",") if s] or list(DESIGNS)
    for name in only:
        for c in a.colors.split(","):
            im = DESIGNS[name](COLORS[c], w, h)
            p = os.path.join(a.out, "%s-%s.jpg" % (name, c)); im.save(p, quality=a.quality, optimize=True, progressive=True, subsampling=0)
            if name == "eclipse":   # the default wallpaper of each theme (rs-wallpaper "default" -> red/blue/green/mono.jpg)
                dflt = os.path.join(a.out, c + ".jpg")
                if os.path.lexists(dflt): os.remove(dflt)
                os.link(p, dflt)
            print("%-8s %-5s %6.0f KB" % (name, c, os.path.getsize(p) / 1024), flush=True)


if __name__ == "__main__":
    main()
