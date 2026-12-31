extends Node3D
## Glue: input -> BikeSim (120 Hz) -> visuals, camera, sound, HUD.

const SAVE := "user://mxdirt.cfg"

var track: TrackData
var bike: BikeSim
var visual: BikeVisual
var cam: Camera3D
var hud: Hud
var cfg := ConfigFile.new()
var best := 0.0
var best_score := 0
var prev := [Vector3.ZERO, 0.0, 0.0]
var cam_yaw := 0.0
var cam_y := 0.0
var shake := 0.0
var paused := false
var auto: Autopilot = null   # only for automated screenshots
var world: World
var engine_p: AudioStreamPlayer      # kept for pause handling: the lowest layer
var layers: Array[AudioStreamPlayer] = []
var layer_rpm := [1800.0, 5500.0, 9500.0]
var dirt_p: AudioStreamPlayer
var wind_p: AudioStreamPlayer
var thud_p: AudioStreamPlayer
var rpm := 1800.0
var limiter_t := 0.0
var seen_lap := 0
var hint_step := 0

func _ready() -> void:
	get_tree().quit_on_go_back = false
	Engine.max_fps = 0
	track = TrackData.load_baked()
	world = World.new()
	add_child(world)
	var t0 := Time.get_ticks_msec()
	world.build(track)
	print("wereld gebouwd in %d ms, %d graspollen" % [Time.get_ticks_msec() - t0, world.get_meta("grass_count")])
	visual = BikeVisual.new()
	add_child(visual)
	cam = Camera3D.new()
	cam.far = 3000
	cam.near = 0.1
	add_child(cam)
	hud = Hud.new()
	add_child(hud)
	hud.controls.pause_pressed.connect(func(): set_paused(true))
	hud.controls.reset_pressed.connect(func(): bike.respawn(); _snap())
	hud.controls.trick.connect(func(n): bike.start_trick(n))
	hud.resume.connect(func(): set_paused(false))
	hud.restart.connect(func(): _new_ride(); set_paused(false))
	hud.setting.connect(func(k, v): _on_setting(k, v); if k == "bike": _engine_layers())
	hud.goto.connect(_goto)
	cfg.load(SAVE)
	best = cfg.get_value("track1", "best", 0.0)
	best_score = cfg.get_value("score", "best", 0)
	_new_ride()
	_sound()
	world.stream_now(bike.pos)
	var defaults := {"quality": "normaal", "bike": "750", "assist": 0.6, "sens": 1.0, "sound": true, "fps": true}
	for k in defaults:
		var v: Variant = cfg.get_value("settings", k, defaults[k])
		hud.show_setting(k, v)
		_apply(k, v)
	var safe := DisplayServer.get_display_safe_area()
	var scr := DisplayServer.screen_get_size()
	if OS.has_feature("mobile") and scr.x > 0:
		var sc := get_viewport().get_visible_rect().size.x / float(scr.x)
		hud.controls.inset.x = maxf(28.0, maxf(safe.position.x, scr.x - safe.end.x) * sc + 12.0)
	hud.hint_l.text = "Schuif links om te sturen, houd GAS vast"

func _new_ride() -> void:
	var a := bike.assist if bike else 0.6
	var kept := bike.score if bike else 0
	var cls := bike.bike_class if bike else "250"
	bike = BikeSim.new(track, track.count() - 16)
	bike.assist = a
	bike.score = kept
	bike.set_class(cls)
	seen_lap = 0
	bike.landed.connect(_on_landed)
	bike.crashed.connect(func(r):
		hud.say("Gevallen: " + r, 1.5, Color(1, 0.55, 0.4))
		shake = 0.5
		thud_p.play()
		Input.vibrate_handheld(180))
	bike.lap_voided.connect(func(): hud.say("Afgesneden: ronde telt niet", 2.2, Color(1, 0.55, 0.4)))
	bike.popped.connect(func(_p): hud.say("Preload!", 0.8, Color(1, 0.85, 0.3)))
	bike.scored.connect(func(pts, label):
		hud.points(pts, label)
		if bike.score > best_score:
			best_score = bike.score
			cfg.set_value("score", "best", best_score)
			cfg.save(SAVE))
	bike.trick_started.connect(func(n): hud.say(n.capitalize() + "!", 0.6, Color(1, 0.85, 0.3)))
	_snap()

func _snap() -> void:
	prev = [bike.pos, bike.yaw, bike.pitch]
	cam_yaw = bike.yaw
	cam_y = bike.pos.y

