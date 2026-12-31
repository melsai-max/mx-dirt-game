class_name BikeSim
extends RefCounted
## Deterministic motocross bike. No engine physics: a body in the plane of travel
## (position, velocity, yaw, pitch) on two sprung wheels, with lean and whip on top.
## Same inputs -> same ride, bit for bit. All tuning lives in the constants below.

signal landed(air_time: float, quality: float, flips: int)
signal crashed(reason: String)
signal popped(power: float)
signal lap_voided
signal scored(points: int, label: String)
signal trick_started(name: String)

## Tricks: name -> [points, seconds]. The rider needs the whole duration to get back on.
const TRICKS := {"superman": [300, 1.0], "heelclicker": [350, 1.1], "nohander": [200, 0.8], "nacnac": [300, 1.0], "cancan": [320, 1.0]}
const TRICK_OUT := 0.25
const TRICK_BACK := 0.3

const DT := 1.0 / 120.0
const G := 12.5
const MASS := 220.0
const INERTIA := 62.0
const FRONT := 0.74
const REAR := -0.68
const HIP := -0.15        # suspension mount relative to centre of mass
const SUSP := 0.42        # mount to wheel centre, fully extended
const TRAVEL := 0.32
const R := 0.34
const SPRING := 12500.0
const DAMP_IN := 1500.0
const DAMP_OUT := 2100.0
const BUMP := 85000.0
## Engine and top speed are per class; everything else is shared. See set_class().
var ENGINE := 2600.0
var VMAX := 27.5
var bike_class := "250"
## engine force, top speed, how much of the drive lifts the front (a big bike is ridden further forward)
const CLASSES := {"250": [2600.0, 27.5, 0.5, 19.0], "750": [6000.0, 46.0, 0.2, 23.0]}
var wheelie_k := 0.55
var hard_landing := 19.0    # m/s into the ground that breaks the landing; the 750 carries more suspension
const BRAKE_ACC := 13.0
const GRIP := 1.12
const TURN_R := 4.2
const AIR_PITCH := 8.0
const POP := 3.0
const CRASH_TIME := 1.6
const HARD_LANDING := 19.0
const OFF_TRACK := 22.0     # further out than this, progress waits until the rider is back

var track: TrackData
# inputs, -1..1 / 0..1
var steer := 0.0
var throttle := 0.0
var brake := 0.0
var lean := 0.0           # + = weight back (nose up), - = forward
var assist := 0.6         # 0..1
# state
var pos: Vector3
var vel: Vector3
var yaw := 0.0
var yaw_rate := 0.0
var pitch := 0.0
var pitch_rate := 0.0
var roll := 0.0           # + = leaning right
var whip := 0.0
var steer_s := 0.0
var lean_s := 0.0
var comp := [0.0, 0.0]    # front, rear suspension travel used
var contact := [false, false]
var spin := [0.0, 0.0]
var slip := 0.0           # sideways speed of the tyres
var wheelspin := 0.0
var charge := 0.0
var release_t := 0.0
var release_power := 0.0
var pop_done := false
var air_time := 0.0
var air_pitch0 := 0.0
var is_crashed := false
var crash_t := 0.0
var respawns := 0
var idx := 0
var progress := 0.0       # metres ridden along the track since the start line
var lap := 0
var lap_time := 0.0
var last_lap := 0.0
var lap_valid := true
var off_steps := 0
var safe: Array = []        # recent upright spots on the ground: [pos, yaw]
var safe_t := 0.0
var free_mode := false      # true when riding away from the track: no laps, respawn in place
var trick := ""
var trick_t := 0.0
var trick_amount := 0.0     # 0 = on the bike, 1 = full pose; visuals blend on this
var air_tricks: Array = []
var max_whip := 0.0
var whip_entry := 1.0       # how crooked the bike was when the landing assist took over
var in_assist := false
var trick_dur := 1.0
var land_slope := 0.0       # slope of the ground where this flight will touch down, along the travel
var land_in := 9.0          # seconds until then
var look_t := 0
var last_turned := 0.0
var score := 0
var time := 0.0

func _init(t: TrackData, start_idx := 0) -> void:
	track = t
	place(start_idx)

