## Temporary arena: a small, worn local gym around the cage. Builds the room, the lights and
## the gym clutter only; the arena builds the cage itself (DebugArena._build_cage), sized from
## the sim's fight area. Plain meshes and textures generated in code (no image files), so it's
## cheap and easy to swap for a real arena later.
extends Node3D

const Cfg := preload("res://sim/FightConfig.gd")

const FLOOR_Y: float = -0.1            # the gym floor, just under the cage canvas
const ROOM_HALF_X: float = 6.4
const ROOM_HALF_Z: float = 5.8
const ROOM_HEIGHT: float = 4.4         # floor to ceiling
## Cameras stay this far inside the walls and below the beams.
const CAMERA_MARGIN: float = 0.5
## Heavy bags hanging in the room's corners (floor x / z). Cameras keep BAG_CLEARANCE from them.
const BAG_SPOTS: Array[Vector2] = [Vector2(-5.4, -4.8), Vector2(5.4, -4.8), Vector2(-5.4, 4.8), Vector2(5.4, 4.8)]
const BAG_CLEARANCE: float = 0.65

var _floor_y: float = FLOOR_Y


## How far a camera can go from `from` along the flat direction `dir` and still be inside the
## walls (CAMERA_MARGIN) and clear of the heavy bags. Used to pull the side camera in. `slack`
## eats into both margins (the last-resort stop on the camera's real position uses a little).
static func camera_room(from: Vector3, dir: Vector3, slack: float = 0.0) -> float:
	var t: float = 99.0
	var hx: float = ROOM_HALF_X - CAMERA_MARGIN + slack
	var hz: float = ROOM_HALF_Z - CAMERA_MARGIN + slack
	if dir.x > 0.0001: t = minf(t, (hx - from.x) / dir.x)
	elif dir.x < -0.0001: t = minf(t, (-hx - from.x) / dir.x)
	if dir.z > 0.0001: t = minf(t, (hz - from.z) / dir.z)
	elif dir.z < -0.0001: t = minf(t, (-hz - from.z) / dir.z)
	for b: Vector2 in BAG_SPOTS:
		# Stop short of the first point of the ray that comes within BAG_CLEARANCE of a bag.
		# A ray that just misses the clearance gets a limit that rises steeply the further it
		# misses by, so the limit never jumps as the ray sweeps past (the camera would jump too).
		var to: Vector2 = b - Vector2(from.x, from.z)
		var d2: Vector2 = Vector2(dir.x, dir.z)
		var along: float = to.dot(d2)
		if along <= 0.0:
			continue
		var off: float = sqrt(maxf(to.length_squared() - along * along, 0.0))
		if off < BAG_CLEARANCE - slack:
			t = minf(t, along - sqrt((BAG_CLEARANCE - slack) * (BAG_CLEARANCE - slack) - off * off))
		else:
			t = minf(t, along + (off - BAG_CLEARANCE + slack) * 4.0)
	return maxf(t, 0.0)


## Keeps a camera position inside the room.
static func clamp_camera(p: Vector3, slack: float = 0.0) -> Vector3:
	var m: float = CAMERA_MARGIN - slack
	return Vector3(clampf(p.x, -ROOM_HALF_X + m, ROOM_HALF_X - m),
		clampf(p.y, 0.4, FLOOR_Y + ROOM_HEIGHT - 0.7),
		clampf(p.z, -ROOM_HALF_Z + m, ROOM_HALF_Z - m))


func _ready() -> void:
	_build_lighting()
	_build_room()
	_build_lamps()
	_build_gym_details()


# --------------------------------------------------------------------------- lighting

func _build_lighting() -> void:
	var env: Environment = Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.05, 0.045, 0.04)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.62, 0.57, 0.5)
	env.ambient_light_energy = 0.3
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var we: WorldEnvironment = WorldEnvironment.new()
	we.environment = env
	add_child(we)

	# Main light: one shadowed spot straight down over the ring (the lamps over the ring).
	# It has to hang below the lamp shades (_build_lamps), or they block it: no light, no shadows.
	var spot: SpotLight3D = SpotLight3D.new()
	spot.position = Vector3(0, FLOOR_Y + ROOM_HEIGHT - 0.9, 0)
	spot.rotation_degrees = Vector3(-90, 0, 0)
	spot.spot_angle = 62.0
	spot.spot_range = 8.0
	spot.spot_attenuation = 0.6
	spot.light_energy = 2.4
	spot.light_color = Color(1.0, 0.95, 0.86)
	spot.shadow_enabled = true
	spot.shadow_blur = 1.5
	add_child(spot)

	# Soft fill so the fighters' faces read from any camera angle (no shadows: cheap).
	var fill: DirectionalLight3D = DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-35, 140, 0)
	fill.light_energy = 0.35
	fill.light_color = Color(1.0, 0.92, 0.8)
	add_child(fill)

	# Warm light around the rest of the gym, from the high windows and the side lamps.
	for p: Vector3 in [Vector3(-4.6, 3.3, -4.0), Vector3(4.6, 3.3, -4.0), Vector3(-4.6, 3.3, 4.0), Vector3(4.6, 3.3, 4.0)]:
		var omni: OmniLight3D = OmniLight3D.new()
		omni.position = p
		omni.omni_range = 6.5
		omni.light_energy = 0.45
		omni.light_color = Color(1.0, 0.85, 0.65)
		add_child(omni)


