extends SceneTree
## godot --headless --script tests/run_tests.gd [-- only=<name>]
## Every bar prints its measured number. Exit code = number of failed bars.

var fails := 0

func bar(id: String, ok: bool, msg: String) -> void:
	print("%s %s  %s" % ["PASS" if ok else "FAIL", id, msg])
	if not ok: fails += 1

func _init() -> void:
	var only := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("only="): only = a.substr(5)
	for m in ["speed", "turn", "rest", "deterministic", "laps", "fuzz", "preload", "landings", "flip", "cut", "respawn", "wheelie", "slam", "suspension", "jumps", "sloppy", "wide", "trees", "seams", "freeride", "climb", "fmx", "canyon", "dunes", "worldfuzz", "tricks", "honesty", "big"]:
		if only == "" or only == m: call("t_" + m)
	print("%d failed" % fails)
	quit(fails)

func ride(b: BikeSim, secs: float) -> void:
	for i in int(secs * 120): b.step()

func t_speed() -> void:
	var b := BikeSim.new(TrackData.make_flat())
	b.throttle = 1.0
	var t := 0.0
	while b.speed() < 16.7 and t < 20: b.step(); t += b.DT
	bar("0-60", t > 1.5 and t < 4.0, "%.2f s (1.5-4)" % t)
	ride(b, 15)
	bar("topsnelheid", b.speed() * 3.6 > 80 and b.speed() * 3.6 < 100, "%.0f km/u (80-100)" % (b.speed() * 3.6))
	bar("geen-looping", not b.is_crashed and b.respawns == 0 and absf(b.pitch) < 0.3, "pitch %.2f na vol gas" % b.pitch)
	b.throttle = 0; b.brake = 1
	var p := b.pos
	t = 0
	while b.speed() > 0.3 and t < 10: b.step(); t += b.DT
	bar("remweg", p.distance_to(b.pos) < 38 and p.distance_to(b.pos) > 14 and b.respawns == 0, "%.1f m (14-38)" % p.distance_to(b.pos))

func t_turn() -> void:
	for s in [1.0, -1.0]:
		var b := BikeSim.new(TrackData.make_flat())
		b.throttle = 1.0
		while b.speed() < 11: b.step()
		b.steer = s
		b.throttle = 0.4
		ride(b, 0.6)
		var y := b.yaw
		ride(b, 1.0)
		var r := b.speed() / absf(wrapf(b.yaw - y, -PI, PI))
		bar("bocht%+d" % s, r < 14 and r > 9 and signf(wrapf(b.yaw - y, -PI, PI)) == -s, "straal %.1f m bij %.0f km/u (9-14)" % [r, b.speed() * 3.6])

func t_rest() -> void:
	var b := BikeSim.new(TrackData.make_flat())
	ride(b, 3)
	bar("stilstaan", b.speed() < 0.05 and absf(b.pitch) < 0.08, "snelheid %.3f, pitch %.3f, vering %.2f/%.2f" % [b.speed(), b.pitch, b.comp[0], b.comp[1]])

func t_deterministic() -> void:
	var h := []
	var t := TrackData.load_baked()
	for k in 2:
		var rng := RandomNumberGenerator.new()
		rng.seed = 7
		var b := BikeSim.new(t)
		for i in 120 * 40:
			if i % 25 == 0: _rand(b, rng)
			b.step()
		h.append(b.state_hash())
	bar("herhaalbaar", h[0] == h[1], "%d == %d" % h)

func _rand(b: BikeSim, r: RandomNumberGenerator) -> void:
	b.steer = r.randf_range(-1, 1); b.throttle = r.randf(); b.lean = r.randf_range(-1, 1)
	b.brake = 1.0 if r.randf() < 0.15 else 0.0

func t_laps() -> void:
	var t := TrackData.load_baked()
	for sk in [0.8, 0.9, 1.0]:
		var b := BikeSim.new(t)
		var a := Autopilot.new()
		a.skill = sk
		var why := []
		b.crashed.connect(func(r): why.append("%s@%d" % [r, b.idx]))
		var airs := []
		b.landed.connect(func(at, _q, _f): airs.append(at))
		var i := 0
		while b.lap < 3 and i < 120 * 400:
			a.drive(b); b.step(); i += 1
		bar("rondes-%.1f" % sk, b.lap == 3 and b.respawns <= 1, "3 ronden in %.0f s, laatste %.1f s, vallen %s, %d sprongen, langste %.2f s" % [b.time, b.last_lap, why, airs.size(), airs.max() if airs else 0.0])

