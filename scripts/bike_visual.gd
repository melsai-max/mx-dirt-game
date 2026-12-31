class_name BikeVisual
extends Node3D
## Bike and rider from simple shapes. Limbs are solved every frame (two-bone IK), so
## the rider really moves with the weight-shift input.

const ORANGE := Color(0.95, 0.30, 0.04)
const DARK := Color(0.03, 0.03, 0.035)
const RUBBER := Color(0.035, 0.034, 0.033)
const VISOR := Color(0.02, 0.02, 0.03)
const CLOTH_O := Color(0.95, 0.30, 0.04, 0.99)
const CLOTH_B := Color(0.05, 0.16, 0.42, 0.99)
const FRAME := Color(0.95, 0.34, 0.06, 0.98)
const MAG := Color(0.42, 0.43, 0.45)
const METAL := Color(0.55, 0.56, 0.58)
const WHITE := Color(0.92, 0.92, 0.9)
const BLUE := Color(0.05, 0.16, 0.42)

var body: Node3D
var front_wheel: Node3D
var rear_wheel: Node3D
var steer_node: Node3D
var torso: MeshInstance3D
var hips: MeshInstance3D
var head: Node3D
var chest_plate: MeshInstance3D
var neck: MeshInstance3D
var seg := {}
var swing: Array[MeshInstance3D] = []
var forks: Array[MeshInstance3D] = []
var chain: MeshInstance3D
var chain2: MeshInstance3D
var roost: CPUParticles3D
var dust: CPUParticles3D
var mats := {}

func _ready() -> void:
	body = Node3D.new()
	add_child(body)
	_bike()
	_rider()
	_dust()

func mat(c: Color, rough := 0.55, metal := 0.0, clear := 0.0) -> StandardMaterial3D:
	var k := [c, rough, metal, clear]
	if not mats.has(k):
		var m := World.flat_mat(c, rough)
		m.metallic = metal
		if clear > 0.0:
			m.clearcoat_enabled = true
			m.clearcoat = clear
			m.clearcoat_roughness = 0.15
		mats[k] = m
	return mats[k]

## Plastics are glossy with a clear coat, metal is metal, rubber and cloth are dull.
func surf(c: Color) -> StandardMaterial3D:
	if c == METAL: return mat(c, 0.32, 0.9)
	if c == RUBBER: return mat(c, 0.9)
	if c == CLOTH_O or c == CLOTH_B: return mat(c, 0.85)
	if c == FRAME: return mat(c, 0.3, 0.6, 0.6)
	if c == MAG: return mat(c, 0.55, 0.7)
	if c == DARK: return mat(c, 0.82)
	if c == ORANGE or c == WHITE or c == BLUE: return mat(c, 0.38, 0.0, 0.4)
	return mat(c)

func box(p: Node3D, size: Vector3, at: Vector3, c: Color, rx := 0.0) -> MeshInstance3D:
	var m := BoxMesh.new()
	m.size = size
	return _put(p, m, at, c, rx)

func _put(p: Node3D, m: PrimitiveMesh, at: Vector3, c: Color, rx := 0.0) -> MeshInstance3D:
	m.material = surf(c)
	var n := MeshInstance3D.new()
	n.mesh = m
	n.position = at
	n.rotation.x = rx
	p.add_child(n)
	return n

