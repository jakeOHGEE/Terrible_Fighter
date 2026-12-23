extends RefCounted
## The blood on ONE fighter's skin (presentation only).
##
## Blood is painted into a small mask that is wrapped round his head, neck and torso; blood_skin.gdshader
## draws it as a second pass on those very meshes. A trickle is a point that crawls over the surface
## of a body part, downhill as the world sees it at that moment, and paints as it goes. So it runs
## sideways when he leans, back toward his ears when he lies on the canvas, and what is already
## painted moves with the skin whatever he does.
##
## Path: cut -> down the face -> along the jaw. There it either drips off (Blood.gd takes the drop)
## or clings, and runs on down the neck and the chest to the waistband. Blood loses volume on dry
## skin and hardly any where it already ran, so a small cut dries up on the cheek while a bad one
## works its way down to the chest.

const HumanBody := preload("res://world/HumanBody.gd")
const SKIN_SHADER := preload("res://world/blood_skin.gdshader")

const MAP_W: int = 256
const MAP_H: int = 416
## Rows of the mask per body part: [first row, rows]. Order = the shader's region index.
const ROWS: Dictionary = {"head": [0, 152], "neck": [152, 64], "chest": [216, 200]}
const PARTS: Array[String] = ["head", "neck", "chest"]
const STAMP_SECONDS: float = 3.0     # drying clock resolution (one byte per texel)
const UPLOAD_EVERY: float = 0.05     # the mask goes to the GPU at most 20 times a second

const MAX_TRICKLES: int = 16
const TRICKLES_PER_CUT: int = 3
const SPEED_MIN: float = 0.018       # m/s down a vertical face, nearly dry...
const SPEED_MAX: float = 0.085       # ...and at its fullest
const WET_SPEED: float = 1.35        # faster where blood already ran
const LOSS_DRY: float = 2.3          # volume lost per metre of dry skin...
const LOSS_WET: float = 0.75         # ...and over an old trail
const WIDTH_MIN: float = 0.0024      # half-width of a trail (m)
const WIDTH_MAX: float = 0.0058
const UNDERSIDE: float = -0.5        # skin facing down more than this: it hangs, drips or clings
const CLING_SHARE: float = 0.55
const WAIST_Y: float = -0.15         # chest space: the shorts start here


class Trickle:
	var part: String = "head"
	var p: Vector3 = Vector3.ZERO    # on the part's surface, in the part's own space
	var volume: float = 0.5
	var spot: int = -1               # the cut it came from (-1 = a drop that landed on him)
	var cling: bool = true
	var phase: float = 0.0
	var last: Vector3 = Vector3.INF  # where it last painted


var trickles: Array[Trickle] = []
var head_mat: ShaderMaterial
var body_mat: ShaderMaterial
var body_painted: bool = false
var painted: bool = false
var _data: PackedByteArray
var _img: Image
var _tex: ImageTexture
var _dirty: bool = false
var _upload_t: float = 0.0
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _geo: Dictionary = {}            # part -> [radius, core half-length, profile]
var _xf: Dictionary = {}             # part -> world transform this frame
var _inv: Dictionary = {}
var now: float = 0.0


func _init(seed_value: int) -> void:
	_rng.seed = seed_value
	_data = PackedByteArray()
	_data.resize(MAP_W * MAP_H * 2)
	_img = Image.create_from_data(MAP_W, MAP_H, false, Image.FORMAT_RG8, _data)
	_tex = ImageTexture.create_from_image(_img)
	head_mat = _make_mat(true)
	body_mat = _make_mat(false)


func _make_mat(is_head: bool) -> ShaderMaterial:
	var m: ShaderMaterial = ShaderMaterial.new()
	m.shader = SKIN_SHADER
	m.set_shader_parameter("is_head", is_head)
	m.set_shader_parameter("blood_map", _tex)
	m.set_shader_parameter("map_rows", float(MAP_H))
	m.set_shader_parameter("stamp_seconds", STAMP_SECONDS)
	return m


