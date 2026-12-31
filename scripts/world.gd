class_name World
extends Node3D
## Everything you see, built from TrackData. The open world is drawn as 128 m tiles in three
## levels of detail that share one footprint, so a tile switches cleanly between them:
## near (2 m cells, built around the rider within a per-frame time budget), mid (8 m, built
## at load) and far (16 m, at load). Fine patches (the track, the FMX park) are cut out of
## the tiles and drawn from their own grids. set_quality() scales it for the phone.

const TILE := 128.0
const NEAR_DIST := 190.0
const MID_DIST := 720.0
const NEAR_KEEP := 330.0
const BUILD_BUDGET_USEC := 2500
const CHUNK := 80            # fine-patch chunk, in cells (40 m at 0.5 m)
const LOD_DIST := 45.0       # fine-patch chunk swaps to its 2 m twin beyond this
const FAR_TILE := 256.0      # far tiles are 2 x 2 mid tiles; they overlap the mid ones between FAR_FROM and MID_DIST
const FAR_FROM := 560.0      # far tiles come in well before the mid ones go: their centres differ
const GRASS_CELL := 32.0

var track: TrackData
var sun: DirectionalLight3D
var env: Environment
var ground_mat: ShaderMaterial
var grass_chunks: Array[MultiMeshInstance3D] = []
var quality := "normaal"
var near_tiles := {}         # Vector2i -> MeshInstance3D
var mid_tiles := {}
var queue: Array[Vector2i] = []
var job: Dictionary = {}     # the near tile under construction
var max_build_usec := 0
var tiles_built := 0
var tile_lo: int
var tile_hi: int
var _cut_idx := {}           # near-tile key -> index buffer with the patch cut out, built at load
var focus := Vector3.ZERO

func build(t: TrackData) -> void:
	track = t
	_light()
	ground_mat = _ground_material()
	_patch(t.heights, t.mask, t.near, t.across, t.nx, t.nz, t.cell, t.origin)
	for p in t.patches:
		_patch(p.heights, p.mask, PackedInt32Array(), PackedFloat32Array(), p.nx, p.nz, p.cell, p.origin)
	if t.has_world:
		tile_lo = 0
		tile_hi = int(ceil(t.world_size() / TILE)) - 1
		_precompute_cuts()
		for iz in range(tile_lo, tile_hi + 1):
			for ix in range(tile_lo, tile_hi + 1):
				var k := Vector2i(ix, iz)
				var mid := _tile_sync(k, 4)
				mid.visibility_range_end = MID_DIST
				mid_tiles[k] = mid
				if ix % 2 == 0 and iz % 2 == 0:
					var far := _tile_sync(k, 8, 2)
					far.visibility_range_begin = FAR_FROM
	else:
		_far_hills()
	_scenery()
	_grass()

static func tex(name: String) -> Texture2D:
	return load("res://textures/%s.png" % name)

# ------------------------------------------------------------------ light and sky
func _light() -> void:
	env = Environment.new()
	var sky := Sky.new()
	var sm := ShaderMaterial.new()
	sm.shader = load("res://data/sky.gdshader")
	sm.set_shader_parameter("noise", tex("noise"))
	sky.sky_material = sm
	sky.radiance_size = Sky.RADIANCE_SIZE_128
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_sky_contribution = 1.0
	env.ambient_light_energy = 1.3
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 1.15
	env.tonemap_white = 6.0
	env.glow_enabled = true
	env.glow_intensity = 0.45
	env.glow_bloom = 0.04
	env.glow_hdr_threshold = 1.1
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SOFTLIGHT
	env.fog_enabled = true
	env.fog_light_color = Color(0.74, 0.76, 0.80)
	env.fog_light_energy = 1.0
	env.fog_density = 0.00032
	env.fog_aerial_perspective = 0.85
	env.fog_sun_scatter = 0.2
	env.fog_sky_affect = 0.0
	env.adjustment_enabled = true
	env.adjustment_contrast = 1.06
	env.adjustment_saturation = 1.08
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	sun = DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-38, 52, 0)
	sun.light_color = Color(1.0, 0.94, 0.84)
	sun.light_energy = 1.85
	sun.light_angular_distance = 0.6
	sun.shadow_enabled = true
	sun.shadow_bias = 0.04
	sun.shadow_normal_bias = 2.5
	sun.shadow_blur = 1.2
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun.directional_shadow_max_distance = 70.0
	sun.directional_shadow_split_1 = 0.2
	sun.directional_shadow_fade_start = 0.85
	add_child(sun)

func _ground_material() -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load("res://data/terrain.gdshader")
	for k in ["dirt_a", "dirt_n", "grass_a", "grass_n", "sand_a", "sand_n", "rock_a", "rock_n", "noise"]:
		m.set_shader_parameter(k, tex(k))
	return m