func t_fuzz() -> void:
	var t := TrackData.load_baked()
	var worst := INF
	var bad := 0
	var falls := 0
	for sd in 8:
		var rng := RandomNumberGenerator.new()
		rng.seed = sd
		var b := BikeSim.new(t, rng.randi() % t.count())
		for i in 120 * 60:
			if i % 20 == 0: _rand(b, rng)
			b.step()
			if not b.pos.is_finite() or not b.vel.is_finite() or b.speed() > 45: bad += 1
			worst = minf(worst, b.pos.y - t.height(b.pos.x, b.pos.z))
		falls += b.respawns
	bar("niet-door-grond", worst > 0.25 and bad == 0, "laagste %.2f m boven grond, %d ongeldige stappen, 8 min willekeurig, %d respawns" % [worst, bad, falls])

func _jump(pre: bool) -> Array:
	var t := TrackData.load_baked()
	var f: Dictionary = t.features[0]
	var b := BikeSim.new(t, f.start - 70)
	var a := Autopilot.new()
	a.use_preload = pre
	var res := [0.0, 0]
	b.landed.connect(func(at, _q, _f): res[0] = maxf(res[0], at))
	b.popped.connect(func(_p): res[1] += 1)
	while b.idx < f.start + 104 or b.idx > t.count() - 200: a.drive(b); b.step()
	res.append(b.respawns)
	return res

func t_preload() -> void:
	var n := _jump(false)
	var p := _jump(true)
	bar("preload", p[0] > n[0] + 0.25 and p[1] == 1 and p[2] == 0, "luchttijd %.2f -> %.2f s" % [n[0], p[0]])

func _drop(pt: float, wh := 0.0, vy := -5.0) -> int:
	var b := BikeSim.new(TrackData.make_flat())
	b.pos.y = 2.0; b.vel = Vector3(0, vy, -14); b.pitch = pt; b.air_pitch0 = 0; b.air_time = 0.5
	b.assist = 0; b.whip = wh; b.steer = wh / 1.05; b.steer_s = b.steer
	var c := [0]
	b.crashed.connect(func(_r): c[0] += 1)
	ride(b, 1.5)
	return c[0]

func t_landings() -> void:
	bar("vlak-landen", _drop(0.05) == 0, "blijft overeind")
	bar("achterwiel-eerst", _drop(0.5) == 0, "blijft overeind")
	bar("neus-landing", _drop(-1.1) == 1, "valt")
	bar("dwars-landing", _drop(0.0, 1.0) == 1, "valt")
	bar("te-hard", _drop(0.0, 0.0, -23.0) == 1, "valt")

func t_flip() -> void:
	var b := BikeSim.new(TrackData.make_flat())
	b.pos.y = 5; b.vel = Vector3(0, 10, -18); b.air_time = 0.5
	var got := [-1]
	b.landed.connect(func(_a, _q, f): got[0] = f)
	b.lean = 1
	for i in 120 * 5:
		if b.pitch > TAU - 1.7: b.lean = 0
		b.step()
	bar("backflip", got[0] == 1 and b.respawns == 0, "geteld: %d" % got[0])

func t_cut() -> void:
	var t := TrackData.load_baked()
	var b := BikeSim.new(t, t.count() - 60)
	b.lap_time = 5
	b.throttle = 0.5
	var a := Autopilot.new()
	for i in 120 * 8: a.drive(b); b.step()
	bar("geen-gratis-ronde", b.lap == 0, "streep over zonder ronde: %d ronden" % b.lap)

