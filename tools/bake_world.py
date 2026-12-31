"""Bakes the open world: a 2 x 2 km heightfield at 2 m, plus the FMX park as a fine 0.5 m patch.
python3 tools/bake_world.py  ->  data/world.bin   (then re-bake the track, it sits on this)
Format, little-endian: 'MXW1', int32 nx nz, f32 cell ox oz, f32 heights[nx*nz],
int32 npatch, per patch: int32 nx nz, f32 cell ox oz, f32 heights, f32 mask."""
import struct
import numpy as np

CELL = 2.0
HALF = 1000.0
N = int(2 * HALF / CELL) + 1
xs = np.linspace(-HALF, HALF, N)
X, Z = np.meshgrid(xs, xs)          # Z rows, X cols


def smoothstep(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def hashf(ix, iz, seed):
    h = (ix.astype(np.uint32) * np.uint32(374761393) + iz.astype(np.uint32) * np.uint32(668265263) + np.uint32(seed * 982451653 % 2**32))
    h = (h ^ (h >> np.uint32(13))) * np.uint32(1274126177)
    h = h ^ (h >> np.uint32(16))
    return (h & np.uint32(0xffffff)) / float(0xffffff)


def vnoise(x, z, scale, seed):
    fx, fz = x / scale, z / scale
    ix, iz = np.floor(fx).astype(np.int64), np.floor(fz).astype(np.int64)
    tx, tz = fx - ix, fz - iz
    tx = tx * tx * (3 - 2 * tx)
    tz = tz * tz * (3 - 2 * tz)
    a, b = hashf(ix, iz, seed), hashf(ix + 1, iz, seed)
    c, d = hashf(ix, iz + 1, seed), hashf(ix + 1, iz + 1, seed)
    return (a * (1 - tx) + b * tx) * (1 - tz) + (c * (1 - tx) + d * tx) * tz


def fbm(x, z, scale, octaves, seed, gain=0.5):
    out, amp, tot = 0.0, 1.0, 0.0
    for i in range(octaves):
        out = out + amp * vnoise(x, z, scale, seed + i)
        tot += amp
        amp *= gain
        scale /= 2.0
    return out / tot


def ridged(x, z, scale, octaves, seed):
    out, amp, tot = 0.0, 1.0, 0.0
    for i in range(octaves):
        n = 1 - np.abs(vnoise(x, z, scale, seed + i) * 2 - 1)
        out = out + amp * n * n
        tot += amp
        amp *= 0.5
        scale /= 2.0
    return out / tot


def seg_dist(px, pz, ax, az, bx, bz):
    dx, dz = bx - ax, bz - az
    t = np.clip(((px - ax) * dx + (pz - az) * dz) / (dx * dx + dz * dz), 0, 1)
    return np.hypot(px - (ax + t * dx), pz - (az + t * dz)), t


# ------------------------------------------------------------------ the desert floor
r = np.hypot(X, Z)
track_base = 2.2 * np.sin(X * 0.021 + 0.6) * np.cos(Z * 0.027) + 1.1 * np.sin(X * 0.043 - Z * 0.031)
floor = 5.0 * fbm(X, Z, 420, 4, 1) + 1.8 * fbm(X, Z, 70, 3, 2) - 3.0
h = track_base + (floor - track_base) * smoothstep(190, 340, r)

# dunes in the south-west: asymmetric ridges, 7 m high, 72 m apart
dmask = smoothstep(-200, -420, X) * smoothstep(60, 220, Z) * smoothstep(1000, 900, np.maximum(np.abs(X), np.abs(Z)))
# real dunes: a long gentle windward side (9 deg), a short steep slip face (29 deg). Riding west you
# climb the gentle side and launch off the crest.
phase = ((X * 0.8 + Z * 0.6) / 72 + 0.35 * fbm(X, Z, 150, 2, 3)) % 1.0
# convex windward side, straight slip face, sharp crest: that is what launches you
dune = 9.0 * np.where(phase > 0.22, ((1 - phase) / 0.78) ** 1.5, phase / 0.22) + 0.8 * fbm(X, Z, 30, 2, 4)
phase2 = (X * -0.6 + Z * 0.8) * 2 * np.pi / 31 + 3.0 * fbm(X, Z, 90, 2, 9)
dune += np.clip(np.sin(phase2), 0, None) ** 0.7 * 1.0
h += dune * dmask

# a dry wash winding north-south through the east: natural berms
xpath = 380 + 120 * np.sin(Z / 150) + 55 * np.sin(Z / 47 + 1)
d = np.abs(X - xpath)
wmask = smoothstep(-260, -160, Z) * smoothstep(820, 700, Z)
h -= (9.0 * 0.5 * (1 + np.cos(np.pi * np.minimum(d / 26, 1))) + 3.0 * (1 - smoothstep(24, 30, d))) * wmask

# mesas with one ramp-shaped spur each: ride up, drop off the sides
for cx, cz, R, H, a0 in [(-450, -150, 90, 32, 0.3), (600, -330, 70, 26, 2.4), (470, -640, 120, 44, 1.2)]:
    dist = np.hypot(X - cx, Z - cz)
    ang = np.arctan2(Z - cz, X - cx)
    top = H * (1 - smoothstep(R - 28, R + 4, dist)) * (0.92 + 0.16 * fbm(X, Z, 40, 3, 5))
    da = (ang - a0 + np.pi) % (2 * np.pi) - np.pi
    ramp = H * np.clip((R + 150 - dist) / 150, 0, 1) * (1 - smoothstep(0.18, 0.30, np.abs(da)))
    ramp = np.where(dist < R, 0, ramp)
    h += np.maximum(top, ramp)

# mountains across the north
mn = smoothstep(-430, -820, Z)
h += 360 * mn ** 1.3 * (0.5 + 0.5 * ridged(X, Z, 430, 4, 6)) + 45 * fbm(X, Z, 130, 4, 7) * smoothstep(-380, -560, Z)

# walls at the world edge
edge = np.maximum(np.abs(X), np.abs(Z))
rim = smoothstep(760, 1000, edge)
h += rim ** 2.2 * (140 + 300 * ridged(X, Z, 260, 4, 11)) + 40 * rim * fbm(X, Z, 90, 3, 12)

# hill-climb road: a switchback blended into the mountain, with a kicker at the summit
road = [(-120, -460), (150, -600), (-170, -740), (90, -860), (-30, -930)]
def h_at(px, pz):
    i = int(round((px + HALF) / CELL)); j = int(round((pz + HALF) / CELL))
    return h[j, i]
# hairpins are arcs (radius 22 m) that keep climbing: the grade is linear in distance along the path
def fillet(pts, radius, n=14):
    out = [np.array(pts[0], float)]
    for i in range(1, len(pts) - 1):
        p = np.array(pts[i], float); a = np.array(pts[i - 1], float); b = np.array(pts[i + 1], float)
        u = (a - p) / np.linalg.norm(a - p); v = (b - p) / np.linalg.norm(b - p)
        half = np.arccos(np.clip(u @ v, -1, 1)) / 2
        cut = radius / np.tan(half)
        c = p + (u + v) / np.linalg.norm(u + v) * (radius / np.sin(half))
        s0 = p + u * cut - c; s1 = p + v * cut - c
        ang = np.arctan2(s0[0] * s1[1] - s0[1] * s1[0], s0 @ s1)
        for k in range(n + 1):
            t = ang * k / n
            out.append(c + np.array([s0[0] * np.cos(t) - s0[1] * np.sin(t), s0[0] * np.sin(t) + s0[1] * np.cos(t)]))
    out.append(np.array(pts[-1], float))
    return out
path = fillet(road, 22.0)
cum = [0.0]
for i in range(len(path) - 1):
    cum.append(cum[-1] + np.linalg.norm(path[i + 1] - path[i]))
h0, h1 = h_at(*road[0]), max(h_at(*road[-1]), 300.0)
best_d = np.full(h.shape, 1e9)
best_h = np.zeros(h.shape)
for i in range(len(path) - 1):
    dd, t = seg_dist(X, Z, *path[i], *path[i + 1])
    rh = h0 + (h1 - h0) * (cum[i] + t * (cum[i + 1] - cum[i])) / cum[-1]
    closer = dd < best_d
    best_h = np.where(closer, rh, best_h)
    best_d = np.where(closer, dd, best_d)
w = 1 - smoothstep(11, 30, best_d)
h = h * (1 - w) + best_h * w
# summit kicker along the last leg direction
ax, az = road[-2]; bx, bz = road[-1]
ux, uz = (bx - ax), (bz - az); L = np.hypot(ux, uz); ux, uz = ux / L, uz / L
s = (X - bx) * ux + (Z - bz) * uz
u = -(X - bx) * uz + (Z - bz) * ux
kick = np.where((s > 0) & (s < 12), 3.5 * (1 - np.cos(np.deg2rad(55) * np.clip(s, 0, 12) / 12)) / (1 - np.cos(np.deg2rad(55))), 0)
kick = np.where(s >= 12, 0, kick) * (1 - smoothstep(4.0, 5.5, np.abs(u)))
h += kick
h = h.astype(np.float32)

# ------------------------------------------------------------------ FMX park, 0.5 m patch aligned to 16 m
PC = 0.5
PX0, PZ0, PW, PH = -248.0, 264.0, 192.0, 144.0   # multiples of 16 m from the world origin
pn, pm = int(PW / PC) + 1, int(PH / PC) + 1
px = PX0 + np.arange(pn) * PC
pz = PZ0 + np.arange(pm) * PC
PXg, PZg = np.meshgrid(px, pz)
# bilinear sample of the coarse grid: the patch is seamless with the world by construction
fx = (PXg + HALF) / CELL; fz = (PZg + HALF) / CELL
i0 = np.floor(fx).astype(int); j0 = np.floor(fz).astype(int)
tx = fx - i0; tz = fz - j0
base = (h[j0, i0] * (1 - tx) + h[j0, i0 + 1] * tx) * (1 - tz) + (h[j0 + 1, i0] * (1 - tx) + h[j0 + 1, i0 + 1] * tx) * tz
feat = np.zeros_like(base)
mask = np.zeros_like(base)
# x, z, heading (rad), ramp height, face length, takeoff angle, gap, landing height
# all ride towards +z; row A is the warm-up line, row B the big ones
RAMPS = [(-222, 396, 0.0, 2.2, 6.0, 50, 11, 2.5), (-172, 396, 0.0, 3.0, 8.0, 58, 14, 3.0),
         (-118, 396, 0.0, 2.5, 6.0, 55, 9, 5.0), (-205, 300, 0.0, 4.0, 9.0, 58, 18, 4.0), (-128, 300, 0.0, 3.2, 7.0, 56, 16, 3.5)]
for rx, rz, hd, H, F, TH, G, LH in RAMPS:
    ux, uz = np.sin(hd), -np.cos(hd)            # heading 0 = towards -z
    s = (PXg - rx) * ux + (PZg - rz) * uz
    u = -(PXg - rx) * uz + (PZg - rz) * ux
    th = np.deg2rad(TH)
    face = H * (1 - np.cos(th * np.clip(s, 0, F) / F)) / (1 - np.cos(th))
    ramp = np.where((s >= 0) & (s <= F), face, 0.0)
    ramp = np.where((s > F) & (s < F + 1.5), H * (1 - (s - F) / 1.5), ramp)   # the back of the ramp
    ramp *= 1 - smoothstep(3.0, 4.2, np.abs(u))
    # landing: steep front, short deck, 32 degree down-slope
    ls = s - (F + G)
    down = LH / np.tan(np.deg2rad(32))
    land = np.where(ls < 0, LH * np.clip(1 + ls / 2.5, 0, 1), 0.0)
    land = np.where((ls >= 0) & (ls < 2), LH, land)
    land = np.where(ls >= 2, LH * np.clip(1 - (ls - 2) / down, 0, 1), land)
    land *= 1 - smoothstep(5.0, 7.0, np.abs(u))
    feat = np.maximum(feat, np.maximum(ramp, land))
    mask = np.maximum(mask, np.clip(np.maximum(ramp, land) * 4, 0, 1))
    mask = np.maximum(mask, np.where((s > -30) & (s < F + G + down + 6) & (np.abs(u) < 7), 1.0, 0.0))
patch_h = (base + feat).astype(np.float32)
mask = mask.astype(np.float32)

# ------------------------------------------------------------------ mega ramp, 0.5 m patch (x 104..296, z 312..568), ride towards -z
MX0, MZ0, MW, MH = 104.0, 168.0, 192.0, 384.0
mn_, mm_ = int(MW / PC) + 1, int(MH / PC) + 1
mx = MX0 + np.arange(mn_) * PC
mz = MZ0 + np.arange(mm_) * PC
MXg, MZg = np.meshgrid(mx, mz)
fx = (MXg + HALF) / CELL; fz = (MZg + HALF) / CELL
i0 = np.floor(fx).astype(int); j0 = np.floor(fz).astype(int)
tx = fx - i0; tz = fz - j0
mbase = (h[j0, i0] * (1 - tx) + h[j0, i0 + 1] * tx) * (1 - tz) + (h[j0 + 1, i0] * (1 - tx) + h[j0 + 1, i0 + 1] * tx) * tz
cx = 200.0
u = np.abs(MXg - cx)
z = MZg
lane = 1 - smoothstep(7.0, 10.0, u)
# flat run-up from the start plateau; behind it a 6 m mound keeps anyone from arriving with a longer,
# faster run-up than the landing is built for
hill = np.where((z > 556) & (z < 572), 6.0 * 0.5 * (1 - np.cos(2 * np.pi * (z - 556) / 16.0)), 0.0)
# kicker
H, F, TH = 10.0, 17.0, np.deg2rad(62)
s = 470.0 - z
kick = np.where((s >= 0) & (s <= F), H * (1 - np.cos(TH * np.clip(s, 0, F) / F)) / (1 - np.cos(TH)), 0.0)
kick *= 1 - smoothstep(4.0, 5.5, u)
# landing: 45 degree front from z 440 to 426, deck 14 m to z 424, then a 33 degree landing slope
# that keeps going into a dug-out basin 12 m deep, rising back out at 9 degrees: fast or slow,
# you land on a slope that runs with you
# The landing follows the 750's own flight: full gas from the start plateau puts it on the lip at
# 31 m/s, 46 degrees (measured: vz 21.3, vy 22.4), i.e. y = 10 + 1.052 x - 0.01378 x^2 metres past the
# lip. The ground is that parabola 2.5 m lower, closing in by 3.6 cm per metre, so the bike touches
# down near x = 70 almost parallel to the ground; a little slower or faster still lands within 20
# degrees of the surface. Past x = 80 a 45 degree slope drops to a floor 12 m down, then a 14 degree
# climb out. Built for the 750; a 250 does not carry the speed and is told so.
lip = 470.0 - F
xpl = lip - z
# measured at the lip with 6000 N and no back-slope: vz 22.4, vy 23.2 -> y = 10 + 1.036 x - 0.01246 x^2.
# A flat deck at lip height for 62 m catches every short flight on the flat. From there the ground
# follows the DESCENDING branch of the full-gas flight, starting 16.3 m below it (so the deck and
# the slope join without a step) and closing by 0.5 m per metre: the big flight touches down near
# x = 93 within 15 degrees of the surface, and a flight 10 m shorter or longer still meets the same
# gentle convergence. Then a 38 degree slope into a basin 14 m deep and a 14 degree climb out.
XS = 62.0
traj = 10.0 + 1.036 * xpl - 0.01246 * xpl ** 2
y_xs = 10.0 + 1.036 * XS - 0.01246 * XS ** 2
seg2 = traj - (y_xs - 10.0) + 0.5 * (xpl - XS)
X2 = 93.0
y2 = 10.0 + 1.036 * X2 - 0.01246 * X2 ** 2 - (y_xs - 10.0) + 0.5 * (X2 - XS)
s2 = np.tan(np.deg2rad(38))
xf = X2 + (y2 + 14.0) / s2
rise = 14.0 / np.tan(np.deg2rad(14))
land = np.where(xpl <= XS, 10.0, 0.0)
land = np.where((xpl > XS) & (xpl <= X2), seg2, land)
land = np.where((xpl > X2) & (xpl <= xf), y2 - s2 * (xpl - X2), land)
land = np.where((xpl > xf) & (xpl <= xf + 10.0), -14.0, land)
land = np.where(xpl > xf + 10.0, -14.0 * np.clip(1 - (xpl - xf - 10.0) / rise, 0, 1), land)
land = np.where(xpl <= 0, 0.0, land)
land *= 1 - smoothstep(13.0, 18.0, u)
mfeat = np.where((xpl > 0) & (np.abs(MXg - cx) < 18.0), np.where(land < 0, land, np.maximum(kick, land)), np.maximum(hill, kick))
mfeat = np.where((xpl > 0) & (np.abs(MXg - cx) >= 18.0), 0.0, mfeat)
mega_h = (mbase + mfeat).astype(np.float32)
mega_mask = np.where((z < 552) & (z > 170) & (u < 13), 1.0, 0.0).astype(np.float32)

with open("data/world.bin", "wb") as f:
    f.write(b"MXW1")
    f.write(struct.pack("<iifff", N, N, CELL, -HALF, -HALF))
    f.write(h.tobytes())
    f.write(struct.pack("<i", 2))
    f.write(struct.pack("<iifff", pn, pm, PC, PX0, PZ0))
    f.write(patch_h.tobytes())
    f.write(mask.tobytes())
    f.write(struct.pack("<iifff", mn_, mm_, PC, MX0, MZ0))
    f.write(mega_h.tobytes())
    f.write(mega_mask.tobytes())
slope = np.hypot(np.gradient(h, CELL, axis=1), np.gradient(h, CELL, axis=0))
print("world: %d x %d, height %.0f..%.0f m, median slope %.1f deg, rideable (<30 deg) %.0f%%" % (
    N, N, h.min(), h.max(), np.degrees(np.arctan(np.median(slope))), 100 * (slope < np.tan(np.radians(30))).mean()))
print("summit %.0f m, road start %.0f m, fmx patch %d x %d" % (h1, h0, pn, pm))