# ------------------------------------------------------------------ meshes
func _mesh_node(arr: Array, mat: Material) -> MeshInstance3D:
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	var mi := MeshInstance3D.new()
	mi.mesh = am
	mi.material_override = mat
	add_child(mi)
	return mi

static func _grid_indices(w: int, h: int) -> PackedInt32Array:
	var idx := PackedInt32Array()
	for j in h - 1:
		for i in w - 1:
			var a := j * w + i
			idx.append_array([a, a + 1, a + w, a + 1, a + w + 1, a + w])
	return idx

## One fine patch: 20 m chunks at full resolution near, a 2 m twin beyond LOD_DIST.
func _patch(hs: PackedFloat32Array, ms: PackedFloat32Array, nr: PackedInt32Array, ac: PackedFloat32Array, pnx: int, pnz: int, pcell: float, porigin: Vector2) -> void:
	var cache := {}
	var dirs := {}
	# which chunks hold track or ramp (mask) and need the full resolution nearby
	var det := {}
	for cj in range(0, pnz - 1, CHUNK):
		for ci in range(0, pnx - 1, CHUNK):
			var w := mini(CHUNK, pnx - 1 - ci)
			var h := mini(CHUNK, pnz - 1 - cj)
			var d := false
			for j in range(maxi(cj - 2, 0), mini(cj + h + 3, pnz)):
				var row := ms.slice(j * pnx + maxi(ci - 2, 0), j * pnx + mini(ci + w + 3, pnx))
				if row.count(0.0) != row.size():
					d = true
					break
			det[Vector2i(ci, cj)] = d
	# plain chunks merge 2 x 2 into one coarse mesh; detailed ones get a near and a far twin
	var done := {}
	for cj in range(0, pnz - 1, CHUNK):
		for ci in range(0, pnx - 1, CHUNK):
			var k := Vector2i(ci, cj)
			if done.has(k): continue
			var block := [k, k + Vector2i(CHUNK, 0), k + Vector2i(0, CHUNK), k + Vector2i(CHUNK, CHUNK)]
			var plain := ci % (2 * CHUNK) == 0 and cj % (2 * CHUNK) == 0
			for b in block:
				if not det.has(b) or det[b]: plain = false
			if plain:
				var w := mini(2 * CHUNK, pnx - 1 - ci)
				var h := mini(2 * CHUNK, pnz - 1 - cj)
				if w % 4 == 0 and h % 4 == 0:
					_patch_chunk(hs, ms, nr, ac, pnx, pnz, pcell, porigin, ci, cj, w, h, 4, cache, dirs)
					for b in block: done[b] = true
					continue
			var w := mini(CHUNK, pnx - 1 - ci)
			var h := mini(CHUNK, pnz - 1 - cj)
			var fine := w % 4 == 0 and h % 4 == 0
			done[k] = true
			if fine and det[k]:
				var near := _patch_chunk(hs, ms, nr, ac, pnx, pnz, pcell, porigin, ci, cj, w, h, 1, cache, dirs)
				near.visibility_range_end = LOD_DIST
				var far := _patch_chunk(hs, ms, nr, ac, pnx, pnz, pcell, porigin, ci, cj, w, h, 4, cache, dirs)
				far.visibility_range_begin = LOD_DIST
			else:
				_patch_chunk(hs, ms, nr, ac, pnx, pnz, pcell, porigin, ci, cj, w, h, 4 if fine else 1, cache, dirs)

func _patch_chunk(hs: PackedFloat32Array, ms: PackedFloat32Array, nr: PackedInt32Array, ac: PackedFloat32Array, pnx: int, pnz: int, pcell: float, porigin: Vector2, ci: int, cj: int, w: int, h: int, step: int, cache: Dictionary, dirs: Dictionary) -> MeshInstance3D:
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var cols := PackedColorArray()
	var uv2 := PackedVector2Array()
	var has_dir := nr.size() > 0
	for j in range(cj, cj + h + 1, step):
		for i in range(ci, ci + w + 1, step):
			var k := j * pnx + i
			var y := hs[k]
			var l := hs[k - 1] if i > 0 else y
			var r := hs[k + 1] if i < pnx - 1 else y
			var u := hs[k - pnx] if j > 0 else y
			var d := hs[k + pnx] if j < pnz - 1 else y
			verts.append(Vector3(porigin.x + i * pcell, y, porigin.y + j * pcell))
			norms.append(Vector3(l - r, 2.0 * pcell, u - d).normalized())
			var dir := Vector3.ZERO
			var n := -1
			if has_dir:
				n = nr[k]
				if n >= 0:
					if not dirs.has(n): dirs[n] = track.dir_at(n)
					dir = dirs[n]
			cols.append(Color(ms[k], clampf(0.45 + (4.0 * y - l - r - u - d) * 2.2, 0.0, 1.0), dir.x * 0.5 + 0.5, dir.z * 0.5 + 0.5))
			uv2.append(Vector2(ac[k], n * track.spacing) if n >= 0 else Vector2.ZERO)
	var key := Vector2i(w / step + 1, h / step + 1)
	if not cache.has(key): cache[key] = _grid_indices(key.x, key.y)
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_NORMAL] = norms
	arr[Mesh.ARRAY_COLOR] = cols
	arr[Mesh.ARRAY_TEX_UV2] = uv2
	arr[Mesh.ARRAY_INDEX] = cache[key]
	return _mesh_node(arr, ground_mat)