# --------------------------------------------------------------------------- room

func _build_room() -> void:
	var floor_mat: StandardMaterial3D = StandardMaterial3D.new()
	floor_mat.albedo_texture = _plank_texture()
	floor_mat.uv1_scale = Vector3(14, 14, 1)
	floor_mat.roughness = 0.75
	floor_mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	_box(Vector3(ROOM_HALF_X * 2, 0.1, ROOM_HALF_Z * 2), Vector3(0, _floor_y - 0.05, 0), floor_mat)

	var brick: StandardMaterial3D = StandardMaterial3D.new()
	brick.albedo_texture = _brick_texture()
	brick.uv1_scale = Vector3(1, 1, 1)
	brick.uv1_triplanar = true
	brick.uv1_world_triplanar = true
	brick.uv1_scale = Vector3(0.35, 0.35, 0.35)
	brick.roughness = 0.95
	brick.albedo_color = Color(0.85, 0.82, 0.78)
	var paint: StandardMaterial3D = _mat(Color(0.2, 0.25, 0.22))
	var top: float = _floor_y + ROOM_HEIGHT
	var mid_y: float = (_floor_y + top) * 0.5
	# Four walls, each with a darker painted band along the bottom.
	var walls: Array = [
		[Vector3(ROOM_HALF_X * 2, ROOM_HEIGHT, 0.3), Vector3(0, mid_y, -ROOM_HALF_Z), Vector3(0, 0, 1)],
		[Vector3(ROOM_HALF_X * 2, ROOM_HEIGHT, 0.3), Vector3(0, mid_y, ROOM_HALF_Z), Vector3(0, 0, -1)],
		[Vector3(0.3, ROOM_HEIGHT, ROOM_HALF_Z * 2), Vector3(-ROOM_HALF_X, mid_y, 0), Vector3(1, 0, 0)],
		[Vector3(0.3, ROOM_HEIGHT, ROOM_HALF_Z * 2), Vector3(ROOM_HALF_X, mid_y, 0), Vector3(-1, 0, 0)],
	]
	for w: Array in walls:
		_box(w[0], w[1], brick)
		var band: Vector3 = w[0]
		band.y = 1.3
		var inward: Vector3 = w[2]
		_box(band + inward.abs() * 0.02, Vector3((w[1] as Vector3).x, _floor_y + 0.65, (w[1] as Vector3).z) + inward * 0.17, paint)

	# Ceiling and its steel beams.
	_box(Vector3(ROOM_HALF_X * 2, 0.2, ROOM_HALF_Z * 2), Vector3(0, top + 0.1, 0), _mat(Color(0.16, 0.14, 0.12)))
	var steel: StandardMaterial3D = _mat(Color(0.12, 0.13, 0.14))
	steel.metallic = 0.6
	steel.roughness = 0.5
	for x: float in [-4.2, 0.0, 4.2]:
		_box(Vector3(0.22, 0.32, ROOM_HALF_Z * 2), Vector3(x, top - 0.25, 0), steel)

	# High windows on the side walls: bright panes with dark frames.
	var glass: StandardMaterial3D = StandardMaterial3D.new()
	glass.albedo_color = Color(0.95, 0.9, 0.78)
	glass.emission_enabled = true
	glass.emission = Color(1.0, 0.92, 0.75)
	glass.emission_energy_multiplier = 0.55
	var frame: StandardMaterial3D = _mat(Color(0.1, 0.1, 0.1))
	for side: float in [-1.0, 1.0]:
		for z: float in [-3.0, 0.0, 3.0]:
			var x: float = side * (ROOM_HALF_X - 0.17)
			_box(Vector3(0.04, 1.1, 1.3), Vector3(x, _floor_y + 3.5, z), glass)
			_box(Vector3(0.06, 0.06, 1.4), Vector3(x, _floor_y + 3.5, z), frame)
			_box(Vector3(0.06, 1.2, 0.06), Vector3(x, _floor_y + 3.5, z), frame)


