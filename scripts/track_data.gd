class_name TrackData
extends RefCounted
## Baked heightfield plus centreline. The heightfield is the ONLY ground: physics and
## the visible mesh both read it, so what you see is what you ride on.

const PATH := "res://data/track1.bin"
const WORLD_PATH := "res://data/world.bin"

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
# the open world: a coarse grid the track patch sits in, plus other fine patches (FMX park)
var has_world := false
var wnx: int
var wnz: int
var wcell: float
var worigin: Vector2
var wheights: PackedFloat32Array
var patches: Array = []         # {nx, nz, cell, origin, heights, mask}

static func load_baked(path := PATH, world_path := WORLD_PATH) -> TrackData:
	var f := FileAccess.open(path, FileAccess.READ)
	assert(f != null, "baked track missing")
	var d: Dictionary = f.get_var()
	var t := TrackData.new()
	for k in d:
		t.set(k, d[k])
	if world_path != "": t.load_world(world_path)
	t._place_scenery()
	return t

## Only the coarse world (for baking the track onto it).
static func load_world_only(path := WORLD_PATH) -> TrackData:
	var t := TrackData.new()
	t.load_world(path)
	return t

func load_world(path: String) -> void:
	var f := FileAccess.open(path, FileAccess.READ)
	assert(f != null, "baked world missing")
	assert(f.get_buffer(4).get_string_from_ascii() == "MXW1")
	wnx = f.get_32(); wnz = f.get_32()
	wcell = f.get_float()
	worigin = Vector2(f.get_float(), f.get_float())
	wheights = f.get_buffer(wnx * wnz * 4).to_float32_array()
	var np := f.get_32()
	for i in np:
		var p := {}
		p.nx = f.get_32(); p.nz = f.get_32()
		p.cell = f.get_float()
		p.origin = Vector2(f.get_float(), f.get_float())
		p.heights = f.get_buffer(p.nx * p.nz * 4).to_float32_array()
		p.mask = f.get_buffer(p.nx * p.nz * 4).to_float32_array()
		patches.append(p)
	has_world = true

func world_size() -> float:
	return (wnx - 1) * wcell

## The hill-climb road, as baked (tools/bake_world.py), and the dune field.
const ROAD := [Vector3(-120, 0, -460), Vector3(150, 0, -600), Vector3(-170, 0, -740), Vector3(90, 0, -860), Vector3(-30, 0, -930)]

static func near_road(x: float, z: float, margin: float) -> bool:
	for i in ROAD.size() - 1:
		var a := Vector2(ROAD[i].x, ROAD[i].z)
		var b := Vector2(ROAD[i + 1].x, ROAD[i + 1].z)
		var ab := b - a
		var t := clampf((Vector2(x, z) - a).dot(ab) / ab.length_squared(), 0.0, 1.0)
		if (a + ab * t).distance_to(Vector2(x, z)) < margin: return true
	# the summit kicker and its landing
	if Vector2(x + 30, z + 930).length() < 70.0: return true
	return false

static func in_dunes(x: float, z: float) -> bool:
	return x < -180.0 and z > 40.0

## The dry wash's centreline, as baked.
static func wash_x(z: float) -> float:
	return 380.0 + 120.0 * sin(z / 150.0) + 55.0 * sin(z / 47.0 + 1.0)

static func in_wash(x: float, z: float, margin: float) -> bool:
	return z > -270.0 and z < 830.0 and absf(x - wash_x(z)) < margin

## Within `margin` metres of any fine patch: the approach lanes stay clear of scenery.
func near_patch(x: float, z: float, margin: float) -> bool:
	if nx > 0 and x >= origin.x - margin and z >= origin.y - margin and x <= origin.x + (nx - 1) * cell + margin and z <= origin.y + (nz - 1) * cell + margin:
		return true
	for p in patches:
		if x >= p.origin.x - margin and z >= p.origin.y - margin and x <= p.origin.x + (p.nx - 1) * p.cell + margin and z <= p.origin.y + (p.nz - 1) * p.cell + margin:
			return true
	return false