func _touches_patch(x0: float, z0: float, x1: float, z1: float) -> bool:
	var t := track
	var rects := [[t.origin, t.nx, t.nz, t.cell]]
	for p in t.patches: rects.append([p.origin, p.nx, p.nz, p.cell])
	for r in rects:
		var o: Vector2 = r[0]
		if x1 > o.x and z1 > o.y and x0 < o.x + (r[1] - 1) * r[3] and z0 < o.y + (r[2] - 1) * r[3]: return true
	return false

## Is this coarse quad fully under a fine patch? Then the patch draws it.
func _cut(x0: float, z0: float, x1: float, z1: float) -> bool:
	var t := track
	if t.nx > 0 and x0 >= t.origin.x and z0 >= t.origin.y and x1 <= t.origin.x + (t.nx - 1) * t.cell and z1 <= t.origin.y + (t.nz - 1) * t.cell:
		return true
	for p in t.patches:
		if x0 >= p.origin.x and z0 >= p.origin.y and x1 <= p.origin.x + (p.nx - 1) * p.cell and z1 <= p.origin.y + (p.nz - 1) * p.cell:
			return true
	return false

func _job_start(k: Vector2i, step: int, span := 1) -> Dictionary:
	var t := track
	var cells := int(TILE / t.wcell)
	var i0 := k.x * cells
	var j0 := k.y * cells
	var i1 := mini(i0 + cells * span, t.wnx - 1)
	var j1 := mini(j0 + cells * span, t.wnz - 1)
	return {"key": k, "step": step, "i0": i0, "j0": j0, "i1": i1, "j1": j1, "j": j0, "ymin": INF, "ymax": -INF, "rows_done": false,
		"verts": PackedVector3Array(), "norms": PackedVector3Array(), "cols": PackedColorArray(), "uv2": PackedVector2Array()}

## The footprint box of a tile, the same for every level of detail of that tile, so Godot's
## range test (distance to the box centre) switches them at one and the same moment.
func _footprint(jb: Dictionary) -> AABB:
	var t := track
	var x0: float = t.worigin.x + jb.i0 * t.wcell
	var z0: float = t.worigin.y + jb.j0 * t.wcell
	var x1: float = t.worigin.x + jb.i1 * t.wcell
	var z1: float = t.worigin.y + jb.j1 * t.wcell
	return AABB(Vector3(x0, jb.ymin, z0), Vector3(x1 - x0, maxf(jb.ymax - jb.ymin, 1.0), z1 - z0))

## Index buffers for the near tiles that touch a patch, so a tile never pays for that mid-ride.
func _precompute_cuts() -> void:
	var t := track
	var cells := int(TILE / t.wcell)
	for iz in range(tile_lo, tile_hi + 1):
		for ix in range(tile_lo, tile_hi + 1):
			var jb := _job_start(Vector2i(ix, iz), 1)
			var x0: float = t.worigin.x + jb.i0 * t.wcell
			var z0: float = t.worigin.y + jb.j0 * t.wcell
			if not _touches_patch(x0, z0, t.worigin.x + jb.i1 * t.wcell, t.worigin.y + jb.j1 * t.wcell): continue
			_cut_idx[Vector2i(ix, iz)] = _cut_indices(jb)

func _cut_indices(jb: Dictionary) -> PackedInt32Array:
	var t := track
	var s: int = jb.step
	var cw: int = (jb.i1 - jb.i0) / s + 1
	var ch: int = (jb.j1 - jb.j0) / s + 1
	var x0: float = t.worigin.x + jb.i0 * t.wcell
	var z0: float = t.worigin.y + jb.j0 * t.wcell
	var idx := PackedInt32Array()
	for j in ch - 1:
		for i in cw - 1:
			var qx: float = x0 + i * s * t.wcell
			var qz: float = z0 + j * s * t.wcell
			if _cut(qx, qz, qx + s * t.wcell, qz + s * t.wcell): continue
			var a := j * cw + i
			idx.append_array([a, a + 1, a + cw, a + 1, a + cw + 1, a + cw])
	return idx + _shape(cw, ch).skirt