func t_respawn() -> void:
	var t := TrackData.load_baked()
	var bad := []
	for i in range(0, t.count(), 60):
		var b := BikeSim.new(t, i)
		b.crash("test")
		ride(b, 1.7)
		var a := Autopilot.new()
		for k in 120 * 5: a.drive(b); b.step()
		if b.respawns > 1 or b.speed() < 4: bad.append(i)
	bar("respawn", bad.size() <= 1, "%d plekken, problemen op %s" % [ceili(t.count() / 60.0), bad])

func t_wheelie() -> void:
	# full gas with the weight all the way back must lift the front, not flip the bike
	var b := BikeSim.new(TrackData.make_flat())
	b.throttle = 1; b.lean = 1
	var top := 0.0
	for i in 120 * 5: b.step(); top = maxf(top, b.pitch)
	bar("wheelie", b.respawns == 0 and not b.is_crashed and top > 0.15 and top < 1.2, "neus tot %.0f graden, geen val (9-69)" % rad_to_deg(top))

func t_slam() -> void:
	# far harder than any jump: wheels must stop at the ground, not in it
	var b := BikeSim.new(TrackData.make_flat())
	b.pos.y = 1.5; b.vel = Vector3(0, -40, -10)
	var low := INF
	for i in 60: b.step(); low = minf(low, b.pos.y)
	bar("bodem", low > 0.45, "laagste zwaartepunt %.2f m bij inslag met 40 m/s (>0.45)" % low)

func t_suspension() -> void:
	# a normal landing uses the travel, bottoms softly, and settles without pogoing
	var b := BikeSim.new(TrackData.make_flat())
	b.pos.y = 0.95; b.vel = Vector3(0, -5.0, -14)
	var used := 0.0
	var hop := 0.0
	var last_move := 0.0
	for i in 240:
		b.step()
		used = maxf(used, minf(b.comp[0], b.comp[1]))
		if i > 60: hop = maxf(hop, b.pos.y)
		if absf(b.vel.y) > 0.15: last_move = i / 120.0
	bar("vering", used > 0.17 and used < 0.325 and hop < 0.86 and last_move < 0.6, "%.0f mm veerweg (170-325), rustig na %.2f s (<0.6), hoogste terugvering %.2f m (<0.86)" % [used * 1000, last_move, hop])

func t_jumps() -> void:
	# every big jump, several run-ups, every sensible release moment
	var t := TrackData.load_baked()
	var bad := []
	var n := 0
	for f in t.features:
		if f.kind != "table" and f.kind != "double": continue
		for run in [40, 70]:
			for early in [0.25, 0.15, 0.05, -0.05]:
				var b := BikeSim.new(t, f.start - run)
				var a := Autopilot.new()
				var lip: int = f.start + 17
				var why := [""]
				b.crashed.connect(func(r): why[0] = r)
				n += 1
				for i in 120 * 9:
					a.drive(b)
					var d := (posmod(lip - b.idx + 400, t.count()) - 400) * t.spacing
					var tt := d / maxf(b.speed(), 1.0)
					b.lean = 1.0 if tt < early + 0.4 and tt > early else 0.0
					b.step()
					if d < -60 or why[0] != "": break
				if why[0] != "": bad.append("%d/%d/%.2f %s" % [f.start, run, early, why[0]])
	bar("alle-sprongen", bad.is_empty(), "%d combinaties, gevallen: %s" % [n, bad])

func t_sloppy() -> void:
	# a human: 0.2 s late, noisy steering, a thumb that sags
	var t := TrackData.load_baked()
	for bias in [0.0, 0.2, -0.2]:
		var rng := RandomNumberGenerator.new()
		rng.seed = 5
		var b := BikeSim.new(t)
		var a := Autopilot.new()
		a.skill = 0.9
		var q := []
		var noise := 0.0
		for i in 120 * 125:
			a.drive(b)
			if i % 30 == 0: noise = rng.randf_range(-0.2, 0.2)
			q.append([b.steer + noise, b.throttle, b.brake])
			var u: Array = q.pop_front() if q.size() > 24 else [0.0, 0.0, 0.0]
			b.steer = u[0]; b.throttle = u[1]; b.brake = u[2]; b.lean = bias
			b.step()
		bar("slordige-rijder%+.1f" % bias, b.respawns <= 2 and b.lap >= 1, "%d keer gevallen in 2 min (<=2), %d ronden" % [b.respawns, b.lap])

