extends Node3D
## Blood (presentation only: reads the fight state and its events, never feeds back).
##
## The sim owns the cuts: four spots per fighter with their own severity (sim/Cuts.gd). This draws
## them and bleeds from them:
##   - on the skin: cuts, bruises, trickles down the face, neck and chest (SkinBlood.gd, one per
##     fighter: painted onto the head and torso themselves, so it goes wherever they go)
##   - in the air: drops that fall off the jaw, and a few thrown off an open cut by a hard shot
##   - on the canvas: pools that grow where drops keep landing
##   - from the nose and the mouth (sim/FaceBlood.gd): out of the nostrils over the upper lip, and between the lips
##     down the chin. They bleed the way the cuts do, from their own places
##   - in the corner: the towel wipes him down between rounds, and closed cuts stop bleeding
##
## From the active-ragdoll toolkit's gore model: every wound bleeds from its own place at its own
## rate, a fresh one bleeds hardest and clots with time (Wound.tick), and landed drops merge into
## capped pools (BloodSystem). Here it's all pooled: two draw calls for everything off the body.

const Cfg := preload("res://sim/FightConfig.gd")
const Cuts := preload("res://sim/Cuts.gd")
const FaceBlood := preload("res://sim/FaceBlood.gd")
const SkinBlood := preload("res://world/SkinBlood.gd")
const POOL_SHADER := preload("res://world/blood_pool.gdshader")

## Where the cuts are on the head: [angle from the front (rad, + = his right), height (m), tilt, seed].
## Order as in Cuts.gd: left cheek, left brow, right cheek, right brow. Not mirror images on purpose.
const SPOTS: Array = [
	[-0.80, -0.030, 0.55, 3.1], [-0.56, 0.046, -0.20, 11.7],
	[0.86, -0.024, -0.38, 23.9], [0.52, 0.050, 0.28, 37.3],
]
## Where the nose and the mouth bleed from, [angle, height] each: the one it starts from, and the one that joins in when
## it is bad. They come after the cuts wherever things are kept per spot (FACE_AT + FaceBlood.NOSE / MOUTH).
const FACE: Array = [
	[[0.085, -0.0295], [-0.075, -0.0290]],
	[[-0.150, -0.0590], [0.185, -0.0580]],
]
const FACE_AT: int = 4
const SOURCES: int = 6
const FACE_BOTH_FROM: float = 0.4  # bleeding worse than this: both nostrils, both corners of the mouth
const FACE_SLOW_S: float = 6.0     # seconds between runs from a nose that has just started...
const FACE_FAST_S: float = 1.1     # ...and from one that is pouring
const BLEED_SLOW_S: float = 7.0    # seconds between trickles from a cut that has just opened up...
const BLEED_FAST_S: float = 0.8    # ...and from one at its very worst
const FACE_SPRAY_FROM: int = 250   # a shot on a nose bleeding this badly knocks some of it loose
const CLOT_S: float = 30.0         # a cut slows down over this long after the last shot on it...
const CLOT_FLOOR: float = 0.45     # ...to this share, and stays there until the corner closes it

const MAX_DROPS: int = 24
const MAX_POOLS: int = 70
const GRAVITY: float = 9.8
const CANVAS_Y: float = 0.005
const POOL_BASE: float = 0.022     # radius of the mark one drop makes
const POOL_MAX: float = 0.11
const POOL_MERGE: float = 0.05     # a drop landing this close to a pool joins it

var rigs: Array = []
var state: Object = null           # the fight (FightState), set by the arena
var paused: bool = false
var _skin: Array = []              # SkinBlood per fighter
var _fresh: Array = []             # per fighter: [6] (the cuts, nose, mouth) 0..1, 1 = just been hit there
var _next: Array = []              # per fighter: [6] 0..1, a trickle starts at 1
var _shown: Array = []             # per fighter: [6] severity as drawn (eases to the real one)
var _wiped: Array[int] = [-1, -1]  # rows of the mask towelled off so far this break (-1 = no break)
var _drops: Array = []             # [position, velocity, volume]
var _pools: Array = []             # [position, radius, seed]
var _next_pool: int = 0
var _drop_mm: MultiMesh
var _pool_mm: MultiMesh
var _pool_mat: ShaderMaterial
var _now: float = 0.0
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()


