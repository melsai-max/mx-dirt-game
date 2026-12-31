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
	for m in ["speed", "turn", "rest", "deterministic", "laps", "fuzz", "preload", "landings", "flip", "cut", "respawn"]:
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
	bar("remweg", p.distance_to(b.pos) < 38 and b.respawns == 0, "%.1f m (<38)" % p.distance_to(b.pos))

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
		bar("bocht%+d" % s, r < 14 and signf(wrapf(b.yaw - y, -PI, PI)) == -s, "straal %.1f m bij %.0f km/u (<14)" % [r, b.speed() * 3.6])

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
	bar("te-hard", _drop(0.0, 0.0, -18.0) == 1, "valt")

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
