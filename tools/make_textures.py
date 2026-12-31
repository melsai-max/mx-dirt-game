"""Procedural, tileable PBR textures. No downloaded assets: python3 tools/make_textures.py"""
import os
import numpy as np
from PIL import Image

rng = np.random.default_rng(42)
os.makedirs("textures", exist_ok=True)


def save(name, rgb, alpha=None):
    a = np.clip(rgb, 0, 1)
    if a.ndim == 2:
        a = np.stack([a] * 3, -1)
    if alpha is not None:
        a = np.concatenate([a, np.clip(alpha, 0, 1)[..., None]], -1)
    Image.fromarray((a * 255 + 0.5).astype(np.uint8)).save("textures/" + name)


def grid(size):
    y, x = np.mgrid[0:size, 0:size]
    return x.astype(np.float64), y.astype(np.float64)


def vnoise(size, cx, cy=None):
    cy = cy or cx
    g = rng.random((cy, cx))
    x, y = grid(size)
    x *= cx / size
    y *= cy / size
    x0 = np.floor(x).astype(int)
    y0 = np.floor(y).astype(int)
    fx = x - x0
    fy = y - y0
    fx = fx * fx * (3 - 2 * fx)
    fy = fy * fy * (3 - 2 * fy)
    x0 %= cx
    y0 %= cy
    x1 = (x0 + 1) % cx
    y1 = (y0 + 1) % cy
    return (g[y0, x0] * (1 - fx) + g[y0, x1] * fx) * (1 - fy) + (g[y1, x0] * (1 - fx) + g[y1, x1] * fx) * fy


def fbm(size, cx, cy=None, octaves=5, gain=0.5):
    cy = cy or cx
    out = np.zeros((size, size))
    amp = 1.0
    tot = 0.0
    for _ in range(octaves):
        out += amp * vnoise(size, cx, cy)
        tot += amp
        amp *= gain
        cx *= 2
        cy *= 2
    return out / tot


def worley(size, cells):
    """Jittered-grid cellular noise, tileable. Returns F1, F2 (cell units) and a random id per cell."""
    jit = rng.random((cells, cells, 2))
    ids = rng.random((cells, cells))
    x, y = grid(size)
    x *= cells / size
    y *= cells / size
    cx0 = np.floor(x).astype(int)
    cy0 = np.floor(y).astype(int)
    f1 = np.full((size, size), 9.0)
    f2 = f1.copy()
    idv = np.zeros((size, size))
    for dy in (-1, 0, 1):
        for dx in (-1, 0, 1):
            cyy = (cy0 + dy) % cells
            cxx = (cx0 + dx) % cells
            px = cx0 + dx + jit[cyy, cxx, 0]
            py = cy0 + dy + jit[cyy, cxx, 1]
            d = np.hypot(px - x, py - y)
            closer = d < f1
            f2 = np.where(closer, f1, np.minimum(f2, d))
            idv = np.where(closer, ids[cyy, cxx], idv)
            f1 = np.where(closer, d, f1)
    return f1, f2, idv


def normal_map(h, strength):
    dx = (np.roll(h, -1, 1) - np.roll(h, 1, 1)) * strength
    dy = (np.roll(h, -1, 0) - np.roll(h, 1, 0)) * strength
    n = np.stack([-dx, -dy, np.ones_like(h)], -1)
    n /= np.linalg.norm(n, axis=-1, keepdims=True)
    return n * 0.5 + 0.5


def seg(h, idm, x0, y0, x1, y1, w0, w1, val, idval, wrap=True):
    """Anti-aliased tapered stroke, max-blended into height map h (and id into idm)."""
    size = h.shape[0]
    w = max(w0, w1) / 2 + 2
    xmin, xmax = int(np.floor(min(x0, x1) - w)), int(np.ceil(max(x0, x1) + w))
    ymin, ymax = int(np.floor(min(y0, y1) - w)), int(np.ceil(max(y0, y1) + w))
    if not wrap:
        xmin, xmax = max(xmin, 0), min(xmax, size - 1)
        ymin, ymax = max(ymin, 0), min(ymax, size - 1)
        if xmin > xmax or ymin > ymax:
            return
    xs = np.arange(xmin, xmax + 1)
    ys = np.arange(ymin, ymax + 1)
    X, Y = np.meshgrid(xs, ys)
    dx, dy = x1 - x0, y1 - y0
    t = np.clip(((X - x0) * dx + (Y - y0) * dy) / (dx * dx + dy * dy + 1e-9), 0, 1)
    dist = np.hypot(X - (x0 + t * dx), Y - (y0 + t * dy))
    hw = (w0 + (w1 - w0) * t) / 2
    cov = np.clip(hw + 0.5 - dist, 0, 1)
    prof = cov * val * np.clip(1 - 0.55 * (dist / (hw + 0.3)) ** 2, 0, 1)
    idx = np.ix_(ys % size, xs % size)
    cur = h[idx]
    upd = prof > cur
    h[idx] = np.where(upd, prof, cur)
    if idm is not None:
        idm[idx] = np.where(upd, idval, idm[idx])