func _ready() -> void:
	_rng.seed = 99
	for i: int in 2:
		_skin.append(SkinBlood.new(1234 + i))
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_color = Color(0.5, 0.01, 0.016)
	mat.roughness = 0.15
	var drop: SphereMesh = SphereMesh.new()
	drop.radius = 0.006
	drop.height = 0.012
	drop.radial_segments = 8
	drop.rings = 4
	drop.material = mat
	_drop_mm = _multimesh(drop, MAX_DROPS, false)
	_pool_mat = ShaderMaterial.new()
	_pool_mat.shader = POOL_SHADER
	var quad: PlaneMesh = PlaneMesh.new()
	quad.size = Vector2(2, 2)
	quad.material = _pool_mat
	_pool_mm = _multimesh(quad, MAX_POOLS, true)
	reset()


func _multimesh(mesh: Mesh, count: int, custom: bool) -> MultiMesh:
	var mm: MultiMesh = MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = custom
	mm.mesh = mesh
	mm.instance_count = count
	mm.visible_instance_count = 0
	var mi: MultiMeshInstance3D = MultiMeshInstance3D.new()
	mi.multimesh = mm
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.custom_aabb = AABB(Vector3(-6, -1, -6), Vector3(12, 5, 12)) # the cage: never re-measured
	add_child(mi)
	return mm


## A new fight: everyone and everything is clean.
func reset() -> void:
	_now = 0.0
	_fresh = [_none(), _none()]
	_next = [_none(), _none()]
	_shown = [_none(), _none()]
	_wiped = [-1, -1]
	_drops.clear()
	_pools.clear()
	_next_pool = 0
	if _drop_mm != null:
		_drop_mm.visible_instance_count = 0
		_pool_mm.visible_instance_count = 0
	for i: int in _skin.size():
		(_skin[i] as SkinBlood).clear()
		if i < rigs.size():
			rigs[i].set_blood(null, null)


static func _none() -> Array:
	var a: Array = []
	a.resize(SOURCES)
	a.fill(0.0)
	return a


## 0..1: how badly fighter i is bleeding, all his cuts together.
func cut_level(i: int) -> float:
	return float(Cuts.bleeding(state.fighters[i])) / 1000.0 if state != null else 0.0


## Where a cut (or the nose, or the mouth) is right now (world space).
func cut_position(i: int, spot: int) -> Vector3:
	return (_skin[i] as SkinBlood).to_world("head", _source(i, spot))


func _source(i: int, spot: int) -> Vector3:
	var at: Array = SPOTS[spot] if spot < FACE_AT else FACE[spot - FACE_AT][0]
	return (_skin[i] as SkinBlood).head_point(at[0], at[1])


func on_event(e: Dictionary) -> void:
	if state == null or rigs.size() < 2:
		return
	match String(e["type"]):
		"cut":
			var i: int = int(e["fighter"])
			if not _track(i):
				return
			var spot: int = int(e["spot"])
			_fresh[i][spot] = 1.0
			for k: int in 2:
				_bleed(i, spot, 0.35 + float(e["severity"]) / 1600.0)
			_throw(i, spot, 1 - i, 3 + int(e["severity"]) / 250)
		"bleed":
			var b: int = int(e["fighter"])
			if not _track(b):
				return
			var w: int = FACE_AT + int(e["where"])
			_fresh[b][w] = 1.0
			_bleed_face(b, w, 0.2 + float(e["severity"]) / 1300.0)
			if int(e["severity"]) >= FACE_SPRAY_FROM:
				_throw(b, w, 1 - b, 1 + int(e["severity"]) / 300)
		"hit":
			# A hard shot to a face that's already open knocks blood loose from the cuts it is near.
			var d: int = int(e["defender"])
			if int(e["zone"]) != 0 or int(e["damage"]) < 60 or not _track(d):
				return
			for s: int in Cuts.COUNT:
				var sev: int = int(state.fighters[d].cut_sev[s])
				if sev > 0:
					_fresh[d][s] = maxf(_fresh[d][s], 0.6)
					_throw(d, s, int(e["attacker"]), 1 + sev / 400)
			for w: int in FaceBlood.COUNT:
				if int(state.fighters[d].face_bleed[w]) > FACE_SPRAY_FROM:
					_throw(d, FACE_AT + w, int(e["attacker"]), 1)


