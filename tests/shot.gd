extends SceneTree
## xvfb-run godot --script tests/shot.gd -- <outdir> <sec,sec,...>   (autopilot, touches faked)
func _init() -> void:
	var a := OS.get_cmdline_user_args()
	# -- <outdir> <sec,...> [side|menu|goto:<where>]
	var m: Node = load("res://main.tscn").instantiate()
	root.add_child(m)
	await process_frame
	m.world.set_quality("hoog")
	m.auto = Autopilot.new()
	m.auto.use_preload = true
	var trick := ""
	for x in a.slice(2):
		if x.begins_with("trick:"): trick = x.substr(6)
		if x.begins_with("bike:"): m.bike.set_class(x.substr(5))
	if a.size() > 2 and a[2].begins_with("goto:"):
		m._goto(a[2].substr(5))
		m.auto = null
		m.world.stream_now(m.bike.pos)
		m.hud.controls.active = true
	for s in a[1].split(","):
		# "air0.5" waits until the bike has been in the air for half a second
		if s.begins_with("air"):
			while m.bike.air_time < float(s.substr(3)):
				if m.auto: m.auto.drive(m.bike)
				else: m.bike.throttle = 1.0
				m.bike.step()
				if trick != "" and m.bike.air_time > 0.12 and m.bike.trick == "" and m.bike.air_tricks.is_empty(): m.bike.start_trick(trick)
				if m.bike.time > 60.0: break
			m.world.stream_now(m.bike.pos)
			m._snap()
			s = "%.2f" % (m.bike.time + 0.1)
		# ride ahead without drawing, then draw the last half second so camera and dust settle
		while m.bike.time < float(s) - 0.6:
			if m.auto: m.auto.drive(m.bike)
			else: m.bike.throttle = 1.0
			m.bike.step()
			if trick != "" and m.bike.air_time > 0.12 and m.bike.trick == "" and m.bike.air_tricks.is_empty(): m.bike.start_trick(trick)
		m.world.stream_now(m.bike.pos)
		m._snap()
		while m.bike.time < float(s): await process_frame
		await process_frame
		if a.size() > 2 and "side" in a:
			var c := Camera3D.new()
			m.add_child(c)
			c.fov = 40
			m.set_process(false)
			c.make_current()
			var b: Basis = m.visual.global_basis
			c.position = m.visual.position + b.x * 4.2 - b.z * 1.2 + Vector3(0, 0.9, 0)
			c.look_at(m.visual.position + Vector3(0, 0.05, 0))
			m.visual.dust.visible = false
			for i in 2: await process_frame
			m.set_process(true)
			c.queue_free()
		root.get_texture().get_image().save_png("%s/s%s.png" % [a[0], s])
	if a.size() > 2 and a[2] == "menu":
		m.set_paused(true)
		for i in 3: await process_frame
		root.get_texture().get_image().save_png("%s/menu.png" % a[0])
	quit()
