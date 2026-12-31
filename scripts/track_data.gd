class_name TrackData
extends RefCounted
## Baked heightfield plus centreline. The heightfield is the ONLY ground: physics and
## the visible mesh both read it, so what you see is what you ride on.

const PATH := "res://data/track1.bin"

var nx: int
var nz: int
var cell: float
var origin: Vector2
var heights: PackedFloat32Array
var mask: PackedFloat32Array      # 1 = track, 0 = grass
var center: PackedVector3Array    # closed centreline, evenly spaced
var spacing: float
var curvature: PackedFloat32Array # signed, + = left turn
var features: Array
var near: PackedInt32Array      # nearest centreline index per cell, -1 away from the track
var across: PackedFloat32Array  # signed metres from the centreline, + = right of travel

static func load_baked(path := PATH) -> TrackData:
	var f := FileAccess.open(path, FileAccess.READ)
	assert(f != null, "baked track missing")
	var d: Dictionary = f.get_var()
	var t := TrackData.new()
	for k in d:
		t.set(k, d[k])
	t._place_scenery()
	return t

## Endless flat (or constantly sloped) ground, used by the physics tests.
static func make_flat(slope := 0.0) -> TrackData:
	var t := TrackData.new()
	t.nx = 401; t.nz = 401; t.cell = 5.0; t.origin = Vector2(-1000, -1000)
	t.heights.resize(t.nx * t.nz)
	t.mask.resize(t.nx * t.nz)
	t.mask.fill(1.0)
	for j in t.nz:
		for i in t.nx:
			t.heights[j * t.nx + i] = -(t.origin.y + j * t.cell) * slope
	t.spacing = 5.0
	for i in 190:
		t.center.append(Vector3(0, 0, -i * 5.0))
	t.curvature.resize(190)
	return t

func _sample(a: PackedFloat32Array, x: float, z: float) -> float:
	var fx := clampf((x - origin.x) / cell, 0.0, nx - 1.001)
	var fz := clampf((z - origin.y) / cell, 0.0, nz - 1.001)
	var i := int(fx)
	var j := int(fz)
	fx -= i
	fz -= j
	var k := j * nx + i
	return lerpf(lerpf(a[k], a[k + 1], fx), lerpf(a[k + nx], a[k + nx + 1], fx), fz)

func height(x: float, z: float) -> float:
	return _sample(heights, x, z)

func on_track(x: float, z: float) -> float:
	return _sample(mask, x, z)

func normal(x: float, z: float) -> Vector3:
	const E := 0.35
	return Vector3(height(x - E, z) - height(x + E, z), 2.0 * E, height(x, z - E) - height(x, z + E)).normalized()

func inside(p: Vector3, margin := 6.0) -> bool:
	return p.x > origin.x + margin and p.z > origin.y + margin \
		and p.x < origin.x + (nx - 1) * cell - margin and p.z < origin.y + (nz - 1) * cell - margin

func count() -> int:
	return center.size()

func dir_at(i: int) -> Vector3:
	var n := count()
	var d := center[(i + 1) % n] - center[(i - 1 + n) % n]
	d.y = 0
	return d.normalized()

func dist2_to(i: int, p: Vector3) -> float:
	var c := center[i]
	return (c.x - p.x) * (c.x - p.x) + (c.z - p.z) * (c.z - p.z)

func nearest(p: Vector3) -> int:
	var best := 0
	var bd := INF
	for i in count():
		var d := dist2_to(i, p)
		if d < bd:
			bd = d
			best = i
	return best

## Nearest index within a few metres of `hint`: never jumps to a neighbouring leg.
func nearest_local(p: Vector3, hint: int) -> int:
	var n := count()
	var best := hint
	var bd := INF
	for o in range(-12, 13):
		var i := posmod(hint + o, n)
		var d := dist2_to(i, p)
		if d < bd:
			bd = d
			best = i
	return best

# --- scenery that can be hit; the world draws exactly these ---
var trees := []     # Transform3D
var blocks := []    # [Transform3D, Color]
var _cells := {}    # Vector2i -> Array[Vector3(x, z, radius)], radius < 0 = soft

func obstacles_near(p: Vector3) -> Array:
	return _cells.get(Vector2i(floori(p.x / 4.0), floori(p.z / 4.0)), [])

func _add_obstacle(x: float, z: float, r: float) -> void:
	var a := absf(r)
	for i in range(floori((x - a) / 4.0), floori((x + a) / 4.0) + 1):
		for j in range(floori((z - a) / 4.0), floori((z + a) / 4.0) + 1):
			_cells.get_or_add(Vector2i(i, j), []).append(Vector3(x, z, r))

func _place_scenery() -> void:
	var n := count()
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var tries := 0
	while trees.size() < 260 and tries < 3000:
		tries += 1
		var p := Vector3(rng.randf_range(-147, 147), 0, rng.randf_range(-97, 105))
		if absf(p.x) < 118 and absf(p.z) < 70 and rng.randf() < 0.72: continue
		var free := true
		for i in range(0, n, 8):
			if dist2_to(i, p) < 14.2 * 14.2: free = false; break
		if not free: continue
		p.y = height(p.x, p.z) - 0.1
		var s := rng.randf_range(0.8, 1.7)
		trees.append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(s, s * rng.randf_range(0.9, 1.25), s)), p))
		_add_obstacle(p.x, p.z, 0.45 + 0.22 * s)
	for i in range(0, n, 5):
		var c := curvature[i]
		if absf(c) > 0.02:
			_block(i, 7.6 * signf(c), Color(0.95, 0.32, 0.06) if (i / 5) % 2 else Color(0.93, 0.93, 0.9))
	for f in features:
		for k in (4 if f.kind == "table" or f.kind == "double" else 2):
			for s in [-6.2, 6.2]: _block((int(f.start) + k * 6) % n, s, Color(0.95, 0.75, 0.08))

func _block(i: int, side: float, c: Color) -> void:
	var d := dir_at(i)
	var p := center[i] + Vector3(-d.z, 0, d.x) * side
	p.y = height(p.x, p.z) + 0.22
	blocks.append([Transform3D(Basis(Vector3.UP, atan2(-d.x, -d.z)), p), c])
	_add_obstacle(p.x, p.z, -0.75)