func place(i: int) -> void:
	idx = posmod(i, track.count())
	var c := track.center[idx]
	var d := track.dir_at(idx)
	yaw = atan2(-d.x, -d.z)
	var a := c + d * FRONT
	var b := c + d * REAR
	pitch = atan2(track.height(a.x, a.z) - track.height(b.x, b.z), FRONT - REAR)
	pos = Vector3(c.x, track.height(c.x, c.z) + 0.95, c.z)
	vel = Vector3.ZERO
	yaw_rate = 0; pitch_rate = 0; roll = 0; whip = 0; steer_s = 0; lean_s = 0
	charge = 0; release_t = 0; air_time = 0; is_crashed = false; slip = 0; wheelspin = 0
	comp = [0.0, 0.0]
	contact = [false, false]

func right() -> Vector3:
	return Vector3(cos(yaw), 0, -sin(yaw))

func forward() -> Vector3:
	return Vector3(-sin(yaw) * cos(pitch), sin(pitch), -cos(yaw) * cos(pitch))

func up() -> Vector3:
	return right().cross(forward())

func speed() -> float:
	return vel.length()

func grounded() -> bool:
	return contact[0] or contact[1]

func set_class(c: String) -> void:
	if not CLASSES.has(c): return
	bike_class = c
	ENGINE = CLASSES[c][0]
	VMAX = CLASSES[c][1]
	wheelie_k = CLASSES[c][2]
	hard_landing = CLASSES[c][3]

## Upright at p, facing yaw, standing still.
func place_free(p: Vector3, y: float) -> void:
	yaw = y
	var d := Vector3(-sin(y), 0, -cos(y))
	var a := p + d * FRONT
	var b := p + d * REAR
	pitch = atan2(track.height(a.x, a.z) - track.height(b.x, b.z), FRONT - REAR)
	pos = Vector3(p.x, track.height(p.x, p.z) + 0.95, p.z)
	vel = Vector3.ZERO
	yaw_rate = 0; pitch_rate = 0; roll = 0; whip = 0; steer_s = 0; lean_s = 0
	charge = 0; release_t = 0; air_time = 0; is_crashed = false; slip = 0; wheelspin = 0
	comp = [0.0, 0.0]
	contact = [false, false]
	trick = ""; trick_t = 0.0; trick_amount = 0.0
	air_tricks.clear(); max_whip = 0.0
	lap_time = 0.0
	safe.clear()
	if track.has_world:
		idx = track.nearest(pos)
		free_mode = track.patch_at(pos.x, pos.z) != 0

func _record_safe() -> void:
	safe_t += DT
	if safe_t < 0.5: return
	safe_t = 0.0
	if not grounded() or is_crashed or absf(pitch) > 0.4 or absf(roll) > 0.6: return
	if track.slope(pos.x, pos.z) > 0.3 or _blocked(pos): return
	safe.append([pos, yaw])
	if safe.size() > 6: safe.pop_front()

func _blocked(p: Vector3) -> bool:
	for o in track.obstacles_near(p):
		if o.z > 0.0 and Vector2(p.x - o.x, p.z - o.y).length() < o.z + 1.0: return true
	return false

## Nearest gentle, clear ground within 40 m, facing downhill: a fall on a face never puts you
## back on the face.
func _sane_spot(from: Vector3) -> Array:
	var best := from
	var found := track.slope(from.x, from.z) < 0.3 and not _blocked(from)
	if not found:
		for r in [6.0, 12.0, 20.0, 30.0, 40.0]:
			for k in 8:
				var a := TAU * k / 8.0
				var p := from + Vector3(cos(a) * r, 0, sin(a) * r)
				if track.inside(p) and track.slope(p.x, p.z) < 0.3 and not _blocked(p):
					best = p
					found = true
					break
			if found: break
	var n := track.normal(best.x, best.z)
	var down := Vector3(n.x, 0, n.z)
	var y := yaw
	if down.length() > 0.05: y = atan2(-down.x, -down.z)
	return [best, y]

func respawn() -> void:
	respawns += 1
	if free_mode or (track.has_world and track.patch_at(pos.x, pos.z) != 0):
		# a spot from about two seconds ago, so you do not come back on the edge you fell off;
		# with no such spot, the nearest gentle ground
		var s: Array = safe[maxi(safe.size() - 4, 0)] if not safe.is_empty() else _sane_spot(pos)
		if track.slope(s[0].x, s[0].z) > 0.3 or _blocked(s[0]): s = _sane_spot(s[0])
		place_free(s[0], s[1])
		safe.append(s)
		return
	var back := idx
	# restart before an obstacle, never on top of one
	for f in track.features:
		var into := posmod(idx - int(f.start), track.count())
		if into < 90:
			back = f.start - 40
			break
	var before := idx
	place(back)
	progress -= posmod(before - idx, track.count()) * track.spacing