func t_wide() -> void:
	var t := TrackData.load_baked()
	# 18 m outside the track, all the way along the first straight: still your lap
	var b := BikeSim.new(t, 20)
	for i in range(20, 300):
		var d := t.dir_at(i)
		b.pos = t.center[i] + Vector3(d.z, 0, -d.x) * 18.0
		b._progress()
	bar("wijd-rijden-mag", b.lap_valid and absi(b.idx - 299) < 6, "index %d" % b.idx)
	# straight across to the next leg: not your lap
	b = BikeSim.new(t, 150)
	var to := t.center[150] + Vector3(0, 0, -36)
	var other := t.nearest(to)
	for k in 200:
		b.pos = t.center[150].lerp(t.center[other], minf(k / 150.0, 1.0))
		b._progress()
	bar("afsnijden-telt-niet", not b.lap_valid and b.idx == other, "index 150 -> %d" % b.idx)
	var from: int = t.features[1].start + 30   # halfway a jump: goes back to before it
	b = BikeSim.new(t, from)
	b.progress = 200
	b.crash("test")
	ride(b, 1.7)
	bar("val-kost-afstand", 200 - b.progress > 20 and absf((200 - b.progress) - posmod(from - b.idx, t.count()) * t.spacing) < 1.0, "%.1f m terug" % (200 - b.progress))

func t_trees() -> void:
	var t := TrackData.load_baked()
	var hit := 0
	# trees in the outer rim are beyond the reset line
	var reach := t.trees.filter(func(q): return t.inside(q.origin, 14.0) and t.slope(q.origin.x, q.origin.z) < 0.15)
	for k in 20:
		var p: Vector3 = reach[k * reach.size() / 20].origin
		var b := BikeSim.new(t, 0)
		b.yaw = 0
		b.pos = p + Vector3(0, 0, 4)
		b.pos.y = t.height(b.pos.x, b.pos.z) + 0.9
		b.vel = Vector3(0, 0, -12)
		var w := [""]
		b.crashed.connect(func(r): w[0] = r)
		for i in 60: b.step()
		if w[0] == "tegen een boom": hit += 1
	bar("bomen-zijn-hard", hit >= 18, "%d van 20" % hit)

## Follows waypoints in the open world: steer at the next one, slow down for the turn.
class PathRider:
	var pts: Array
	var i := 0
	var vmax := 12.0
	func drive(b: BikeSim) -> void:
		var p: Vector3 = pts[i]
		var to := Vector3(p.x - b.pos.x, 0, p.z - b.pos.z)
		if to.length() < 8.0 and i < pts.size() - 1:
			i += 1
			p = pts[i]
			to = Vector3(p.x - b.pos.x, 0, p.z - b.pos.z)
		var want := atan2(-to.x, -to.z)
		var err := wrapf(want - b.yaw, -PI, PI)
		b.steer = clampf(-err * 2.2, -1, 1) if b.grounded() else 0.0
		# slow down before a sharp turn at the next waypoint
		var v := vmax if absf(err) < 0.35 else 4.5
		if i < pts.size() - 1 and to.length() < 24.0:
			var nxt: Vector3 = pts[i + 1]
			var turn := absf(wrapf(atan2(-(nxt.x - p.x), -(nxt.z - p.z)) - want, -PI, PI))
			if turn > 1.0: v = minf(v, 6.0)
		b.throttle = clampf((v - b.speed()) * 0.6, 0, 1)
		b.brake = clampf((b.speed() - v) * 0.4 - 0.3, 0, 1)
		b.lean = 0.0
	func done() -> bool:
		return i >= pts.size() - 1
	## Corners rounded like the baked road (tools/bake_world.py fillet).
	static func fillet(src: Array, radius: float, n := 6) -> Array:
		var out := [src[0]]
		for k in range(1, src.size() - 1):
			var p: Vector3 = src[k]
			var u: Vector3 = (src[k - 1] - p).normalized()
			var v: Vector3 = (src[k + 1] - p).normalized()
			var half := acos(clampf(u.dot(v), -1, 1)) / 2.0
			var c := p + (u + v).normalized() * (radius / sin(half))
			var s0 := p + u * (radius / tan(half)) - c
			var s1 := p + v * (radius / tan(half)) - c
			var ang := s0.signed_angle_to(s1, Vector3.UP)
			for q in n + 1:
				out.append(c + s0.rotated(Vector3.UP, ang * q / n))
		out.append(src[-1])
		return out