## Append rows of vertices until the budget is spent. Returns true when the grid is complete.
func _job_rows(jb: Dictionary, budget_usec: int) -> bool:
	var t := track
	var t0 := Time.get_ticks_usec()
	var s: int = jb.step
	var w := t.wnx
	var hs := t.wheights
	while jb.j <= jb.j1:
		var j: int = jb.j
		var jm := maxi(j - s, 0) * w
		var jp := mini(j + s, t.wnz - 1) * w
		for i in range(jb.i0, jb.i1 + 1, s):
			var k := j * w + i
			var y := hs[k]
			var l := hs[j * w + maxi(i - s, 0)]
			var r := hs[j * w + mini(i + s, w - 1)]
			var u := hs[jm + i]
			var d := hs[jp + i]
			jb.verts.append(Vector3(t.worigin.x + i * t.wcell, y, t.worigin.y + j * t.wcell))
			if y < jb.ymin: jb.ymin = y
			if y > jb.ymax: jb.ymax = y
			jb.norms.append(Vector3(l - r, 2.0 * t.wcell * s, u - d).normalized())
			jb.cols.append(Color(0.0, clampf(0.45 + (4.0 * y - l - r - u - d) * 0.4 / s, 0.0, 1.0), 0.5, 0.5))
		jb.j += s
		if Time.get_ticks_usec() - t0 > budget_usec and jb.j <= jb.j1:
			return false
	return true

var _shape_cache := {}

## Index buffer with skirt for a tile of cw x ch vertices; the same for every tile of that shape.
func _shape(cw: int, ch: int) -> Dictionary:
	var key := Vector2i(cw, ch)
	if _shape_cache.has(key): return _shape_cache[key]
	var idx := _grid_indices(cw, ch)
	var ring := PackedInt32Array()
	for i in cw: ring.append(i)
	for j in range(1, ch): ring.append(j * cw + cw - 1)
	for i in range(cw - 2, -1, -1): ring.append((ch - 1) * cw + i)
	for j in range(ch - 2, 0, -1): ring.append(j * cw)
	var base := cw * ch
	var skirt := PackedInt32Array()
	for q in ring.size():
		var a := ring[q]
		var b := ring[(q + 1) % ring.size()]
		skirt.append_array([a, base + q, b, b, base + q, base + (q + 1) % ring.size()])
	var d := {"idx": idx, "ring": ring, "skirt": skirt, "full": idx + skirt}
	_shape_cache[key] = d
	return d

func _job_finish(jb: Dictionary) -> MeshInstance3D:
	var t := track
	var s: int = jb.step
	var cw: int = (jb.i1 - jb.i0) / s + 1
	var ch: int = (jb.j1 - jb.j0) / s + 1
	var shape := _shape(cw, ch)
	var x0: float = t.worigin.x + jb.i0 * t.wcell
	var z0: float = t.worigin.y + jb.j0 * t.wcell
	var x1: float = t.worigin.x + jb.i1 * t.wcell
	var z1: float = t.worigin.y + jb.j1 * t.wcell
	var idx: PackedInt32Array
	if s == 1 and _cut_idx.has(jb.key):
		idx = _cut_idx[jb.key]
	elif _touches_patch(x0, z0, x1, z1):
		idx = _cut_indices(jb)
	else:
		idx = shape.full
	# skirt: the border dropped by a few metres hides cracks against the neighbouring level of detail
	var verts: PackedVector3Array = jb.verts
	var norms: PackedVector3Array = jb.norms
	var cols: PackedColorArray = jb.cols
	var drop := 2.0 * s + 1.0
	var ring: PackedInt32Array = shape.ring
	for q in ring.size():
		var v: int = ring[q]
		verts.append(verts[v] - Vector3(0, drop, 0))
		norms.append(norms[v])
		cols.append(cols[v])
	var uv2 := PackedVector2Array()
	uv2.resize(verts.size())
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_NORMAL] = norms
	arr[Mesh.ARRAY_COLOR] = cols
	arr[Mesh.ARRAY_TEX_UV2] = uv2
	arr[Mesh.ARRAY_INDEX] = idx
	tiles_built += 1
	var mi := _mesh_node(arr, ground_mat)
	mi.custom_aabb = _footprint(jb)
	return mi

func _tile_sync(k: Vector2i, step: int, span := 1) -> MeshInstance3D:
	var jb := _job_start(k, step, span)
	_job_rows(jb, 1 << 30)
	return _job_finish(jb)

func tile_of(p: Vector3) -> Vector2i:
	return Vector2i(floori((p.x - track.worigin.x) / TILE), floori((p.z - track.worigin.y) / TILE))

func _tile_dist(k: Vector2i, p: Vector3) -> float:
	var x0 := track.worigin.x + k.x * TILE
	var z0 := track.worigin.y + k.y * TILE
	var dx := maxf(maxf(x0 - p.x, p.x - x0 - TILE), 0.0)
	var dz := maxf(maxf(z0 - p.z, p.z - z0 - TILE), 0.0)
	return sqrt(dx * dx + dz * dz)