def blade(h, idm, x0, y0, ang, L, w0, w1, bend, idval, wrap, n=6):
    px, py = x0, y0
    for i in range(1, n + 1):
        t = i / n
        a = ang + bend * t * t
        qx = x0 + np.cos(a) * L * t
        qy = y0 - np.sin(a) * L * t
        seg(h, idm, px, py, qx, qy, w0 + (w1 - w0) * (i - 1) / n, w0 + (w1 - w0) * t, 1.0 - 0.25 * t, idval, wrap)
        px, py = qx, qy


# ---------------------------------------------------------------- dirt (tile ~1.7 m, V runs along the track)
S = 1024
base = fbm(S, 6, octaves=6)
grain = vnoise(S, 256)
f1, f2, pid = worley(S, 48)
pebble = np.clip((0.33 - f1) / 0.33, 0, 1) ** 0.6
pebble *= (fbm(S, 12, octaves=3) > 0.5) & (pid > 0.62)
knob = np.zeros((S, S))
# tyre imprints: strips the width of a tyre, in patches, each strip with its own offset
strip = np.zeros(S)
for u in rng.uniform(0, S, 9):
    strip = np.maximum(strip, np.clip(1 - (np.minimum(np.abs(np.arange(S) - u), S - np.abs(np.arange(S) - u)) - 30) / 8, 0, 1))
for row in range(0, S, 30):
    off = int(rng.integers(0, 25))
    for col in range(off, S, 25):
        cx_ = col + rng.uniform(-2, 2)
        cy_ = row + rng.uniform(-3, 3)
        xs = np.arange(int(cx_) - 12, int(cx_) + 13)
        ys = np.arange(int(cy_) - 15, int(cy_) + 16)
        X, Y = np.meshgrid(xs, ys)
        d = np.sqrt(np.maximum(np.abs(X - cx_) - 5, 0) ** 2 + np.maximum(np.abs(Y - cy_) - 8, 0) ** 2)
        p = np.clip(1 - (d - 2) / 2.5, 0, 1)
        idx = np.ix_(ys % S, xs % S)
        knob[idx] = np.maximum(knob[idx], p)
knob *= strip[None, :] * np.clip((fbm(S, 4, octaves=3) - 0.42) * 4, 0, 1)
c1, c2, _ = worley(S, 10)
crack = np.clip(1 - (c2 - c1) / 0.03, 0, 1) * (fbm(S, 4, octaves=2) > 0.6)
h = base + grain * 0.18 + pebble * 0.5 - knob * 0.45 - crack * 0.3
col = np.array([0.40, 0.27, 0.16]) * (0.70 + 0.55 * base)[..., None]
col += (vnoise(S, 20) - 0.5)[..., None] * np.array([0.08, 0.04, 0.0])
peb_col = np.array([0.44, 0.38, 0.31]) * (0.5 + 0.7 * pid)[..., None]
col = col * (1 - pebble[..., None] ** 0.5) + peb_col * pebble[..., None] ** 0.5
col *= (1 - knob * 0.14 - crack * 0.35)[..., None]
col *= (0.9 + 0.2 * grain)[..., None]
save("dirt_a.png", col)
save("dirt_n.png", normal_map(h, 7.0))

# ---------------------------------------------------------------- grass (tile ~1.1 m)
h = np.zeros((S, S))
idm = np.zeros((S, S))
for _ in range(7000):
    x0, y0 = rng.uniform(0, S, 2)
    L = rng.uniform(14, 36)
    ang = np.deg2rad(90 + rng.uniform(-55, 55))
    blade(h, idm, x0, y0, ang, L, 2.8, 1.0, rng.uniform(-0.6, 0.6), rng.random(), True, 4)