# --------------------------------------------------------------------------- lamps

func _build_lamps() -> void:
	# Three long lamp shades over the cage with glowing undersides (the spot light is them).
	var shade: StandardMaterial3D = _mat(Color(0.15, 0.17, 0.16))
	var bulb: StandardMaterial3D = StandardMaterial3D.new()
	bulb.albedo_color = Color(1, 0.97, 0.9)
	bulb.emission_enabled = true
	bulb.emission = Color(1, 0.95, 0.85)
	bulb.emission_energy_multiplier = 0.8
	var y: float = FLOOR_Y + ROOM_HEIGHT - 0.75
	var top: float = FLOOR_Y + ROOM_HEIGHT
	for x: float in [-1.3, 0.0, 1.3]:
		_box(Vector3(0.45, 0.16, 2.0), Vector3(x, y, 0), shade)
		_box(Vector3(0.38, 0.02, 1.9), Vector3(x, y - 0.09, 0), bulb)
		for z: float in [-0.8, 0.8]:
			_cylinder(0.01, top - y, Vector3(x, (top + y) * 0.5, z), shade)


# --------------------------------------------------------------------------- details

func _build_gym_details() -> void:
	# Heavy bags hanging in the corners of the room, clear of the cage.
	var leather: StandardMaterial3D = _mat(Color(0.33, 0.2, 0.12))
	leather.roughness = 0.6
	var chain: StandardMaterial3D = _mat(Color(0.25, 0.25, 0.26))
	chain.metallic = 0.8
	var top: float = _floor_y + ROOM_HEIGHT
	for p: Vector2 in BAG_SPOTS:
		_cylinder(0.19, 1.15, Vector3(p.x, _floor_y + 1.35, p.y), leather)
		_cylinder(0.01, top - (_floor_y + 1.93), Vector3(p.x, (top + _floor_y + 1.93) * 0.5, p.y), chain)
	# Benches along the long walls.
	var wood: StandardMaterial3D = _mat(Color(0.38, 0.26, 0.15))
	for z: float in [-ROOM_HALF_Z + 0.5, ROOM_HALF_Z - 0.5]:
		_box(Vector3(2.2, 0.42, 0.42), Vector3(0, _floor_y + 0.21, z), wood)
	# Old fight posters with fighters on them, on all four walls.
	var poses: Array = POSES.keys()
	var k: int = 0
	var spots: Array = []
	for x: float in [-3.9, -1.3, 1.3, 3.9]:
		spots.append([Vector3(x, _floor_y + 2.1, -ROOM_HALF_Z + 0.17), 0.0])
		spots.append([Vector3(x, _floor_y + 2.1, ROOM_HALF_Z - 0.17), PI])
	for z: float in [-2.0, 2.0]:
		spots.append([Vector3(-ROOM_HALF_X + 0.17, _floor_y + 2.1, z), PI * 0.5])
		spots.append([Vector3(ROOM_HALF_X - 0.17, _floor_y + 2.1, z), -PI * 0.5])
	for sp: Array in spots:
		var poster: MeshInstance3D = MeshInstance3D.new()
		var q: QuadMesh = QuadMesh.new()
		q.size = Vector2(0.95, 1.33)
		poster.mesh = q
		var m: StandardMaterial3D = StandardMaterial3D.new()
		m.albedo_texture = _poster_texture(String(poses[k % poses.size()]), k)
		m.roughness = 0.9
		poster.material_override = m
		poster.position = sp[0]
		poster.rotation.y = float(sp[1])
		add_child(poster)
		k += 1


# --------------------------------------------------------------------------- posters

