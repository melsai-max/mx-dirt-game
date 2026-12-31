extends SceneTree
## Real touch events through the real scene: thumbs in, riding out.
var fails := 0
func bar(n: String, ok: bool, m := "") -> void:
	print("%s %s  %s" % ["PASS" if ok else "FAIL", n, m])
	if not ok: fails += 1
func touch(i: int, p: Vector2, on: bool) -> void:
	var e := InputEventScreenTouch.new()
	e.index = i; e.position = root.get_final_transform() * p; e.pressed = on
	Input.parse_input_event(e)
func drag(i: int, p: Vector2) -> void:
	var e := InputEventScreenDrag.new()
	e.index = i; e.position = root.get_final_transform() * p
	Input.parse_input_event(e)
func frames(n: int) -> void:
	for i in n: await process_frame
func _init() -> void:
	root.size = Vector2i(1280, 720)
	var m: Node = load("res://main.tscn").instantiate()
	root.add_child(m)
	await frames(3)
	var c: TouchControls = m.hud.controls
	bar("knoppen-in-beeld", Rect2(Vector2.ZERO, c.size).has_point(c.gas_pos()) and Rect2(Vector2.ZERO, c.size).has_point(c.brake_pos()), str(c.gas_pos()))
	touch(0, Vector2(200, 560), true)
	touch(1, c.gas_pos(), true)
	await frames(60)
	bar("gas", c.throttle == 1.0 and m.bike.speed() > 3.0, "%.1f m/s" % m.bike.speed())
	drag(0, Vector2(330, 560))
	drag(1, c.gas_pos() + Vector2(0, 92))
	await frames(3)
	bar("sturen+gewicht+gas-tegelijk", c.steer > 0.9 and m.bike.lean > 0.9 and m.bike.steer > 0.9 and c.throttle == 1.0, "steer %.2f lean %.2f" % [c.steer, c.lean])
	touch(4, c.brake_pos(), true)
	await frames(3)
	bar("rem-wint-van-gas", c.brake == 1.0 and c.throttle == 0.0)
	touch(4, c.brake_pos(), false)
	drag(1, c.brake_pos())
	await frames(3)
	bar("schuif-gas-naar-rem", c.brake == 1.0 and c.throttle == 0.0)
	drag(1, c.gas_pos())
	await frames(3)
	bar("schuif-terug-naar-gas", c.brake == 0.0 and c.throttle == 1.0)
	drag(1, c.gas_pos() + Vector2(0, 26))
	await frames(3)
	bar("zakkende-duim-doet-niets", c.lean == 0.0)
	# tricks: a swipe on the gas thumb while airborne
	m.bike.pos.y += 6.0
	m.bike.vel.y = 4.0
	for i in 30: m.bike.step()
	await frames(12)
	# a real swipe spans a few frames (Godot merges drags that land in one frame)
	for k in 3:
		drag(1, c.gas_pos() + Vector2(k * 35.0, 26))
		await frames(1)
	await frames(1)
	bar("veeg-rechts-superman", m.bike.trick == "superman", "truc '%s', lucht %.2f" % [m.bike.trick, m.bike.air_time])
	bar("veeg-houdt-gas", c.throttle == 1.0)
	touch(1, c.gas_pos(), false)
	touch(5, c.gas_pos(), true)
	await frames(2)
	touch(5, c.gas_pos(), false)
	await frames(2)
	bar("tik-no-hander-wacht", m.bike.trick == "superman", "een tik tijdens een truc start niets")
	# a settling or drifting thumb never fires a trick; a double tap in clean air is a no-hander
	m.bike.trick = ""; m.bike.trick_amount = 0.0; m.bike.air_tricks.clear()
	m.bike.pos.y += 9.0; m.bike.vel.y = 5.0
	for i in 30: m.bike.step()
	touch(6, c.gas_pos() + Vector2(60, 0), true)
	for k in 7:
		drag(6, c.gas_pos() + Vector2(60 - k * 10, 0))
		await frames(1)
	bar("zettende-duim-geen-truc", m.bike.trick == "", "truc '%s'" % m.bike.trick)
	for k in 40:
		drag(6, c.gas_pos() + Vector2(k * 1.6, sin(k * 0.7) * 3.0))
		await frames(1)
	bar("driftende-duim-geen-truc", m.bike.trick == "", "truc '%s'" % m.bike.trick)
	for k in 3:
		drag(6, c.gas_pos() + Vector2(64 + k * 38.0, 2))
		await frames(1)
	await frames(1)
	bar("snelle-veeg-wel", m.bike.trick == "superman", "truc '%s'" % m.bike.trick)
	touch(6, c.gas_pos(), false)
	m.bike.trick = ""; m.bike.trick_amount = 0.0; m.bike.air_tricks.clear()
	m.bike.pos.y += 9.0; m.bike.vel.y = 5.0
	for i in 30: m.bike.step()
	touch(7, c.gas_pos(), true); touch(7, c.gas_pos(), false)
	await frames(6)
	bar("enkele-tik-geen-truc", m.bike.trick == "", "truc '%s'" % m.bike.trick)
	touch(7, c.gas_pos(), true); touch(7, c.gas_pos(), false)
	await frames(2)
	bar("dubbeltik-no-hander", m.bike.trick == "nohander", "truc '%s'" % m.bike.trick)
	# streaming: a kilometre of riding keeps the near tiles bounded
	for k in 40:
		m.bike.place_free(Vector3(-500 + k * 25.0, 0, 300), PI / 2)
		for q in 4: m.world.update(m.bike.pos)
	var far := 0
	for key in m.world.near_tiles:
		if m.world._tile_dist(key, m.bike.pos) > m.world.NEAR_KEEP: far += 1
	bar("tegels-opgeruimd", m.world.near_tiles.size() <= 25 and far == 0, "%d nabije tegels, %d te ver, max %d us per beeld" % [m.world.near_tiles.size(), far, m.world.max_build_usec])
	touch(0, Vector2(330, 560), false)
	await frames(3)
	bar("loslaten", c.throttle == 0.0 and c.steer == 0.0 and c.lean == 0.0)
	touch(2, c.brake_pos(), true)
	await frames(150)
	bar("rem", m.bike.speed() < 0.5, "%.2f m/s" % m.bike.speed())
	touch(2, c.brake_pos(), false)
	touch(3, c.pause_pos(), true)
	touch(3, c.pause_pos(), false)
	await frames(3)
	var t: float = m.bike.time
	await frames(10)
	bar("pauze", m.paused and m.bike.time == t and m.hud.panel.visible)
	m.notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
	await frames(10)
	bar("terugknop-hervat", not m.paused and m.bike.time > t)
	m.notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	await frames(2)
	bar("app-naar-achtergrond-pauzeert", m.paused)
	m.bike.last_lap = 61.5; m.bike.lap += 1
	m.best = 0.0
	m.set_paused(false)
	await frames(3)
	m.queue_free()
	await frames(2)
	m = load("res://main.tscn").instantiate()
	root.add_child(m)
	await frames(3)
	bar("beste-ronde-bewaard", is_equal_approx(m.best, 61.5), str(m.best))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(m.SAVE))
	quit(fails)