## Call every frame with the rider's position: streams the near tiles in and out.
func update(p: Vector3) -> void:
	if not track.has_world: return
	focus = p
	var t0 := Time.get_ticks_usec()
	if job.is_empty():
		# drop tiles far behind, then find the nearest missing one
		for k in near_tiles.keys():
			if _tile_dist(k, p) > NEAR_KEEP:
				near_tiles[k].queue_free()
				near_tiles.erase(k)
				mid_tiles[k].visibility_range_begin = 0.0
		var c := tile_of(p)
		var best := Vector2i(-99, -99)
		var bd := INF
		for dz in range(-2, 3):
			for dx in range(-2, 3):
				var k := Vector2i(c.x + dx, c.y + dz)
				if k.x < tile_lo or k.y < tile_lo or k.x > tile_hi or k.y > tile_hi or near_tiles.has(k): continue
				var d := _tile_dist(k, p)
				if d < NEAR_DIST + 40.0 and d < bd:
					bd = d
					best = k
		if best.x == -99: return
		job = _job_start(best, 1)
	# the rows are built within the budget; the mesh itself goes in the frame after
	if job.rows_done:
		var mi := _job_finish(job)
		mi.visibility_range_end = NEAR_DIST
		near_tiles[job.key] = mi
		mid_tiles[job.key].visibility_range_begin = NEAR_DIST
		job = {}
	elif _job_rows(job, BUILD_BUDGET_USEC):
		job.rows_done = true
	max_build_usec = maxi(max_build_usec, Time.get_ticks_usec() - t0)

## For tests and the loading step: build every near tile around p now.
func stream_now(p: Vector3) -> void:
	for i in 80:
		update(p)
		if job.is_empty() and near_tiles.has(tile_of(p)):
			var missing := false
			for dz in range(-1, 2):
				for dx in range(-1, 2):
					var k := tile_of(p) + Vector2i(dx, dz)
					if k.x >= tile_lo and k.y >= tile_lo and k.x <= tile_hi and k.y <= tile_hi and _tile_dist(k, p) < NEAR_DIST and not near_tiles.has(k): missing = true
			if not missing: return

func _far_hills() -> void:
	pass

# ------------------------------------------------------------------ scenery
static func flat_mat(c: Color, rough := 0.9) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	return m

static func foliage_mat(t: String, sway: float, up: float) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load("res://data/foliage.gdshader")
	m.set_shader_parameter("tex", tex(t))
	m.set_shader_parameter("sway", sway)
	m.set_shader_parameter("up_normal", up)
	return m

func _multi(mesh: Mesh, xf: Array, cols := [], far := 0.0, near := 0.0) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = not cols.is_empty()
	mm.mesh = mesh
	mm.instance_count = xf.size()
	for i in xf.size():
		mm.set_instance_transform(i, xf[i])
		if mm.use_colors: mm.set_instance_color(i, cols[i])
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	if far > 0.0:
		mi.visibility_range_end = far
		mi.visibility_range_end_margin = far * 0.2
		mi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	if near > 0.0: mi.visibility_range_begin = near
	add_child(mi)
	return mi

## Instances grouped per 128 m tile, so the frustum and the range can drop whole groups.
func _multi_tiled(mesh: Mesh, xf: Array, cols: Array, far: float, near := 0.0, shadows := true, group := TILE) -> void:
	var cells := {}
	for i in xf.size():
		var o: Vector3 = xf[i].origin
		var ck := Vector2i(floori(o.x / group), floori(o.z / group))
		cells.get_or_add(ck, [[], []])
		cells[ck][0].append(xf[i])
		if not cols.is_empty(): cells[ck][1].append(cols[i])
	for ck in cells:
		var mi := _multi(mesh, cells[ck][0], cells[ck][1], far, near)
		if not shadows: mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

static func _quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
	var n := (b - a).cross(c - a).normalized()
	for q in [[a, Vector2(0, 1)], [b, Vector2(1, 1)], [d, Vector2(1, 0)], [a, Vector2(0, 1)], [d, Vector2(1, 0)], [c, Vector2(0, 0)]]:
		st.set_normal(n)
		st.set_uv(q[1])
		st.add_vertex(q[0])