## Fighter poses for the posters, as 2D joints on a 100 x 140 poster (y down): head, neck,
## pelvis, then [shoulder/hip, elbow/knee, hand/foot] for each arm and leg.
const POSES: Dictionary = {
	"guard": {"head": Vector2(50, 34), "neck": Vector2(50, 44), "pelvis": Vector2(50, 80),
		"arms": [[Vector2(42, 48), Vector2(36, 60), Vector2(44, 40)], [Vector2(58, 48), Vector2(64, 60), Vector2(56, 42)]],
		"legs": [[Vector2(45, 80), Vector2(38, 100), Vector2(34, 122)], [Vector2(55, 80), Vector2(62, 100), Vector2(68, 122)]]},
	"jab": {"head": Vector2(46, 34), "neck": Vector2(48, 44), "pelvis": Vector2(52, 80),
		"arms": [[Vector2(42, 48), Vector2(28, 46), Vector2(12, 42)], [Vector2(56, 48), Vector2(62, 58), Vector2(52, 40)]],
		"legs": [[Vector2(47, 80), Vector2(38, 100), Vector2(30, 122)], [Vector2(57, 80), Vector2(64, 100), Vector2(72, 122)]]},
	"high kick": {"head": Vector2(62, 36), "neck": Vector2(60, 46), "pelvis": Vector2(54, 80),
		"arms": [[Vector2(55, 50), Vector2(50, 60), Vector2(56, 42)], [Vector2(64, 50), Vector2(76, 62), Vector2(84, 72)]],
		"legs": [[Vector2(58, 80), Vector2(60, 102), Vector2(62, 124)], [Vector2(50, 78), Vector2(34, 60), Vector2(14, 40)]]},
	"uppercut": {"head": Vector2(52, 38), "neck": Vector2(52, 48), "pelvis": Vector2(50, 82),
		"arms": [[Vector2(45, 52), Vector2(40, 62), Vector2(46, 44)], [Vector2(59, 52), Vector2(58, 46), Vector2(56, 26)]],
		"legs": [[Vector2(45, 82), Vector2(36, 100), Vector2(32, 122)], [Vector2(55, 82), Vector2(64, 100), Vector2(66, 122)]]},
	"hook": {"head": Vector2(48, 34), "neck": Vector2(50, 44), "pelvis": Vector2(50, 80),
		"arms": [[Vector2(43, 48), Vector2(28, 46), Vector2(22, 34)], [Vector2(57, 48), Vector2(62, 58), Vector2(54, 40)]],
		"legs": [[Vector2(45, 80), Vector2(38, 100), Vector2(32, 122)], [Vector2(55, 80), Vector2(62, 100), Vector2(68, 122)]]},
	"teep": {"head": Vector2(58, 34), "neck": Vector2(58, 44), "pelvis": Vector2(58, 80),
		"arms": [[Vector2(52, 48), Vector2(46, 58), Vector2(52, 40)], [Vector2(63, 48), Vector2(68, 58), Vector2(62, 42)]],
		"legs": [[Vector2(62, 80), Vector2(64, 102), Vector2(66, 124)], [Vector2(54, 80), Vector2(36, 70), Vector2(16, 76)]]},
}
const POSTER_BG: Array[Color] = [Color(0.86, 0.78, 0.58), Color(0.78, 0.36, 0.22), Color(0.9, 0.86, 0.74),
	Color(0.55, 0.62, 0.6), Color(0.82, 0.66, 0.34)]


## An old fight poster: faded paper, a big fighter silhouette in a pose, and blocks of print
## above and below (bars standing in for the lettering).
static func _poster_texture(pose: String, seed: int) -> ImageTexture:
	var w: int = 100
	var h: int = 140
	var sc: int = 2 # draw at 200 x 280
	var img: Image = Image.create(w * sc, h * sc, false, Image.FORMAT_RGB8)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = seed * 13 + 5
	var bg: Color = POSTER_BG[seed % POSTER_BG.size()]
	img.fill(bg)
	var ink: Color = Color(0.12, 0.1, 0.09)
	var accent: Color = Color(0.65, 0.12, 0.1) if seed % 2 == 0 else Color(0.12, 0.16, 0.35)
	# Print blocks: a headline across the top, smaller lines at the bottom.
	_fill(img, Rect2i(8 * sc, 6 * sc, 84 * sc, 9 * sc), accent)
	_fill(img, Rect2i(16 * sc, 18 * sc, 68 * sc, 4 * sc), ink)
	for row: int in 3:
		var lw: int = rng.randi_range(40, 80)
		_fill(img, Rect2i((100 - lw) / 2 * sc, (125 + row * 4) * sc, lw * sc, 2 * sc), ink)
	# The fighter.
	var p: Dictionary = POSES[pose]
	var flip: bool = seed % 3 == 1
	var tx: Callable = func(v: Vector2) -> Vector2:
		return Vector2((100.0 - v.x) if flip else v.x, v.y) * float(sc)
	_limb(img, tx.call(p["neck"]), tx.call(p["pelvis"]), 8.0 * sc, ink) # torso
	for limb: Array in p["legs"]:
		_limb(img, tx.call(limb[0]), tx.call(limb[1]), 4.0 * sc, ink)
		_limb(img, tx.call(limb[1]), tx.call(limb[2]), 3.4 * sc, ink)
	for limb: Array in p["arms"]:
		_limb(img, tx.call(limb[0]), tx.call(limb[1]), 3.2 * sc, ink)
		_limb(img, tx.call(limb[1]), tx.call(limb[2]), 2.8 * sc, ink)
		_disc(img, tx.call(limb[2]), 4.6 * sc, accent) # glove
	_disc(img, tx.call(p["head"]), 6.5 * sc, ink)
	# Age: a few faded patches.
	for n: int in 6:
		var c: Vector2 = Vector2(rng.randf_range(0, w * sc), rng.randf_range(0, h * sc))
		_blend_disc(img, c, rng.randf_range(6, 16) * sc, bg.lightened(0.25), 0.35)
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