func crash(reason: String) -> void:
	if is_crashed: return
	is_crashed = true
	trick = ""
	trick_amount = 0.0
	crash_t = 0
	pitch_rate = clampf(pitch_rate + (3.0 if pitch_rate >= 0 else -3.0), -7, 7)
	crashed.emit(reason)

## Where this flight ends and how the ground lies there, along the direction of travel.
func _look_ahead() -> void:
	land_in = air_left()
	var t := land_in
	var px := pos.x + vel.x * t
	var pz := pos.z + vel.z * t
	var f := Vector2(vel.x, vel.z)
	if f.length() < 1.0: f = Vector2(-sin(yaw), -cos(yaw))
	f = f.normalized() * 0.7
	land_slope = atan2(track.height(px + f.x, pz + f.y) - track.height(px - f.x, pz - f.y), 1.4)

## Seconds until the wheels meet the ground ahead, on the current flight path.
func air_left() -> float:
	var t := 0.0
	for i in 150:
		t += 1.0 / 30.0
		var hy := pos.y + vel.y * t - 0.5 * G * t * t
		if hy <= track.height(pos.x + vel.x * t, pos.z + vel.z * t) + 0.85: return t
	return 5.0

## Only in the air, only when the rider is back on the bike, and only when the trick fits in the
## flight that is left: a short flight gets a shorter pose, a very short one gets nothing.
func start_trick(name: String) -> bool:
	if grounded() or is_crashed or trick != "" or not TRICKS.has(name) or air_time < 0.1: return false
	var left := air_left() - 0.12
	var dur: float = TRICKS[name][1]
	if left < 0.6: return false
	trick_dur = minf(dur, left)
	trick = name
	trick_t = 0.0
	trick_started.emit(name)
	return true

func _trick_step() -> void:
	if trick == "": return
	trick_t += DT
	var dur := trick_dur
	if trick_t < TRICK_OUT: trick_amount = trick_t / TRICK_OUT
	elif trick_t < dur - TRICK_BACK: trick_amount = 1.0
	elif trick_t < dur: trick_amount = (dur - trick_t) / TRICK_BACK
	else:
		trick_amount = 0.0
		air_tricks.append(trick)
		trick = ""

## Points for one jump, after a clean landing.
func _score_jump(q: float, flips: int, air: float) -> void:
	var total := 0.0
	var labels := []
	for t in air_tricks:
		total += TRICKS[t][0]
		labels.append(t.capitalize())
	if flips > 0:
		total += 500 * flips
		labels.append(("Backflip" if last_turned > 0 else "Frontflip") + ("" if flips == 1 else " x%d" % flips))
	# a whip only counts when the rider threw it and straightened it: the assist may not do the work
	if max_whip > 0.7 and whip_entry < 0.35 and air > 0.6:
		total += 150
		labels.append("Whip")
	if total <= 0.0: return
	var n := labels.size()
	total += 60.0 * air
	total *= (1.0 + 0.25 * (n - 1)) * (0.7 + 0.3 * q)
	var pts := int(round(total / 10.0)) * 10
	score += pts
	scored.emit(pts, " + ".join(labels) + (" x%.2f" % (1.0 + 0.25 * (n - 1)) if n > 1 else ""))

