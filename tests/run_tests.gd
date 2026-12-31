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
	for m in ["speed", "turn", "rest", "deterministic", "laps", "fuzz", "preload", "landings", "flip", "cut", "respawn", "wheelie", "slam", "suspension", "jumps", "sloppy", "wide", "trees"]:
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
	var reach := t.trees.filter(func(q): return t.inside(q.origin, 14.0))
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