static func _fill(img: Image, r: Rect2i, col: Color) -> void:
	img.fill_rect(r.intersection(Rect2i(0, 0, img.get_width(), img.get_height())), col)


static func _disc(img: Image, c: Vector2, r: float, col: Color) -> void:
	for y: int in range(maxi(0, int(c.y - r)), mini(img.get_height(), int(c.y + r) + 1)):
		for x: int in range(maxi(0, int(c.x - r)), mini(img.get_width(), int(c.x + r) + 1)):
			if Vector2(x, y).distance_to(c) <= r:
				img.set_pixel(x, y, col)


static func _blend_disc(img: Image, c: Vector2, r: float, col: Color, a: float) -> void:
	for y: int in range(maxi(0, int(c.y - r)), mini(img.get_height(), int(c.y + r) + 1)):
		for x: int in range(maxi(0, int(c.x - r)), mini(img.get_width(), int(c.x + r) + 1)):
			if Vector2(x, y).distance_to(c) <= r:
				img.set_pixel(x, y, img.get_pixel(x, y).lerp(col, a))


## A thick rounded stroke (a limb).
static func _limb(img: Image, a: Vector2, b: Vector2, r: float, col: Color) -> void:
	var steps: int = maxi(1, int(a.distance_to(b) / maxf(1.0, r * 0.5)))
	for i: int in steps + 1:
		_disc(img, a.lerp(b, float(i) / float(steps)), r, col)


# --------------------------------------------------------------------------- helpers

func _mat(col: Color) -> StandardMaterial3D:
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = 0.85
	return m


func _box(size: Vector3, pos: Vector3, mat: Material, parent: Node3D = self) -> MeshInstance3D:
	var mi: MeshInstance3D = MeshInstance3D.new()
	var bm: BoxMesh = BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi)
	return mi


func _cylinder(radius: float, height: float, pos: Vector3, mat: Material, parent: Node3D = self) -> MeshInstance3D:
	var mi: MeshInstance3D = MeshInstance3D.new()
	var cm: CylinderMesh = CylinderMesh.new()
	cm.top_radius = radius
	cm.bottom_radius = radius
	cm.height = height
	cm.radial_segments = 12
	mi.mesh = cm
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi)
	return mi


## Worn wooden floorboards, generated (no image files to ship).
static func _plank_texture() -> ImageTexture:
	var img: Image = Image.create(256, 256, false, Image.FORMAT_RGB8)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 7
	var plank_w: int = 32
	for px: int in range(0, 256, plank_w):
		var base: Color = Color(0.36, 0.25, 0.16).darkened(rng.randf_range(0.0, 0.35))
		var joint: int = rng.randi_range(0, 255)
		for x: int in range(px, px + plank_w):
			for y: int in 256:
				var c: Color = base.lightened(0.06 * sin(float(y) * 0.13 + float(x) * 0.7 + float(px)))
				if x == px or y == joint:
					c = base.darkened(0.55)
				img.set_pixel(x, y, c)
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


## Old, patchy brick wall, generated.
static func _brick_texture() -> ImageTexture:
	var img: Image = Image.create(256, 256, false, Image.FORMAT_RGB8)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 11
	var mortar: Color = Color(0.55, 0.52, 0.47)
	img.fill(mortar)
	var bh: int = 16
	var bw: int = 48
	for row: int in range(0, 256 / bh):
		var shift: int = (bw / 2) * (row % 2)
		for col: int in range(-1, 256 / bw + 1):
			var x0: int = col * bw + shift
			# Old brick, half of it painted over long ago and worn back.
			var tone: Color = Color(0.42, 0.32, 0.26).lerp(Color(0.66, 0.62, 0.55), rng.randf())
			tone = tone.darkened(rng.randf_range(0.0, 0.25))
			for x: int in range(maxi(0, x0 + 2), mini(256, x0 + bw - 1)):
				for y: int in range(row * bh + 2, row * bh + bh - 1):
					img.set_pixel(x, y, tone)
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)
