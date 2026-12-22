extends RefCounted
## Animation step 3: short motion clips layered on the procedural rig (visual only).
##
## Like StrikePoses, a clip is a table of key poses per track, sampled with smooth easing.
## Tracks add on top of the rig's pose: "off" (pelvis offset, m), "rot" (torso rotation, rad),
## "lead_hand" / "rear_hand" (guard offset, m). Clips never move the fighter or change timing:
## the sim alone decides where he is and when strikes land.
##
##   paw ... sway - small gestures in the guard, one at a time; GuardMotion.gd picks and times them.
##   walk         - while stepping: shoulders counter-rotate against the stepping foot and the
##                  hips drop as the weight lands. Driven by the step's own progress (0..1), so
##                  it always matches the feet.

## clip -> {length (s, for clocked clips), loop, tracks: {track: [[t, Vector3], ...]}}
const CLIPS: Dictionary = {
	# ---- gestures in the guard (GuardMotion.gd picks them)
	# The lead hand reaches for his glove and comes back; the shoulder goes with it.
	"paw": {
		"length": 0.46,
		"tracks": {
			"off": [[0.0, Vector3.ZERO], [0.4, Vector3(0, -0.006, -0.02)], [1.0, Vector3.ZERO]],
			"rot": [[0.0, Vector3.ZERO], [0.4, Vector3(-0.01, -0.1, 0)], [1.0, Vector3.ZERO]],
			"lead_hand": [[0.0, Vector3.ZERO], [0.4, Vector3(0.03, 0.015, -0.15)], [1.0, Vector3.ZERO]],
			"rear_hand": [[0.0, Vector3.ZERO], [0.4, Vector3(-0.015, 0.015, 0.02)], [1.0, Vector3.ZERO]],
		},
	},
	"double_paw": {
		"length": 0.8,
		"tracks": {
			"off": [[0.0, Vector3.ZERO], [0.25, Vector3(0, -0.005, -0.015)], [0.7, Vector3(0, -0.012, -0.025)], [1.0, Vector3.ZERO]],
			"rot": [[0.0, Vector3.ZERO], [0.22, Vector3(0, -0.07, 0)], [0.45, Vector3(0, -0.02, 0)], [0.68, Vector3(-0.01, -0.11, 0)], [1.0, Vector3.ZERO]],
			"lead_hand": [[0.0, Vector3.ZERO], [0.22, Vector3(0.02, 0.01, -0.1)], [0.45, Vector3(0, 0, -0.03)], [0.68, Vector3(0.03, -0.02, -0.15)], [1.0, Vector3.ZERO]],
			"rear_hand": [[0.0, Vector3.ZERO], [0.68, Vector3(-0.02, 0.02, 0.02)], [1.0, Vector3.ZERO]],
		},
	},
	# The rear shoulder shows a cross that doesn't come.
	"twitch": {
		"length": 0.5,
		"tracks": {
			"off": [[0.0, Vector3.ZERO], [0.35, Vector3(0, -0.012, -0.015)], [1.0, Vector3.ZERO]],
			"rot": [[0.0, Vector3.ZERO], [0.35, Vector3(-0.02, 0.12, 0)], [1.0, Vector3.ZERO]],
			"lead_hand": [[0.0, Vector3.ZERO], [0.35, Vector3(0.01, 0.01, 0.03)], [1.0, Vector3.ZERO]],
			"rear_hand": [[0.0, Vector3.ZERO], [0.35, Vector3(-0.02, 0.02, -0.085)], [1.0, Vector3.ZERO]],
		},
	},
	# The lead hand drops, circles out and comes back up.
	"drop": {
		"length": 1.15,
		"tracks": {
			"off": [[0.0, Vector3.ZERO], [0.5, Vector3(0.01, -0.008, 0.01)], [1.0, Vector3.ZERO]],
			"rot": [[0.0, Vector3.ZERO], [0.4, Vector3(0, 0.05, -0.02)], [1.0, Vector3.ZERO]],
			"lead_hand": [[0.0, Vector3.ZERO], [0.3, Vector3(0.01, -0.1, 0.01)], [0.55, Vector3(-0.045, -0.1, -0.05)], [0.8, Vector3(-0.04, -0.01, -0.05)], [1.0, Vector3.ZERO]],
			"rear_hand": [[0.0, Vector3.ZERO], [0.4, Vector3(-0.02, 0.025, 0.0)], [1.0, Vector3.ZERO]],
		},
	},
	# The two gloves knocked together.
	"touch": {
		"length": 0.7,
		"tracks": {
			"off": [[0.0, Vector3.ZERO], [1.0, Vector3.ZERO]],
			"rot": [[0.0, Vector3.ZERO], [0.4, Vector3(-0.02, 0.03, 0)], [1.0, Vector3.ZERO]],
			"lead_hand": [[0.0, Vector3.ZERO], [0.4, Vector3(0.065, -0.02, 0.03)], [0.55, Vector3(0.04, -0.015, 0.02)], [1.0, Vector3.ZERO]],
			"rear_hand": [[0.0, Vector3.ZERO], [0.4, Vector3(-0.055, 0.0, -0.07)], [0.55, Vector3(-0.035, 0, -0.045)], [1.0, Vector3.ZERO]],
		},
	},
	# The knees give and he comes up again.
	"dip": {
		"length": 0.7,
		"tracks": {
			"off": [[0.0, Vector3.ZERO], [0.4, Vector3(0.012, -0.042, -0.01)], [1.0, Vector3.ZERO]],
			"rot": [[0.0, Vector3.ZERO], [0.4, Vector3(-0.05, 0.03, -0.03)], [1.0, Vector3.ZERO]],
			"lead_hand": [[0.0, Vector3.ZERO], [0.4, Vector3(0.01, 0.025, 0.02)], [1.0, Vector3.ZERO]],
			"rear_hand": [[0.0, Vector3.ZERO], [0.4, Vector3(-0.01, 0.025, 0.0)], [1.0, Vector3.ZERO]],
		},
	},
	# One shoulder, then the other.
	"shrug": {
		"length": 0.95,
		"tracks": {
			"off": [[0.0, Vector3.ZERO], [1.0, Vector3.ZERO]],
			"rot": [[0.0, Vector3.ZERO], [0.3, Vector3(0, -0.06, -0.045)], [0.65, Vector3(0, 0.06, 0.045)], [1.0, Vector3.ZERO]],
			"lead_hand": [[0.0, Vector3.ZERO], [0.3, Vector3(-0.01, 0.045, 0.0)], [0.65, Vector3(0, -0.02, 0)], [1.0, Vector3.ZERO]],
			"rear_hand": [[0.0, Vector3.ZERO], [0.3, Vector3(0, -0.02, 0)], [0.65, Vector3(0.01, 0.045, 0)], [1.0, Vector3.ZERO]],
		},
	},
	# Behind a raised guard: looks out past one glove; presses the arms together; rolls behind them.
	"peek": {
		"length": 1.0,
		"tracks": {
			"off": [[0.0, Vector3.ZERO], [0.4, Vector3(0.012, 0, 0)], [0.6, Vector3(0.012, 0, 0)], [1.0, Vector3.ZERO]],
			"rot": [[0.0, Vector3.ZERO], [0.4, Vector3(0, -0.04, -0.03)], [0.6, Vector3(0, -0.04, -0.03)], [1.0, Vector3.ZERO]],
			"lead_hand": [[0.0, Vector3.ZERO], [1.0, Vector3.ZERO]],
			"rear_hand": [[0.0, Vector3.ZERO], [0.35, Vector3(0.025, -0.045, -0.03)], [0.6, Vector3(0.025, -0.045, -0.03)], [1.0, Vector3.ZERO]],
		},
	},
	"squeeze": {
		"length": 0.6,
		"tracks": {
			"off": [[0.0, Vector3.ZERO], [0.4, Vector3(0, -0.025, 0.005)], [1.0, Vector3.ZERO]],
			"rot": [[0.0, Vector3.ZERO], [0.4, Vector3(-0.04, 0, 0)], [1.0, Vector3.ZERO]],
			"lead_hand": [[0.0, Vector3.ZERO], [0.4, Vector3(0.015, 0.025, 0.01)], [1.0, Vector3.ZERO]],
			"rear_hand": [[0.0, Vector3.ZERO], [0.4, Vector3(-0.015, 0.025, 0.01)], [1.0, Vector3.ZERO]],
		},
	},
	"sway": {
		"length": 1.2,
		"tracks": {
			"off": [[0.0, Vector3.ZERO], [0.3, Vector3(-0.02, -0.012, 0)], [0.7, Vector3(0.02, -0.012, 0)], [1.0, Vector3.ZERO]],
			"rot": [[0.0, Vector3.ZERO], [0.3, Vector3(-0.01, 0.07, 0.04)], [0.7, Vector3(-0.01, -0.07, -0.04)], [1.0, Vector3.ZERO]],
			"lead_hand": [[0.0, Vector3.ZERO], [1.0, Vector3.ZERO]],
			"rear_hand": [[0.0, Vector3.ZERO], [1.0, Vector3.ZERO]],
		},
	},
	# t = progress through one step (lead foot); the rear foot's step uses the mirror (x -1).
	"walk": {
		"length": 1.0,
		"tracks": {
			"off": [[0.0, Vector3(0, 0, 0)], [0.5, Vector3(0, 0.006, 0)], [0.85, Vector3(0, -0.02, 0)],
				[1.0, Vector3(0, -0.012, 0)]],
			"rot": [[0.0, Vector3(0, 0, 0)], [0.5, Vector3(0, 0.07, 0.015)], [1.0, Vector3(0, 0.03, 0.006)]],
			"lead_hand": [[0.0, Vector3(0, 0, 0)], [0.5, Vector3(0.0, 0.0, 0.025)], [1.0, Vector3(0, 0, 0.01)]],
			"rear_hand": [[0.0, Vector3(0, 0, 0)], [0.5, Vector3(0.0, 0.0, -0.02)], [1.0, Vector3(0, 0, -0.008)]],
		},
	},
}


## Pose of `clip` at time t (0..1 of its length). Returns {track: Vector3}.
static func sample(clip: String, t: float) -> Dictionary:
	var out: Dictionary = {}
	var tracks: Dictionary = (CLIPS[clip] as Dictionary)["tracks"]
	for track: String in tracks.keys():
		out[track] = _sample_track(tracks[track], t)
	return out


static func length(clip: String) -> float:
	return float((CLIPS[clip] as Dictionary)["length"])


static func _sample_track(keys: Array, t: float) -> Vector3:
	if keys.is_empty():
		return Vector3.ZERO
	t = clampf(t, 0.0, 1.0)
	for i: int in range(1, keys.size()):
		var k1: Array = keys[i]
		if t <= float(k1[0]):
			var k0: Array = keys[i - 1]
			var span: float = maxf(0.0001, float(k1[0]) - float(k0[0]))
			var s: float = (t - float(k0[0])) / span
			s = s * s * (3.0 - 2.0 * s)
			return (k0[1] as Vector3).lerp(k1[1] as Vector3, s)
	return (keys[keys.size() - 1] as Array)[1]