func _tree_mesh() -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var mesh := ArrayMesh.new()
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var segs := 8
	for i in segs + 1:
		var a := TAU * i / segs
		for lvl in [[0.0, 0.28], [2.5, 0.19], [5.5, 0.11], [7.8, 0.03]]:
			st.set_uv(Vector2(float(i) / segs * 2.0, lvl[0] * 0.45))
			st.set_normal(Vector3(cos(a), 0, sin(a)))
			st.add_vertex(Vector3(cos(a) * lvl[1], lvl[0], sin(a) * lvl[1]))
	for i in segs:
		for l in 3:
			var a := i * 4 + l
			var b := (i + 1) * 4 + l
			for k in [a, b, a + 1, b, b + 1, a + 1]: st.add_index(k)
	st.generate_tangents()
	var bark := StandardMaterial3D.new()
	bark.albedo_texture = tex("bark_a")
	bark.normal_enabled = true
	bark.normal_texture = tex("bark_n")
	bark.roughness = 0.95
	bark.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	st.set_material(bark)
	st.commit(mesh)
	st = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var tiers := 15
	for ti in tiers:
		var f := float(ti) / (tiers - 1)
		var y := 1.3 + f * 6.2
		var L := lerpf(2.7, 0.8, f) * rng.randf_range(0.9, 1.1)
		var W := L * 0.8
		var cards := 6 if f < 0.6 else 5
		for c in cards:
			var a := TAU * (c + rng.randf() * 0.5) / cards + ti * 0.7
			var out := Vector3(cos(a), 0, sin(a))
			var side := Vector3(-sin(a), 0, cos(a)) * W * 0.5
			var droop := lerpf(0.5, 0.2, f) * rng.randf_range(0.8, 1.2)
			var root := Vector3(0, y, 0) + out * 0.08
			var tip := root + out * L - Vector3(0, L * droop, 0)
			var midp := root + out * L * 0.55 - Vector3(0, L * droop * 0.35, 0)
			var lift := Vector3(0, 0.18 * L, 0)
			_quad(st, root - side, root + side, midp - side + lift * 0.3, midp + side + lift * 0.3)
			_quad(st, midp - side + lift * 0.3, midp + side + lift * 0.3, tip - side, tip + side)
	for c in 3:
		var a := TAU * c / 3 + 0.4
		var side := Vector3(-sin(a), 0, cos(a))
		_quad(st, Vector3(0, 1.0, 0) - side * 1.5, Vector3(0, 1.0, 0) + side * 1.5, Vector3(0, 8.1, 0) - side * 0.15, Vector3(0, 8.1, 0) + side * 0.15)
	st.set_material(foliage_mat("pine_branch", 0.03, 0.55))
	st.commit(mesh)
	return mesh

## Cheap stand-in for a pine beyond 250 m: two cones on a trunk.
func _tree_far_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var mesh := ArrayMesh.new()
	for part in [[0.25, 0.0, 2.0, Color(0.3, 0.22, 0.14)], [2.3, 1.2, 4.0, Color(0.10, 0.2, 0.07)], [1.6, 4.0, 4.2, Color(0.12, 0.23, 0.08)]]:
		var c := CylinderMesh.new()
		c.top_radius = 0.0 if part[1] > 0.5 else part[0]
		c.bottom_radius = part[0]
		c.height = part[2]
		c.radial_segments = 6
		c.rings = 0
		var a := c.get_mesh_arrays()
		for k in a[Mesh.ARRAY_INDEX]:
			st.set_color(part[3])
			st.set_normal(a[Mesh.ARRAY_NORMAL][k])
			st.add_vertex(a[Mesh.ARRAY_VERTEX][k] + Vector3(0, part[1] + part[2] / 2, 0))
	var m := flat_mat(Color.WHITE, 0.95)
	m.vertex_color_use_as_albedo = true
	st.set_material(m)
	st.commit(mesh)
	return mesh

func _rock_mesh(seed_: int) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_
	var sm := SphereMesh.new()
	sm.radius = 1.0
	sm.height = 2.0
	sm.radial_segments = 10
	sm.rings = 6
	var a := sm.get_mesh_arrays()
	var v: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
	var fn := FastNoiseLite.new()
	fn.seed = seed_
	fn.frequency = 0.9
	for i in v.size():
		var p := v[i]
		var n := 1.0 + 0.35 * fn.get_noise_3dv(p * 1.7) + 0.15 * fn.get_noise_3dv(p * 4.0)
		p *= n
		p.y = maxf(p.y, -0.35) * 0.75
		v[i] = p
	a[Mesh.ARRAY_VERTEX] = v
	var st := SurfaceTool.new()
	st.create_from_arrays(a)
	st.generate_normals()
	var m := StandardMaterial3D.new()
	m.albedo_texture = tex("rock_a")
	m.normal_enabled = true
	m.normal_texture = tex("rock_n")
	m.roughness = 0.9
	m.uv1_triplanar = true
	m.uv1_scale = Vector3(0.6, 0.6, 0.6)
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	st.set_material(m)
	return st.commit()