## Which fine patch covers (x, z): 0 = the track, 1.. = other patches, -1 = coarse world only.
func patch_at(x: float, z: float) -> int:
	if nx > 0 and x >= origin.x and z >= origin.y and x <= origin.x + (nx - 1) * cell and z <= origin.y + (nz - 1) * cell:
		return 0
	for i in patches.size():
		var p: Dictionary = patches[i]
		if x >= p.origin.x and z >= p.origin.y and x <= p.origin.x + (p.nx - 1) * p.cell and z <= p.origin.y + (p.nz - 1) * p.cell:
			return i + 1
	return -1

static func _bilinear(a: PackedFloat32Array, gnx: int, gnz: int, gcell: float, gorigin: Vector2, x: float, z: float) -> float:
	var fx := clampf((x - gorigin.x) / gcell, 0.0, gnx - 1.001)
	var fz := clampf((z - gorigin.y) / gcell, 0.0, gnz - 1.001)
	var i := int(fx)
	var j := int(fz)
	fx -= i
	fz -= j
	var k := j * gnx + i
	return lerpf(lerpf(a[k], a[k + 1], fx), lerpf(a[k + gnx], a[k + gnx + 1], fx), fz)

func coarse_height(x: float, z: float) -> float:
	return _bilinear(wheights, wnx, wnz, wcell, worigin, x, z)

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
	if not has_world: return _sample(heights, x, z)
	var pi := patch_at(x, z)
	if pi == 0: return _sample(heights, x, z)
	if pi > 0:
		var p: Dictionary = patches[pi - 1]
		return _bilinear(p.heights, p.nx, p.nz, p.cell, p.origin, x, z)
	return coarse_height(x, z)

func on_track(x: float, z: float) -> float:
	if not has_world: return _sample(mask, x, z)
	var pi := patch_at(x, z)
	if pi == 0: return _sample(mask, x, z)
	if pi > 0:
		var p: Dictionary = patches[pi - 1]
		return _bilinear(p.mask, p.nx, p.nz, p.cell, p.origin, x, z)
	return 0.0

func normal(x: float, z: float) -> Vector3:
	const E := 0.35
	return Vector3(height(x - E, z) - height(x + E, z), 2.0 * E, height(x, z - E) - height(x, z + E)).normalized()

func inside(p: Vector3, margin := 6.0) -> bool:
	if has_world:
		var m := margin + 40.0   # the outer 40 m is the wall
		return p.x > worigin.x + m and p.z > worigin.y + m \
			and p.x < worigin.x + (wnx - 1) * wcell - m and p.z < worigin.y + (wnz - 1) * wcell - m
	return p.x > origin.x + margin and p.z > origin.y + margin \
		and p.x < origin.x + (nx - 1) * cell - margin and p.z < origin.y + (nz - 1) * cell - margin

## Ground type at (x, z): [grip factor, rolling drag]. Dirt is the prepared track, grass the
## soft infield around it, sand the desert, soil the mountain sides, rock the steep faces.
func surface(x: float, z: float) -> Vector2:
	var m := on_track(x, z)
	if m > 0.99: return Vector2(1.0, 0.03)
	var soft := Vector2(0.72, 0.42)
	if has_world:
		var y := height(x, z)
		var sl := slope(x, z)
		if sl > 0.55: soft = Vector2(1.0, 0.05)
		elif y > 60.0: soft = Vector2(0.95, 0.06)
		elif Vector2(x, z).length() > 200.0: soft = Vector2(0.85, 0.09)
	# loose ground: nothing to push against past 35 degrees, on the track too
	soft.x *= 1.0 - smoothstep(0.55, 0.78, slope(x, z))
	return soft.lerp(Vector2(1.0, 0.03), m)