## Reads where his parts are now. False until there is a rig to bleed on.
func _track(i: int) -> bool:
	var s: SkinBlood = _skin[i]
	if i >= rigs.size() or rigs[i] == null or not rigs[i].has_method("part_node"):
		return false
	if not s.is_bound():
		s.bind(rigs[i])
	s.track(rigs[i])
	return true


func _process(delta: float) -> void:
	if state == null or paused:
		return
	delta = minf(delta, 0.05)
	_now += delta
	for i: int in mini(2, rigs.size()):
		if not _track(i):
			continue
		_corner(i)
		_bleed_cuts(i, delta)
		_bleed_noses(i, delta)
		var skin: SkinBlood = _skin[i]
		for d: Array in skin.step(delta):
			_add_drop(d[0], Vector3(_rng.randf_range(-0.05, 0.05), 0.0, _rng.randf_range(-0.05, 0.05)), d[1])
		_show(i, delta)
		skin.upload(delta)
	_fly(delta)
	_pool_mat.set_shader_parameter("now", _now)


## Every open cut feeds its own trickles: the worse it is and the fresher, the more often and the fuller.
func _bleed_cuts(i: int, delta: float) -> void:
	var f: Object = state.fighters[i]
	for s: int in Cuts.COUNT:
		_fresh[i][s] = maxf(0.0, float(_fresh[i][s]) - delta / CLOT_S)
		var sev: float = float(f.cut_sev[s]) / 1000.0
		if sev <= 0.0:
			_next[i][s] = 0.0
			continue
		if _in_corner() and int(f.cut_taped[s]) == 1:
			continue # the cutman has his thumb on it
		var clot: float = lerpf(CLOT_FLOOR, 1.0, float(_fresh[i][s]))
		_next[i][s] = float(_next[i][s]) + delta * clot / lerpf(BLEED_SLOW_S, BLEED_FAST_S, sqrt(sev))
		if float(_next[i][s]) >= 1.0:
			_next[i][s] = _rng.randf_range(-0.25, 0.25)
			_bleed(i, s, lerpf(0.22, 1.0, sev) * _rng.randf_range(0.8, 1.2))


## The nose and the mouth: the same, out of one side first and out of both when it is bad.
func _bleed_noses(i: int, delta: float) -> void:
	var f: Object = state.fighters[i]
	for w: int in FaceBlood.COUNT:
		var s: int = FACE_AT + w
		_fresh[i][s] = maxf(0.0, float(_fresh[i][s]) - delta / CLOT_S)
		var sev: float = float(f.face_bleed[w]) / 1000.0
		if sev <= 0.0:
			_next[i][s] = 0.0
			continue
		if _in_corner():
			continue # gauze up his nose, water in his mouth
		_next[i][s] = float(_next[i][s]) + delta * lerpf(CLOT_FLOOR, 1.0, float(_fresh[i][s])) / lerpf(FACE_SLOW_S, FACE_FAST_S, sqrt(sev))
		if float(_next[i][s]) >= 1.0:
			_next[i][s] = _rng.randf_range(-0.25, 0.25)
			_bleed_face(i, s, lerpf(0.18, 1.0, sev) * _rng.randf_range(0.8, 1.2))


func _bleed_face(i: int, spot: int, volume: float) -> void:
	var skin: SkinBlood = _skin[i]
	var from: Array = FACE[spot - FACE_AT]
	var both: bool = float(state.fighters[i].face_bleed[spot - FACE_AT]) / 1000.0 > FACE_BOTH_FROM
	var at: Array = from[1 if both and _rng.randf() < 0.5 else 0]
	skin.start("head", skin.head_point(float(at[0]) + _rng.randfn(0.0, 0.012), float(at[1])), minf(volume, 1.0), spot)


## The corner is working on him: he has walked back to it and the break is running.
func _in_corner() -> bool:
	return state.break_frames_left > 0 and state.break_walk == 0


