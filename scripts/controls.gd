class_name TouchControls
extends Control
## Left thumb: slide sideways to steer. Right thumb: press gas or brake, and slide the
## same thumb down/up to shift the rider's weight. Touching the empty right half only
## shifts weight. Gamepad and keyboard work too.

signal pause_pressed
signal reset_pressed

const STEER_RANGE := 95.0
const LEAN_RANGE := 80.0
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
var right_id := -1
var left_at := Vector2.ZERO
var left_now := Vector2.ZERO
var right_at := Vector2.ZERO
var right_now := Vector2.ZERO
var right_kind := ""      # gas, brake, lean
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
	right_id = -1
	right_kind = ""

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
			elif right_id < 0:
				right_id = e.index; right_at = p; right_now = p
				right_kind = _kind(p)
		else:
			if e.index == left_id: left_id = -1
			if e.index == right_id: right_id = -1; right_kind = ""
	elif e is InputEventScreenDrag:
		var p: Vector2 = get_global_transform_with_canvas().affine_inverse() * e.position
		if e.index == left_id:
			left_now = p
			# the anchor follows a thumb that slides too far, so turning back is instant
			var d := left_now.x - left_at.x
			if absf(d) > STEER_RANGE: left_at.x = left_now.x - signf(d) * STEER_RANGE
		if e.index == right_id:
			right_now = p
			var d := right_now.y - right_at.y
			if absf(d) > LEAN_RANGE: right_at.y = right_now.y - signf(d) * LEAN_RANGE

func _kind(p: Vector2) -> String:
	var g := p.distance_to(gas_pos())
	var b := p.distance_to(brake_pos())
	if b < BRAKE_R * 1.25 and b < g: return "brake"
	if g < GAS_R * 1.45: return "gas"
	return "lean"

func _process(_d: float) -> void:
	steer = 0; throttle = 0; brake = 0; lean = 0
	if active:
		if left_id >= 0:
			var x := clampf((left_now.x - left_at.x) / STEER_RANGE * sensitivity, -1, 1)
			steer = signf(x) * pow(absf(x), 1.25)
		if right_id >= 0:
			throttle = 1.0 if right_kind == "gas" else 0.0
			brake = 1.0 if right_kind == "brake" else 0.0
			var y := (right_now.y - right_at.y) / LEAN_RANGE
			lean = signf(y) * clampf((absf(y) - 0.18) / 0.82, 0, 1)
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
		if e.button_index == JOY_BUTTON_Y: reset_pressed.emit()
	elif e is InputEventKey:
		if e.keycode == KEY_ESCAPE: pause_pressed.emit()
		if e.keycode == KEY_R: reset_pressed.emit()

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
	draw_circle(g, GAS_R, Color(0.95, 0.30, 0.04, 0.85 if right_kind == "gas" else 0.42))
	draw_arc(g, GAS_R, 0, TAU, 64, line, 3, true)
	_txt(g, "GAS", 34)
	var b := brake_pos()
	draw_circle(b, BRAKE_R, Color(0.75, 0.08, 0.06, 0.85) if right_kind == "brake" else ink)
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