func _cactus_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var parts := []
	var trunk := CylinderMesh.new()
	trunk.top_radius = 0.22; trunk.bottom_radius = 0.3; trunk.height = 4.6; trunk.radial_segments = 10; trunk.rings = 0
	parts.append([trunk, Transform3D(Basis(), Vector3(0, 2.3, 0))])
	var cap := SphereMesh.new()
	cap.radius = 0.22; cap.height = 0.44; cap.radial_segments = 10; cap.rings = 4
	parts.append([cap, Transform3D(Basis(), Vector3(0, 4.6, 0))])
	for s in [-1.0, 1.0]:
		var arm := CylinderMesh.new()
		arm.top_radius = 0.17; arm.bottom_radius = 0.17; arm.height = 0.9; arm.radial_segments = 8; arm.rings = 0
		parts.append([arm, Transform3D(Basis(Vector3.BACK, PI / 2), Vector3(0.6 * s, 2.0 + 0.5 * s, 0))])
		var up := CylinderMesh.new()
		up.top_radius = 0.15; up.bottom_radius = 0.17; up.height = 1.8; up.radial_segments = 8; up.rings = 0
		parts.append([up, Transform3D(Basis(), Vector3(1.05 * s, 2.9 + 0.5 * s, 0))])
		var el := SphereMesh.new()
		el.radius = 0.17; el.height = 0.34; el.radial_segments = 8; el.rings = 4
		parts.append([el, Transform3D(Basis(), Vector3(1.05 * s, 2.0 + 0.5 * s, 0))])
		parts.append([el, Transform3D(Basis(), Vector3(1.05 * s, 3.8 + 0.5 * s, 0))])
	for p in parts:
		st.append_from(p[0], 0, p[1])
	var m := flat_mat(Color(0.30, 0.44, 0.22), 0.85)
	st.set_material(m)
	return st.commit()

func _scenery() -> void:
	var t := track
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var tree_mesh := _tree_mesh()
	var cols := []
	for i in t.trees.size():
		cols.append(Color(1, 1, 1).lerp(Color(0.8, 0.95, 0.6), rng.randf()) * rng.randf_range(0.8, 1.05))
	_multi_tiled(tree_mesh, t.trees, cols, 260.0)
	_multi_tiled(_tree_far_mesh(), t.trees, [], 1400.0, 260.0, false, 384.0)
	var bm := BoxMesh.new()
	bm.size = Vector3(0.4, 0.5, 1.5)
	var m := flat_mat(Color.WHITE, 0.7)
	m.vertex_color_use_as_albedo = true
	bm.material = m
	_multi(bm, t.blocks.map(func(q): return q[0]), t.blocks.map(func(q): return q[1]))
	_start_arch()
	if not t.has_world: return
	# small rocks vanish at 170 m, boulders carry to 450 m
	var rocks := [[], [], [], []]
	for r in t.rocks:
		if r[0].basis.get_scale().x > 1.1: rocks[3].append(r[0])
		else: rocks[int(r[1]) % 3].append(r[0])
	for i in 3:
		_multi_tiled(_rock_mesh(i + 1), rocks[i], [], 170.0, 0.0, true, 256.0)
	_multi_tiled(_rock_mesh(4), rocks[3], [], 450.0, 0.0, true, 384.0)
	_multi_tiled(_cactus_mesh(), t.cacti, [], 320.0, 0.0, true, 384.0)
	var bush := SurfaceTool.new()
	bush.begin(Mesh.PRIMITIVE_TRIANGLES)
	for k in 2:
		var a := PI * 0.5 * k + 0.3
		var s := Vector3(cos(a), 0, sin(a)) * 0.7
		_quad(bush, -s, s, -s + Vector3(0, 0.8, 0), s + Vector3(0, 0.8, 0))
	bush.set_material(foliage_mat("grass_card", 0.05, 0.8))
	var bcols := []
	for i in t.bushes.size(): bcols.append(Color(0.55, 0.5, 0.3).lerp(Color(0.45, 0.55, 0.32), rng.randf()))
	_multi_tiled(bush.commit(), t.bushes, bcols, 190.0, 0.0, false)