func t_seams() -> void:
	var t := TrackData.load_baked()
	var worst := 0.0
	for q in [[t.origin, t.nx, t.nz, t.cell], [t.patches[0].origin, t.patches[0].nx, t.patches[0].nz, t.patches[0].cell]]:
		var o: Vector2 = q[0]
		var w: float = (q[1] - 1) * q[3]
		var h: float = (q[2] - 1) * q[3]
		for i in 400:
			var f := i / 400.0
			for p in [Vector2(o.x + f * w, o.y), Vector2(o.x + f * w, o.y + h), Vector2(o.x, o.y + f * h), Vector2(o.x + w, o.y + f * h)]:
				worst = maxf(worst, absf(t.height(p.x, p.y) - t.coarse_height(p.x, p.y)))
	bar("naden", worst < 0.02, "grootste hoogteverschil op een patchrand %.3f m (<0.02)" % worst)

func t_freeride() -> void:
	var t := TrackData.load_baked()
	var b := BikeSim.new(t)
	b.place_free(Vector3(-470, 0, 300), PI / 2)
	b.throttle = 1.0
	ride(b, 6)
	var before := b.pos
	b.crash("test")
	ride(b, 2.0)
	var d := Vector2(b.pos.x - before.x, b.pos.z - before.z).length()
	var ok := b.respawns == 1 and not b.is_crashed and d < 60.0 and b.free_mode and absf(b.pos.y - t.height(b.pos.x, b.pos.z) - 0.95) < 0.3
	ride(b, 2)
	bar("vrij-respawn", ok and b.respawns == 1 and b.speed() > 3.0, "%.0f m van de val, free_mode %s, rijdt weer %.1f m/s" % [d, b.free_mode, b.speed()])
	# back onto the track from outside the patch: the lap picks up without credit
	var west := 0
	for i in t.count():
		if t.center[i].x < t.center[west].x: west = i
	b.place_free(Vector3(t.origin.x - 8.0, 0, t.center[west].z), -PI / 2)
	var was_free := b.free_mode
	b.throttle = 0.6
	for i in 120 * 6:
		b.steer = clampf(-wrapf(atan2(-(t.center[west].x - b.pos.x), -(t.center[west].z - b.pos.z)) - b.yaw, -PI, PI) * 2.0, -1, 1)
		b.step()
	bar("terug-op-baan", was_free and not b.free_mode and not b.lap_valid and b.lap == 0, "begon vrij %s, nu vrij %s, ronde geldig %s" % [was_free, b.free_mode, b.lap_valid])

func t_climb() -> void:
	var t := TrackData.load_baked()
	var b := BikeSim.new(t)
	b.place_free(Vector3(-120, 0, -460), atan2(-270.0, 140.0))
	var r := PathRider.new()
	r.pts = PathRider.fillet(TrackData.ROAD, 22.0).slice(1)
	var top := 0.0
	var steep := 0.0
	var i := 0
	while i < 120 * 200 and not (r.done() and Vector2(b.pos.x + 30, b.pos.z + 930).length() < 12.0):
		r.drive(b); b.step(); i += 1
		top = maxf(top, b.pos.y)
		if b.grounded(): steep = maxf(steep, t.slope(b.pos.x, b.pos.z))
	bar("heuvelklim", top > 300.0 and b.respawns <= 1 and i < 120 * 200, "tot %.0f m in %.0f s, %d keer gevallen, steilste stuk %.0f graden" % [top, i / 120.0, b.respawns, rad_to_deg(steep)])