## Reads the shape of the parts from the rig once.
func bind(rig: Node) -> void:
	var regions: Array[Vector4] = []
	for part: String in PARTS:
		var cm: CapsuleMesh = (rig.part_node(part) as MeshInstance3D).mesh
		var core: float = cm.height * 0.5 - cm.radius
		_geo[part] = [cm.radius, core, HumanBody.PROFILE[part] if part != "head" else [[0.0, 1.0], [1.0, 1.0]]]
		regions.append(Vector4(float(ROWS[part][0]), float(ROWS[part][1]), core, cm.radius))
	for m: ShaderMaterial in [head_mat, body_mat]:
		m.set_shader_parameter("region", regions)


func is_bound() -> bool:
	return not _geo.is_empty()


func clear() -> void:
	trickles.clear()
	_data.fill(0)
	painted = false
	body_painted = false
	now = 0.0
	_dirty = true
	_upload_t = 0.0


## Where the parts are this frame (animated, or the ragdoll's pieces).
func track(rig: Node) -> void:
	for part: String in PARTS:
		var n: Node3D = rig.part_node(part)
		_xf[part] = n.global_transform
		_inv[part] = n.global_transform.affine_inverse()


# --------------------------------------------------------------------------- the surface

func _profile(part: String, y: float) -> float:
	var g: Array = _geo[part]
	var half: float = float(g[0]) + float(g[1])
	return HumanBody._sample(g[2], (y + half) / (half * 2.0))


## The nearest point on the part's skin.
func project(part: String, p: Vector3) -> Vector3:
	var r: float = _geo[part][0]
	var core: float = _geo[part][1]
	var k: float = _profile(part, p.y)
	var q: Vector3 = Vector3(p.x / k, p.y, p.z / k)
	var c: Vector3 = Vector3(0, clampf(q.y, -core, core), 0)
	var d: Vector3 = q - c
	if d.length_squared() < 1e-8:
		d = Vector3.FORWARD
	q = c + d.normalized() * r
	k = _profile(part, q.y)
	return Vector3(q.x * k, q.y, q.z * k)


func _normal(part: String, p: Vector3) -> Vector3:
	var core: float = _geo[part][1]
	return Vector3(p.x, p.y - clampf(p.y, -core, core), p.z).normalized()


## A point on the head at this angle from the front (+ = his right) and height.
func head_point(angle: float, y: float) -> Vector3:
	return project("head", Vector3(sin(angle) * 0.1, y, -cos(angle) * 0.1))


func to_world(part: String, p: Vector3) -> Vector3:
	return (_xf[part] as Transform3D) * p


func world_normal(part: String, p: Vector3) -> Vector3:
	return ((_inv[part] as Transform3D).basis.transposed() * _normal(part, p)).normalized()


## How far a world point is outside (+) or inside (-) the part's skin, measured across it.
func outside(part: String, w: Vector3) -> float:
	var q: Vector3 = (_inv[part] as Transform3D) * w
	var r: float = _geo[part][0]
	var core: float = _geo[part][1]
	if absf(q.y) >= core + r: # past the tip, or right on it
		return Vector3(q.x, absf(q.y) - core - r, q.z).length()
	var over: float = q.y - clampf(q.y, -core, core)
	return Vector2(q.x, q.z).length() - sqrt(maxf(0.0, r * r - over * over)) * _profile(part, q.y)


func _arc(part: String, y: float) -> float:
	var r: float = _geo[part][0]
	var core: float = _geo[part][1]
	var a: float = absf(y)
	return signf(y) * (a if a <= core else core + r * asin(clampf((a - core) / r, 0.0, 1.0)))


## Texel coordinates of a point on the skin.
func texel(part: String, p: Vector3) -> Vector2:
	var half: float = float(_geo[part][1]) + float(_geo[part][0]) * PI * 0.5
	var rows: Array = ROWS[part]
	return Vector2((atan2(p.x, -p.z) / TAU + 0.5) * MAP_W,
		float(rows[0]) + 1.0 + (_arc(part, p.y) + half) / (half * 2.0) * (float(rows[1]) - 2.0))


## How much blood is on the skin there, 0..1.
func amount_at(part: String, p: Vector3) -> float:
	var t: Vector2 = texel(part, p)
	return float(_data[(clampi(int(t.y), 0, MAP_H - 1) * MAP_W + posmod(int(t.x), MAP_W)) * 2]) / 255.0


# --------------------------------------------------------------------------- painting