## Tapered plastic panel: a prism from (rear, bottom, half width) style corner lists.
func panel(p: Node3D, side: PackedVector2Array, half_w: float, c: Color, taper := 0.7) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(-1)
	var n := side.size()
	var tri := Geometry2D.triangulate_polygon(side)
	var ymin := INF
	var ymax := -INF
	for q in side:
		ymin = minf(ymin, q.y); ymax = maxf(ymax, q.y)
	var at := func(i: int, s: float) -> Vector3:
		var w := half_w * lerpf(1.0, taper, absf((side[i].y - ymin) / maxf(ymax - ymin, 0.01) * 2.0 - 1.0))
		return Vector3(w * s, side[i].y, side[i].x)
	var emit := func(a: Vector3, b: Vector3, d: Vector3, out: Vector3):
		if (d - a).cross(b - a).dot(out) < 0.0:
			var t := b; b = d; d = t
		for v in [a, b, d]: st.add_vertex(v)
	for s in [-1.0, 1.0]:
		for k in range(0, tri.size(), 3):
			emit.call(at.call(tri[k], s), at.call(tri[k + 1], s), at.call(tri[k + 2], s), Vector3(s, 0, 0))
	var mid := Vector2.ZERO
	for q in side: mid += q / n
	for i in n:
		var j := (i + 1) % n
		var e := (side[i] + side[j]) / 2 - mid
		var o := Vector3(0, e.y, e.x)
		emit.call(at.call(i, -1.0), at.call(j, -1.0), at.call(i, 1.0), o)
		emit.call(at.call(j, -1.0), at.call(j, 1.0), at.call(i, 1.0), o)
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = surf(c)
	p.add_child(mi)

func _wheel(r: float, w: float) -> Node3D:
	var n := Node3D.new()
	body.add_child(n)
	var tm := TorusMesh.new()
	tm.outer_radius = r - 0.01; tm.inner_radius = r - w; tm.rings = 24; tm.ring_segments = 8
	_put(n, tm, Vector3.ZERO, RUBBER).rotation.z = PI / 2
	var rim := TorusMesh.new()
	rim.outer_radius = r - w + 0.015; rim.inner_radius = r - w - 0.02; rim.rings = 24; rim.ring_segments = 6
	_put(n, rim, Vector3.ZERO, METAL).rotation.z = PI / 2
	var st := SurfaceTool.new() # knobs + spokes in one mesh
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var b := BoxMesh.new()
	b.size = Vector3(0.05, 0.035, 0.04)
	for i in 22:
		for s in [-0.035, 0.035]:
			var a := TAU * (i + (0.5 if s > 0 else 0.0)) / 22
			st.append_from(b, 0, Transform3D(Basis(Vector3.RIGHT, a), Basis(Vector3.RIGHT, a) * Vector3(s, r - 0.012, 0)))
	_mi(n, st.commit(), RUBBER)
	st = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	b = BoxMesh.new()
	b.size = Vector3(0.006, r - w, 0.006)
	for i in 14:
		var a := TAU * i / 14
		st.append_from(b, 0, Transform3D(Basis(Vector3.RIGHT, a), Basis(Vector3.RIGHT, a) * Vector3(0.02 if i % 2 else -0.02, (r - w) / 2, 0)))
	var hub := CylinderMesh.new()
	hub.top_radius = 0.05; hub.bottom_radius = 0.05; hub.height = 0.13; hub.radial_segments = 10
	st.append_from(hub, 0, Transform3D(Basis(Vector3.BACK, PI / 2), Vector3.ZERO))
	_mi(n, st.commit(), METAL)
	return n

func _mi(p: Node3D, m: Mesh, c: Color) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = m
	mi.material_override = surf(c)
	p.add_child(mi)

func _seg(p: Node3D, r0: float, r1: float, c: Color) -> MeshInstance3D:
	var m := CylinderMesh.new()
	m.bottom_radius = r0; m.top_radius = r1; m.height = 1.0; m.radial_segments = 8; m.rings = 0
	return _put(p, m, Vector3.ZERO, c)

static func span(n: MeshInstance3D, a: Vector3, b: Vector3) -> void:
	var y := b - a
	var l := y.length()
	if l < 0.001: return
	y /= l
	var x := y.cross(Vector3.BACK if absf(y.z) < 0.9 else Vector3.RIGHT).normalized()
	n.transform = Transform3D(Basis(x, y * l, x.cross(y)), (a + b) / 2)

static func knee(a: Vector3, b: Vector3, la: float, lb: float, hint: Vector3) -> Vector3:
	var d := b - a
	var l := clampf(d.length(), 0.05, la + lb - 0.002)
	var u := d.normalized()
	var x := (la * la - lb * lb + l * l) / (2 * l)
	var h := sqrt(maxf(la * la - x * x, 0))
	return a + u * x + (hint - u * hint.dot(u)).normalized() * h