func t_fmx() -> void:
	var t := TrackData.load_baked()
	var bad := []
	var airs := []
	# every ramp, straight at it, full gas from 55 m out
	for r in [[-222, 396], [-172, 396], [-118, 396], [-205, 300], [-128, 300]]:
		var b := BikeSim.new(t)
		b.place_free(Vector3(r[0], 0, r[1] + 80), 0.0)
		b.throttle = 1.0
		var why := [""]
		b.crashed.connect(func(w): why[0] = w)
		var air := [0.0]
		b.landed.connect(func(at, _q, _f): air[0] = maxf(air[0], at))
		for i in 120 * 9:
			b.step()
			if b.pos.z < r[1] - 60 or why[0] != "": break
		airs.append("%.1f" % air[0])
		if why[0] != "" or air[0] < 1.0: bad.append("%s: %s (%.1f s)" % [r, why[0], air[0]])
	bar("fmx-schansen", bad.is_empty(), "luchttijden %s, mis: %s" % [airs, bad])

func t_canyon() -> void:
	var t := TrackData.load_baked()
	var b := BikeSim.new(t)
	var r := PathRider.new()
	r.vmax = 16.0
	for z in range(-100, 701, 30):
		var x := 380.0 + 120.0 * sin(z / 150.0) + 55.0 * sin(z / 47.0 + 1.0)
		r.pts.append(Vector3(x, 0, z))
	b.place_free(Vector3(r.pts[0].x, 0, -130), PI)
	var i := 0
	var low := INF
	while i < 120 * 120 and not r.done():
		r.drive(b); b.step(); i += 1
		low = minf(low, b.pos.y)
	bar("canyon", r.done() and b.respawns == 0, "%.0f m gereden in %.0f s, %d keer gevallen, diepste punt %.1f m" % [800.0 * r.i / r.pts.size(), i / 120.0, b.respawns, low])

func t_dunes() -> void:
	var t := TrackData.load_baked()
	var b := BikeSim.new(t)
	b.place_free(Vector3(-470, 0, 300), PI / 2)
	b.throttle = 1.0
	var jumps := [0]
	b.landed.connect(func(at, _q, _f): if at > 0.5: jumps[0] += 1)
	ride(b, 24)
	bar("duinen", b.respawns <= 1 and jumps[0] >= 2 and b.pos.x < -600, "vol gas westwaarts: %d sprongen, %d keer gevallen, tot x=%.0f" % [jumps[0], b.respawns, b.pos.x])
	# the boundary mountains cannot be climbed: loose rock gives no grip past 35 degrees
	b.place_free(Vector3(-800, 0, 300), PI / 2)
	b.throttle = 1.0
	ride(b, 30)
	bar("rand-niet-beklimbaar", b.pos.x > -900 and b.pos.y < 70.0, "komt tot x=%.0f, hoogte %.0f m (<70)" % [b.pos.x, b.pos.y])

func t_worldfuzz() -> void:
	var t := TrackData.load_baked()
	var worst := INF
	var bad := 0
	var falls := 0
	var spots := [Vector3(-470, 0, 300), Vector3(-450, 0, 0), Vector3(235, 0, -130), Vector3(-120, 0, -460), Vector3(600, 0, 500), Vector3(100, 0, -700)]
	for k in spots.size():
		var rng := RandomNumberGenerator.new()
		rng.seed = k
		var b := BikeSim.new(t)
		b.place_free(spots[k], rng.randf() * TAU)
		for i in 120 * 40:
			if i % 20 == 0: _rand(b, rng)
			b.step()
			if not b.pos.is_finite() or not b.vel.is_finite() or b.speed() > 60: bad += 1
			if not b.is_crashed: worst = minf(worst, b.pos.y - t.height(b.pos.x, b.pos.z))
		falls += b.respawns
	bar("wereld-fuzz", worst > 0.25 and bad == 0, "laagste %.2f m boven de grond, %d ongeldige stappen, %d respawns op 6 plekken" % [worst, bad, falls])

func _flight(secs_before_trick: float, name: String, vy := 9.0, second := "") -> Array:
	var b := BikeSim.new(TrackData.make_flat())
	b.pos.y = 1.0; b.vel = Vector3(0, vy, -14); b.air_time = 0.0
	b.contact = [true, true]
	var got := [0, "", ""]
	b.scored.connect(func(p, l): got[0] += p; got[1] = l)
	b.crashed.connect(func(r): got[2] = r)
	var started := false
	var started2 := false
	for i in 120 * 4:
		b.step()
		if not started and b.air_time >= secs_before_trick:
			started = b.start_trick(name)
		if started and second != "" and not started2 and b.trick == "" and b.air_tricks.size() == 1:
			started2 = b.start_trick(second)
	return [got[0], got[1], got[2], b]