## Slope angle in radians at (x, z).
func slope(x: float, z: float) -> float:
	return acos(clampf(normal(x, z).y, -1.0, 1.0))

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
var rocks := []     # [Transform3D, variant]
var cacti := []
var bushes := []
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
	if has_world: _place_world_scenery()

## Rocks on slopes and in the mountains, scrub on the flats, cacti on the low desert,
## pines on the mountain sides. All of it can be hit.
func _place_world_scenery() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 17
	var half := world_size() / 2.0
	var tries := 0
	while rocks.size() < 2600 and tries < 40000:
		tries += 1
		var x := rng.randf_range(-half + 50, half - 50)
		var z := rng.randf_range(-half + 50, half - 50)
		if near_patch(x, z, 110.0) or near_road(x, z, 24.0) or in_dunes(x, z) or in_wash(x, z, 28.0): continue
		var sl := slope(x, z)
		var y := coarse_height(x, z)
		var want := (sl > 0.42 and (y > 20.0 or z < -300.0)) or (z < -350.0 and rng.randf() < 0.25) or (y > 60.0 and rng.randf() < 0.2)
		if not want or sl > 1.1: continue
		var s := rng.randf_range(0.35, 1.0)
		if rng.randf() < 0.12: s = rng.randf_range(1.2, 2.6)
		var xf := Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(s, s * rng.randf_range(0.7, 1.1), s)), Vector3(x, y - s * 0.2, z))
		rocks.append([xf, rng.randi() % 3])
		_add_obstacle(x, z, s * 0.8)
	tries = 0
	while cacti.size() < 340 and tries < 20000:
		tries += 1
		var x := rng.randf_range(-half + 60, half - 60)
		var z := rng.randf_range(-260, half - 60)
		if near_patch(x, z, 110.0) or near_road(x, z, 24.0) or in_wash(x, z, 34.0) or coarse_height(x, z) > 50.0 or slope(x, z) > 0.3: continue
		var s := rng.randf_range(0.7, 1.3)
		cacti.append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(s, s, s)), Vector3(x, coarse_height(x, z) - 0.1, z)))
		_add_obstacle(x, z, 0.35 * s)
	tries = 0
	while bushes.size() < 7000 and tries < 40000:
		tries += 1
		var x := rng.randf_range(-half + 50, half - 50)
		var z := rng.randf_range(-half + 50, half - 50)
		if near_patch(x, z, 110.0) or near_road(x, z, 18.0) or in_wash(x, z, 30.0) or coarse_height(x, z) > 120.0 or slope(x, z) > 0.4: continue
		var s := rng.randf_range(0.6, 1.4)
		bushes.append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(s, s * rng.randf_range(0.7, 1.1), s)), Vector3(x, coarse_height(x, z) - 0.05, z)))
		_add_obstacle(x, z, -0.5 * s)
	tries = 0
	var n0 := trees.size()
	while trees.size() < n0 + 1400 and tries < 40000:
		tries += 1
		var x := rng.randf_range(-half + 60, half - 60)
		var z := rng.randf_range(-half + 60, -380)
		var y := coarse_height(x, z)
		if y < 25.0 or y > 290.0 or slope(x, z) > 0.6 or patch_at(x, z) >= 0 or near_road(x, z, 26.0): continue
		var s := rng.randf_range(0.9, 1.8)
		trees.append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(s, s * rng.randf_range(0.9, 1.25), s)), Vector3(x, y - 0.1, z)))
		_add_obstacle(x, z, 0.45 + 0.22 * s)

func _block(i: int, side: float, c: Color) -> void:
	var d := dir_at(i)
	var p := center[i] + Vector3(-d.z, 0, d.x) * side
	p.y = height(p.x, p.z) + 0.22
	blocks.append([Transform3D(Basis(Vector3.UP, atan2(-d.x, -d.z)), p), c])
	_add_obstacle(p.x, p.z, -0.75)
