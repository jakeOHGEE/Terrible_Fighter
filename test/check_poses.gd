## Checks the strike pose table (world/StrikePoses.gd) after editing it: every move has poses,
## keys are in time order and inside the strike clock, eases and track names are known.
## Run: godot --headless --path . -s res://test/check_poses.gd
extends SceneTree

const MoveDB := preload("res://sim/MoveDB.gd")
const StrikePoses := preload("res://world/StrikePoses.gd")
const TRACKS: Array[String] = ["lead_hand", "rear_hand", "lead_foot", "rear_foot", "rot", "off", "poles"]
const POLES: Array[String] = ["lead_elbow", "rear_elbow", "lead_knee", "rear_knee", "lead_knee_up", "rear_knee_up"]
const EASES: Array[String] = ["linear", "in", "out", "out3", "snap", "inout"]


func _init() -> void:
	var problems: Array[String] = []
	for id: int in MoveDB.COUNT:
		var name: String = String(MoveDB.get_move(id)["name"])
		if not StrikePoses.MOVES.has(id):
			problems.append("%s has no poses" % name)
			continue
		var m: Dictionary = StrikePoses.MOVES[id]
		for t: String in m:
			if not TRACKS.has(t):
				problems.append("%s: unknown track '%s'" % [name, t])
		for p: String in m.get("poles", {}):
			if not POLES.has(p):
				problems.append("%s: unknown pole '%s'" % [name, p])
		for t: String in ["lead_hand", "rear_hand", "lead_foot", "rear_foot", "rot", "off"]:
			var last: float = 0.0
			for k: Dictionary in m.get(t, []):
				var s: float = float(k.get("s", -1.0))
				if s <= last or s > 3.0:
					problems.append("%s %s: key at s=%.2f is out of order or outside 0..3" % [name, t, s])
				last = s
				if not (k.get("p") is Vector3):
					problems.append("%s %s: key at s=%.2f needs a Vector3 'p'" % [name, t, s])
				if not EASES.has(String(k.get("ease", "inout"))):
					problems.append("%s %s: unknown ease '%s'" % [name, t, k["ease"]])
		var limb: String = ["lead_hand", "rear_hand", "lead_foot", "rear_foot"][int(MoveDB.get_move(id)["limb"])] \
			if int(MoveDB.get_move(id)["limb"]) < 4 else ""
		if limb != "" and m.get(limb, []).is_empty():
			problems.append("%s: the striking limb (%s) has no keys" % [name, limb])
	for p: String in problems:
		print("  FAIL  ", p)
	print("%s: %d moves checked, %d problems" % ["OK" if problems.is_empty() else "PROBLEMS",
		MoveDB.COUNT, problems.size()])
	quit(1 if not problems.is_empty() else 0)