func _on_landed(air: float, q: float, flips: int) -> void:
	thud_p.volume_db = lerpf(-4, -14, q)
	thud_p.play()
	shake = (1.0 - q) * 0.25
	if q < 0.6: Input.vibrate_handheld(40)
	if flips > 0:
		hud.say("Backflip!" if flips == 1 else "%d flips!" % flips, 1.8, Color(1, 0.85, 0.3))
	elif air > 0.9:
		hud.say("%.1f s in de lucht%s" % [air, ", perfect geland" if q > 0.75 else ""], 1.4)

## Freeride spots. Headings: forward = (-sin yaw, 0, -cos yaw).
func _goto(where: String) -> void:
	match where:
		"baan": _new_ride()
		"fmx": bike.place_free(Vector3(-172, 0, 480), 0.0)
		"duinen": bike.place_free(Vector3(-470, 0, 300), PI / 2)
		"canyon": bike.place_free(Vector3(TrackData.wash_x(-130.0), 0, -130), PI)
		"berg": bike.place_free(Vector3(-120, 0, -460), atan2(-270.0, 140.0))
		"mega":
			bike.place_free(Vector3(200, 0, 505), 0.0)
			hud.say("Megaschans: vol gas vanaf hier" if bike.bike_class == "750" else "Megaschans: hier heb je de 750 voor nodig (menu Motor)", 3.0)
	_snap()
	set_paused(false)

func _on_setting(k: String, v: Variant) -> void:
	_apply(k, v)
	cfg.set_value("settings", k, v)
	cfg.save(SAVE)

func _apply(k: String, v: Variant) -> void:
	match k:
		"quality": world.set_quality(v)
		"bike": bike.set_class(v)
		"assist": bike.assist = v
		"sens": hud.controls.sensitivity = v
		"sound": AudioServer.set_bus_mute(0, not v)
		"fps": hud.fps_l.visible = v

func set_paused(on: bool) -> void:
	paused = on
	hud.open_menu(on)
	for l in layers: l.stream_paused = on
	dirt_p.stream_paused = on
	wind_p.stream_paused = on

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		if hud: set_paused(not paused)
	elif what == NOTIFICATION_APPLICATION_PAUSED or what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		if hud: set_paused(true)

func _loop(path: String) -> AudioStreamPlayer:
	var s: AudioStreamWAV = load(path)
	s.loop_mode = AudioStreamWAV.LOOP_FORWARD
	s.loop_end = int(s.get_length() * s.mix_rate)
	var p := AudioStreamPlayer.new()
	p.stream = s
	add_child(p)
	p.play()
	return p

func _sound() -> void:
	_engine_layers()
	dirt_p = _loop("res://audio/dirt.wav")
	dirt_p.volume_db = -60
	wind_p = _loop("res://audio/wind.wav")
	wind_p.volume_db = -60

## Three recordings of the engine (idle, mid, high) cross-faded by rpm, so no layer is ever
## pitched far from where it was made.
func _engine_layers() -> void:
	for l in layers: l.queue_free()
	layers.clear()
	for n in ["lo", "mid", "hi"]:
		var p := _loop("res://audio/engine%s_%s.wav" % [bike.bike_class, n])
		p.volume_db = -60
		layers.append(p)
	engine_p = layers[0]
	thud_p = AudioStreamPlayer.new()
	thud_p.stream = load("res://audio/thud.wav")
	add_child(thud_p)

func _physics_process(_dt: float) -> void:
	if paused: return
	prev = [bike.pos, bike.yaw, bike.pitch]
	var c := hud.controls
	bike.steer = c.steer
	bike.throttle = c.throttle
	bike.brake = c.brake
	bike.lean = c.lean
	var r := bike.respawns
	for i in 2:
		if auto: auto.drive(bike)
		bike.step()
	if bike.respawns != r: _snap()
	if bike.lap != seen_lap:
		seen_lap = bike.lap
		if best <= 0.0 or bike.last_lap < best:
			best = bike.last_lap
			cfg.set_value("track1", "best", best)
			cfg.save(SAVE)
			hud.say("Beste ronde: " + Hud.clock(best), 2.5, Color(1, 0.85, 0.3))
		else:
			hud.say("Ronde: " + Hud.clock(bike.last_lap), 2.0)

func _process(dt: float) -> void:
	if not paused:
		var f := Engine.get_physics_interpolation_fraction()
		var p: Vector3 = (prev[0] as Vector3).lerp(bike.pos, f)
		var yaw := lerp_angle(prev[1], bike.yaw, f)
		visual.pose(bike, p, yaw, lerp_angle(prev[2], bike.pitch, f))
		_camera(p, dt)
		_engine_note(dt)
		world.update(bike.pos)
	visual.dust.speed_scale = 0.0 if paused else 1.0
	hud.refresh(bike, best, dt)
	hud.score_l.text = "Punten %d   beste %d   motor %s" % [bike.score, best_score, bike.bike_class]
	_hints()