## One 1/120 s step.
func step() -> void:
	time += DT
	lap_time += DT
	if is_crashed:
		_step_crashed()
		return
	steer_s = move_toward(steer_s, clampf(steer, -1, 1), DT * 6.0)
	lean_s = move_toward(lean_s, clampf(lean, -1, 1), DT * 9.0)
	var rt := right()
	var fw := forward()
	var u := rt.cross(fw)
	var was_air := not grounded()
	var acc := Vector3(0, -G, 0)
	var torque := 0.0
	var load_n := 0.0
	var n_avg := Vector3.ZERO
	var rear_n := 0.0
	var rear_c := Vector3.ZERO
	var rear_nrm := Vector3.UP
	for i in 2:
		var off := FRONT if i == 0 else REAR
		var c := pos + fw * off + u * (HIP - SUSP)
		var n := track.normal(c.x, c.z)
		var depth := R - (c.y - track.height(c.x, c.z)) * n.y
		var align := n.dot(u)
		contact[i] = depth > 0.0 and align > 0.25
		if not contact[i]:
			comp[i] = move_toward(comp[i], 0.0, DT * 3.0)
			continue
		var x := depth / maxf(align, 0.4)
		comp[i] = clampf(x, 0.0, TRAVEL)
		var arm := c - pos
		var v_pt := vel + rt.cross(arm) * pitch_rate
		var closing := -v_pt.dot(n)
		var f := SPRING * x + (DAMP_IN if closing > 0.0 else DAMP_OUT) * closing
		if x > TRAVEL: f += BUMP * (x - TRAVEL)
		# a tyre and spring pass about six g; past that the wheel bottoms and _unstick holds the line
		f = clampf(f, 0.0, MASS * G * 6.0)
		acc += n * (f / MASS)
		torque += rt.dot(arm.cross(n * f))
		load_n += f
		n_avg += n * maxf(f, 1.0)
		if i == 1:
			rear_n = f
			rear_c = arm - n * R
			rear_nrm = n
	var g_now := grounded()
	if g_now and was_air and air_time > 0.2:
		if _land(n_avg.normalized(), fw): return
	wheelspin = move_toward(wheelspin, 0.0, DT * 3.0)
	if g_now:
		n_avg = n_avg.normalized()
		var sf := track.surface(pos.x, pos.z)
		var grip := GRIP * sf.x
		var ld := clampf(load_n / (MASS * G), 0.0, 2.0)
		var t := (fw - n_avg * fw.dot(n_avg)).normalized()
		var v := vel.dot(t)
		# engine through the rear tyre
		if contact[1] and throttle > 0.0:
			var tr := (fw - rear_nrm * fw.dot(rear_nrm)).normalized()
			var want := throttle * ENGINE * clampf(1.0 - pow(maxf(v, 0.0) / VMAX, 2.2), 0.0, 1.0)
			var maxf_ := rear_n * grip * 1.25 + 350.0
			if want > maxf_: wheelspin = minf(wheelspin + DT * 8.0, 1.0)
			var f := minf(want, maxf_)
			acc += tr * (f / MASS)
			torque += rt.dot(rear_c.cross(tr * f)) * wheelie_k
		if brake > 0.0:
			var b := minf(BRAKE_ACC * brake * grip * minf(ld, 1.2), absf(v) / DT)
			acc -= t * b * signf(v)
			if contact[0]: torque -= b * MASS * 0.18 * signf(v)
		acc -= t * (v * sf.y + 0.0018 * v * absf(v))
		# steering: tight at walking pace, grip limited at speed; banking adds to it
		var bankg := absf(n_avg.dot(rt)) * G
		var lat_max := G * grip * maxf(ld, 0.35) + bankg
		var lim := minf(absf(v) / TURN_R, (G * grip * 0.95 + bankg) / maxf(absf(v), 1.0))
		var slide := 1.0 + 0.22 * throttle * absf(steer_s)
		var bite := 1.0 if contact[0] else 0.45
		yaw_rate = lerpf(yaw_rate, -steer_s * lim * slide * bite * signf(v), 1.0 - exp(-DT * 9.0))
		var rs := (rt - n_avg * rt.dot(n_avg)).normalized()
		slip = vel.dot(rs)
		acc += rs * clampf(-slip * 16.0, -lat_max, lat_max)
		var lean_to := atan2(-yaw_rate * v, G) * 0.9
		roll = lerpf(roll, clampf(lean_to, -0.95, 0.95), 1.0 - exp(-DT * 9.0))
		whip = lerpf(whip, 0.0, 1.0 - exp(-DT * 10.0))
		# body weight, and a helping hand against looping out / going over the bars
		torque += lean_s * MASS * G * 0.34
		var rel := wrapf(pitch - asin(clampf(t.y, -1, 1)), -PI, PI)
		if contact[0] != contact[1]:
			var over := maxf(absf(rel) - 0.35, 0.0) * signf(rel)
			torque -= (over * 5200.0 + rel * 500.0 + pitch_rate * 190.0) * (0.45 + assist * 0.8)
		_preload_ground()
		air_time = 0.0
		air_pitch0 = pitch
		pop_done = false
		air_tricks.clear()
		max_whip = 0.0
		whip_entry = 1.0
		in_assist = false
		land_in = 9.0
		land_slope = 0.0
		look_t = 5
	else:
		air_time += DT
		slip = 0
		_preload_air()
		yaw_rate *= exp(-DT * 1.2)
		var pr := lean_s * AIR_PITCH + throttle * 0.5 - brake * 1.4
		# the nose follows the flight path; fades out as the rider takes over, so a thumb
		# that sags a little does not switch it off
		var help := assist * (1.0 - smoothstep(0.2, 0.75, absf(lean_s)))
		if help > 0.0:
			# the nose follows the flight path, and as the ground nears it turns to the slope it will meet
			look_t += 1
			if look_t % 6 == 0: _look_ahead()
			var path := atan2(vel.y, maxf(Vector2(vel.x, vel.z).length(), 3.0)) * 0.85
			var w := clampf(1.0 - (land_in - 0.15) / 0.6, 0.0, 1.0)
			var aim := lerp_angle(path, land_slope, w)
			pr += (wrapf(aim - pitch, -PI, PI) * 11.0 - pitch_rate * 3.5) * help
		pitch_rate += pr * DT
		pitch_rate *= exp(-DT * 1.7)
		var whip_to := steer_s * 1.05
		var whip_rate := 3.2 if absf(steer_s) > 0.1 else 6.5
		if vel.y < 0.0 and pos.y - track.height(pos.x, pos.z) - 0.9 < -vel.y * 0.4:
			if not in_assist:
				in_assist = true
				whip_entry = absf(whip)
			whip_to *= 1.0 - assist   # assist straightens the bike just before touchdown
			whip_rate = lerpf(whip_rate, 9.0, assist)
		whip = lerpf(whip, whip_to, 1.0 - exp(-DT * whip_rate))
		roll = lerpf(roll, 0.0, 1.0 - exp(-DT * 4.0))
		acc -= vel * 0.012
		_trick_step()
		max_whip = maxf(max_whip, absf(whip))
	vel += acc * DT
	pitch_rate = clampf(pitch_rate + torque / INERTIA * DT, -9.0, 9.0)
	if g_now: pitch_rate *= exp(-DT * 2.5)
	pos += vel * DT
	pitch += pitch_rate * DT
	yaw = wrapf(yaw + yaw_rate * DT, -PI, PI)
	_unstick()
	_obstacles()
	if is_crashed: return
	_record_safe()
	var vf := vel.dot(forward())
	spin[0] += vf / R * DT
	spin[1] += (vf + wheelspin * 14.0) / R * DT
	var head := pos + up() * 0.85
	if head.y < track.height(head.x, head.z) + 0.05: crash("over de kop")
	_progress()

