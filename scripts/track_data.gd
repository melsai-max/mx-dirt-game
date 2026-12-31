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

static func load_baked(path := PATH) -> TrackData:
	var f := FileAccess.open(path, FileAccess.READ)
	assert(f != null, "baked track missing")
	var d: Dictionary = f.get_var()
	var t := TrackData.new()
	for k in d:
		t.set(k, d[k])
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

## Nearest centreline index. Searches near `hint` first; global only when far off.
func nearest(p: Vector3, hint := -1) -> int:
	var n := count()
	var best := 0
	var bd := INF
	if hint >= 0:
		for o in range(-12, 13):
			var i := posmod(hint + o, n)
			var d := dist2_to(i, p)
			if d < bd:
				bd = d
				best = i
		if bd < 14.0 * 14.0:
			return best
	for i in n:
		var d := dist2_to(i, p)
		if d < bd:
			bd = d
			best = i
	return best