func _camera(p: Vector3, dt: float) -> void:
	var v := bike.speed()
	var want := bike.yaw
	if v > 4.0 and not bike.is_crashed: want = lerp_angle(bike.yaw, atan2(-bike.vel.x, -bike.vel.z), 0.6)
	if not bike.is_crashed: cam_yaw = lerp_angle(cam_yaw, want, 1.0 - exp(-dt * 6.5))
	cam_y = lerpf(cam_y, p.y, 1.0 - exp(-dt * 9.0))
	cam_y = clampf(cam_y, p.y - 1.3, p.y + 1.6)
	var back := Vector3(sin(cam_yaw), 0, cos(cam_yaw))
	var at := Vector3(p.x, cam_y, p.z) + back * (4.1 + v * 0.045) + Vector3(0, 1.55, 0)
	at.y = maxf(at.y, track.height(at.x, at.z) + 0.7)
	# on a steep climb keep the camera above the slope behind the bike
	at.y = maxf(at.y, track.height(at.x + back.x * 2.0, at.z + back.z * 2.0) + 0.9)
	shake = maxf(shake - dt, 0.0)
	at += Vector3(randf() - 0.5, randf() - 0.5, randf() - 0.5) * shake * 0.6
	cam.position = at
	cam.look_at(Vector3(p.x, lerpf(cam_y, p.y, 0.5) + 0.65, p.z) - back * 2.5)
	cam.rotate_object_local(Vector3.BACK, -bike.roll * 0.10)
	cam.fov = lerpf(cam.fov, minf(62.0 + v * 0.75, 88.0), 1.0 - exp(-dt * 4.0))

## Gearbox feel: rpm climbs through each gear, drops at the shift, screams on the limiter in
## the air or with wheelspin; the wind grows with the square of the speed.
func _engine_note(dt: float) -> void:
	var v := bike.speed()
	var gears := 5 if bike.bike_class == "250" else 6
	var gw := bike.VMAX / (gears - 0.5)
	var gear := clampi(int(v / gw), 0, gears - 1)
	var frac := clampf((v - gear * gw) / gw, 0.0, 1.0)
	var to := 2400.0 + 7000.0 * frac
	if v < 2.5: to = 1800.0 + bike.throttle * 3500.0
	to += bike.wheelspin * 2500.0
	if not bike.contact[1] and bike.throttle > 0.1: to = 10200.0
	if bike.throttle < 0.1 and v > 2.5: to -= 600.0
	rpm = lerpf(rpm, to, 1.0 - exp(-dt * (10.0 if to > rpm else 7.0)))
	# rev limiter: the spark cuts out eight times a second past the red line
	limiter_t += dt
	var cut := rpm > 9900.0 and fmod(limiter_t, 0.125) < 0.05
	var lr := log(clampf(rpm, 1200.0, 11000.0))
	for i in layers.size():
		var ref: float = layer_rpm[i]
		var d := absf(lr - log(ref))
		var w := clampf(1.0 - d / 0.62, 0.0, 1.0)
		layers[i].pitch_scale = clampf(rpm / ref, 0.5, 1.9)
		var vol := lerpf(0.35, 1.0, bike.throttle) * w * (0.25 if cut else 1.0)
		layers[i].volume_db = linear_to_db(maxf(vol * 0.9, 0.001)) - 4.0
	wind_p.volume_db = linear_to_db(maxf(0.6 * pow(clampf(v / 42.0, 0.0, 1.0), 2.0), 0.001))
	wind_p.pitch_scale = 0.8 + v / 60.0
	var rub := clampf(absf(bike.slip) / 5.0 + v / 60.0, 0, 1) if bike.grounded() else 0.0
	dirt_p.volume_db = lerpf(dirt_p.volume_db, linear_to_db(maxf(rub * 0.35, 0.001)), 1.0 - exp(-dt * 12.0))

func _hints() -> void:
	if hint_step == 0 and bike.time > 9.0:
		hint_step = 1
		hud.hint_l.text = "Sprong: veeg GAS omlaag en laat op de top weer los"
	elif hint_step == 1 and bike.time > 24.0:
		hint_step = 2
		hud.hint_l.text = "In de lucht: omlaag is neus omhoog, omhoog is neus omlaag"
	elif hint_step == 2 and bike.time > 36.0:
		hint_step = 3
		hud.hint_l.text = "Trucs in de lucht: veeg snel op GAS naar rechts (Superman) of links (Heelclicker), dubbeltik voor No-hander"
	elif hint_step == 3 and bike.time > 52.0:
		hint_step = 4
		hud.hint_l.text = ""