soil = fbm(S, 8, octaves=5)
soil_col = np.array([0.22, 0.17, 0.09]) * (0.7 + 0.6 * soil)[..., None]
g_dark = np.array([0.20, 0.38, 0.09])
g_light = np.array([0.42, 0.60, 0.16])
g_dry = np.array([0.58, 0.54, 0.24])
bcol = g_dark + (g_light - g_dark) * idm[..., None]
bcol = np.where((idm > 0.86)[..., None], g_dry, bcol)
cov = np.clip(h / 0.55, 0, 1)
col = soil_col * (1 - cov[..., None]) + bcol * (0.55 + 0.6 * h)[..., None] * cov[..., None]
save("grass_a.png", col)
save("grass_n.png", normal_map(h, 3.0))

# ---------------------------------------------------------------- sand (tile ~2.9 m): grain plus wind ripples
x, y = grid(S)
rip_dir = np.array([0.8, 0.6])
ph = (x * rip_dir[0] + y * rip_dir[1]) * 2 * np.pi / 48 + 3.0 * fbm(S, 5, octaves=3)
rip = (0.5 + 0.5 * np.sin(ph)) ** 1.6
grain = vnoise(S, 256)
h = rip * 0.6 + fbm(S, 8, octaves=5) * 0.5 + grain * 0.25
col = np.array([0.80, 0.66, 0.46]) * (0.78 + 0.3 * fbm(S, 6, octaves=4))[..., None]
col *= (0.9 + 0.2 * grain + 0.1 * rip)[..., None]
col += (vnoise(S, 16) - 0.5)[..., None] * np.array([0.06, 0.02, -0.03])
save("sand_a.png", col)
save("sand_n.png", normal_map(h, 4.0))

# ---------------------------------------------------------------- rock (tile ~5 m): strata, cracks, grain
strata = 0.5 + 0.5 * np.sin(y * 2 * np.pi / 90 + 6.0 * fbm(S, 4, octaves=3))
f1, f2, rid = worley(S, 9)
crack = np.clip(1 - (f2 - f1) / 0.07, 0, 1)
h = fbm(S, 5, octaves=6) * 0.9 + strata * 0.35 - crack * 0.5 + (rid - 0.5) * 0.3
col = np.array([0.46, 0.41, 0.36]) * (0.55 + 0.7 * h)[..., None]
col = col * (1 - 0.35 * np.clip(strata - 0.5, 0, 1))[..., None]
col += (vnoise(S, 7) - 0.5)[..., None] * np.array([0.10, 0.05, 0.0])
col *= (1 - crack * 0.45)[..., None]
save("rock_a.png", col)
save("rock_n.png", normal_map(h, 9.0))

# ---------------------------------------------------------------- bark (512)
B = 512
ridges = fbm(B, 28, 4, octaves=4)
h = ridges * 0.8 + fbm(B, 16, octaves=3) * 0.3
col = np.array([0.33, 0.26, 0.19]) * (0.45 + 0.9 * h)[..., None]
moss = np.clip((fbm(B, 6, 10, octaves=4) - 0.58) * 4, 0, 1) * 0.6
col = col * (1 - moss[..., None]) + np.array([0.24, 0.30, 0.11]) * moss[..., None]
save("bark_a.png", col)
save("bark_n.png", normal_map(h, 5.0))

# ---------------------------------------------------------------- pine branch card (512, root at the bottom)
P = 512
h = np.zeros((P, P))
idm = np.zeros((P, P))


def needles(x0, y0, x1, y1, count, L0, L1, w):
    dx, dy = x1 - x0, y1 - y0
    L = np.hypot(dx, dy)
    ux, uy = dx / L, dy / L
    for s in np.linspace(0.04, 1.0, count):
        px, py = x0 + dx * s, y0 + dy * s
        ln = (L0 + (L1 - L0) * s) * rng.uniform(0.8, 1.15)
        for side in (-1, 1):
            a = np.deg2rad(side * rng.uniform(38, 62))
            ca, sa = np.cos(a), np.sin(a)
            nx, ny = ux * ca - uy * sa, ux * sa + uy * ca
            seg(h, idm, px, py, px + nx * ln, py + ny * ln, w, 0.6, 1.0, rng.random(), False)