func textured(path: String, rough := 0.8, clear := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_texture = World.tex(path)
	m.roughness = rough
	if clear > 0.0:
		m.clearcoat_enabled = true
		m.clearcoat = clear
		m.clearcoat_roughness = 0.1
	return m

## A coil spring: a ring of small cylinders along a helix.
func coil(p: Node3D, a: Vector3, b: Vector3, r: float, turns: int, wire: float, c: Color) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var axis := (b - a)
	var L := axis.length()
	axis /= L
	var x := axis.cross(Vector3.RIGHT if absf(axis.x) < 0.9 else Vector3.UP).normalized()
	var y := axis.cross(x)
	var seg_n := turns * 10
	var cyl := CylinderMesh.new()
	cyl.top_radius = wire; cyl.bottom_radius = wire; cyl.radial_segments = 5; cyl.rings = 0
	var prev := a + x * r
	for i in range(1, seg_n + 1):
		var t := float(i) / seg_n
		var ang := TAU * turns * t
		var q := a + axis * (L * t) + (x * cos(ang) + y * sin(ang)) * r
		var d := q - prev
		cyl.height = d.length()
		var up := d.normalized()
		var side := up.cross(Vector3.BACK if absf(up.z) < 0.9 else Vector3.RIGHT).normalized()
		st.append_from(cyl, 0, Transform3D(Basis(side, up, side.cross(up)), (prev + q) / 2))
		prev = q
	_mi(p, st.commit(), c)

func _bike() -> void:
	rear_wheel = _wheel(0.34, 0.115)
	front_wheel = _wheel(0.355, 0.09)
	for s in 2: swing.append(_seg(body, 0.035, 0.028, METAL))
	var disc := CylinderMesh.new()
	disc.top_radius = 0.125; disc.bottom_radius = 0.125; disc.height = 0.006; disc.radial_segments = 24
	_put(front_wheel, disc, Vector3(-0.07, 0, 0), METAL).rotation.z = PI / 2
	var spr := CylinderMesh.new()
	spr.top_radius = 0.11; spr.bottom_radius = 0.11; spr.height = 0.008; spr.radial_segments = 24
	_put(rear_wheel, spr, Vector3(-0.085, 0, 0), METAL).rotation.z = PI / 2
	chain = _seg(body, 0.012, 0.012, DARK)
	chain2 = _seg(body, 0.012, 0.012, DARK)
	# engine and frame
	box(body, Vector3(0.24, 0.26, 0.30), Vector3(0, -0.24, -0.02), Color(0.16, 0.16, 0.17))
	box(body, Vector3(0.17, 0.26, 0.17), Vector3(0, -0.02, -0.10), METAL, 0.25)
	box(body, Vector3(0.28, 0.10, 0.26), Vector3(0, -0.36, 0.0), DARK)
	for s in [-1.0, 1.0]:
		var f := _seg(body, 0.024, 0.024, FRAME)
		span(f, Vector3(0.09 * s, 0.24, -0.38), Vector3(0.11 * s, -0.22, 0.20))
		var g := _seg(body, 0.02, 0.02, FRAME)
		span(g, Vector3(0.03 * s, 0.16, -0.42), Vector3(0.09 * s, -0.36, -0.14))
		var sub := _seg(body, 0.016, 0.016, FRAME)
		span(sub, Vector3(0.1 * s, 0.2, 0.1), Vector3(0.12 * s, 0.3, 0.6))
		var sub2 := _seg(body, 0.014, 0.014, FRAME)
		span(sub2, Vector3(0.11 * s, -0.1, 0.22), Vector3(0.12 * s, 0.28, 0.58))
		box(body, Vector3(0.14, 0.02, 0.05), Vector3(0.2 * s, -0.34, 0.08), METAL)
		# radiator behind the shroud, with louvres
		box(body, Vector3(0.03, 0.22, 0.14), Vector3(0.14 * s, 0.05, -0.3), DARK)
		for k in 5: box(body, Vector3(0.035, 0.012, 0.14), Vector3(0.145 * s, -0.04 + k * 0.045, -0.3), MAG)
	# cylinder fins, clutch and ignition covers
	for k in 4: box(body, Vector3(0.2, 0.012, 0.19), Vector3(0, 0.03 + k * 0.035, -0.08), MAG)
	var cc := CylinderMesh.new()
	cc.top_radius = 0.1; cc.bottom_radius = 0.1; cc.height = 0.03; cc.radial_segments = 14
	_put(body, cc, Vector3(0.13, -0.22, -0.02), MAG).rotation.z = PI / 2
	var ic := CylinderMesh.new()
	ic.top_radius = 0.08; ic.bottom_radius = 0.08; ic.height = 0.03; ic.radial_segments = 14
	_put(body, ic, Vector3(-0.13, -0.2, -0.04), MAG).rotation.z = PI / 2
	# shock spring
	coil(body, Vector3(0, 0.2, 0.13), Vector3(0, -0.2, 0.24), 0.045, 7, 0.009, Color(0.95, 0.75, 0.08))
	# shift lever and brake pedal
	var lev := _seg(body, 0.01, 0.01, METAL)
	span(lev, Vector3(-0.14, -0.3, -0.02), Vector3(-0.2, -0.32, -0.2))
	var ped := _seg(body, 0.01, 0.01, METAL)
	span(ped, Vector3(0.15, -0.3, 0.02), Vector3(0.2, -0.3, -0.18))
	# exhaust header curls out of the cylinder head, then runs back to the can
	var hd := box(body, Vector3(0.16, 0.14, 0.16), Vector3(0, 0.14, -0.08), METAL, 0.25)
	hd.material_override = mat(Color(0.35, 0.36, 0.38), 0.5, 0.8)
	var pipe := [Vector3(0.02, 0.10, -0.20), Vector3(0.12, 0.04, -0.30), Vector3(0.17, -0.08, -0.22), Vector3(0.16, -0.06, 0.0), Vector3(0.14, 0.05, 0.28)]
	for i in pipe.size() - 1:
		var e := _seg(body, 0.03, 0.03, METAL)
		span(e, pipe[i], pipe[i + 1])
	# rear shock and linkage
	var shock := _seg(body, 0.045, 0.03, Color(0.95, 0.75, 0.08))
	span(shock, Vector3(0, 0.22, 0.12), Vector3(0, -0.28, 0.26))
	var can := _seg(body, 0.055, 0.065, METAL)
	span(can, Vector3(0.14, 0.05, 0.28), Vector3(0.15, 0.20, 0.72))
	# plastics: side view coordinates are (z, y)
	panel(body, [Vector2(-0.46, 0.16), Vector2(-0.40, 0.33), Vector2(-0.12, 0.34), Vector2(-0.02, 0.24), Vector2(-0.10, 0.10), Vector2(-0.30, -0.06)], 0.19, ORANGE, 0.55)
	panel(body, [Vector2(-0.36, 0.05), Vector2(-0.12, 0.13), Vector2(-0.2, 0.0), Vector2(-0.3, -0.08)], 0.215, WHITE, 0.95)
	for s in [-1.0, 1.0]:
		var pl := Label3D.new()
		pl.text = "7"
		pl.font_size = 96
		pl.pixel_size = 0.0014
		pl.modulate = DARK
		pl.outline_size = 0
		pl.transform = Transform3D(Basis(Vector3.UP, PI / 2 * s), Vector3(0.222 * s, 0.03, -0.24))
		body.add_child(pl)
	panel(body, [Vector2(-0.16, 0.30), Vector2(-0.14, 0.36), Vector2(0.62, 0.38), Vector2(0.66, 0.33), Vector2(0.3, 0.25)], 0.10, DARK, 0.85)
	panel(body, [Vector2(0.16, 0.02), Vector2(0.12, 0.26), Vector2(0.56, 0.30), Vector2(0.60, 0.16)], 0.145, WHITE, 0.8)
	panel(body, [Vector2(0.48, 0.27), Vector2(0.50, 0.33), Vector2(1.02, 0.44), Vector2(1.03, 0.40)], 0.095, ORANGE, 0.8)
	# steering assembly: forks are spanned every frame
	steer_node = Node3D.new()
	steer_node.position = Vector3(0, 0.30, -0.44)
	body.add_child(steer_node)
	for s in 2: forks.append(_seg(steer_node, 0.03, 0.036, METAL))
	var bar := _seg(steer_node, 0.013, 0.013, DARK)
	span(bar, Vector3(-0.38, 0.17, 0.10), Vector3(0.38, 0.17, 0.10))
	for s in [-1.0, 1.0]:
		var g := _seg(steer_node, 0.02, 0.02, DARK)
		span(g, Vector3(0.27 * s, 0.17, 0.10), Vector3(0.40 * s, 0.17, 0.11))
		var b := _seg(steer_node, 0.012, 0.012, METAL)
		span(b, Vector3(0.05 * s, 0.04, 0.0), Vector3(0.13 * s, 0.17, 0.09))
	box(steer_node, Vector3(0.22, 0.24, 0.03), Vector3(0, 0.05, -0.09), WHITE, -0.35)
	box(steer_node, Vector3(0.2, 0.06, 0.06), Vector3(0, 0.19, 0.10), ORANGE)
	# triple clamps, levers, fork guards, brake caliper and hose
	box(steer_node, Vector3(0.26, 0.03, 0.08), Vector3(0, 0.06, 0.02), MAG)
	box(steer_node, Vector3(0.26, 0.03, 0.08), Vector3(0, -0.1, 0.0), MAG)
	for s in [-1.0, 1.0]:
		var lv := _seg(steer_node, 0.008, 0.006, METAL)
		span(lv, Vector3(0.2 * s, 0.17, 0.12), Vector3(0.36 * s, 0.17, 0.2))
		var guard := _seg(steer_node, 0.045, 0.04, ORANGE)
		span(guard, Vector3(0.095 * s, -0.12, 0.0), Vector3(0.095 * s, -0.6, 0.0))
	box(steer_node, Vector3(0.05, 0.1, 0.06), Vector3(-0.12, -0.72, 0.06), MAG)
	var hose := _seg(steer_node, 0.006, 0.006, DARK)
	span(hose, Vector3(-0.12, 0.1, 0.1), Vector3(-0.12, -0.7, 0.06))
	var l := Label3D.new()
	l.text = "7"
	l.font_size = 96
	l.pixel_size = 0.0021
	l.modulate = DARK
	l.outline_size = 0
	l.transform = Transform3D(Basis(Vector3.UP, PI) * Basis(Vector3.RIGHT, 0.35), Vector3(0, 0.05, -0.112))
	steer_node.add_child(l)
	panel(steer_node, [Vector2(0.10, -0.19), Vector2(0.08, -0.14), Vector2(-0.30, -0.09), Vector2(-0.62, -0.17), Vector2(-0.62, -0.20), Vector2(-0.3, -0.14)], 0.085, ORANGE, 0.75)

func _rider() -> void:
	for s in ["L", "R"]:
		seg["thigh" + s] = _seg(body, 0.085, 0.062, CLOTH_B)
		seg["shin" + s] = _seg(body, 0.062, 0.05, DARK)
		seg["uarm" + s] = _seg(body, 0.068, 0.054, CLOTH_O)
		seg["farm" + s] = _seg(body, 0.054, 0.04, CLOTH_O)
		seg["boot" + s] = box(body, Vector3(0.09, 0.09, 0.27), Vector3.ZERO, WHITE)
		var hand := SphereMesh.new()
		hand.radius = 0.048; hand.height = 0.09; hand.radial_segments = 8; hand.rings = 4
		seg["hand" + s] = _put(body, hand, Vector3.ZERO, DARK)
		var kn := SphereMesh.new()
		kn.radius = 0.066; kn.height = 0.13; kn.radial_segments = 8; kn.rings = 4
		seg["knee" + s] = _put(body, kn, Vector3.ZERO, WHITE)
		var el := SphereMesh.new()
		el.radius = 0.052; el.height = 0.1; el.radial_segments = 8; el.rings = 4
		seg["elbow" + s] = _put(body, el, Vector3.ZERO, CLOTH_O)
	var tm := CapsuleMesh.new()
	tm.radius = 0.165; tm.height = 0.62; tm.radial_segments = 12; tm.rings = 4
	torso = _put(body, tm, Vector3.ZERO, CLOTH_O)
	torso.material_override = textured("jersey", 0.85)
	var hm := CapsuleMesh.new()
	hm.radius = 0.135; hm.height = 0.34; hm.radial_segments = 12; hm.rings = 3
	hips = _put(body, hm, Vector3.ZERO, CLOTH_B)
	hips.material_override = textured("pants", 0.85)
	# chest protector and neck brace
	chest_plate = box(body, Vector3(0.26, 0.3, 0.06), Vector3.ZERO, DARK)
	chest_plate.material_override = mat(Color(0.1, 0.1, 0.11), 0.35, 0.0, 0.5)
	var nb := TorusMesh.new()
	nb.inner_radius = 0.13; nb.outer_radius = 0.19; nb.rings = 12; nb.ring_segments = 6
	neck = _put(body, nb, Vector3.ZERO, WHITE)
	for s in ["L", "R"]:
		seg["thigh" + s].material_override = textured("pants", 0.85)
		seg["uarm" + s].material_override = textured("jersey", 0.85)
		seg["farm" + s].material_override = textured("jersey", 0.85)
		for k in 3:
			seg["buckle%s%d" % [s, k]] = box(body, Vector3(0.1, 0.03, 0.05), Vector3.ZERO, MAG)
	head = Node3D.new()
	body.add_child(head)
	var sm := SphereMesh.new()
	sm.radius = 0.145; sm.height = 0.30; sm.radial_segments = 14; sm.rings = 8
	_put(head, sm, Vector3.ZERO, WHITE).material_override = textured("helmet", 0.2, 1.0)
	box(head, Vector3(0.17, 0.11, 0.15), Vector3(0, -0.085, -0.115), WHITE)
	box(head, Vector3(0.21, 0.085, 0.05), Vector3(0, 0.01, -0.125), VISOR).material_override = mat(VISOR, 0.08, 1.0)
	box(head, Vector3(0.21, 0.02, 0.19), Vector3(0, 0.115, -0.17), ORANGE, 0.2)
	box(head, Vector3(0.05, 0.02, 0.24), Vector3(0, 0.148, 0.0), ORANGE)
	box(head, Vector3(0.23, 0.03, 0.26), Vector3(0, 0.03, 0.0), DARK)   # goggle strap
	var bn := Label3D.new()
	bn.text = "7"
	bn.font_size = 110
	bn.pixel_size = 0.0016
	bn.modulate = BLUE
	bn.outline_size = 0
	torso.add_child(bn)
	bn.position = Vector3(0, 0.1, 0.168)

func _dust() -> void:
	dust = CPUParticles3D.new()
	dust.amount = 48
	dust.lifetime = 1.0
	dust.local_coords = false
	dust.emitting = false
	dust.direction = Vector3(0, 0.6, 1)
	dust.spread = 22
	dust.initial_velocity_min = 1.5
	dust.initial_velocity_max = 4.5
	dust.gravity = Vector3(0, -1.2, 0)
	dust.scale_amount_min = 0.7
	dust.scale_amount_max = 1.5
	var c := Curve.new()
	c.add_point(Vector2(0, 0.3)); c.add_point(Vector2(1, 1))
	dust.scale_amount_curve = c
	var g := Gradient.new()
	g.set_color(0, Color(0.50, 0.36, 0.22, 0.55)); g.set_color(1, Color(0.60, 0.48, 0.36, 0.0))
	dust.color_ramp = g
	var q := QuadMesh.new()
	q.size = Vector2(1.1, 1.1)
	var gt := GradientTexture2D.new()
	gt.width = 64; gt.height = 64
	gt.fill = GradientTexture2D.FILL_RADIAL
	gt.fill_from = Vector2(0.5, 0.5); gt.fill_to = Vector2(1.0, 0.5)
	var tg := Gradient.new()
	tg.set_color(0, Color.WHITE); tg.set_color(1, Color(1, 1, 1, 0))
	gt.gradient = tg
	var m := StandardMaterial3D.new()
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.billboard_keep_scale = true  # unborn particles have scale 0; without this they show as a black disc
	m.vertex_color_use_as_albedo = true
	m.albedo_texture = World.tex("puff")
	q.material = m
	dust.mesh = q
	dust.position = Vector3(0, -0.7, 0.75)
	dust.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(dust)
	roost = CPUParticles3D.new()
	roost.amount = 30
	roost.lifetime = 0.9
	roost.local_coords = false
	roost.emitting = false
	roost.direction = Vector3(0, 0.9, 1)
	roost.spread = 28
	roost.initial_velocity_min = 4.0
	roost.initial_velocity_max = 9.0
	roost.gravity = Vector3(0, -14, 0)
	roost.scale_amount_min = 0.5
	roost.scale_amount_max = 1.4
	roost.angular_velocity_min = -300
	roost.angular_velocity_max = 300
	var rb := BoxMesh.new()
	rb.size = Vector3(0.06, 0.04, 0.05)
	rb.material = World.flat_mat(Color(0.22, 0.13, 0.06), 0.95)
	roost.mesh = rb
	roost.position = Vector3(0, -0.7, 0.7)
	add_child(roost)

func pose(b: BikeSim, p: Vector3, yaw: float, pitch: float) -> void:
	var bas := Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, pitch)
	transform = Transform3D(bas, p)
	# lean pivots at the tyres on the ground, at the centre of mass in the air
	var piv := Vector3(0, -0.78, 0) if b.grounded() else Vector3.ZERO
	var lb := Basis(Vector3.FORWARD, b.roll + b.whip * 0.75) * Basis(Vector3.UP, -b.whip * 0.8)
	if b.grounded(): lb = Basis(Vector3.UP, clampf(b.slip * 0.05, -0.35, 0.35)) * lb
	body.transform = Transform3D(lb, piv - lb * piv)
	var fy := BikeSim.HIP - BikeSim.SUSP + float(b.comp[0])
	var ry := BikeSim.HIP - BikeSim.SUSP + float(b.comp[1])
	front_wheel.position = Vector3(0, fy, -BikeSim.FRONT)
	rear_wheel.position = Vector3(0, ry, -BikeSim.REAR)
	var st := -b.steer_s * (0.28 if b.grounded() else 0.12)
	var sb := Basis(Vector3(0, 0.9, 0.42).normalized(), st)
	steer_node.basis = sb
	front_wheel.basis = sb * Basis(Vector3.RIGHT, -fmod(b.spin[0], TAU))
	rear_wheel.basis = Basis(Vector3.RIGHT, -fmod(b.spin[1], TAU))
	for i in 2:
		var s := -1.0 if i == 0 else 1.0
		span(swing[i], Vector3(0.09 * s, -0.24, 0.16), rear_wheel.position + Vector3(0.08 * s, 0, 0))
		span(forks[i], front_wheel.position - steer_node.position + Vector3(0.095 * s, 0, 0), Vector3(0.095 * s, 0.12, 0.05))
	span(chain, Vector3(-0.085, -0.14, 0.02), rear_wheel.position + Vector3(-0.085, 0.11, 0))
	span(chain2, Vector3(-0.085, -0.30, 0.02), rear_wheel.position + Vector3(-0.085, -0.11, 0))
	_pose_rider(b)
	dust.emitting = b.contact[1] and not b.is_crashed and (b.throttle > 0.3 and b.speed() > 2.0 or absf(b.slip) > 2.5)
	roost.emitting = b.contact[1] and not b.is_crashed and (b.throttle > 0.6 and b.speed() > 3.0 or b.wheelspin > 0.3)

