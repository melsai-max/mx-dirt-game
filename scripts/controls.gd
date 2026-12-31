class_name TouchControls
extends Control
## Left thumb: slide sideways to steer. Right thumb: press gas or brake, and slide the
## same thumb down/up to shift the rider's weight. Touching the empty right half only
## shifts weight. Gamepad and keyboard work too.

signal pause_pressed
signal reset_pressed
signal trick(name: String)

const STEER_RANGE := 95.0
const LEAN_RANGE := 92.0
const LEAN_DEAD := 0.3
const SWIPE := 55.0
const SWIPE_WINDOW := 0.16   # seconds of game time
const SETTLE := 0.12
var clock := 0.0             # game time: gestures are judged on frames, not on the wall clock
var last_tap := -10.0
const GAS_R := 92.0
const BRAKE_R := 66.0

var steer := 0.0
var throttle := 0.0
var brake := 0.0
var lean := 0.0
var sensitivity := 1.0
var active := true
var used_touch := false
var left_id := -1
var rights := {}         # finger -> {at, now, kind: gas|brake|lean}
var left_at := Vector2.ZERO
var left_now := Vector2.ZERO
var inset := Vector2(28, 0)

func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	mouse_filter = MOUSE_FILTER_IGNORE

func gas_pos() -> Vector2: return Vector2(size.x - inset.x - 130, size.y - 140)
func brake_pos() -> Vector2: return Vector2(size.x - inset.x - 318, size.y - 104)
func pause_pos() -> Vector2: return Vector2(size.x - inset.x - 42, 46)
func reset_pos() -> Vector2: return Vector2(size.x - inset.x - 122, 46)

func release_all() -> void:
	left_id = -1
	rights.clear()

func _input(e: InputEvent) -> void:
	if not active: return
	if e is InputEventScreenTouch:
		var p: Vector2 = get_global_transform_with_canvas().affine_inverse() * e.position
		if e.pressed:
			used_touch = true
			if p.distance_to(pause_pos()) < 40: pause_pressed.emit(); return
			if p.distance_to(reset_pos()) < 40: reset_pressed.emit(); return
			if p.x < size.x * 0.45:
				if left_id < 0:
					left_id = e.index; left_at = p; left_now = p
			else:
				rights[e.index] = {"at": p, "now": p, "kind": _kind(p), "t": clock, "moved": 0.0, "swiped": false, "hist": [], "switched": false}
		else:
			if e.index == left_id: left_id = -1
			if rights.has(e.index):
				var r: Dictionary = rights[e.index]
				# two quick taps on the gas: no-hander (a single tap is a throttle blip)
				if r.kind == "gas" and clock - r.t < 0.22 and r.moved < 15.0 and not r.switched:
					if clock - last_tap < 0.38: trick.emit("nohander"); last_tap = -10.0
					else: last_tap = clock
				rights.erase(e.index)
	elif e is InputEventScreenDrag:
		var p: Vector2 = get_global_transform_with_canvas().affine_inverse() * e.position
		if e.index == left_id:
			left_now = p
			# the anchor follows a thumb that slides too far, so turning back is instant
			var d := left_now.x - left_at.x
			if absf(d) > STEER_RANGE: left_at.x = left_now.x - signf(d) * STEER_RANGE
		if rights.has(e.index):
			var r: Dictionary = rights[e.index]
			r.now = p
			r.moved = maxf(r.moved, p.distance_to(r.at))
			var now := clock
			# sliding onto the other pedal switches to it; that slide is never a trick
			if r.kind != "brake" and p.distance_to(brake_pos()) < BRAKE_R:
				r.kind = "brake"; r.at = p; r.switched = true; r.hist = []
			elif r.kind != "gas" and p.distance_to(gas_pos()) < GAS_R:
				r.kind = "gas"; r.at = p; r.switched = true; r.hist = []
			# a sideways flick of the gas thumb is a trick: judged on the last 160 ms, not on where the
			# thumb first landed, so a drifting or settling thumb never fires one
			var h: Array = r.hist
			h.append([now, p])
			# only the last 160 ms count, and nothing from before the thumb had settled
			while h.size() > 1 and (now - h[0][0] > SWIPE_WINDOW or h[0][0] < r.t + SETTLE): h.pop_front()
			var dx: float = p.x - h[0][1].x
			var dy: float = p.y - h[0][1].y
			if r.kind == "gas" and now - r.t > SETTLE:
				if not r.swiped and absf(dx) > SWIPE and absf(dx) > 1.5 * absf(dy):
					r.swiped = true
					trick.emit("superman" if dx > 0.0 else "heelclicker")
				elif r.swiped and absf(dx) < 12.0:
					r.swiped = false
			var d: float = p.y - r.at.y
			if absf(d) > LEAN_RANGE: r.at.y = p.y - signf(d) * LEAN_RANGE

func _kind(p: Vector2) -> String:
	var g := p.distance_to(gas_pos())
	var b := p.distance_to(brake_pos())
	if b < BRAKE_R * 1.25 and b < g: return "brake"
	if g < GAS_R * 1.45: return "gas"
	return "lean"

