extends SceneTree
## godot --headless --script tools/bake_track.gd
## Track = polygon with rounded corners + obstacles placed at a distance along a leg.

const CELL := 0.5
# aligned to the 16 m tiling of the world, so the coarse tiles under it can be cut out cleanly
const X0 := -152.0
const X1 := 152.0
const Z0 := -104.0
const Z1 := 120.0
const HALF_W := 5.0
const BLEND := 6.0
const SP := 0.5
# x, z, corner radius
const POLY := [[-118, 70, 20], [112, 72, 17], [112, 37, 17], [-42, 34, 16], [-42, 1, 16],
	[108, 3, 20], [120, -64, 22], [-112, -66, 22], [-96, -8, 40]]
# leg, metres from the leg's first vertex, kind, params
const FEATURES := [
	[0, 84, "table", 2.3, 9.0, 9.0], [0, 138, "table", 2.9, 10.0, 12.0], [0, 185, "roll", 0.55, 9.0, 2],
	[2, 28, "whoops", 0.32, 4.5, 8], [2, 88, "table", 2.2, 8.0, 7.0],
	[4, 28, "roll", 0.8, 11.0, 3], [4, 82, "double", 2.3, 9.0, 8.0],
	[6, 34, "double", 3.0, 11.0, 13.0], [6, 96, "whoops", 0.35, 5.0, 6], [6, 148, "table", 2.6, 9.0, 11.0],
	[8, 22, "roll", 0.7, 11.0, 2]]

static var world: TrackData

## The track sits on the open world: its base is the coarse world grid, so the patch edge is seamless.
static func base_h(x: float, z: float) -> float:
	return world.coarse_height(x, z)

static func profile(f: Array, d: float) -> float:
	var h: float = f[3]
	match f[2]:
		"table", "double":
			var face: float = f[4]
			var top: float = f[5]
			var down := face * 1.25
			if d < 0.0 or d > face + top + down: return 0.0
			if d < face: return h * pow(d / face, 1.6)
			if d < face + top:
				if f[2] == "table": return h
				var t := (d - face) / top
				return h * (1.0 - 0.75 * pow(sin(PI * t), 0.7))
			return h * (1.0 - smoothstep(0.0, 1.0, (d - face - top) / down))
		_:
			var wl: float = f[4]
			var n: int = f[5]
			if d < 0.0 or d > wl * n: return 0.0
			return h * (0.5 - 0.5 * cos(TAU * d / wl)) * (2.0 if f[2] == "roll" else 1.6)
	return 0.0