func _grass() -> void:
	var t := track
	var rng := RandomNumberGenerator.new()
	rng.seed = 21
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for k in 2:
		var a := PI * 0.5 * k + 0.3
		var s := Vector3(cos(a), 0, sin(a)) * 0.42
		_quad(st, -s, s, -s + Vector3(0, 0.55, 0), s + Vector3(0, 0.55, 0))
	st.set_material(foliage_mat("grass_card", 0.07, 0.9))
	var mesh := st.commit()
	var cells := {}
	var taken := {}
	var n := t.count()
	for i in range(0, n, 2):
		var c := t.center[i]
		var d := t.dir_at(i)
		var r := Vector3(-d.z, 0, d.x)
		for k in 26:
			var side := (6.0 + 34.0 * pow(rng.randf(), 1.7)) * (1.0 if k % 2 else -1.0)
			if absf(side) > 22.0 and rng.randf() < (absf(side) - 22.0) / 18.0: continue
			var p := c + r * side + d * rng.randf_range(-1.0, 1.0)
			if t.patch_at(p.x, p.z) != 0 or t.on_track(p.x, p.z) > 0.2: continue
			var key := Vector2i(floori(p.x / 0.9), floori(p.z / 0.9))
			if taken.has(key): continue
			var blocked := false
			for o in t.obstacles_near(p):
				if Vector2(p.x - o.x, p.z - o.y).length() < absf(o.z) + 0.4: blocked = true
			if blocked: continue
			taken[key] = true
			p.y = t.height(p.x, p.z) - 0.02
			var sc := rng.randf_range(0.55, 1.0)
			var xf := Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(sc, sc * rng.randf_range(0.8, 1.2), sc)), p)
			var ck := Vector2i(floori(p.x / GRASS_CELL), floori(p.z / GRASS_CELL))
			cells.get_or_add(ck, []).append(xf)
	var total := 0
	for ck in cells:
		var xf: Array = cells[ck]
		xf.shuffle()
		var cols := []
		for j in xf.size(): cols.append(Color(0.5, 0.62, 0.42).lerp(Color(0.66, 0.62, 0.38), rng.randf() * 0.5))
		var mi := _multi(mesh, xf, cols, 75.0)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		grass_chunks.append(mi)
		total += xf.size()
	set_meta("grass_count", total)

func set_quality(q: String) -> void:
	quality = q
	var vp := get_viewport()
	match q:
		"laag":
			vp.scaling_3d_scale = 0.62
			vp.msaa_3d = Viewport.MSAA_DISABLED
			sun.directional_shadow_max_distance = 40.0
			sun.light_angular_distance = 0.0
			env.glow_enabled = false
			ground_mat.set_shader_parameter("detail", 0.0)
			_grass_density(0.0)
		"hoog":
			vp.scaling_3d_scale = 1.0
			vp.msaa_3d = Viewport.MSAA_2X
			sun.directional_shadow_max_distance = 90.0
			sun.light_angular_distance = 0.6
			env.glow_enabled = true
			ground_mat.set_shader_parameter("detail", 1.0)
			_grass_density(1.0)
		_:
			vp.scaling_3d_scale = 0.8
			vp.msaa_3d = Viewport.MSAA_2X
			sun.directional_shadow_max_distance = 70.0
			sun.light_angular_distance = 0.4
			env.glow_enabled = true
			ground_mat.set_shader_parameter("detail", 1.0)
			_grass_density(0.55)
	vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
	RenderingServer.directional_shadow_atlas_set_size(1024 if q == "laag" else 2048, true)

func _grass_density(f: float) -> void:
	for mi in grass_chunks:
		mi.visible = f > 0.0
		mi.multimesh.visible_instance_count = int(mi.multimesh.instance_count * f)

func _start_arch() -> void:
	var c := track.center[0]
	var d := track.dir_at(0)
	var root := Node3D.new()
	root.transform = Transform3D(Basis(Vector3.UP, atan2(-d.x, -d.z)), c)
	add_child(root)
	var orange := flat_mat(Color(0.95, 0.32, 0.06), 0.5)
	var dark := flat_mat(Color(0.07, 0.07, 0.08), 0.6)
	var parts := [[Vector3(0.5, 6, 0.5), Vector3(-6.6, 2.6, 0), dark], [Vector3(0.5, 6, 0.5), Vector3(6.6, 2.6, 0), dark],
		[Vector3(13.7, 1.3, 0.4), Vector3(0, 5.3, 0), orange]]
	for p in parts:
		var b := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = p[0]
		bm.material = p[2]
		b.mesh = bm
		b.position = p[1]
		root.add_child(b)
	for s in [1.0, -1.0]:
		var l := Label3D.new()
		l.text = "MX DIRT"
		l.font_size = 150
		l.pixel_size = 0.0075
		l.outline_size = 0
		l.position = Vector3(0, 5.3, 0.22 * s)
		if s < 0: l.rotation.y = PI
		root.add_child(l)
	var q := MeshInstance3D.new()
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in 20:
		for j in 2:
			var a := Vector3(-5 + i * 0.5, 0, -0.5 + j * 0.5)
			st.set_color(Color.WHITE if (i + j) % 2 else Color(0.05, 0.05, 0.05))
			for v in [Vector3.ZERO, Vector3(0.5, 0, 0), Vector3(0, 0, 0.5), Vector3(0.5, 0, 0), Vector3(0.5, 0, 0.5), Vector3(0, 0, 0.5)]:
				var w: Vector3 = root.transform * (a + v)
				st.set_normal(Vector3.UP)
				st.add_vertex(Vector3(w.x, track.height(w.x, w.z) + 0.03, w.z))
	var m := flat_mat(Color.WHITE, 0.8)
	m.vertex_color_use_as_albedo = true
	q.mesh = st.commit()
	q.material_override = m
	add_child(q)
