extends SceneTree
## xvfb-run godot --script tests/metrics.gd : draw calls and triangles per quality, from the rider's camera.
func _init() -> void:
	var m: Node = load("res://main.tscn").instantiate()
	root.add_child(m)
	await process_frame
	m.auto = Autopilot.new()
	for q in ["laag", "normaal", "hoog"]:
		m.world.set_quality(q)
		var worst := [0, 0]
		var t0: float = m.bike.time
		while m.bike.time < t0 + 20.0:
			while m.bike.time < t0 + 20.0 and int(m.bike.time * 2.0) == int((m.bike.time - 0.5) * 2.0 + 1.0) and false: pass
			for i in 60: m.auto.drive(m.bike); m.bike.step()
			m._snap()
			await process_frame
			await process_frame
			worst[0] = maxi(worst[0], int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)))
			worst[1] = maxi(worst[1], int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)))
		print("%-8s max %4d tekenopdrachten, %5dk driehoeken, schaal %.2f" % [q, worst[0], worst[1] / 1000, root.scaling_3d_scale])
	quit()
