class_name Hud
extends CanvasLayer

signal resume
signal restart
signal setting(key: String, value: Variant)
signal goto(where: String)

var controls: TouchControls
var speed_l: Label
var lap_l: Label
var info_l: Label
var msg_l: Label
var hint_l: Label
var fps_l: Label
var score_l: Label
var pop_l: Label
var pop_t := 0.0
var panel: PanelContainer
var msg_t := 0.0
var frames := PackedFloat32Array()
var fps_t := 0.0
var rows := {}

func _ready() -> void:
	var vig := ColorRect.new()
	vig.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	vig.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var vm := ShaderMaterial.new()
	vm.shader = load("res://data/vignette.gdshader")
	vig.material = vm
	add_child(vig)
	controls = TouchControls.new()
	add_child(controls)
	speed_l = _label(58, HORIZONTAL_ALIGNMENT_LEFT)
	speed_l.position = Vector2(40, 18)
	lap_l = _label(24, HORIZONTAL_ALIGNMENT_LEFT)
	lap_l.position = Vector2(42, 92)
	msg_l = _label(54, HORIZONTAL_ALIGNMENT_CENTER)
	msg_l.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	msg_l.offset_top = 130
	hint_l = _label(24, HORIZONTAL_ALIGNMENT_CENTER)
	hint_l.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	hint_l.offset_top = 24
	score_l = _label(26, HORIZONTAL_ALIGNMENT_LEFT)
	score_l.position = Vector2(42, 176)
	pop_l = _label(40, HORIZONTAL_ALIGNMENT_CENTER)
	pop_l.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	pop_l.offset_top = 200
	pop_l.modulate = Color(1, 0.85, 0.3)
	fps_l = _label(20, HORIZONTAL_ALIGNMENT_RIGHT)
	fps_l.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	fps_l.offset_left = -360; fps_l.offset_right = -40; fps_l.offset_top = 88
	_menu()

func _label(sz: int, al: int) -> Label:
	var l := Label.new()
	l.add_theme_font_size_override("font_size", sz)
	l.add_theme_color_override("font_outline_color", Color(0.05, 0.04, 0.03, 0.8))
	l.add_theme_constant_override("outline_size", maxi(6, sz / 6))
	l.horizontal_alignment = al as HorizontalAlignment
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(l)
	return l

func _style(c: Color, r := 12) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = c
	s.set_corner_radius_all(r)
	s.set_content_margin_all(14)
	return s

func _button(t: String, primary := false) -> Button:
	var b := Button.new()
	b.text = t
	b.custom_minimum_size = Vector2(150, 62)
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", 24)
	var c := Color(0.90, 0.28, 0.04) if primary else Color(0.24, 0.21, 0.18)
	for k in ["normal", "hover"]: b.add_theme_stylebox_override(k, _style(c))
	b.add_theme_stylebox_override("pressed", _style(c.lightened(0.2)))
	return b

func _menu() -> void:
	panel = PanelContainer.new()
	panel.add_theme_stylebox_override("panel", _style(Color(0.09, 0.08, 0.07, 0.95), 18))
	panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 14)
	panel.add_child(v)
	var t := Label.new()
	t.text = "Pauze"
	t.add_theme_font_size_override("font_size", 38)
	v.add_child(t)
	var g := HBoxContainer.new()
	g.add_theme_constant_override("separation", 10)
	v.add_child(g)
	var gl := Label.new()
	gl.text = "Ga naar"
	gl.custom_minimum_size.x = 270
	gl.add_theme_font_size_override("font_size", 24)
	g.add_child(gl)
	for o in [["Baan", "baan"], ["FMX", "fmx"], ["Mega", "mega"], ["Duinen", "duinen"], ["Canyon", "canyon"], ["Berg", "berg"]]:
		var b := _button(o[0])
		b.custom_minimum_size.x = 104
		b.pressed.connect(func(): goto.emit(o[1]))
		g.add_child(b)
	_row(v, "bike", "Motor", [["250", "250"], ["750", "750"]])
	_row(v, "quality", "Beeld", [["Laag", "laag"], ["Normaal", "normaal"], ["Hoog", "hoog"]])
	_row(v, "assist", "Hulp bij springen", [["Uit", 0.0], ["Normaal", 0.6], ["Veel", 1.0]])
	_row(v, "sens", "Stuurgevoeligheid", [["Laag", 0.75], ["Normaal", 1.0], ["Hoog", 1.35]])
	_row(v, "sound", "Geluid", [["Uit", false], ["Aan", true]])
	_row(v, "fps", "Meetwaarden", [["Uit", false], ["Aan", true]])
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 14)
	v.add_child(h)
	var a := _button("Verder rijden", true)
	a.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	a.pressed.connect(func(): resume.emit())
	h.add_child(a)
	var b := _button("Terug naar start")
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.pressed.connect(func(): restart.emit())
	h.add_child(b)
	panel.hide()

func _row(v: Control, key: String, label: String, opts: Array) -> void:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 10)
	v.add_child(h)
	var l := Label.new()
	l.text = label
	l.custom_minimum_size.x = 270
	l.add_theme_font_size_override("font_size", 24)
	h.add_child(l)
	rows[key] = []
	for o in opts:
		var b := _button(o[0])
		b.pressed.connect(func(): show_setting(key, o[1]); setting.emit(key, o[1]))
		h.add_child(b)
		rows[key].append([b, o[1]])

func show_setting(key: String, value: Variant) -> void:
	for r in rows[key]:
		var on: bool = r[1] == value
		var s := _style(Color(0.90, 0.28, 0.04) if on else Color(0.24, 0.21, 0.18))
		r[0].add_theme_stylebox_override("normal", s)
		r[0].add_theme_stylebox_override("hover", s)

func open_menu(on: bool) -> void:
	panel.visible = on
	controls.active = not on
	controls.release_all()

func say(t: String, secs := 1.4, c := Color.WHITE) -> void:
	msg_l.text = t
	msg_l.modulate = c
	msg_t = secs

static func clock(t: float) -> String:
	return "%d:%05.2f" % [int(t) / 60, fmod(t, 60.0)]

func points(pts: int, label: String) -> void:
	pop_l.text = "+%d  %s" % [pts, label]
	pop_t = 2.2

func refresh(b: BikeSim, best: float, dt: float) -> void:
	pop_t -= dt
	pop_l.visible = pop_t > 0
	pop_l.self_modulate.a = clampf(pop_t * 2.0, 0, 1)
	speed_l.text = "%d km/u" % roundi(b.speed() * 3.6)
	if b.free_mode:
		lap_l.text = "Freeride   hoogte %d m" % roundi(b.pos.y)
	else:
		lap_l.text = "Ronde %d   %s\nLaatste   %s\nBeste   %s" % [b.lap + 1, clock(b.lap_time) + ("" if b.lap_valid else "  (telt niet)"),
			clock(b.last_lap) if b.last_lap > 0 else "–", clock(best) if best > 0 else "–"]
	msg_t -= dt
	msg_l.visible = msg_t > 0
	msg_l.self_modulate.a = clampf(msg_t * 3.0, 0, 1)
	frames.append(dt)
	fps_t += dt
	if fps_t > 5.0:
		var s := frames.duplicate()
		s.sort()
		fps_l.text = "%d fps, laagste 1%%: %d\n%d tekenopdrachten, %dk driehoeken" % [roundi(frames.size() / fps_t), roundi(1.0 / maxf(s[int(s.size() * 0.99)], 0.0001)),
			Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME), Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME) / 1000]
		frames.clear()
		fps_t = 0.0