func _preload_ground() -> void:
	release_t = maxf(release_t - DT, 0.0)
	if lean_s > 0.4:
		charge = minf(charge + DT / 0.32, 1.0)
	elif charge > 0.0:
		if charge > 0.25:
			release_t = 0.28
			release_power = charge
		charge = 0.0

func _preload_air() -> void:
	# released just before leaving the lip, or just after: both count
	if pop_done: return
	if air_time > 0.14:
		pop_done = true
		charge = 0.0
		release_t = 0.0
		return
	if charge > 0.25 and lean_s < 0.4:
		release_t = 0.28
		release_power = charge
	if release_t > 0.0 and air_time > 0.03 and vel.y > 1.0:
		vel.y += POP * release_power
		pop_done = true
		charge = 0.0
		release_t = 0.0
		popped.emit(release_power)

## Returns true when the landing is a crash.
func _land(n: Vector3, fw: Vector3) -> bool:
	var flat := Vector3(-sin(yaw), 0, -cos(yaw))
	var slope := atan2(-(n.x * flat.x + n.z * flat.z), n.y)
	var diff := wrapf(pitch - slope, -PI, PI)
	var hit := -vel.dot(n)
	var turned := pitch - air_pitch0
	var flips := int(round(absf(turned) / TAU)) if absf(turned) > 4.5 else 0
	last_turned = turned
	pitch = slope + diff
	# a pose that is still going out snaps back; one that is out, or on its way back, is a fall
	if trick != "" and trick_amount > 0.35 and trick_t >= TRICK_OUT: crash("te laat terug van de " + trick); return true
	trick = ""
	trick_amount = 0.0
	if diff < -0.75: crash("neus in de grond"); return true
	if diff > 1.1: crash("te ver achterover"); return true
	if absf(whip) > 0.8: crash("dwars geland"); return true
	if hit > hard_landing: crash("te hard geland"); return true
	var q := clampf(1.0 - absf(diff) / 0.75 * 0.6 - absf(whip) * 0.6 - maxf(hit - 4.0, 0.0) / 14.0, 0.0, 1.0)
	vel *= lerpf(0.80, 1.0, clampf(q * 1.5, 0.0, 1.0))
	vel += flat * 1.5 * smoothstep(0.7, 1.0, q)   # a clean landing carries speed
	if air_time > 0.35: landed.emit(air_time, q, flips)
	_score_jump(q, flips, air_time)
	return false