func _process(dt: float) -> void:
	clock += dt
	steer = 0; throttle = 0; brake = 0; lean = 0
	if active:
		if left_id >= 0:
			var x := clampf((left_now.x - left_at.x) / STEER_RANGE * sensitivity, -1, 1)
			steer = signf(x) * pow(absf(x), 1.25)
		for r in rights.values():
			if r.kind == "gas": throttle = 1.0
			if r.kind == "brake": brake = 1.0
			var y: float = (r.now.y - r.at.y) / LEAN_RANGE
			var l := signf(y) * clampf((absf(y) - LEAN_DEAD) / (1.0 - LEAN_DEAD), 0, 1)
			if absf(l) > absf(lean): lean = l
			# a resting thumb drifts: let its zero point follow slowly
			if absf(y) < LEAN_DEAD: r.at.y = move_toward(r.at.y, r.now.y, dt * 30.0)
			r.at.x = move_toward(r.at.x, r.now.x, dt * 30.0)
		if brake > 0.0: throttle = 0.0
		_pad()
	queue_redraw()

func _pad() -> void:
	for id in Input.get_connected_joypads():
		var sx := Input.get_joy_axis(id, JOY_AXIS_LEFT_X)
		var ry := Input.get_joy_axis(id, JOY_AXIS_RIGHT_Y)
		if absf(sx) > 0.12: steer = sx
		if absf(ry) > 0.15: lean = ry
		throttle = maxf(throttle, Input.get_joy_axis(id, JOY_AXIS_TRIGGER_RIGHT))
		brake = maxf(brake, Input.get_joy_axis(id, JOY_AXIS_TRIGGER_LEFT))
		if Input.is_joy_button_pressed(id, JOY_BUTTON_A): throttle = 1.0
		if Input.is_joy_button_pressed(id, JOY_BUTTON_B): brake = 1.0
	var kx := float(Input.is_key_pressed(KEY_D)) - float(Input.is_key_pressed(KEY_A))
	if kx != 0.0: steer = kx
	if Input.is_key_pressed(KEY_W): throttle = 1.0
	if Input.is_key_pressed(KEY_S): brake = 1.0
	var ky := float(Input.is_key_pressed(KEY_DOWN)) - float(Input.is_key_pressed(KEY_UP))
	if ky != 0.0: lean = ky

func _unhandled_input(e: InputEvent) -> void:
	if not active or not e.is_pressed() or e.is_echo(): return
	if e is InputEventJoypadButton:
		if e.button_index == JOY_BUTTON_START: pause_pressed.emit()
		if e.button_index == JOY_BUTTON_BACK: reset_pressed.emit()
		if e.button_index == JOY_BUTTON_X: trick.emit("superman")
		if e.button_index == JOY_BUTTON_Y: trick.emit("heelclicker")
		if e.button_index == JOY_BUTTON_LEFT_SHOULDER: trick.emit("nohander")
		if e.button_index == JOY_BUTTON_RIGHT_SHOULDER: trick.emit("nacnac")
		if e.button_index == JOY_BUTTON_LEFT_STICK: trick.emit("cancan")
	elif e is InputEventKey:
		if e.keycode == KEY_ESCAPE: pause_pressed.emit()
		if e.keycode == KEY_R: reset_pressed.emit()
		var keys := {KEY_1: "superman", KEY_2: "heelclicker", KEY_3: "nohander", KEY_4: "nacnac", KEY_5: "cancan"}
		if keys.has(e.keycode): trick.emit(keys[e.keycode])

func _txt(at: Vector2, s: String, sz: int, c := Color.WHITE) -> void:
	var f := get_theme_default_font()
	draw_string(f, at + Vector2(-150, sz * 0.36), s, HORIZONTAL_ALIGNMENT_CENTER, 300, sz, c)

func _draw() -> void:
	if not active: return
	var ink := Color(0.05, 0.04, 0.03, 0.42)
	var line := Color(1, 1, 1, 0.55)
	# steering
	var c := left_at if left_id >= 0 else Vector2(inset.x + 170, size.y - 130)
	draw_line(c - Vector2(STEER_RANGE, 0), c + Vector2(STEER_RANGE, 0), ink, 26)
	draw_line(c - Vector2(STEER_RANGE, 0), c + Vector2(STEER_RANGE, 0), Color(1, 1, 1, 0.22), 3)
	var knob := c + Vector2(clampf(left_now.x - left_at.x, -STEER_RANGE, STEER_RANGE) if left_id >= 0 else 0.0, 0)
	draw_circle(knob, 40, ink)
	draw_arc(knob, 40, 0, TAU, 40, line, 3, true)
	# gas and brake
	var g := gas_pos()
	draw_circle(g, GAS_R, Color(0.95, 0.30, 0.04, 0.85 if throttle > 0.0 else 0.42))
	draw_arc(g, GAS_R, 0, TAU, 64, line, 3, true)
	_txt(g, "GAS", 34)
	var b := brake_pos()
	draw_circle(b, BRAKE_R, Color(0.75, 0.08, 0.06, 0.85) if brake > 0.0 else ink)
	draw_arc(b, BRAKE_R, 0, TAU, 48, line, 3, true)
	_txt(b, "REM", 26)
	# weight gauge next to the thumb
	var w := Vector2(size.x - inset.x - 14, g.y)
	draw_line(w - Vector2(0, 80), w + Vector2(0, 80), ink, 14)
	draw_circle(w + Vector2(0, lean * 74), 11, Color(1, 0.8, 0.2) if absf(lean) > 0.4 else Color.WHITE)
	for q in [[pause_pos(), "II"], [reset_pos(), "R"]]:
		draw_circle(q[0], 30, ink)
		draw_arc(q[0], 30, 0, TAU, 32, line, 2, true)
		_txt(q[0], q[1], 24)