## Pose targets per trick, in bike space: feet, hands (absent = on the bars), hip and chest offsets.
const POSES := {
	"superman": {"footL": Vector3(-0.22, 0.25, 1.15), "footR": Vector3(0.22, 0.25, 1.15), "hip": Vector3(0, 0.35, 0.75), "chest": Vector3(0, 0.05, 0.1)},
	"heelclicker": {"footL": Vector3(-0.08, 0.62, -0.72), "footR": Vector3(0.08, 0.62, -0.72), "hip": Vector3(0, 0.12, 0.25), "chest": Vector3(0, 0.1, 0.05)},
	"nohander": {"handL": Vector3(-0.5, 0.95, 0.05), "handR": Vector3(0.5, 0.95, 0.05), "hip": Vector3(0, 0.08, 0.05), "chest": Vector3(0, 0.15, 0.25)},
	"nacnac": {"footR": Vector3(-0.55, 0.15, 0.75), "hip": Vector3(0.1, 0.2, 0.3), "chest": Vector3(0.15, 0.05, 0.05)},
	"cancan": {"footL": Vector3(0.5, 0.2, -0.05), "hip": Vector3(-0.1, 0.18, 0.1), "chest": Vector3(-0.1, 0.05, 0.0)},
}

func _pose_rider(b: BikeSim) -> void:
	# standing in the air and over bumps, sitting in corners
	var ln := b.lean_s
	var sit := clampf(absf(b.roll) * 2.2, 0.0, 1.0) if b.grounded() else 0.0
	var crouch: float = (float(b.comp[0]) + float(b.comp[1])) * 0.35 + b.charge * 0.12
	var pose: Dictionary = POSES.get(b.trick, {})
	var tk := b.trick_amount
	var hip := Vector3(-b.roll * 0.12, lerpf(0.66, 0.52, sit) - crouch, 0.27 + ln * 0.26)
	hip += (pose.get("hip", Vector3.ZERO) as Vector3) * tk
	var chest: Vector3 = hip + Vector3(-b.roll * 0.10, 0.33 - absf(ln) * 0.05, -0.40 + ln * 0.07) + (pose.get("chest", Vector3.ZERO) as Vector3) * tk
	var tdir := (chest - hip).normalized()
	span(hips, hip - Vector3(0.09, 0, 0), hip + Vector3(0.09, 0, 0))
	hips.basis = Basis(Vector3.BACK, PI / 2)
	torso.transform = Transform3D(Basis(Quaternion(Vector3.UP, tdir)), hip.lerp(chest, 0.55))
	chest_plate.transform = torso.transform.translated_local(Vector3(0, 0.06, -0.15))
	neck.transform = Transform3D(Basis(Quaternion(Vector3.UP, tdir)), chest + tdir * 0.1)
	head.position = chest + tdir * 0.17 + Vector3(0, 0.13, -0.03)
	head.rotation = Vector3(-0.12 - ln * 0.15, -b.steer_s * 0.35, -b.roll * 0.45)
	for i in 2:
		var s := -1.0 if i == 0 else 1.0
		var k := "L" if i == 0 else "R"
		var foot := Vector3(0.20 * s, -0.24, 0.12)
		var h := hip + Vector3(0.09 * s, 0, 0)
		var out := 0.35
		# inside foot out in a real corner
		if b.grounded() and b.roll * s > 0.35 and b.speed() > 4.0:
			var w := clampf((b.roll * s - 0.35) * 3.0, 0, 1)
			foot = foot.lerp(Vector3(0.42 * s, -0.22, -0.42), w)
			out = 0.9
		if pose.has("foot" + k): foot = foot.lerp(pose["foot" + k] as Vector3, tk)
		var kn := knee(h, foot, 0.44, 0.47, Vector3(out * s, 0.25, -1))
		span(seg["thigh" + k], h, kn)
		span(seg["shin" + k], kn, foot)
		seg["knee" + k].position = kn
		seg["boot" + k].position = foot + Vector3(0.01 * s, -0.04, -0.05)
		var sdir := (kn - foot).normalized()
		for q in 3: seg["buckle%s%d" % [k, q]].position = foot + sdir * (0.08 + q * 0.09) + Vector3(0.0, 0.0, -0.06)
		var hand := steer_node.transform * Vector3(0.33 * s, 0.17, 0.10)
		if pose.has("hand" + k): hand = hand.lerp(pose["hand" + k] as Vector3, tk)
		var sh := chest + Vector3(0.18 * s, 0.03, 0)
		var el := knee(sh, hand, 0.30, 0.30, Vector3(1.0 * s, 0.65, 0.1))
		span(seg["uarm" + k], sh, el)
		span(seg["farm" + k], el, hand)
		seg["elbow" + k].position = el
		seg["hand" + k].position = hand
