class_name World
extends Node3D
## Builds everything you see around the bike from TrackData.

const CHUNK := 40
var track: TrackData

func build(t: TrackData) -> void:
	track = t
	_light()
	_terrain()
	_far_hills()
	_scenery()

func _light() -> void:
	var env := Environment.new()
	var sky := Sky.new()
	var sm := ProceduralSkyMaterial.new()
	sm.sky_top_color = Color(0.16, 0.38, 0.72)
	sm.sky_horizon_color = Color(0.80, 0.80, 0.74)
	sm.ground_horizon_color = Color(0.80, 0.80, 0.74)
	sm.ground_bottom_color = Color(0.35, 0.3, 0.22)
	sm.sun_angle_max = 12.0
	sky.sky_material = sm
	sky.radiance_size = Sky.RADIANCE_SIZE_64
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.66, 0.72, 0.85)
	env.ambient_light_energy = 0.62
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.fog_enabled = true
	env.fog_light_color = Color(0.80, 0.80, 0.74)
	env.fog_density = 0.0022
	env.fog_sky_affect = 0.0
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-38, 52, 0)
	sun.light_color = Color(1.0, 0.93, 0.80)
	sun.light_energy = 1.55
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun.directional_shadow_max_distance = 70.0
	sun.directional_shadow_split_1 = 0.22
	add_child(sun)

func _ground_material() -> ShaderMaterial:
	var fn := FastNoiseLite.new()
	fn.frequency = 0.02
	fn.fractal_octaves = 4
	var img := fn.get_seamless_image(256, 256)
	img.generate_mipmaps()
	var m := ShaderMaterial.new()
	m.shader = load("res://data/terrain.gdshader")
	m.set_shader_parameter("noise_tex", ImageTexture.create_from_image(img))
	return m

func _mesh_node(verts: PackedVector3Array, norms: PackedVector3Array, cols: PackedColorArray, idx: PackedInt32Array, mat: Material) -> MeshInstance3D:
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_NORMAL] = norms
	arr[Mesh.ARRAY_COLOR] = cols
	arr[Mesh.ARRAY_INDEX] = idx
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
	var mat := _ground_material()
	set_meta("ground", mat)
	var t := track
	var cache := {}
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
			var verts := PackedVector3Array()
			var norms := PackedVector3Array()
			var cols := PackedColorArray()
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
					# curvature: lips catch light, hollows go dark
					cols.append(Color(t.mask[k], clampf(0.4 + (4.0 * y - l - r - u - d) * 2.2, 0.0, 1.0), 0))
			var key := Vector2i(w / step + 1, h / step + 1)
			if not cache.has(key): cache[key] = _grid_indices(key.x, key.y)
			_mesh_node(verts, norms, cols, cache[key], mat)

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
	var outs := [0.0, 12.0, 30.0, 60.0, 110.0, 180.0, 280.0]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var mid := Vector2((x0 + x1) / 2, (z0 + z1) / 2)
	for r in outs.size():
		for i in n:
			var p := edge[i]
			var q := p + (p - mid).normalized() * float(outs[r])
			var y := t.height(p.x, p.y)
			var a := float(i) / n * TAU
			y += outs[r] * 0.20 + (sin(a * 5.0) + sin(a * 11.0 + r)) * outs[r] * 0.045
			if r == outs.size() - 1: y -= 20.0
			st.set_color(Color(0, 0.4, 0))
			st.add_vertex(Vector3(q.x, y, q.y))
	for r in outs.size() - 1:
		for i in n:
			var a := r * n + i
			var b := r * n + (i + 1) % n
			for k in [a, a + n, b, b, a + n, b + n]: st.add_index(k)
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = get_meta("ground")
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)

static func flat_mat(c: Color, rough := 0.9) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	return m

func _multi(mesh: Mesh, xf: Array, cols := [], far := 0.0) -> void:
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
	if far > 0.0: mi.visibility_range_end = far
	add_child(mi)

func _tree_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var parts := [[0.16, 0.22, 1.4, 0.7, Color(0.25, 0.16, 0.09)], [0.0, 1.7, 2.6, 2.3, Color(0.07, 0.16, 0.05)],
		[0.0, 1.35, 2.3, 3.7, Color(0.09, 0.20, 0.06)], [0.0, 0.9, 1.9, 5.0, Color(0.12, 0.25, 0.08)]]
	for p in parts:
		var c := CylinderMesh.new()
		c.top_radius = p[0]; c.bottom_radius = p[1]; c.height = p[2]
		c.radial_segments = 7; c.rings = 0; c.cap_top = false
		var a := c.get_mesh_arrays()
		for k in a[Mesh.ARRAY_INDEX]:
			st.set_color(p[4])
			st.set_normal(a[Mesh.ARRAY_NORMAL][k])
			st.add_vertex(a[Mesh.ARRAY_VERTEX][k] + Vector3(0, p[3], 0))
	var m := flat_mat(Color.WHITE)
	m.vertex_color_use_as_albedo = true
	st.set_material(m)
	return st.commit()

func _scenery() -> void:
	var t := track
	var n := t.count()
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var trees := []
	var tries := 0
	while trees.size() < 260 and tries < 3000:
		tries += 1
		var p := Vector3(rng.randf_range(-147, 147), 0, rng.randf_range(-97, 105))
		if sqrt(t.dist2_to(t.nearest(p), p)) < 14.0: continue
		if absf(p.x) < 118 and absf(p.z) < 70 and rng.randf() < 0.72: continue
		p.y = t.height(p.x, p.z) - 0.1
		var s := rng.randf_range(0.8, 1.7)
		trees.append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(s, s * rng.randf_range(0.9, 1.25), s)), p))
	_multi(_tree_mesh(), trees)
	# foam blocks: outside of every corner, and both sides of every obstacle
	var blocks := []
	var cols := []
	var put := func(i: int, side: float, c: Color):
		var d := t.dir_at(i)
		var r := Vector3(-d.z, 0, d.x)
		var p := t.center[i] + r * side
		p.y = t.height(p.x, p.z) + 0.22
		blocks.append(Transform3D(Basis(Vector3.UP, atan2(-d.x, -d.z)), p))
		cols.append(c)
	for i in range(0, n, 5):
		var c := t.curvature[i]
		if absf(c) > 0.02:
			put.call(i, 7.6 * signf(c), Color(0.95, 0.32, 0.06) if (i / 5) % 2 else Color(0.93, 0.93, 0.9))
	for f in t.features:
		for k in (4 if f.kind == "table" or f.kind == "double" else 2):
			for s in [-6.2, 6.2]:
				put.call((int(f.start) + k * 6) % n, s, Color(0.95, 0.75, 0.08))
	var bm := BoxMesh.new()
	bm.size = Vector3(0.4, 0.5, 1.5)
	var m := flat_mat(Color.WHITE)
	m.vertex_color_use_as_albedo = true
	bm.material = m
	_multi(bm, blocks, cols)
	_start_arch()

func _start_arch() -> void:
	var c := track.center[0]
	var d := track.dir_at(0)
	var root := Node3D.new()
	root.transform = Transform3D(Basis(Vector3.UP, atan2(-d.x, -d.z)), c)
	add_child(root)
	var orange := flat_mat(Color(0.95, 0.32, 0.06))
	var dark := flat_mat(Color(0.07, 0.07, 0.08))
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
	var m := flat_mat(Color.WHITE)
	m.vertex_color_use_as_albedo = true
	q.mesh = st.commit()
	q.material_override = m
	add_child(q)