seg(h, idm, 256, 505, 256, 22, 8, 2.5, 1.0, 0.1, False)
needles(256, 500, 256, 30, 260, 52, 22, 3.2)
for s in np.linspace(0.10, 0.82, 9):
    for side in (-1, 1):
        y0 = 500 - 470 * s
        a = np.deg2rad(side * rng.uniform(42, 58))
        ln = rng.uniform(110, 160) * (1 - 0.45 * s)
        x1, y1 = 256 + np.sin(a) * ln, y0 - np.cos(a) * ln
        seg(h, idm, 256, y0, x1, y1, 3.5, 1.5, 1.0, 0.1, False)
        needles(256, y0, x1, y1, 60, 34, 16, 2.6)
dark = np.array([0.08, 0.17, 0.05])
light = np.array([0.24, 0.40, 0.11])
col = dark + (light - dark) * np.clip(idm, 0, 1)[..., None]
col *= (0.6 + 0.6 * h)[..., None]
col = np.where((idm < 0.11)[..., None], np.array([0.30, 0.22, 0.14]) * (0.6 + 0.5 * h)[..., None], col)
save("pine_branch.png", col, np.clip(h * 1.8, 0, 1))

# ---------------------------------------------------------------- grass clump card (256)
G = 256
h = np.zeros((G, G))
idm = np.zeros((G, G))
for _ in range(18):
    ang = np.deg2rad(90 + rng.uniform(-38, 38))
    blade(h, idm, 128 + rng.uniform(-14, 14), 250, ang, rng.uniform(140, 235), 9, 1.2, -np.sign(ang - np.pi / 2) * rng.uniform(0.3, 0.9), rng.random(), False, 8)
bcol = g_dark * 0.9 + (g_light * 1.15 - g_dark * 0.9) * idm[..., None]
bcol = np.where((idm > 0.9)[..., None], g_dry, bcol)
save("grass_card.png", bcol * (0.6 + 0.5 * h)[..., None], np.clip(h * 1.6, 0, 1))

# ---------------------------------------------------------------- rider gear (u around the body, v top to bottom)
G = 256
x, y = grid(G)
u, v = x / G, y / G
orange = np.array([0.95, 0.30, 0.04]); navy = np.array([0.05, 0.16, 0.42]); white = np.array([0.92, 0.92, 0.9])
weave = 0.92 + 0.08 * vnoise(G, 64)
# jersey: orange, navy shoulder yoke, white diagonal flash, number block on the back (u ~ 0.5)
col = np.tile(orange, (G, G, 1))
col = np.where((v < 0.22)[..., None], navy, col)
flash = (np.abs((v - 0.55) - 0.6 * (u - 0.5)) < 0.05) | (np.abs((v - 0.75) - 0.6 * (u - 0.5)) < 0.03)
col = np.where((flash & (v > 0.25))[..., None], white, col)
back = (np.abs(u - 0.5) < 0.16) & (v > 0.3) & (v < 0.62)
col = np.where(back[..., None], white, col)
save("jersey.png", col * weave[..., None])
# pants: navy, orange knee and hip panels, white stripe down the side
col = np.tile(navy, (G, G, 1))
col = np.where(((v > 0.62) & (np.abs(((u + 0.25) % 0.5) - 0.25) < 0.12))[..., None], orange, col)
col = np.where((np.abs(((u + 0.0) % 0.5) - 0.25) < 0.015)[..., None], white, col)
col = np.where((v < 0.12)[..., None], orange * 0.9, col)
save("pants.png", col * weave[..., None])
# helmet: white with an orange swoosh and navy band
col = np.tile(white, (G, G, 1))
sw = np.abs((v - 0.45) - 0.25 * np.sin(u * 2 * np.pi * 2)) < 0.06
col = np.where(sw[..., None], orange, col)
col = np.where((np.abs(v - 0.62) < 0.02)[..., None], navy, col)
col = np.where((v > 0.9)[..., None], navy, col)
save("helmet.png", col)

# ---------------------------------------------------------------- soft dust puff, shader noise
D = 128
x, y = grid(D)
r = np.hypot(x - 63.5, y - 63.5) / 60
puff = np.clip(1 - r, 0, 1) ** 1.6 * (0.55 + 0.7 * fbm(D, 3, octaves=4))
save("puff.png", np.ones((D, D)), puff)
N = 512
f1, _, _ = worley(N, 12)
save("noise.png", np.stack([fbm(N, 4, octaves=6), fbm(N, 7, octaves=5), np.clip(f1 / 0.9, 0, 1)], -1), vnoise(N, 64))
print("textures done")