## Starts a trickle somewhere along the cut.
func _bleed(i: int, spot: int, volume: float) -> void:
	var skin: SkinBlood = _skin[i]
	var sp: Array = SPOTS[spot]
	# Blood gathers at the low end of the cut and mostly leaves from there.
	var low: float = -0.55 * signf(float(sp[2]))
	var along: float = clampf(low + _rng.randfn(0.0, 0.3), -1.0, 1.0) \
		* lerpf(0.007, 0.022, float(state.fighters[i].cut_peak[spot]) / 1000.0)
	skin.start("head", skin.head_point(float(sp[0]) + along * cos(sp[2]) / 0.105, float(sp[1]) + along * sin(sp[2])),
		minf(volume, 1.0), spot)


## Drops thrown off a cut by the shot from fighter `from`.
func _throw(i: int, spot: int, from: int, count: int) -> void:
	var skin: SkinBlood = _skin[i]
	var at: Vector3 = cut_position(i, spot)
	var out: Vector3 = skin.world_normal("head", _source(i, spot))
	var away: Vector3 = (rigs[i] as Node3D).global_position - (rigs[from] as Node3D).global_position
	away.y = 0.0
	away = away.normalized()
	for k: int in mini(count, 7):
		var v: Vector3 = out * _rng.randf_range(0.5, 1.5) + away * _rng.randf_range(-0.2, 0.9) \
			+ Vector3(_rng.randf_range(-0.5, 0.5), _rng.randf_range(0.0, 1.1), _rng.randf_range(-0.5, 0.5))
		_add_drop(at + out * 0.01, v, _rng.randf_range(0.15, 0.5))


# --------------------------------------------------------------------------- what's shown on him

## The cuts themselves. The extra pass on his skin is only there while there is something to draw.
func _show(i: int, delta: float) -> void:
	var f: Object = state.fighters[i]
	var skin: SkinBlood = _skin[i]
	var cuts: Array[Vector4] = []
	var spots: Array[Vector4] = []
	var marked: bool = false
	for s: int in Cuts.COUNT:
		_shown[i][s] = move_toward(float(_shown[i][s]), float(f.cut_sev[s]) / 1000.0, delta * 2.5)
		cuts.append(Vector4(_shown[i][s], float(f.cut_peak[s]) / 1000.0, float(f.cut_wear[s]) / 1000.0, float(f.cut_taped[s])))
		spots.append(Vector4(SPOTS[s][0], SPOTS[s][1], SPOTS[s][2], SPOTS[s][3]))
		marked = marked or int(f.cut_wear[s]) > 100 or int(f.cut_peak[s]) > 0
	var face: Array[Vector4] = []
	for w: int in FaceBlood.COUNT:
		var s: int = FACE_AT + w
		_shown[i][s] = move_toward(float(_shown[i][s]), float(f.face_bleed[w]) / 1000.0, delta * 1.2)
		var wear: float = float(f.face_wear[w]) / 1000.0
		face.append(Vector4(_shown[i][s], wear, FACE[w][0][0], FACE[w][0][1]))
		marked = marked or wear > 0.1
	skin.head_mat.set_shader_parameter("face", face)
	skin.head_mat.set_shader_parameter("face_other", PackedVector2Array([Vector2(FACE[0][1][0], FACE[0][1][1]), Vector2(FACE[1][1][0], FACE[1][1][1])]))
	skin.head_mat.set_shader_parameter("cuts", cuts)
	skin.head_mat.set_shader_parameter("spots", spots)
	rigs[i].set_blood(skin.head_mat if marked or skin.painted else null, skin.body_mat if skin.body_painted else null)


## Between rounds the towel works its way down him, from the forehead to the waist, over the break.
func _corner(i: int) -> void:
	var skin: SkinBlood = _skin[i]
	if _in_corner():
		if _wiped[i] < 0:
			_wiped[i] = 0
			skin.trickles.clear()
		var done: float = 1.0 - float(state.break_frames_left) / float(Cfg.ROUND_BREAK_FRAMES)
		_wipe_to(i, int(clampf(done * 1.25, 0.0, 1.0) * float(SkinBlood.MAP_H)))
	elif _wiped[i] >= 0:
		_wipe_to(i, SkinBlood.MAP_H)
		_wiped[i] = -1


