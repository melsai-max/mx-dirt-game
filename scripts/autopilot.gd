class_name Autopilot
extends RefCounted
## Rides the centreline. Test driver now, base for the AI riders in phase 3.

var skill := 1.0
var use_preload := false

func drive(b: BikeSim) -> void:
	var t := b.track
	var n := t.count()
	var v := b.speed()
	var look := int((5.0 + v * 0.45) / t.spacing)
	var target := t.center[(b.idx + look) % n]
	var to := target - b.pos
	var want := atan2(-to.x, -to.z)
	b.steer = clampf(-wrapf(want - b.yaw, -PI, PI) * 2.6, -1, 1)
	if not b.grounded(): b.steer = 0.0
	var vmax := 40.0
	for k in range(0, int(45.0 / t.spacing), 4):
		var c := absf(t.curvature[(b.idx + k) % n])
		if c > 0.01:
			var vc := sqrt(12.5 / c) * skill
			vmax = minf(vmax, sqrt(vc * vc + 2.0 * 8.0 * maxf(k * t.spacing - 3.0, 0.0)))
	b.throttle = clampf((vmax - v) * 0.6, 0.0, 1.0)
	b.brake = clampf((v - vmax) * 0.4 - 0.2, 0.0, 1.0)
	b.lean = 0.0
	if use_preload and b.grounded():
		for f in t.features:
			if f.kind == "whoops" or f.kind == "roll": continue
			var d := posmod(int(f.start) + 18 - b.idx, n) * t.spacing
			if d < 12.0 and d > v * 0.16: b.lean = 1.0
