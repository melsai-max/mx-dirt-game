extends SceneTree
## xvfb-run godot --script tests/metrics.gd : draw calls and triangles per quality, from the rider's camera.
func _init() -> void:
	var m: Node = load("res://main.tscn").instantiate()
	root.add_child(m)
	await process_frame
	m.auto = Autopilot.new()
	m.world.set_quality("normaal")
	for w in ["baan", "fmx", "duinen", "canyon", "berg"]:
		m._goto(w)
		m.world.max_build_usec = 0
		var worst := [0, 0]
		var t0: float = m.bike.time
		while m.bike.time < t0 + 16.0:
			for i in 60:
				if w == "baan": m.auto.drive(m.bike)
				else: m.bike.throttle = 1.0
				m.bike.step()
			m._snap()
			await process_frame
			await process_frame
			worst[0] = maxi(worst[0], int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)))
			worst[1] = maxi(worst[1], int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)))
		print("%-7s max %4d tekenopdrachten, %5dk driehoeken, tegelbouw max %d us per beeld, %d tegels" % [w, worst[0], worst[1] / 1000, m.world.max_build_usec, m.world.near_tiles.size()])
	quit()