func _init() -> void:
	world = TrackData.load_world_only()
	var n := POLY.size()
	var raw: PackedVector2Array = []
	var starts := {}
	for i in n:
		var p := Vector2(POLY[i][0], POLY[i][1])
		var a := Vector2(POLY[posmod(i - 1, n)][0], POLY[posmod(i - 1, n)][1])
		var b := Vector2(POLY[(i + 1) % n][0], POLY[(i + 1) % n][1])
		var u := (a - p).normalized()
		var v := (b - p).normalized()
		var half := acos(clampf(u.dot(v), -1, 1)) / 2.0
		var r: float = POLY[i][2]
		var cut := r / tan(half)
		var c := p + (u + v).normalized() * (r / sin(half))
		var s := p + u * cut - c
		var ang := s.angle_to(p + v * cut - c)
		var steps := int(ceil(absf(ang) * r / 0.1))
		for k in steps + 1:
			raw.append(c + s.rotated(ang * k / steps))
	# even resampling
	raw.append(raw[0])
	var total := 0.0
	for i in raw.size() - 1: total += raw[i].distance_to(raw[i + 1])
	var cnt := int(round(total / SP))
	var sp := total / cnt
	var c2: PackedVector2Array = []
	var acc := 0.0
	var want := 0.0
	for i in raw.size() - 1:
		var l := raw[i].distance_to(raw[i + 1])
		while want <= acc + l and c2.size() < cnt:
			c2.append(raw[i].lerp(raw[i + 1], (want - acc) / maxf(l, 1e-6)))
			want += sp
		acc += l
	# start line 45 m along leg 0
	var start_pt := Vector2(POLY[0][0] + 45, POLY[0][1])
	var si := 0
	for i in cnt:
		if c2[i].distance_squared_to(start_pt) < c2[si].distance_squared_to(start_pt): si = i
	c2 = c2.slice(si) + c2.slice(0, si)
	var feat_h := PackedFloat32Array(); feat_h.resize(cnt)
	var curv := PackedFloat32Array(); curv.resize(cnt)
	var info := []
	for f in FEATURES:
		var a := Vector2(POLY[f[0]][0], POLY[f[0]][1])
		var b := Vector2(POLY[(f[0] + 1) % n][0], POLY[(f[0] + 1) % n][1])
		var pt := a + (b - a).normalized() * float(f[1])
		var k0 := 0
		for i in cnt:
			if c2[i].distance_squared_to(pt) < c2[k0].distance_squared_to(pt): k0 = i
		info.append({"start": k0, "kind": f[2], "h": f[3]})
		for k in 160: feat_h[(k0 + k) % cnt] += profile(f, k * sp)
	for i in cnt:
		var d0 := c2[i] - c2[posmod(i - 4, cnt)]
		var d1 := c2[(i + 4) % cnt] - c2[i]
		curv[i] = -d0.angle_to(d1) / (4 * sp)
	var bank := PackedFloat32Array(); bank.resize(cnt)
	for i in cnt:
		var s := 0.0
		for o in range(-14, 15): s += curv[posmod(i + o, cnt)]
		bank[i] = clampf(s / 29.0 / 0.055, -1.0, 1.0)
	var nx := int((X1 - X0) / CELL) + 1
	var nz := int((Z1 - Z0) / CELL) + 1
	var near := PackedInt32Array(); near.resize(nx * nz); near.fill(-1)
	var nd := PackedFloat32Array(); nd.resize(nx * nz); nd.fill(1e9)
	var rad := HALF_W + BLEND + 1.0
	var rc := int(rad / CELL)
	for i in cnt:
		var ci := int((c2[i].x - X0) / CELL)
		var cj := int((c2[i].y - Z0) / CELL)
		for j in range(maxi(cj - rc, 0), mini(cj + rc, nz - 1) + 1):
			for k in range(maxi(ci - rc, 0), mini(ci + rc, nx - 1) + 1):
				var d := c2[i].distance_squared_to(Vector2(X0 + k * CELL, Z0 + j * CELL))
				if d < nd[j * nx + k]:
					nd[j * nx + k] = d
					near[j * nx + k] = i
	var hs := PackedFloat32Array(); hs.resize(nx * nz)
	var acr := PackedFloat32Array(); acr.resize(nx * nz)
	var ms := PackedFloat32Array(); ms.resize(nx * nz)
	for j in nz:
		for k in nx:
			var q := j * nx + k
			var p := Vector2(X0 + k * CELL, Z0 + j * CELL)
			var bh := base_h(p.x, p.y)
			hs[q] = bh
			if near[q] < 0: continue
			var i := near[q]
			var d := sqrt(nd[q])
			var t := (c2[(i + 1) % cnt] - c2[posmod(i - 1, cnt)]).normalized()
			var side := (p - c2[i]).dot(Vector2(-t.y, t.x)) # + = right of travel
			acr[q] = side
			var w := 1.0 - smoothstep(HALF_W, HALF_W + BLEND, d)
			var berm := 2.1 * absf(bank[i]) * smoothstep(0.5, 6.5, side * signf(bank[i]))
			hs[q] = lerpf(bh, base_h(c2[i].x, c2[i].y) + feat_h[i] + berm, w)
			ms[q] = 1.0 - smoothstep(HALF_W, HALF_W + 1.5, d)
	var ctr: PackedVector3Array = []
	for i in cnt: ctr.append(Vector3(c2[i].x, base_h(c2[i].x, c2[i].y) + feat_h[i], c2[i].y))
	var f := FileAccess.open("res://data/track1.bin", FileAccess.WRITE)
	f.store_var({"nx": nx, "nz": nz, "cell": CELL, "origin": Vector2(X0, Z0), "heights": hs, "mask": ms,
		"center": ctr, "spacing": sp, "curvature": curv, "features": info, "near": near, "across": acr})
	f.close()
	print("baked: %.0f m, %d x %d" % [total, nx, nz])
	quit()