## A round dab of blood on the skin, `half` metres in half-width.
func dab(part: String, p: Vector3, half: float, strength: float = 1.0) -> void:
	var t: Vector2 = texel(part, p)
	var ang: float = atan2(p.x, -p.z)
	var scl: Vector3 = (_xf[part] as Transform3D).basis.get_scale() if _xf.has(part) else Vector3.ONE
	var round_scale: float = Vector2(cos(ang) * scl.x, sin(ang) * scl.z).length()
	var mx: float = maxf(0.0005, Vector2(p.x, p.z).length() * TAU / MAP_W * round_scale)
	var rows: Array = ROWS[part]
	var my: float = (float(_geo[part][1]) + float(_geo[part][0]) * PI * 0.5) * 2.0 / (float(rows[1]) - 2.0) * scl.y
	var reach: float = half + 0.0035 # a texel or so past the edge, so the edge fades out smoothly
	var nx: int = mini(ceili(reach / mx), 24)
	var ny: int = mini(ceili(reach / my), 24)
	var stamp: int = clampi(int(now / STAMP_SECONDS), 0, 255)
	var x0: int = floori(t.x)
	var y0: int = floori(t.y)
	for y: int in range(maxi(int(rows[0]), y0 - ny), mini(int(rows[0]) + int(rows[1]) - 1, y0 + ny) + 1):
		var dy: float = (float(y) + 0.5 - t.y) * my
		for x: int in range(x0 - nx, x0 + nx + 1):
			var dx: float = (float(x) + 0.5 - t.x) * mx
			var d: float = sqrt(dx * dx + dy * dy)
			if d > reach + 0.002:
				continue
			var at: int = (y * MAP_W + posmod(x, MAP_W)) * 2
			var v: int = int(255.0 * strength * clampf((reach - d) / 0.005, 0.0, 1.0))
			if v >= _data[at] / 2:
				_data[at + 1] = stamp
			if v > _data[at]:
				_data[at] = v
	painted = true
	if part != "head":
		body_painted = true
	_dirty = true


## Starts a trickle at a point on the skin.
func start(part: String, p: Vector3, volume: float, spot: int) -> void:
	if spot >= 0:
		var own: int = 0
		var thinnest: Trickle = null
		for t: Trickle in trickles:
			if t.spot == spot:
				own += 1
				if thinnest == null or t.volume < thinnest.volume:
					thinnest = t
		if own >= TRICKLES_PER_CUT:
			thinnest.volume = minf(1.0, thinnest.volume + volume * 0.5) # feeds what already runs
			return
	if trickles.size() >= MAX_TRICKLES:
		return
	var n: Trickle = Trickle.new()
	n.part = part
	n.p = project(part, p)
	n.volume = volume
	n.spot = spot
	n.cling = _rng.randf() < CLING_SHARE
	n.phase = _rng.randf() * TAU
	trickles.append(n)


## Moves every trickle. Returns the drops that fell off him: [world position, volume].
func step(delta: float) -> Array:
	now += delta
	var drops: Array = []
	for i: int in range(trickles.size() - 1, -1, -1):
		var fell: float = _crawl(trickles[i], delta)
		if fell > 0.0:
			var t: Trickle = trickles[i]
			drops.append([to_world(t.part, t.p) + world_normal(t.part, t.p) * 0.012, fell])
		if fell >= 0.0:
			trickles.remove_at(i)
	return drops