func t_tricks() -> void:
	var g := BikeSim.new(TrackData.make_flat())
	ride(g, 1)
	bar("truc-op-grond-niet", not g.start_trick("superman") and g.trick == "", "op de grond start geen truc")
	var r := _flight(0.2, "superman")
	bar("truc-compleet", r[2] == "" and r[0] >= 300 and "Superman" in r[1], "%d punten, '%s', val '%s'" % [r[0], r[1], r[2]])
	r = _flight(1.1, "heelclicker")
	bar("truc-past-niet-geweigerd", r[2] == "" and r[0] == 0 and r[3].air_tricks.is_empty(), "val '%s', %d punten, trucs %s" % [r[2], r[0], r[3].air_tricks])
	# the landing check itself: a pose that is halfway back when the wheels touch is a fall
	var late := BikeSim.new(TrackData.make_flat())
	late.pos.y = 1.2; late.vel = Vector3(0, -2.0, -14); late.air_time = 1.0
	late.trick = "superman"; late.trick_dur = 1.0; late.trick_t = 0.72; late.trick_amount = 0.93
	var why := [""]
	late.crashed.connect(func(w): why[0] = w)
	ride(late, 1)
	bar("truc-te-laat", why[0].begins_with("te laat"), "val '%s'" % why[0])
	r = _flight(0.15, "superman", 13.0, "nohander")
	bar("truc-combo", r[2] == "" and "x1.25" in r[1] and r[0] > 450, "%d punten, '%s'" % [r[0], r[1]])
	var b := BikeSim.new(TrackData.make_flat())
	b.pos.y = 5; b.vel = Vector3(0, 10, -18); b.air_time = 0.5
	var got := [0, ""]
	b.scored.connect(func(p, l): got[0] += p; got[1] = l)
	b.lean = 1
	for i in 120 * 5:
		if b.pitch > TAU - 1.7: b.lean = 0
		b.step()
	bar("flip-telt", got[0] >= 350 and "Backflip" in got[1], "%d punten, '%s'" % [got[0], got[1]])
	bar("score-opgeteld", b.score == got[0], "sim-score %d" % b.score)

func t_honesty() -> void:
	# loose ground: a 40 degree slope cannot be climbed from a standstill
	var b := BikeSim.new(TrackData.make_flat(0.85))
	b.throttle = 1.0
	ride(b, 10)
	bar("steile-helling-geen-grip", b.pos.z > -25.0, "kwam %.0f m ver op 40 graden in 10 s (<25)" % -b.pos.z)
	# a fall on a cliff face respawns on gentle ground, away from the face
	var t := TrackData.load_baked()
	var steep := Vector3.ZERO
	for r in range(60, 140, 2):
		var p := Vector3(-450 + r, 0, -150)
		if t.slope(p.x, p.z) > 0.7: steep = p; break
	var c := BikeSim.new(t)
	c.place_free(steep, 0.0)
	c.crash("test")
	ride(c, 2.0)
	var sl := t.slope(c.pos.x, c.pos.z)
	bar("klif-respawn", steep != Vector3.ZERO and sl < 0.3 and not c.is_crashed, "van %.0f graden naar %.0f graden, %.0f m verderop" % [rad_to_deg(t.slope(steep.x, steep.z)), rad_to_deg(sl), Vector2(c.pos.x - steep.x, c.pos.z - steep.z).length()])
	# whips: held into the landing and straightened by the assist, no points; thrown and taken back, points
	for mode in [["vast", 9.0, false], ["losgelaten", 0.6, true]]:
		var w := BikeSim.new(TrackData.make_flat())
		w.pos.y = 1.0; w.vel = Vector3(0, 11.0, -14); w.contact = [true, true]
		var got := [0, ""]
		w.scored.connect(func(p, l): got[0] += p; got[1] = l)
		for i in 120 * 4:
			w.steer = 1.0 if w.air_time < mode[1] else 0.0
			w.step()
		bar("whip-" + mode[0], ("Whip" in got[1]) == mode[2] and not w.is_crashed, "%d punten '%s'" % [got[0], got[1]])