func _wipe_to(i: int, row: int) -> void:
	if row > _wiped[i]:
		if (_skin[i] as SkinBlood).painted:
			(_skin[i] as SkinBlood).wipe_rows(_wiped[i], row)
		_wiped[i] = row


# --------------------------------------------------------------------------- drops and pools

func _add_drop(at: Vector3, v: Vector3, volume: float) -> void:
	if _drops.size() < MAX_DROPS:
		_drops.append([at, v, volume])


func _fly(delta: float) -> void:
	for k: int in range(_drops.size() - 1, -1, -1):
		var d: Array = _drops[k]
		var v: Vector3 = d[1]
		v.y -= GRAVITY * delta
		var from: Vector3 = d[0]
		var to: Vector3 = from + v * delta
		d[1] = v
		d[0] = to
		if to.y <= CANVAS_Y:
			_land(to, d[2])
			_drops.remove_at(k)
		elif _lands_on_body(from, to, d[2]):
			_drops.remove_at(k)
	for k: int in _drops.size():
		var v: Vector3 = _drops[k][1]
		var size: float = lerpf(0.6, 1.25, float(_drops[k][2]))
		var up: Vector3 = v.normalized() if v.length() > 0.1 else Vector3.UP
		var side: Vector3 = up.cross(Vector3.RIGHT if absf(up.x) < 0.8 else Vector3.BACK).normalized()
		var b: Basis = Basis(side * size, up * size * (1.0 + minf(v.length() * 0.45, 1.6)), side.cross(up) * size)
		_drop_mm.set_instance_transform(k, Transform3D(b, _drops[k][0]))
	_drop_mm.visible_instance_count = _drops.size()


## A drop that meets someone's chest stays there: off his own chin, or thrown at the other man.
func _lands_on_body(from: Vector3, to: Vector3, volume: float) -> bool:
	for i: int in _skin.size():
		var skin: SkinBlood = _skin[i]
		if not skin.is_bound():
			continue
		for w: Vector3 in [from.lerp(to, 0.5), to]:
			if skin.outside("chest", w) > 0.0:
				continue
			var p: Vector3 = skin.project("chest", (skin._inv["chest"] as Transform3D) * w)
			if p.y > SkinBlood.WAIST_Y:
				skin.dab("chest", p, lerpf(0.004, 0.009, volume))
				if volume > 0.3:
					skin.start("chest", p, volume * 0.6, -1)
			return true
	return false


## A drop reaches the canvas: it joins the pool it lands in, or makes a new mark (oldest reused).
func _land(at: Vector3, volume: float) -> void:
	var p: Vector3 = Vector3(at.x, CANVAS_Y, at.z)
	var best: int = -1
	var best_d: float = INF
	for k: int in _pools.size():
		var d: float = (_pools[k][0] as Vector3).distance_to(p)
		if d < POOL_MERGE + float(_pools[k][1]) * 0.5 and d < best_d:
			best_d = d
			best = k
	if best >= 0:
		var r: float = _pools[best][1]
		# Same amount of blood on a bigger edge: it grows slower the bigger it is.
		_pools[best][1] = minf(POOL_MAX, sqrt(r * r + POOL_BASE * POOL_BASE * lerpf(0.4, 1.0, volume)))
	else:
		var fresh: Array = [p, POOL_BASE * lerpf(0.6, 1.3, volume), _rng.randf()]
		if _pools.size() < MAX_POOLS:
			_pools.append(fresh)
			best = _pools.size() - 1
		else:
			best = _next_pool
			_pools[best] = fresh
			_next_pool = (_next_pool + 1) % MAX_POOLS
	var pool: Array = _pools[best]
	var turn: Basis = Basis(Vector3.UP, float(pool[2]) * TAU).scaled(Vector3(float(pool[1]), 1.0, float(pool[1])))
	_pool_mm.visible_instance_count = _pools.size()
	_pool_mm.set_instance_transform(best, Transform3D(turn, pool[0]))
	_pool_mm.set_instance_custom_data(best, Color(_now, pool[2], 0, 0))
