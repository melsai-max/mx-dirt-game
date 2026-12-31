class_name World
extends Node3D
## Builds everything you see around the bike from TrackData: sky, light, terrain,
## trees, grass, blocks. set_quality() scales it for the phone.

const CHUNK := 40
const GRASS_CELL := 32.0
const TREE_CELL := 48.0
const LOD_DIST := 70.0   # beyond this a track chunk swaps to its quarter-resolution twin
var track: TrackData
var sun: DirectionalLight3D
var env: Environment
var ground_mat: ShaderMaterial
var grass_chunks: Array[MultiMeshInstance3D] = []
var quality := "normaal"

func build(t: TrackData) -> void:
	track = t
	_light()
	_terrain()
	_far_hills()
	_scenery()
	_grass()

static func tex(name: String) -> Texture2D:
	return load("res://textures/%s.png" % name)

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
	env.fog_light_color = Color(0.72, 0.78, 0.86)
	env.fog_light_energy = 1.0
	env.fog_density = 0.0016
	env.fog_aerial_perspective = 0.75
	env.fog_sun_scatter = 0.25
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
	for k in ["dirt_a", "dirt_n", "grass_a", "grass_n", "noise"]:
		m.set_shader_parameter(k, tex(k))
	return m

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

func _terrain() -> void:
	ground_mat = _ground_material()
	var t := track
	var cache := {}
	var dirs := {}
	for cj in range(0, t.nz - 1, CHUNK):
		for ci in range(0, t.nx - 1, CHUNK):
			var w := mini(CHUNK, t.nx - 1 - ci)
			var h := mini(CHUNK, t.nz - 1 - cj)
			# plain grass gets a quarter of the detail; edges stay on the grid
			var step := 1
			if w % 4 == 0 and h % 4 == 0:
				step = 4
				for j in range(maxi(cj - 2, 0), mini(cj + h + 3, t.nz)):
					var row := t.mask.slice(j * t.nx + maxi(ci - 2, 0), j * t.nx + mini(ci + w + 3, t.nx))
					if row.count(0.0) != row.size():
						step = 1
						break
			for lod in ([1, 4] if step == 1 and w % 4 == 0 and h % 4 == 0 else [step]):
				var mi := _chunk(ci, cj, w, h, lod, cache, dirs)
				if lod == 1 and step == 1 and w % 4 == 0 and h % 4 == 0:
					mi.visibility_range_end = LOD_DIST
				elif lod == 4 and step == 1:
					mi.visibility_range_begin = LOD_DIST

func _chunk(ci: int, cj: int, w: int, h: int, step: int, cache: Dictionary, dirs: Dictionary) -> MeshInstance3D:
	var t := track
	if true:
		if true:
			var verts := PackedVector3Array()
			var norms := PackedVector3Array()
			var cols := PackedColorArray()
			var uv2 := PackedVector2Array()
			for j in range(cj, cj + h + 1, step):
				for i in range(ci, ci + w + 1, step):
					var k := j * t.nx + i
					var y := t.heights[k]
					var l := t.heights[k - 1] if i > 0 else y
					var r := t.heights[k + 1] if i < t.nx - 1 else y
					var u := t.heights[k - t.nx] if j > 0 else y
					var d := t.heights[k + t.nx] if j < t.nz - 1 else y
					verts.append(Vector3(t.origin.x + i * t.cell, y, t.origin.y + j * t.cell))
					norms.append(Vector3(l - r, 2.0 * t.cell, u - d).normalized())
					var n := t.near[k]
					var dir := Vector3(0, 0, 1)
					if n >= 0:
						if not dirs.has(n): dirs[n] = t.dir_at(n)
						dir = dirs[n]
					# curvature: lips catch light, hollows go dark
					cols.append(Color(t.mask[k], clampf(0.4 + (4.0 * y - l - r - u - d) * 2.2, 0.0, 1.0), dir.x * 0.5 + 0.5, dir.z * 0.5 + 0.5))
					uv2.append(Vector2(t.across[k], (n if n >= 0 else 0) * t.spacing))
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
	return null

func _far_hills() -> void:
	# rings that start on the terrain edge and roll out to the horizon
	var t := track
	var x0 := t.origin.x
	var z0 := t.origin.y
	var x1 := x0 + (t.nx - 1) * t.cell
	var z1 := z0 + (t.nz - 1) * t.cell
	var edge := PackedVector2Array()
	for i in 60: edge.append(Vector2(lerpf(x0, x1, i / 60.0), z0))
	for i in 42: edge.append(Vector2(x1, lerpf(z0, z1, i / 42.0)))
	for i in 60: edge.append(Vector2(lerpf(x1, x0, i / 60.0), z1))
	for i in 42: edge.append(Vector2(x0, lerpf(z1, z0, i / 42.0)))
	var n := edge.size()
	var outs := [0.0, 12.0, 30.0, 60.0, 110.0, 180.0, 280.0, 420.0]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var mid := Vector2((x0 + x1) / 2, (z0 + z1) / 2)
	for r in outs.size():
		for i in n:
			var p := edge[i]
			var q := p + (p - mid).normalized() * float(outs[r])
			var y := t.height(p.x, p.y)
			var a := float(i) / n * TAU
			y += outs[r] * 0.22 + (sin(a * 5.0) + sin(a * 11.0 + r) + 0.5 * sin(a * 23.0 + 2.0 * r)) * outs[r] * 0.05
			if r == outs.size() - 1: y -= 30.0
			st.set_color(Color(0, 0.4, 0.5, 1.0))
			st.set_uv2(Vector2.ZERO)
			st.add_vertex(Vector3(q.x, y, q.y))
	for r in outs.size() - 1:
		for i in n:
			var a := r * n + i
			var b := r * n + (i + 1) % n
			for k in [a, a + n, b, b, a + n, b + n]: st.add_index(k)
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = ground_mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)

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