func t_big() -> void:
	var b := BikeSim.new(TrackData.make_flat())
	b.set_class("750")
	b.throttle = 1.0
	var t := 0.0
	while b.speed() < 27.8 and t < 20: b.step(); t += b.DT
	bar("750-0-100", t > 1.7 and t < 4.5 and not b.is_crashed, "%.2f s (1.7-4.5)" % t)
	ride(b, 9)
	bar("750-topsnelheid", b.speed() * 3.6 > 143 and b.speed() * 3.6 < 157, "%.0f km/u (143-157)" % (b.speed() * 3.6))
	bar("750-geen-looping", not b.is_crashed and b.respawns == 0 and absf(b.pitch) < 0.3, "pitch %.2f na vol gas" % b.pitch)
	b.throttle = 0; b.brake = 1
	var p := b.pos
	t = 0
	while b.speed() > 0.5 and t < 15: b.step(); t += b.DT
	bar("750-remweg", p.distance_to(b.pos) < 110 and b.respawns == 0, "%.0f m vanaf 150 km/u (<110)" % p.distance_to(b.pos))
	# the track is still rideable on the big bike
	var w := TrackData.load_baked()
	var r := BikeSim.new(w)
	r.set_class("750")
	var a := Autopilot.new()
	var i := 0
	while r.lap < 2 and i < 120 * 300:
		a.drive(r); r.step(); i += 1
	bar("750-ronden", r.lap == 2 and r.respawns <= 1, "2 ronden in %.0f s, laatste %.1f s, %d keer gevallen" % [r.time, r.last_lap, r.respawns])
	# mega ramp: straight off the start hill, full gas
	var m := BikeSim.new(w)
	m.set_class("750")
	m.place_free(Vector3(200, 0, 505), 0.0)
	m.throttle = 1.0
	var top := 0.0
	var air := [0.0]
	var why := [""]
	m.landed.connect(func(at, _q, _f): air[0] = maxf(air[0], at))
	m.crashed.connect(func(x): why[0] = x)
	for k in 120 * 14:
		m.step()
		top = maxf(top, m.pos.y)
		if m.pos.z < 200 or why[0] != "": break
	bar("megaschans", air[0] > 2.3 and top > 25.0 and why[0] == "", "%.1f s lucht, top %.0f m boven de startvlakte, val '%s', eind %.0f km/u" % [air[0], top, why[0], m.speed() * 3.6])
	# a short run-up (80 km/h) must still land; faster is kept out by the mound behind the plateau
	for boost in [-0.1]:
		var s := BikeSim.new(w)
		s.set_class("750")
		s.place_free(Vector3(200, 0, 505 + boost * 150.0), 0.0)
		s.throttle = 1.0
		var why2 := [""]
		var atk := [0.0]
		s.crashed.connect(func(x): why2[0] = x)
		for k in 120 * 14:
			s.step()
			if s.pos.z > 470 and s.pos.z < 472: atk[0] = s.speed() * 3.6
			if s.pos.z < 200 or why2[0] != "": break
		bar("megaschans-marge%+.0f" % (boost * 150), why2[0] == "", "%.0f km/u bij de schans, val '%s'" % [atk[0], why2[0]])
	# and the 250, which only reaches about 75 km/h, gets a short flight and a soft landing
	var q := BikeSim.new(w)
	q.place_free(Vector3(200, 0, 505), 0.0)
	q.throttle = 1.0
	var why3 := [""]
	var air3 := [0.0]
	q.crashed.connect(func(x): why3[0] = x)
	q.landed.connect(func(at, _qq, _f): air3[0] = maxf(air3[0], at))
	for k in 120 * 14:
		q.step()
		if q.pos.z < 200 or why3[0] != "": break
	bar("megaschans-250", why3[0] == "" and air3[0] > 1.0, "%.1f s lucht, val '%s'" % [air3[0], why3[0]])