## Suspension out of travel: the wheel stops at the ground, it never goes through.
func _unstick() -> void:
	var fw := forward()
	var u := up()
	for i in 2:
		var c := pos + fw * (FRONT if i == 0 else REAR) + u * (HIP - SUSP + TRAVEL + 0.06)
		var n := track.normal(c.x, c.z)
		var pen := R - (c.y - track.height(c.x, c.z)) * n.y
		if pen > 0.0:
			pos += n * pen
			var vn := vel.dot(n)
			if vn < 0.0: vel -= n * vn
	var floor_y := track.height(pos.x, pos.z) + 0.3
	if pos.y < floor_y:
		pos.y = floor_y
		vel.y = maxf(vel.y, 0.0)

func _step_crashed() -> void:
	crash_t += DT
	vel.y -= G * DT
	pos += vel * DT
	pitch += pitch_rate * DT
	roll = lerpf(roll, 1.35, DT * 4.0)
	if not track.inside(pos, 1.0): vel = Vector3(0, vel.y, 0)
	var h := track.height(pos.x, pos.z) + 0.45
	if pos.y < h:
		pos.y = h
		var n := track.normal(pos.x, pos.z)
		var vn := vel.dot(n)
		if vn < 0.0: vel -= n * vn * 1.25
		vel *= exp(-DT * 3.5)
		pitch_rate *= exp(-DT * 4.0)
	contact = [false, false]
	if crash_t > CRASH_TIME: respawn()

## Trees stop you, foam blocks only slow you down.
func _obstacles() -> void:
	for o in track.obstacles_near(pos):
		var d := Vector2(pos.x - o.x, pos.z - o.y)
		var r: float = absf(o.z)
		if d.length_squared() > r * r: continue
		var above := pos.y - track.height(pos.x, pos.z)
		if o.z > 0.0:
			if above > 7.0: continue
			var n := d.normalized()
			var v_in := -(vel.x * n.x + vel.z * n.y)
			if v_in > 5.0: crash("tegen een boom")
			pos.x = o.x + n.x * r
			pos.z = o.y + n.y * r
			if v_in > 0.0: vel += Vector3(n.x, 0, n.y) * v_in
		elif above < 1.3:
			vel *= exp(-DT * 5.0)

func _progress() -> void:
	if not track.inside(pos):
		respawn()
		return
	if track.has_world:
		var on_patch := track.patch_at(pos.x, pos.z) == 0
		if free_mode and on_patch:
			off_steps += 1
			if off_steps % 12 == 0 and track.dist2_to(track.nearest(pos), pos) < 10.0 * 10.0:
				# back on the track: pick the lap up from here, no credit for the detour
				free_mode = false
				idx = track.nearest(pos)
				lap_valid = false
				lap_time = 0.0
				progress = lap * track.count() * track.spacing
		elif not free_mode and not on_patch:
			free_mode = true
			lap_valid = false
			lap_time = 0.0
		if free_mode: return
	var n := track.count()
	# Follow the leg we are on, even when running wide. Only when really away from it does
	# progress wait, and then the rider must be back ON the track before it moves again.
	var ni := track.nearest_local(pos, idx)
	if track.dist2_to(ni, pos) > OFF_TRACK * OFF_TRACK:
		off_steps += 1
		if off_steps % 12 != 0: return
		ni = track.nearest(pos)
		if track.dist2_to(ni, pos) > 7.0 * 7.0: return
	off_steps = 0
	var d := posmod(ni - idx + n / 2, n) - n / 2
	if d > 40 and lap_valid:
		lap_valid = false                  # cut across the infield
		lap_voided.emit()
	var crossed := d > 0 and ni < idx
	idx = ni
	progress += d * track.spacing
	if crossed:
		if lap_valid and progress > (lap + 0.9) * n * track.spacing:
			lap += 1
			last_lap = lap_time
		else:
			progress = lap * n * track.spacing
		lap_time = 0.0
		lap_valid = true

func state_hash() -> int:
	return hash([pos, vel, yaw, pitch, pitch_rate, roll, whip, comp, idx, lap, respawns])
