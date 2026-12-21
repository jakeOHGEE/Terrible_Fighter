extends RefCounted
## Animation step 3: short motion clips layered on the procedural rig (visual only).
##
## Like StrikePoses, a clip is a table of key poses per track, sampled with smooth easing.
## Tracks add on top of the rig's pose: "off" (pelvis offset, m), "rot" (torso rotation, rad),
## "lead_hand" / "rear_hand" (guard offset, m). Clips never move the fighter or change timing:
## the sim alone decides where he is and when strikes land.
##
##   guard_bounce - between exchanges: the weight rocks from the lead foot to the rear foot and back
##                  over planted feet (no bobbing), hands pumping a little. Looped on the clock.
##   walk         - while stepping: shoulders counter-rotate against the stepping foot and the
##                  hips drop as the weight lands. Driven by the step's own progress (0..1), so
##                  it always matches the feet.

## clip -> {length (s, for clocked clips), loop, tracks: {track: [[t, Vector3], ...]}}
const CLIPS: Dictionary = {
	"guard_bounce": {
		"length": 1.9,
		"tracks": {
			"off": [[0.0, Vector3(0, -0.004, 0)], [0.25, Vector3(-0.012, -0.012, -0.022)], [0.5, Vector3(0, -0.004, 0)],
				[0.75, Vector3(0.012, -0.014, 0.022)], [1.0, Vector3(0, -0.004, 0)]],
			"rot": [[0.0, Vector3(0, 0.0, 0)], [0.25, Vector3(-0.015, 0.04, 0.008)], [0.5, Vector3(0, 0.0, 0)],
				[0.75, Vector3(-0.005, -0.04, -0.008)], [1.0, Vector3(0, 0.0, 0)]],
			"lead_hand": [[0.0, Vector3(0, 0, 0)], [0.25, Vector3(0, -0.012, -0.02)], [0.5, Vector3(0, 0.004, 0.005)],
				[0.75, Vector3(0, -0.01, -0.012)], [1.0, Vector3(0, 0, 0)]],
			"rear_hand": [[0.0, Vector3(0, 0, 0)], [0.25, Vector3(0, -0.008, 0.006)], [0.5, Vector3(0, 0.003, 0)],
				[0.75, Vector3(0, -0.012, -0.008)], [1.0, Vector3(0, 0, 0)]],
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