## One trickle, one frame. -1 = still running, 0 = dried up, > 0 = dripped off with that volume.
func _crawl(t: Trickle, delta: float) -> float:
	var n: Vector3 = world_normal(t.part, t.p)
	var down: Vector3 = Vector3.DOWN - n * Vector3.DOWN.dot(n)
	var slope: float = down.length()
	if n.y < UNDERSIDE and t.part != "neck": # (the neck just ends in the chest, below)
		if not t.cling or t.part == "chest":
			return t.volume
		# Clings to the jaw: creeps in under it to the neck.
		var inward: Vector3 = to_world("neck", Vector3.ZERO) - to_world(t.part, t.p)
		down = inward - n * inward.dot(n)
		slope = 0.6
	if down.length_squared() < 1e-6:
		return 0.0
	down = down.normalized()
	var side: Vector3 = n.cross(down)
	# Skin isn't smooth: it wanders a little, and is drawn into a trail that's already wet.
	t.phase += delta * lerpf(0.6, 1.6, t.volume)
	var steer: float = sin(t.phase) * 0.32 + sin(t.phase * 2.7 + 1.3) * 0.16
	var bi: Basis = (_inv[t.part] as Transform3D).basis
	var look: Vector3 = down * 0.009
	var wl: float = amount_at(t.part, project(t.part, t.p + bi * (look - side * 0.007)))
	var wr: float = amount_at(t.part, project(t.part, t.p + bi * (look + side * 0.007)))
	steer += (wr - wl) * 0.45
	var wet: float = amount_at(t.part, project(t.part, t.p + bi * look))
	var speed: float = lerpf(SPEED_MIN, SPEED_MAX, t.volume) * maxf(0.15, slope) * lerpf(1.0, WET_SPEED, wet)
	var dist: float = speed * delta
	t.p = project(t.part, t.p + bi * ((down + side * steer).normalized() * dist))
	t.volume -= dist * lerpf(LOSS_DRY, LOSS_WET, wet)
	# Runs on to the next part where they meet.
	if t.part != "chest":
		var w: Vector3 = to_world(t.part, t.p)
		for next: String in (["neck", "chest"] if t.part == "head" else ["chest"]):
			# The foot of the neck flares into the chest: hand over before it curls under.
			if outside(next, w) < 0.002 or (t.part == "neck" and (n.y < -0.1 or outside(next, w) < 0.012)):
				_paint_to(t)
				t.p = project(next, (_inv[next] as Transform3D) * w)
				t.part = next
				t.last = Vector3.INF
				break
	elif t.p.y < WAIST_Y:
		_paint_to(t)
		return 0.0 # soaks into the waistband
	if t.last == Vector3.INF or t.last.distance_to(t.p) >= 0.0016 or t.volume < 0.05:
		_paint_to(t)
	return -1.0 if t.volume >= 0.05 else 0.0


## Paints the trail from the last painted point to here (no gaps on a slow frame).
func _paint_to(t: Trickle) -> void:
	var half: float = lerpf(WIDTH_MIN, WIDTH_MAX, clampf(t.volume, 0.0, 1.0)) \
		* (1.0 + 0.22 * sin(t.phase * 5.0) + 0.16 * sin(t.phase * 13.0))
	if t.last == Vector3.INF:
		dab(t.part, t.p, half)
	else:
		var steps: int = clampi(ceili(t.last.distance_to(t.p) / 0.0025), 1, 12)
		for k: int in steps:
			dab(t.part, project(t.part, t.last.lerp(t.p, float(k + 1) / float(steps))), half)
	t.last = t.p


# --------------------------------------------------------------------------- the corner's towel

## Wipes the mask rows [from, to): most of it comes off the face and neck, the chest keeps a stain.
func wipe_rows(from: int, to: int) -> void:
	for y: int in range(maxi(0, from), mini(MAP_H, to)):
		var keep: int = 38 if y < int(ROWS["chest"][0]) else 82 # per 256
		for at: int in range(y * MAP_W * 2, (y + 1) * MAP_W * 2, 2):
			if _data[at] > 0:
				_data[at] = _data[at] * keep / 256
	_dirty = true


## Sends the mask to the GPU when it changed.
func upload(delta: float) -> void:
	_upload_t -= delta
	head_mat.set_shader_parameter("now", now)
	body_mat.set_shader_parameter("now", now)
	if not _dirty or _upload_t > 0.0:
		return
	_dirty = false
	_upload_t = UPLOAD_EVERY
	_img.set_data(MAP_W, MAP_H, false, Image.FORMAT_RG8, _data)
	_tex.update(_img)


## Share of the head's / torso's mask that has blood on it (checks and tests).
func coverage(part: String) -> float:
	var rows: Array = ROWS[part]
	var n: int = 0
	for at: int in range(int(rows[0]) * MAP_W * 2, (int(rows[0]) + int(rows[1])) * MAP_W * 2, 2):
		if _data[at] > 100:
			n += 1
	return float(n) / float(int(rows[1]) * MAP_W)