func _multi(mesh: Mesh, xf: Array, cols := [], far := 0.0) -> MultiMeshInstance3D:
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
		mi.visibility_range_end_margin = far * 0.25
		mi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	add_child(mi)
	return mi

static func _quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
	# a,b = bottom (v=1) left/right, c,d = top (v=0) left/right
	var n := (b - a).cross(c - a).normalized()
	for q in [[a, Vector2(0, 1)], [b, Vector2(1, 1)], [d, Vector2(1, 0)], [a, Vector2(0, 1)], [d, Vector2(1, 0)], [c, Vector2(0, 0)]]:
		st.set_normal(n)
		st.set_uv(q[1])
		st.add_vertex(q[0])

func _tree_mesh() -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var mesh := ArrayMesh.new()
	# trunk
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
	bark.normal_scale = 1.0
	bark.roughness = 0.95
	bark.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	st.set_material(bark)
	st.commit(mesh)
	# branch tiers of drooping cards, lower tiers longer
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
			# two segments so the card bends down; a little tilt so it is not seen edge-on
			var lift := Vector3(0, 0.18 * L, 0)
			_quad(st, root - side, root + side, midp - side + lift * 0.3, midp + side + lift * 0.3)
			_quad(st, midp - side + lift * 0.3, midp + side + lift * 0.3, tip - side, tip + side)
	# vertical cards through the core give the silhouette its mass
	for c in 3:
		var a := TAU * c / 3 + 0.4
		var side := Vector3(-sin(a), 0, cos(a))
		_quad(st, Vector3(0, 1.0, 0) - side * 1.5, Vector3(0, 1.0, 0) + side * 1.5, Vector3(0, 8.1, 0) - side * 0.15, Vector3(0, 8.1, 0) + side * 0.15)
	st.set_material(foliage_mat("pine_branch", 0.03, 0.55))
	st.commit(mesh)
	return mesh

func _scenery() -> void:
	var t := track
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var tree_mesh := _tree_mesh()
	var cells := {}
	for xf in t.trees:
		var ck := Vector2i(floori(xf.origin.x / TREE_CELL), floori(xf.origin.z / TREE_CELL))
		cells.get_or_add(ck, []).append(xf)
	for ck in cells:
		var cols := []
		for i in cells[ck].size():
			cols.append(Color(1, 1, 1).lerp(Color(0.8, 0.95, 0.6), rng.randf()) * rng.randf_range(0.8, 1.05))
		_multi(tree_mesh, cells[ck], cols)
	var bm := BoxMesh.new()
	bm.size = Vector3(0.4, 0.5, 1.5)
	var m := flat_mat(Color.WHITE, 0.7)
	m.vertex_color_use_as_albedo = true
	bm.material = m
	_multi(bm, t.blocks.map(func(q): return q[0]), t.blocks.map(func(q): return q[1]))
	_start_arch()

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
	# clumps in a band either side of the track, thinning out, never on dirt or in a tree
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
			if not t.inside(p, 8.0) or t.on_track(p.x, p.z) > 0.2: continue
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
			vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
			vp.scaling_3d_scale = 0.62
			vp.msaa_3d = Viewport.MSAA_DISABLED
			sun.directional_shadow_max_distance = 40.0
			sun.light_angular_distance = 0.0
			env.glow_enabled = false
			ground_mat.set_shader_parameter("detail", 0.0)
			_grass_density(0.0)
		"hoog":
			vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
			vp.scaling_3d_scale = 1.0
			vp.msaa_3d = Viewport.MSAA_2X
			sun.directional_shadow_max_distance = 90.0
			sun.light_angular_distance = 0.6
			env.glow_enabled = true
			ground_mat.set_shader_parameter("detail", 1.0)
			_grass_density(1.0)
		_:
			vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
			vp.scaling_3d_scale = 0.8
			vp.msaa_3d = Viewport.MSAA_2X
			sun.directional_shadow_max_distance = 70.0
			sun.light_angular_distance = 0.4
			env.glow_enabled = true
			ground_mat.set_shader_parameter("detail", 1.0)
			_grass_density(0.55)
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
