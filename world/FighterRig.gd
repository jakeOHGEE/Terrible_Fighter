## Visual fighter: a capsule "mannequin" driven by the deterministic sim.
## PRESENTATION ONLY. Nothing here feeds back into the fight result, so the physics used for
## hit reactions and ragdolls can be as non-deterministic as Godot's physics engine is.
##
## Layers, from bottom to top:
##   1. Pose from the sim (guard, strike frame data, head movement), with sub-frame interpolation.
##   2. Planted feet with a step-drag shuffle.
##   3. Spring physics for hit reactions (snap, fold, buckle, wobble when rocked).
##   4. Full rigid-body ragdoll (Jolt) on knockdowns and KOs, blending back up for knockdowns.
## Replaced by the Blender character later; the same inputs will drive its AnimationTree.
extends Node3D

const Cfg := preload("res://sim/FightConfig.gd")
const MoveDB := preload("res://sim/MoveDB.gd")
const StrikePoses := preload("res://world/StrikePoses.gd")
const HumanBody := preload("res://world/HumanBody.gd")
const MotionClips := preload("res://world/MotionClips.gd")
# Hips and shoulders (handoff 4 phase 1 part B). The torso turn of a strike or step is shared: the
# hips take HIP_YAW_SHARE of it and the shoulders the rest on top, so a punch drives from the hips
# with the shoulders turning further (the "separation" real strikers have), and the legs hang off
# the turning pelvis instead of off a fixed point. Gloves are unaffected (reach / hits unchanged).
const HIP_YAW_SHARE: float = 0.55
const SHOULDER_EXTRA_YAW: float = 0.2 # shoulders turn this much further than the torso pose
const WALK_HIP_COUNTER: float = 1.6  # hips swing this much against the walk clip's shoulder turn
const CLIP_BLEND_PER_S: float = 4.0 # clip weights ease in over ~0.25 s...
const CLIP_FADE_PER_S: float = 10.0 # ...and out over ~0.1 s
## Animation step 2: draw the fighter as one skinned humanoid body (false = the old capsules).
const USE_HUMAN_BODY: bool = true
const FightInput := preload("res://sim/FightInput.gd")
const FighterState := preload("res://sim/FighterState.gd")

const SKIN: Color = Color(0.86, 0.68, 0.55)

# Proportions (metres)
const HIP_Y: float = 0.88
const UPPER_ARM: float = 0.31
const FOREARM: float = 0.3
const THIGH: float = 0.45
const SHIN: float = 0.44
# Pivot (hip) space. Local -Z faces the opponent; orthodox stance, lead side = -X.
const SHOULDER_LEAD: Vector3 = Vector3(-0.2, 0.5, -0.02)
const SHOULDER_REAR: Vector3 = Vector3(0.2, 0.5, 0.03)
const NECK: Vector3 = Vector3(0, 0.6, 0)
const GUARD_LEAD: Vector3 = Vector3(-0.13, 0.64, -0.3)
const GUARD_REAR: Vector3 = Vector3(0.12, 0.62, -0.2)
const BLOCK_LEAD: Vector3 = Vector3(-0.09, 0.7, -0.22)
const BLOCK_REAR: Vector3 = Vector3(0.09, 0.69, -0.2)
const BLOCK_LOW_LEAD: Vector3 = Vector3(-0.13, 0.33, -0.2)  # elbows down over the ribs
const BLOCK_LOW_REAR: Vector3 = Vector3(0.13, 0.31, -0.17)
# Body (feet) space.
const HIP_LEAD: Vector3 = Vector3(-0.11, HIP_Y, 0.0)
const HIP_REAR: Vector3 = Vector3(0.11, HIP_Y, 0.0)
const FOOT_LEAD: Vector3 = Vector3(-0.17, 0.07, -0.26)
const CHECK_LIFT_FRAMES: int = 20
# Tired guard: hands sink to the chest, elbows flare, the high block slips a little too.
const TIRED_GUARD_DROP: Vector3 = Vector3(0.0, -0.19, 0.06)
const TIRED_BLOCK_DROP: Vector3 = Vector3(0.0, -0.06, 0.02)
const TIRED_BLEND_PER_S: float = 0.9 # how fast the look follows the stamina (no snapping) # how long the shin stays up after a low-guard tap
const FOOT_REAR: Vector3 = Vector3(0.19, 0.07, 0.26)

# Shuffle footwork
const STEP_TRIGGER: float = 0.12     # foot steps once it's this far from where it should be (was 0.07: stutter)
const STEP_FORCE_BOTH: float = 0.45  # beyond this both feet may move at once (lunges, pushback)
const STEP_TIME: float = 0.11
const STEP_LIFT: float = 0.03        # low: feet skim the canvas
const STEP_LEAD_AHEAD: float = 0.12  # step ahead of the body so one foot at a time keeps up
const GAIT_STRIDE_PER_SPEED: float = 0.15 # half a stride per m/s of speed
const GAIT_STRIDE_MAX: float = 0.2    # longest half-stride (keeps the feet within reach)
const GAIT_STEP_MIN: float = 0.15
const GAIT_STEP_MAX: float = 0.26
const GAIT_OVERLAP: float = 0.6      # the other foot may lift once this one is 60% through
const GAIT_REACH: float = 0.4        # a planted foot this far behind steps no matter what
const MAX_FRAME_DELTA: float = 1.0 / 20.0
const AIM_START: float = 0.6        # strike clock: start pulling the glove onto the target...
const AIM_END: float = 2.5          # ...and let go of it during the recovery
const HEAD_RADIUS: float = 0.105
const RIBS_RADIUS: float = 0.13
const GLOVE_RADIUS: float = 0.085
const THIGH_RADIUS: float = 0.08
const SHIN_RADIUS: float = 0.062
const KICK_AIM_START: float = 0.45
const KICK_AIM_FULL: float = 0.9
const KICK_AIM_OVERLAP: float = 0.05 # a kick sinks in a little further than a punch
const KICK_OMEGA: float = 48.0      # how tightly the kicking foot follows its path (was 34: landed late)
const SHIN_CONTACT_FROM_FOOT: float = 0.14 # round kicks land with the lower shin, this far up from the foot
const AIM_OVERLAP: float = 0.02     # sink in a touch on contact
const AIM_CROSS_MAX: float = 0.5    # how far past the centre line an aimed punch may finish
const POLE_OMEGA: float = 28.0       # how fast elbows / knees turn to a new direction
const WEIGHT_OMEGA: float = 16.0     # weight shift follows the steps through a spring (no wobble)

# Hit-reaction springs (stiffness, damping ratio < 1 = a little wobble)
const SPRING_K: float = 170.0
const SPRING_ZETA: float = 0.45
const SPRING_K_SHIFT: float = 120.0

# Ragdoll
const GETUP_FRAMES: int = 110        # last frames of a knockdown spent getting up (~1.8 s)
const RAGDOLL_BLEND_TIME: float = 0.15 # final hand-over from physics to the animated rig
const GETUP_TRACK_GAIN: float = 9.0    # how hard the muscles pull parts toward the get-up pose
const LAYER_WORLD: int = 1
const LAYER_RAGDOLL: int = 2

var index: int = 0
var color: Color = Color.RED
var reduced_motion: bool = false
## The other fighter's rig: punches aim at its actual head / ribs so a punch that lands is a
## punch that visibly touches (set by the arena).
var opponent: Node3D = null
var _aim_w: Dictionary = {}
var _kick_hip_w: float = 0.0
var _human: HumanBody = null     # skinned body (built from the first standing pose)
var _human_wait: int = 0
var _rag_mesh: Dictionary = {}    # part -> its ragdoll piece (the skin follows these when down)
var _bounce_t: float = -1.0       # guard-bounce clip clock (0..1), -1 = not started
var _clip_w: Dictionary = {"bounce": 0.0, "walk": 0.0}
var _shorts_mat: StandardMaterial3D
var _tired: float = 0.0          # smoothed fatigue 0..1 (guard sag, hunch, heavy breathing)

var weight_class: int = 1
const WEIGHT_SCALE: Array[Vector3] = [Vector3(0.94, 0.97, 0.94), Vector3.ONE, Vector3(1.13, 1.03, 1.13)]
const WEIGHT_MASS: Array[float] = [0.85, 1.0, 1.2]
var _flinch: float = 0.0          # forearms snap up to the face after a frontal head shot
var _save: float = 0.0            # a hand reaches out to catch balance in a big stagger
var _rag_time: float = 0.0        # seconds since the ragdoll started
var _rag_power: float = 1.0       # how hard the knockdown was (weak ones topple slowly)
var _caught: bool = false         # catch-fall already done this knockdown

# Muscle tone: a hit drops it (arms go loose and sag), then it comes back (~0.6 s).
var _tone: float = 0.0
# How the fighter landed, for the get-up: 0 face up, 1 face down, 2 left side, 3 right side.
var _lie_kind: int = 0
var _lie_offset: Vector3 = Vector3.ZERO   # shift so the lying pose sits where the ragdoll landed
const LIE_ROT: Array[Vector3] = [Vector3(1.45, 0, 0), Vector3(-1.45, 0, 0), Vector3(0, 0, 1.45),
	Vector3(0, 0, -1.45)]
const LIE_POS: Array[Vector3] = [Vector3(0, 0.12, 0.35), Vector3(0, 0.12, -0.35),
	Vector3(-0.35, 0.12, 0), Vector3(0.35, 0.12, 0)]

var _body: Node3D               # whole fighter (tips over on the animated get-up)
var _pivot: Node3D              # hips: twists for strikes, slips, ducks
var _head_pivot: Node3D
var _head_mat: StandardMaterial3D
var _skin_mat: StandardMaterial3D
var _leg_mat: StandardMaterial3D
var _parts: Dictionary = {}     # name -> MeshInstance3D
# Kinematic colliders that follow every limb of the animated fighter, so a falling ragdoll
# lands against, slides off and gets shoved by the other fighter's actual body and limbs.
var _limb_colliders: Dictionary = {} # part name -> AnimatableBody3D
const COLLIDER_PARTS: Array[String] = ["pelvis", "chest", "head", "lead_upper", "rear_upper",
	"lead_fore", "rear_fore", "lead_glove", "rear_glove", "lead_thigh", "rear_thigh",
	"lead_shin", "rear_shin", "lead_foot", "rear_foot"]

# Smoothed pose targets
var _hand: Dictionary = {"lead": GUARD_LEAD, "rear": GUARD_REAR}
var _hand_v: Dictionary = {"lead": Vector3.ZERO, "rear": Vector3.ZERO}
var _kick: Dictionary = {}      # side -> smoothed kicking-foot position (body space)
var _kick_v: Dictionary = {}
var _smooth_ready: bool = false
# Transitions: the body pose from strikes, head movement and guards goes through a fast
# critically damped spring, so a cancel, an interrupted strike or a guard change blends
# instead of snapping (the springs are quick enough that strikes stay sharp).
const ACTION_OMEGA: float = 50.0
const KICK_RELEASE_OMEGA: float = 30.0
var _act: Dictionary = {"rot": Vector3.ZERO, "off": Vector3.ZERO, "ws": Vector3.ZERO}
var _act_v: Dictionary = {"rot": Vector3.ZERO, "off": Vector3.ZERO, "ws": Vector3.ZERO}

# Feet
var _feet: Dictionary = {}      # side -> {planted, from, to, t}
var _prev_render_pos: Vector3 = Vector3.ZERO
var _velocity: Vector3 = Vector3.ZERO
var _shoulder_yaw: float = 0.0     # shoulders' extra turn on top of the torso pose (pivot space)
var _hip_counter: float = 0.0      # extra hip yaw from the walk (hips swing against the shoulders)
var _prev_local_v: Vector3 = Vector3.ZERO
var _lean: Vector3 = Vector3.ZERO
var _last_step_side: String = ""
var _limit_side: Dictionary = {}  # joint -> which edge of its limit it was last held at
var _poles: Dictionary = {}       # smoothed elbow / knee directions (no snapping between moves)
var _poles_v: Dictionary = {}

# Springs
var _spr_rot: Vector3 = Vector3.ZERO
var _spr_rot_v: Vector3 = Vector3.ZERO
var _spr_head: Vector3 = Vector3.ZERO
var _spr_head_v: Vector3 = Vector3.ZERO
var _spr_off: Vector3 = Vector3.ZERO
var _spr_off_v: Vector3 = Vector3.ZERO
var _spr_hands: Vector3 = Vector3.ZERO
var _spr_hands_v: Vector3 = Vector3.ZERO
var _buckle: float = 0.0
var _buckle_v: float = 0.0
var _time: float = 0.0

# Ragdoll
var _ragdoll: Node3D = null
var _rag_bodies: Dictionary = {} # part name -> RigidBody3D
var _rag_blend: float = -1.0     # -1 = not blending back, 0..1 = blending to animated pose
var _getup_active: bool = false  # physics get-up in progress (active ragdoll)
var _getup_g: float = 0.0        # get-up progress 0..1
var _getup_yaw: float = 0.0      # which way he faced on the floor (relative to facing the opponent)
var _rag_from: Dictionary = {}   # part name -> Transform3D captured when blending starts
var _ragdoll_parent: Node3D


func setup(p_index: int, p_color: Color, ragdoll_parent: Node3D) -> void:
	index = p_index
	color = p_color
	_ragdoll_parent = ragdoll_parent
	name = "Fighter%d" % (index + 1)
	_build()


# =========================================================================== building

func _build() -> void:
	_skin_mat = _mat(SKIN)
	_leg_mat = _mat(SKIN)
	_head_mat = _mat(SKIN)
	var glove_mat: StandardMaterial3D = _mat(color)
	var shorts_mat: StandardMaterial3D = _mat(color.darkened(0.15))
	_shorts_mat = shorts_mat

	_body = Node3D.new()
	add_child(_body)
	_pivot = Node3D.new()
	_pivot.position = Vector3(0, HIP_Y, 0)
	_body.add_child(_pivot)

	_parts["pelvis"] = _capsule(0.17, 0.34, shorts_mat, _pivot)
	(_parts["pelvis"] as Node3D).position = Vector3(0, 0.02, 0)
	(_parts["pelvis"] as Node3D).scale = Vector3(1.15, 1, 0.85)
	_parts["chest"] = _capsule(0.16, 0.5, _skin_mat, _pivot)
	(_parts["chest"] as Node3D).position = Vector3(0, 0.33, 0)
	(_parts["chest"] as Node3D).scale = Vector3(1.3, 1, 0.8)
	_head_pivot = Node3D.new()
	_head_pivot.position = NECK
	_pivot.add_child(_head_pivot)
	_parts["neck"] = _capsule(0.05, 0.14, _skin_mat, _head_pivot)
	(_parts["neck"] as Node3D).position = Vector3(0, 0.03, 0)
	_parts["head"] = _capsule(0.105, 0.27, _head_mat, _head_pivot)
	(_parts["head"] as Node3D).position = Vector3(0, 0.16, -0.01)

	for side: String in ["lead", "rear"]:
		_parts[side + "_upper"] = _capsule(0.052, UPPER_ARM + 0.08, _skin_mat, _pivot)
		_parts[side + "_fore"] = _capsule(0.045, FOREARM + 0.06, _skin_mat, _pivot)
		_parts[side + "_glove"] = _sphere(0.085, glove_mat, _pivot)
		_parts[side + "_thigh"] = _capsule(0.08, THIGH + 0.1, shorts_mat, _body)
		_parts[side + "_shin"] = _capsule(0.062, SHIN + 0.08, _leg_mat, _body)
		_parts[side + "_foot"] = _capsule(0.045, 0.22, _leg_mat, _body)
		_feet[side] = {"planted": Vector3.ZERO, "from": Vector3.ZERO, "to": Vector3.ZERO, "t": -1.0}

	for part: String in COLLIDER_PARTS:
		var body: AnimatableBody3D = AnimatableBody3D.new()
		body.top_level = true          # placed in world space every physics frame
		body.sync_to_physics = true    # moves as a kinematic body, so it pushes ragdolls with velocity
		body.collision_layer = LAYER_WORLD
		body.collision_mask = 0
		var cs: CollisionShape3D = CollisionShape3D.new()
		var src: MeshInstance3D = _parts[part]
		if src.mesh is SphereMesh:
			var sph: SphereShape3D = SphereShape3D.new()
			sph.radius = (src.mesh as SphereMesh).radius
			cs.shape = sph
		else:
			var cap: CapsuleShape3D = CapsuleShape3D.new()
			cap.radius = (src.mesh as CapsuleMesh).radius
			cap.height = (src.mesh as CapsuleMesh).height
			cs.shape = cap
		body.add_child(cs)
		add_child(body)
		_limb_colliders[part] = body


## Snap everything to the current position (fight start, new round, teleports).
func reset_pose(world_pos: Vector3, facing_target: Vector3) -> void:
	clear_ragdoll()
	position = world_pos
	_face(facing_target)
	_prev_render_pos = world_pos
	_velocity = Vector3.ZERO
	for side: String in ["lead", "rear"]:
		var f: Dictionary = _feet[side]
		f["planted"] = _body.global_transform * (FOOT_LEAD if side == "lead" else FOOT_REAR)
		f["t"] = -1.0
	_spr_rot = Vector3.ZERO; _spr_rot_v = Vector3.ZERO
	_spr_head = Vector3.ZERO; _spr_head_v = Vector3.ZERO
	_spr_off = Vector3.ZERO; _spr_off_v = Vector3.ZERO
	_spr_hands = Vector3.ZERO; _spr_hands_v = Vector3.ZERO
	_buckle = 0.0; _buckle_v = 0.0
	_body.rotation = Vector3.ZERO
	_body.position = Vector3.ZERO
	_lie_kind = 0
	_lie_offset = Vector3.ZERO
	_tone = 0.0
	_smooth_ready = false
	_act = {"rot": Vector3.ZERO, "off": Vector3.ZERO, "ws": Vector3.ZERO}
	_act_v = {"rot": Vector3.ZERO, "off": Vector3.ZERO, "ws": Vector3.ZERO}


# =========================================================================== per frame

## alpha: 0..1 progress from the previous sim tick to the current one (render interpolation).
func update_visual(f: FighterState, world_pos: Vector3, opp_pos: Vector3, alpha: float,
		delta: float, flash: bool, impact_shake: bool = false) -> void:
	# A long frame (loading, window dragged, slow machine) must not blow the springs up: the
	# stiff ones go unstable if integrated in steps that are too big.
	delta = minf(delta, MAX_FRAME_DELTA)
	_time += delta
	position = world_pos
	_face(opp_pos)
	if impact_shake and not reduced_motion:
		# Tiny tremor on the fighter who got hit while the impact freeze holds.
		position += global_transform.basis.x * 0.014 * sin(_time * 95.0)
	if delta > 0.0:
		var v: Vector3 = (world_pos - _prev_render_pos) / delta
		v.y = 0
		if v.length() > 8.0: # teleport, not movement
			v = Vector3.ZERO
		_velocity = _velocity.lerp(v, clampf(delta * 12.0, 0.0, 1.0))
	_prev_render_pos = world_pos

	_step_springs(delta, f)

	var knee_kd: bool = f.kd_timer > 0 and f.kd_kind == 1 and f.is_ko == 0
	# A leg-kick slip goes down and gets up like a knockdown, just quicker (it isn't one).
	var down_t: int = f.kd_timer if f.kd_timer > 0 else f.slip_timer
	var down: bool = (down_t > 0 and not knee_kd) or f.is_ko == 1
	var getting_up: bool = down_t > 0 and down_t <= GETUP_FRAMES and f.is_ko == 0 and not knee_kd

	# Ragdoll lifecycle: lying -> active-ragdoll get-up -> short hand-over to the animated rig
	if getting_up:
		_getup_g = clampf(1.0 - (float(down_t) - alpha) / float(GETUP_FRAMES), 0.0, 1.0)
	if _ragdoll != null and _rag_blend < 0.0:
		if getting_up and not _getup_active:
			_begin_getup()
		elif _getup_active and (_getup_g >= 0.97 or not down):
			_begin_ragdoll_blend()
		elif not down and not _getup_active:
			_read_landing()
			_begin_ragdoll_blend() # saved by the bell / restart: get up quickly

	_pose(f, alpha, delta, down, getting_up)

	if _ragdoll != null and _rag_blend >= 0.0:
		_rag_blend = minf(1.0, _rag_blend + delta / RAGDOLL_BLEND_TIME)
		_drive_ragdoll_blend(_rag_blend)
		if _rag_blend >= 1.0:
			clear_ragdoll()

	_body.visible = _ragdoll == null
	if USE_HUMAN_BODY:
		if _human != null:
			_human.sync(_rag_mesh if _ragdoll != null else {})
		elif _ragdoll == null and not down and not getting_up:
			# Bind the skin to a real standing pose (the parts are placed from the 2nd frame on).
			_human_wait += 1
			if _human_wait >= 3:
				_human = HumanBody.new()
				_human.build(self, _parts, [_skin_mat, _shorts_mat, _leg_mat])
	_colour(f, flash)


## Keep the limb colliders on the animated limbs (physics step, so their motion has velocity).
func _physics_process(delta: float) -> void:
	if _ragdoll != null and not _pending_pairs.is_empty():
		_update_self_collision()
	if _ragdoll != null and _rag_blend < 0.0:
		if _getup_active:
			_drive_getup()
		else:
			_ragdoll_muscles(delta)
	var active: bool = _ragdoll == null and _body.visible
	for part: String in COLLIDER_PARTS:
		var body: AnimatableBody3D = _limb_colliders[part]
		body.collision_layer = LAYER_WORLD if active else 0
		if not active:
			continue
		var src: MeshInstance3D = _parts[part]
		var xf: Transform3D = src.global_transform
		var scl: Vector3 = xf.basis.get_scale()
		body.global_transform = Transform3D(xf.basis.orthonormalized(), xf.origin)
		var shape: Shape3D = (body.get_child(0) as CollisionShape3D).shape
		if shape is CapsuleShape3D:
			var cap: CapsuleShape3D = shape
			var cm: CapsuleMesh = src.mesh
			cap.radius = cm.radius * minf(scl.x, scl.z)
			cap.height = maxf(cm.height * scl.y, cap.radius * 2.0 + 0.01)


func _face(target: Vector3) -> void:
	var to: Vector3 = target - global_position
	to.y = 0
	if to.length() > 0.01:
		look_at(global_position + to, Vector3.UP) # -Z faces the opponent


# Get-up key poses (body space; hands in body space too). Face up: lie -> sit and plant a hand
# -> one knee -> stand. Face down / side: lie -> hands and knees -> one knee -> stand.
const GU_UP: Array = [
	{"off": Vector3(0, -0.76, 0), "rot": Vector3(1.5, 0, 0),
		"lf": Vector3(-0.15, 0.07, -0.85), "rf": Vector3(0.15, 0.07, -0.8), "kp": Vector3(0, 1, 0),
		"lh": Vector3(-0.36, 0.05, 0.2), "rh": Vector3(0.36, 0.05, 0.2)},
	{"off": Vector3(0, -0.72, 0.05), "rot": Vector3(0.55, 0, 0),
		"lf": Vector3(-0.17, 0.07, -0.5), "rf": Vector3(0.12, 0.07, -0.25), "kp": Vector3(0, 1, -0.3),
		"lh": Vector3(-0.15, 0.45, -0.3), "rh": Vector3(0.36, 0.03, 0.3)},
]
const GU_DOWN: Array = [
	{"off": Vector3(0, -0.76, 0), "rot": Vector3(-1.5, 0, 0),
		"lf": Vector3(-0.15, 0.07, 0.85), "rf": Vector3(0.15, 0.07, 0.8), "kp": Vector3(0, -1, 0),
		"lh": Vector3(-0.3, 0.05, -0.35), "rh": Vector3(0.3, 0.05, -0.35)},
	{"off": Vector3(0, -0.4, 0), "rot": Vector3(-1.2, 0, 0),
		"lf": Vector3(-0.12, 0.07, 0.45), "rf": Vector3(0.12, 0.07, 0.45), "kp": Vector3(0, -1, -0.6),
		"lh": Vector3(-0.22, 0.04, -0.5), "rh": Vector3(0.22, 0.04, -0.5)},
]
const GU_KNEEL: Dictionary = {"off": Vector3(0, -0.42, 0), "rot": Vector3(-0.15, 0, 0),
	"lf": Vector3(-0.17, 0.07, -0.32), "rf": Vector3(0.16, 0.07, 0.45), "kp": Vector3(0, 0.2, -1),
	"lh": Vector3(-0.15, 0.5, -0.3), "rh": Vector3(0.13, 1.15, -0.2)}


# Flash knockdown: drops to one knee, glove on the canvas, then stands back up (no ragdoll).
const GU_TAKE_KNEE: Dictionary = {"off": Vector3(0, -0.45, 0.02), "rot": Vector3(-0.32, 0, 0),
	"lf": Vector3(-0.17, 0.07, -0.34), "rf": Vector3(0.16, 0.07, 0.45), "kp": Vector3(0, 0.2, -1),
	"lh": Vector3(-0.22, 0.09, -0.42), "rh": Vector3(0.1, 0.5, -0.28)}


## p: 0 -> 1 over the knee knockdown count.
func _pose_take_knee(p: float) -> void:
	var stand: Dictionary = {"off": Vector3.ZERO, "rot": Vector3.ZERO, "lf": FOOT_LEAD, "rf": FOOT_REAR,
		"kp": Vector3(0, 0, -1), "lh": GUARD_LEAD + Vector3(0, HIP_Y, 0),
		"rh": GUARD_REAR + Vector3(0, HIP_Y, 0)}
	var a: Dictionary = stand
	var b: Dictionary = GU_TAKE_KNEE
	var t: float = 1.0
	if p < 0.12:
		t = p / 0.12 # drops
	elif p > 0.72:
		a = GU_TAKE_KNEE # gets back up
		b = stand
		t = (p - 0.72) / 0.28
	t = t * t * (3.0 - 2.0 * t)
	var off: Vector3 = (a["off"] as Vector3).lerp(b["off"], t)
	var rot: Vector3 = (a["rot"] as Vector3).lerp(b["rot"], t)
	var on_knee: float = 1.0 - absf(off.y - GU_TAKE_KNEE["off"].y) / 0.45
	off.y += sin(_time * 3.0) * 0.008 * on_knee # breathing hard on the knee
	_body.rotation = Vector3.ZERO
	_body.position = Vector3.ZERO
	_pivot.rotation = rot
	_pivot.position = Vector3(0, HIP_Y, 0) + off
	_head_pivot.rotation = Vector3(0.25 * on_knee, 0, 0) # head down
	var knee_pole: Vector3 = (a["kp"] as Vector3).lerp(b["kp"], t)
	for side: String in ["lead", "rear"]:
		var key: String = "lf" if side == "lead" else "rf"
		var hip: Vector3 = Vector3(-0.11 if side == "lead" else 0.11, HIP_Y + off.y, off.z)
		var foot: Vector3 = (a[key] as Vector3).lerp(b[key], t)
		var pole: Vector3 = Vector3(0, -0.2, -1) if side == "rear" and on_knee > 0.3 else knee_pole
		_place_leg(side, hip, foot, pole)
	for side: String in ["lead", "rear"]:
		var key: String = "lh" if side == "lead" else "rh"
		var hand_body: Vector3 = (a[key] as Vector3).lerp(b[key], t)
		var hand_piv: Vector3 = _pivot.to_local(_body.to_global(hand_body))
		var shoulder: Vector3 = SHOULDER_LEAD if side == "lead" else SHOULDER_REAR
		var elbow_pole: Vector3 = Vector3(-0.6 if side == "lead" else 0.6, -0.5, 0.4)
		_place_arm(side, shoulder, hand_piv, elbow_pole)
		_hand[side] = hand_piv
		_hand_v[side] = Vector3.ZERO


func _pose_getup(g: float) -> void:
	var seq: Array = GU_UP if _lie_kind == 0 else GU_DOWN
	var stand: Dictionary = {"off": Vector3.ZERO, "rot": Vector3.ZERO, "lf": FOOT_LEAD, "rf": FOOT_REAR,
		"kp": Vector3(0, 0, -1), "lh": GUARD_LEAD + Vector3(0, HIP_Y, 0),
		"rh": GUARD_REAR + Vector3(0, HIP_Y, 0)}
	var keys: Array = [seq[0], seq[1], GU_KNEEL, stand]
	var stops: Array[float] = [0.0, 0.3, 0.65, 1.0]
	var k: int = 0
	while k < 2 and g > stops[k + 1]:
		k += 1
	var t: float = clampf((g - stops[k]) / (stops[k + 1] - stops[k]), 0.0, 1.0)
	t = t * t * (3.0 - 2.0 * t)
	var a: Dictionary = keys[k]
	var b: Dictionary = keys[k + 1]
	var off: Vector3 = (a["off"] as Vector3).lerp(b["off"], t)
	var rot: Vector3 = (a["rot"] as Vector3).lerp(b["rot"], t)
	# Rise where he landed, turning from the way he lay to face the opponent as he stands.
	var settle: float = smoothstep(0.55, 1.0, g)
	_body.rotation = Vector3(0, lerp_angle(_getup_yaw, 0.0, settle), 0)
	_body.position = _lie_offset * (1.0 - settle)
	_pivot.rotation = rot
	_pivot.position = Vector3(0, HIP_Y, 0) + off
	_head_pivot.rotation = Vector3(-0.4 * clampf(rot.x, 0.0, 1.0), 0, 0) # chin tucked off the canvas
	var knee_pole: Vector3 = (a["kp"] as Vector3).lerp(b["kp"], t)
	for side: String in ["lead", "rear"]:
		var key: String = "lf" if side == "lead" else "rf"
		var hip: Vector3 = Vector3(-0.11 if side == "lead" else 0.11, HIP_Y + off.y, off.z)
		var foot: Vector3 = (a[key] as Vector3).lerp(b[key], t)
		var pole: Vector3 = knee_pole
		if k >= 1 and side == "rear":
			pole = Vector3(0, -0.2, -1) # the knee that goes down to the canvas
		_place_leg(side, hip, foot, pole)
	for side: String in ["lead", "rear"]:
		var key: String = "lh" if side == "lead" else "rh"
		var hand_body: Vector3 = (a[key] as Vector3).lerp(b[key], t)
		var hand_piv: Vector3 = _pivot.to_local(_body.to_global(hand_body))
		var shoulder: Vector3 = SHOULDER_LEAD if side == "lead" else SHOULDER_REAR
		var elbow_pole: Vector3 = Vector3(-0.6 if side == "lead" else 0.6, -0.5, 0.4)
		_place_arm(side, shoulder, hand_piv, elbow_pole)
	_hand["lead"] = _pivot.to_local(_body.to_global(b["lh"] if t > 0.5 else a["lh"]))
	_hand["rear"] = _pivot.to_local(_body.to_global(b["rh"] if t > 0.5 else a["rh"]))


func _pose(f: FighterState, alpha: float, delta: float, down: bool, getting_up: bool) -> void:
	if f.kd_timer > 0 and f.kd_kind == 1 and f.is_ko == 0 and _ragdoll == null:
		_update_feet(delta, {}, true)
		_kick.clear()
		_pose_take_knee(clampf(1.0 - (float(f.kd_timer) - alpha) / float(Cfg.KNOCKDOWN_KNEE_FRAMES), 0.0, 1.0))
		_act = {"rot": Vector3.ZERO, "off": Vector3.ZERO, "ws": Vector3.ZERO} # stand up into a neutral stance
		_act_v = {"rot": Vector3.ZERO, "off": Vector3.ZERO, "ws": Vector3.ZERO}
		return
	if getting_up:
		_update_feet(delta, {}, true)
		_kick.clear()
		_pose_getup(_getup_g)
		_act = {"rot": Vector3.ZERO, "off": Vector3.ZERO, "ws": Vector3.ZERO} # stand up into a neutral stance
		_act_v = {"rot": Vector3.ZERO, "off": Vector3.ZERO, "ws": Vector3.ZERO}
		return
	var lead_hand: Vector3 = GUARD_LEAD
	var rear_hand: Vector3 = GUARD_REAR
	if f.blocking == 1:
		lead_hand = BLOCK_LEAD
		rear_hand = BLOCK_REAR
	elif f.blocking == 2:
		lead_hand = BLOCK_LOW_LEAD
		rear_hand = BLOCK_LOW_REAR
	# ---- fatigue: blends in below 30% of the tank, all the way when gassed
	var tired_target: float = 1.0 if f.is_gassed() else float(f.fatigue_pm()) / 1000.0
	_tired = move_toward(_tired, tired_target, TIRED_BLEND_PER_S * delta)
	var tw: float = smoothstep(0.0, 1.0, _tired)
	if f.blocking == 0:
		lead_hand += TIRED_GUARD_DROP * tw + Vector3(-0.03, 0, 0) * tw
		rear_hand += TIRED_GUARD_DROP * tw * 0.85 + Vector3(0.03, 0, 0) * tw
	elif f.blocking == 1:
		lead_hand += TIRED_BLOCK_DROP * tw
		rear_hand += TIRED_BLOCK_DROP * tw
	var lead_elbow: Vector3 = Vector3(-0.5 - 0.4 * tw, -1, 0.3)
	var rear_elbow: Vector3 = Vector3(0.5 + 0.4 * tw, -1, 0.3)
	var lead_knee: Vector3 = Vector3(-0.3, 0, -1)
	var rear_knee: Vector3 = Vector3(0.3, 0, -1)
	var kick_foot: Dictionary = {} # side -> body-space foot override while kicking
	_kick_hip_w = 0.0
	var rot: Vector3 = Vector3.ZERO
	var off: Vector3 = Vector3.ZERO
	var striking: bool = false
	if tw > 0.0:
		# Shoulders roll forward, knees soften, and the chest heaves (faster the emptier).
		var breath: float = sin(_time * lerpf(4.0, 7.5, tw))
		rot.x -= 0.1 * tw + 0.025 * tw * breath
		off.y += -0.025 * tw + 0.012 * tw * breath
		off.z += 0.02 * tw

	# ---- stumble on damaged legs: the knee gives, he dips and lurches forward
	if f.stumble > 0:
		var sp: float = sin(PI * (1.0 - (float(f.stumble) - alpha) / float(Cfg.STUMBLE_FRAMES)))
		off.y -= 0.07 * sp
		off.z -= 0.04 * sp
		rot.x -= 0.14 * sp
		rot.z += 0.06 * sp

	# ---- motion clips (animation step 3): guard bounce between exchanges, walk overlay
	var speed_now: float = Vector2(_velocity.x, _velocity.z).length()
	var busy: bool = f.move_id != MoveDB.NONE or f.hitstun > 0 or f.blockstun > 0 or f.evade_type != 0 \
		or f.caught_leg > 0 or f.guard_broken > 0
	var bounce_target: float = 0.0
	if not busy:
		bounce_target = (1.0 - clampf(speed_now / 0.4, 0.0, 1.0)) * (0.45 if f.blocking != 0 else 1.0) \
			* (1.0 - 0.8 * tw)
	var walk_target: float = 0.0 if busy else clampf(speed_now / 0.5, 0.0, 1.0)
	# In over ~0.25 s, out over ~0.1 s (a strike or a block must not wait for the clip).
	for ck: String in ["bounce", "walk"]:
		var tgt: float = bounce_target if ck == "bounce" else walk_target
		var cur: float = _clip_w[ck]
		_clip_w[ck] = move_toward(cur, tgt, (CLIP_BLEND_PER_S if tgt > cur else CLIP_FADE_PER_S) * delta)
	if _bounce_t < 0.0:
		_bounce_t = fposmod(color.h * 3.7, 1.0) # the two fighters bounce out of step
	_bounce_t = fposmod(_bounce_t + delta / MotionClips.length("guard_bounce") * (1.0 - 0.35 * tw), 1.0)
	var wb: float = float(_clip_w["bounce"])
	if wb > 0.001:
		var cb: Dictionary = MotionClips.sample("guard_bounce", _bounce_t)
		off += (cb["off"] as Vector3) * wb
		rot += (cb["rot"] as Vector3) * wb
		lead_hand += (cb["lead_hand"] as Vector3) * wb
		rear_hand += (cb["rear_hand"] as Vector3) * wb
	var walk_hip_y: float = 0.0
	var ww: float = float(_clip_w["walk"])
	if ww > 0.001:
		for side: String in ["lead", "rear"]:
			var st: float = float((_feet[side] as Dictionary)["t"])
			if st < 0.0:
				continue
			var cw: Dictionary = MotionClips.sample("walk", st)
			var mir: float = 1.0 if side == "lead" else -1.0 # the other foot: the mirror image
			off += (cw["off"] as Vector3) * ww
			rot += Vector3((cw["rot"] as Vector3).x, (cw["rot"] as Vector3).y * mir, (cw["rot"] as Vector3).z * mir) * ww
			walk_hip_y -= (cw["rot"] as Vector3).y * mir * ww * WALK_HIP_COUNTER
			lead_hand += (cw["lead_hand"] as Vector3) * mir * ww
			rear_hand += (cw["rear_hand"] as Vector3) * mir * ww

	# ---- strikes, evaluated at a fractional frame so 144 Hz screens stay smooth
	if f.move_id != MoveDB.NONE:
		striking = true
		var m: Dictionary = MoveDB.get_move(f.move_id)
		var fm: float = maxf(0.0, float(f.move_frame) - 1.0 + alpha)
		if f.move_windup_pm != 1000 and f.move_frame < int(m["windup"]):
			# Combo flow / gassed change the wind-up speed: follow the sim's tick counter instead.
			fm = minf(float(m["windup"]),
				maxf(0.0, float(f.move_ticks) - 1.0 + alpha) * 1000.0 / float(f.move_windup_pm))
		# The look of the strike comes from its key poses in StrikePoses.gd, stretched to the
		# sim's frames (presentation only: the sim alone decides when it lands).
		var wu: float = float(m["windup"])
		var ac: float = float(m["active"])
		var rc: float = float(m["recovery"])
		var sc: float = StrikePoses.clock(fm, wu, ac, rc)
		var sb: float = StrikePoses.clock(fm + StrikePoses.BODY_LEAD_FRAMES, wu, ac, rc)
		var reach_z: float = -(float(m["range_mm"]) * 0.001 - 0.3)
		var id: int = f.move_id
		lead_hand = StrikePoses.sample(StrikePoses.track(id, "lead_hand"), sc, lead_hand, reach_z)
		rear_hand = StrikePoses.sample(StrikePoses.track(id, "rear_hand"), sc, rear_hand, reach_z)
		for side: String in ["lead", "rear"]:
			var keys: Array = StrikePoses.track(id, side + "_foot")
			if not keys.is_empty():
				kick_foot[side] = StrikePoses.sample(keys, sc, FOOT_LEAD if side == "lead" else FOOT_REAR, reach_z)
		# Kicks land on the real target too: the shin onto the thigh / ribs / head, the teep's sole
		# onto the stomach (as far as the leg reaches).
		if MoveDB.is_kick(id):
			# The kicking hip rides on the pelvis as it turns over and lifts (that's where a
			# kick's reach comes from).
			_kick_hip_w = smoothstep(0.0, 0.6, sc) * (1.0 - smoothstep(2.0, 3.0, sc))
		if opponent != null and MoveDB.is_kick(id) and id != MoveDB.REAR_KNEE:
			var side_k: String = "lead" if int(m["limb"]) == MoveDB.LIMB_LEAD_LEG else "rear"
			if kick_foot.has(side_k):
				var w_k: float = _aim_weight(sc, true)
				if w_k > 0.0:
					kick_foot[side_k] = (kick_foot[side_k] as Vector3).lerp(_kick_aim(id, side_k, m), w_k)
		rot += StrikePoses.sample(StrikePoses.track(id, "rot"), sb, Vector3.ZERO, reach_z)
		off += StrikePoses.sample(StrikePoses.track(id, "off"), sb, Vector3.ZERO, reach_z)
		lead_elbow = StrikePoses.pole(id, "lead_elbow", lead_elbow)
		rear_elbow = StrikePoses.pole(id, "rear_elbow", rear_elbow)
		lead_knee = StrikePoses.pole(id, "lead_knee", lead_knee)
		rear_knee = StrikePoses.pole(id, "rear_knee", rear_knee)

	# ---- a fresh low-guard tap lifts the lead shin (the check), knee out to the side
	if not striking and f.blocking == 2 and f.guard_age < CHECK_LIFT_FRAMES:
		var cf: float = (float(f.guard_age) + alpha) / float(CHECK_LIFT_FRAMES)
		var lift: float = sin(PI * clampf(cf, 0.0, 1.0))
		kick_foot["lead"] = FOOT_LEAD + Vector3(-0.08, 0.36, -0.06) * lift
		lead_knee = Vector3(-1, 0.2, -0.6)
	# ---- caught kick: the leg stays trapped, the kicker hops on the standing leg
	if f.caught_leg > 0:
		off.y += 0.035 * absf(sin(_time * 13.0))
		rot.x += 0.08

	# ---- head movement (fractional frame too)
	if f.evade_type != 0:
		var ef: float = maxf(0.0, float(f.evade_frame) - 1.0 + alpha)
		var e: float = sin(PI * clampf(ef / float(Cfg.EVADE_TOTAL_FRAMES), 0.0, 1.0))
		match f.evade_type:
			FightInput.EVADE_SLIP_LEFT:
				rot.z += 0.42 * e
				off.x -= 0.08 * e
			FightInput.EVADE_SLIP_RIGHT:
				rot.z -= 0.42 * e
				off.x += 0.08 * e
			FightInput.EVADE_DUCK:
				rot.x -= 0.45 * e
				off.y -= 0.28 * e
	if f.guard_broken > 0 and not striking:
		lead_hand = lead_hand.lerp(Vector3(-0.3, 0.3, -0.15), 0.7)
		rear_hand = rear_hand.lerp(Vector3(0.3, 0.3, -0.1), 0.7)

	# ---- low guard: sit down into the stance and hunch over the body
	if f.blocking == 2 and not striking:
		off.y -= 0.07
		rot.x -= 0.14

	# ---- transitions: blend the action layer (strikes, head movement, guard posture)
	_follow(_act, _act_v, "rot", rot, ACTION_OMEGA, delta)
	_follow(_act, _act_v, "off", off, ACTION_OMEGA, delta)
	rot = _act["rot"]
	off = _act["off"]

	# ---- rocked: legs go loose and the upper body sways
	var rocked: float = clampf(1.0 - float(f.hp_head) / (Cfg.MAX_HP_HEAD * 0.3), 0.0, 1.0)
	if rocked > 0.0 and not down:
		rot.z += sin(_time * 3.1) * 0.12 * rocked
		rot.x += sin(_time * 2.3) * 0.06 * rocked
		off.y -= 0.05 * rocked

	# ---- momentum: lean into the direction of travel and into changes of speed
	var local_v: Vector3 = global_transform.basis.inverse() * _velocity
	var local_a: Vector3 = (local_v - _prev_local_v) / maxf(delta, 0.001)
	_prev_local_v = local_v
	# Fighters keep the head over the stance: only a slight lean forward/back, and almost none
	# sideways (a big sideways tilt reads as toppling over). The weight moves instead (below).
	_lean = _lean.lerp(Vector3(
		local_v.z * 0.03 + local_a.z * 0.005,
		0.0,
		-local_v.x * 0.01 - local_a.x * 0.0015), clampf(delta * 8.0, 0.0, 1.0))
	if not down:
		rot += _lean.limit_length(0.1)
		_follow(_act, _act_v, "ws", _weight_shift(local_v), WEIGHT_OMEGA, delta)
		off += _act["ws"]

	# ---- springs on top (physical hit reactions)
	rot += _spr_rot
	off += _spr_off
	off.y -= _buckle * 0.12
	rot.z += _buckle * 0.18

	# ---- flinch: hands snap up to the face; save: lead hand reaches out and down for balance
	if not striking and _flinch > 0.0:
		var fl: float = smoothstep(0.0, 0.12, _flinch) # quick up, eases off as it expires
		lead_hand = lead_hand.lerp(Vector3(-0.08, 0.76, -0.16), fl)
		rear_hand = rear_hand.lerp(Vector3(0.08, 0.75, -0.15), fl)
	if not striking and _save > 0.0:
		var sv: float = sin(PI * clampf(_save / 0.65, 0.0, 1.0))
		lead_hand = lead_hand.lerp(Vector3(-0.45, 0.05, -0.2), sv)
		rot.x += -0.25 * sv

	# ---- contact: in the last part of the wind-up and through the active frames, the punching
	# hand is pulled onto the opponent's head / ribs (as far as the arm reaches)
	_aim_w = {"lead": 0.0, "rear": 0.0}
	if striking and opponent != null and not MoveDB.is_kick(f.move_id):
		var aim: Dictionary = _punch_aim(f, alpha, rot, off)
		if not aim.is_empty():
			_aim_w[aim["side"]] = float(aim["w"])
			if String(aim["side"]) == "lead":
				lead_hand = lead_hand.lerp(aim["point"], float(aim["w"]))
			else:
				rear_hand = rear_hand.lerp(aim["point"], float(aim["w"]))

	# ---- second-order follow for hands: fluid motion with follow-through, no teleports
	if not _smooth_ready:
		_hand["lead"] = lead_hand
		_hand["rear"] = rear_hand
		_hand_v["lead"] = Vector3.ZERO
		_hand_v["rear"] = Vector3.ZERO
		_smooth_ready = true
	var omega: float = (70.0 if striking else 24.0) * (1.0 - 0.55 * _tone) # fast while striking: no input lag
	var sag: Vector3 = Vector3(0, -0.16, 0.05) * _tone # loose arms drop
	_follow(_hand, _hand_v, "lead", lead_hand + sag, omega, delta)
	_follow(_hand, _hand_v, "rear", rear_hand + sag, omega, delta)
	var hands_jolt: Vector3 = _spr_hands

	# ---- body: lies the way the ragdoll landed, then gets up from there
	var lie_rot: Vector3 = LIE_ROT[_lie_kind]
	var lie_pos: Vector3 = LIE_POS[_lie_kind] + _lie_offset
	if down and not getting_up:
		_body.rotation = lie_rot
		_body.position = lie_pos
	elif getting_up:
		var g: float = 1.0 - float(f.kd_timer if f.kd_timer > 0 else f.slip_timer) / float(GETUP_FRAMES)
		g = g * g * (3.0 - 2.0 * g)
		_body.rotation = lie_rot * (1.0 - g)
		_body.position = lie_pos * (1.0 - g)
	else:
		_body.rotation = Vector3.ZERO
		_body.position = Vector3.ZERO
		_lie_offset = Vector3.ZERO

	_pivot.rotation = rot
	_pivot.position = Vector3(0, HIP_Y, 0) + off
	_head_pivot.rotation = _spr_head + Vector3(rot.x * -0.3, 0, rocked * sin(_time * 2.7) * 0.15)
	# ---- hips vs shoulders: the pelvis keeps only its share of the torso's turn (+ the walk swing)
	_hip_counter = walk_hip_y
	var pelvis_yaw: float = rot.y * HIP_YAW_SHARE + _hip_counter
	(_parts["pelvis"] as Node3D).rotation = Vector3(0, pelvis_yaw - rot.y, 0)
	_shoulder_yaw = rot.y * SHOULDER_EXTRA_YAW
	(_parts["chest"] as Node3D).rotation = Vector3(0, _shoulder_yaw, 0)

	# ---- elbows and knees turn to a move's direction over a few frames instead of snapping
	var pole_targets: Dictionary = {"lead_elbow": lead_elbow, "rear_elbow": rear_elbow,
		"lead_knee": lead_knee, "rear_knee": rear_knee}
	for k: String in pole_targets:
		var want: Vector3 = (pole_targets[k] as Vector3).normalized()
		if not _poles.has(k):
			_poles[k] = want
			_poles_v[k] = Vector3.ZERO
		_follow(_poles, _poles_v, k, want, POLE_OMEGA, delta)
	lead_elbow = _poles["lead_elbow"]
	rear_elbow = _poles["rear_elbow"]
	lead_knee = _poles["lead_knee"]
	rear_knee = _poles["rear_knee"]

	# ---- arms
	for side: String in ["lead", "rear"]:
		var sh: Vector3 = Basis(Vector3.UP, _shoulder_yaw) * (SHOULDER_LEAD if side == "lead" else SHOULDER_REAR)
		# A hook finishing on the chin crosses the centre line; that's allowed only while aimed.
		var cross_max: float = lerpf(HAND_CROSS_MAX, AIM_CROSS_MAX, float(_aim_w.get(side, 0.0)))
		var limited_hand: Vector3 = _limit_hand(side, sh, (_hand[side] as Vector3) + hands_jolt, cross_max)
		if limited_hand != (_hand[side] as Vector3) + hands_jolt:
			# Pull the spring state in too (and kill the outward velocity) so it doesn't fight the limit.
			_hand[side] = limited_hand - hands_jolt
			_hand_v[side] = (_hand_v[side] as Vector3) * 0.5
		_place_arm(side, sh, limited_hand, lead_elbow if side == "lead" else rear_elbow, true)

	# ---- legs: planted shuffle feet unless kicking / down
	var pelvis_xf: Transform3D = Transform3D(
		(_pivot.transform.basis * (_parts["pelvis"] as Node3D).basis).orthonormalized(), _pivot.position)
	_update_feet(delta, kick_foot, down or getting_up)
	for side: String in ["lead", "rear"]:
		var hip_base: Vector3 = HIP_LEAD if side == "lead" else HIP_REAR
		# Hip joints sit on the pelvis and go wherever it goes (turn, tilt, sway, hit reactions);
		# the planted feet are IK targets, so the legs bend to keep them where they are.
		var hip: Vector3 = pelvis_xf * (hip_base - Vector3(0, HIP_Y, 0))
		if kick_foot.has(side) and _kick_hip_w > 0.0:
			var base: Vector3 = HIP_LEAD if side == "lead" else HIP_REAR
			var on_pelvis: Vector3 = Vector3(0, HIP_Y, 0) + off \
				+ Basis.from_euler(rot) * (base - Vector3(0, HIP_Y, 0))
			hip = hip.lerp(on_pelvis, _kick_hip_w)
		var foot_local: Vector3
		if kick_foot.has(side):
			if not _kick.has(side):
				_kick[side] = _body.to_local(_foot_world(side)) # start from the planted foot
				_kick_v[side] = Vector3.ZERO
			_follow(_kick, _kick_v, side, kick_foot[side], KICK_OMEGA, delta)
			foot_local = _kick[side]
		elif down or getting_up:
			foot_local = FOOT_LEAD if side == "lead" else FOOT_REAR
			_kick.erase(side)
		elif _kick.has(side):
			# Kick just ended or was cut short: the foot travels back down to the canvas
			# instead of teleporting to its planted spot.
			var target: Vector3 = _body.to_local(_foot_world(side))
			_follow(_kick, _kick_v, side, target, KICK_RELEASE_OMEGA, delta)
			foot_local = _kick[side]
			if (foot_local - target).length() < 0.01:
				_kick.erase(side)
		else:
			foot_local = _body.to_local(_foot_world(side))
		_place_leg(side, hip, foot_local, lead_knee if side == "lead" else rear_knee, true)


## How much a strike is pulled onto its target at strike-clock `sc`: from the end of the wind-up
## through the active frames, let go during the recovery.
static func _aim_weight(sc: float, kick: bool = false) -> float:
	# A leg is heavier and slower to redirect: kicks start homing in earlier so the foot is
	# there on the first active frame.
	var start: float = KICK_AIM_START if kick else AIM_START
	var full: float = KICK_AIM_FULL if kick else 1.0
	return smoothstep(start, full, sc) * (1.0 - smoothstep(2.0, AIM_END, sc))


## The opponent's point a strike to `zone` lands on (world space) and that target's radius.
func _target_point(zone: int) -> Array:
	var parts: Dictionary = opponent.get("_parts")
	if zone == MoveDB.ZONE_HEAD:
		return [(parts["head"] as Node3D).global_position, HEAD_RADIUS]
	if zone == MoveDB.ZONE_BODY:
		var chest: Node3D = parts["chest"]
		return [chest.global_position - chest.global_transform.basis.y.normalized() * 0.1, RIBS_RADIUS]
	var thigh: Node3D = parts["lead_thigh"]
	return [thigh.global_position, THIGH_RADIUS]


## Where the kicking foot should be (body space) for the kick to land on its target: round kicks
## put the lower shin on it (the foot carries on a little past, across the body), the teep puts
## the sole on it.
func _kick_aim(id: int, side: String, m: Dictionary) -> Vector3:
	var tp: Array = _target_point(int(m["zone"]))
	var t: Vector3 = _body.global_transform.affine_inverse() * (tp[0] as Vector3)
	var hip: Vector3 = HIP_LEAD if side == "lead" else HIP_REAR
	var dir: Vector3 = (t - hip).normalized()
	var contact: Vector3 = t - dir * (float(tp[1]) + SHIN_RADIUS - KICK_AIM_OVERLAP)
	if id == MoveDB.TEEP:
		return contact
	# Round kicks sweep across: rear leg toward the lead side (-x), lead leg the other way.
	var sweep: Vector3 = Vector3(-1, 0, 0) if side == "rear" else Vector3(1, 0, 0)
	return contact + sweep * SHIN_CONTACT_FROM_FOOT


## Where the punching glove should be to touch the opponent this frame (pivot space), and how
## much to blend toward it. Empty when there's nothing to aim at.
func _punch_aim(f: FighterState, alpha: float, rot: Vector3, off: Vector3) -> Dictionary:
	var m: Dictionary = MoveDB.get_move(f.move_id)
	var limb: int = int(m["limb"])
	if limb > MoveDB.LIMB_REAR_HAND:
		return {}
	var wu: float = float(m["windup"])
	var fm: float = maxf(0.0, float(f.move_frame) - 1.0 + alpha)
	if f.move_windup_pm != 1000 and f.move_frame < int(m["windup"]):
		fm = minf(wu, maxf(0.0, float(f.move_ticks) - 1.0 + alpha) * 1000.0 / float(f.move_windup_pm))
	var sc: float = StrikePoses.clock(fm, wu, float(m["active"]), float(m["recovery"]))
	var w: float = _aim_weight(sc)
	if w <= 0.0:
		return {}
	var tp: Array = _target_point(int(m["zone"]))
	var target: Vector3 = tp[0]
	var radius: float = tp[1]
	# This frame's torso placement (the pivot node itself is only updated further down).
	var piv: Transform3D = _body.global_transform * Transform3D(Basis.from_euler(rot), Vector3(0, HIP_Y, 0) + off)
	var t_local: Vector3 = piv.affine_inverse() * target
	var side: String = "lead" if limb == MoveDB.LIMB_LEAD_HAND else "rear"
	var sh: Vector3 = SHOULDER_LEAD if side == "lead" else SHOULDER_REAR
	var dir: Vector3 = (t_local - sh).normalized()
	# Glove surface just touching the target surface.
	var point: Vector3 = t_local - dir * (radius + GLOVE_RADIUS - AIM_OVERLAP)
	return {"side": side, "point": point, "w": w}


## Weight transfer while walking: the hips ride over the planted foot while the other one
## steps, with a small bob, and lead slightly in the direction of travel.
func _weight_shift(local_v: Vector3) -> Vector3:
	var w: Vector3 = Vector3(clampf(local_v.x * 0.02, -0.04, 0.04), 0, 0)
	for side: String in ["lead", "rear"]:
		var ft: Dictionary = _feet[side]
		var t: float = ft["t"]
		if t < 0.0:
			continue
		var other: Dictionary = _feet["rear" if side == "lead" else "lead"]
		var planted_local: Vector3 = _body.to_local(other["planted"])
		var k: float = sin(PI * clampf(t, 0.0, 1.0))
		w.x += clampf(planted_local.x * 0.3, -0.05, 0.05) * k
		w.y -= 0.012 * k
	return w


## Critically damped spring: moves store[key] toward target smoothly (no overshoot, no lag spikes).
static func _follow(store: Dictionary, vel: Dictionary, key: String, target: Vector3, omega: float,
		delta: float) -> void:
	var x: Vector3 = store[key]
	var v: Vector3 = vel[key]
	var steps: int = clampi(int(ceil(delta * 240.0)), 1, 8)
	var h: float = delta / float(steps)
	for _i: int in steps:
		var a: Vector3 = (target - x) * omega * omega - v * 2.0 * omega
		v += a * h
		x += v * h
	store[key] = x
	vel[key] = v


# =========================================================================== shuffle footwork

func _foot_home(side: String) -> Vector3:
	return _body.global_transform * (FOOT_LEAD if side == "lead" else FOOT_REAR)


func _foot_world(side: String) -> Vector3:
	var ft: Dictionary = _feet[side]
	var t: float = ft["t"]
	if t < 0.0:
		return ft["planted"]
	var e: float = t * t * (3.0 - 2.0 * t)
	var p: Vector3 = (ft["from"] as Vector3).lerp(ft["to"], e)
	p.y += sin(PI * t) * STEP_LIFT
	return p


## Feet stay planted on the canvas and step when the body has moved away from them.
## Only one foot moves at a time, the one in the direction of travel first: a step-drag shuffle.
func _update_feet(delta: float, kick_foot: Dictionary, locked: bool) -> void:
	var local_vel: Vector3 = global_transform.basis.inverse() * _velocity
	for side: String in ["lead", "rear"]:
		var ft: Dictionary = _feet[side]
		if locked or kick_foot.has(side):
			# Kicking or down: the foot is animated; re-plant it under the body afterwards.
			ft["planted"] = _foot_home(side)
			ft["t"] = -1.0
			continue
		if float(ft["t"]) >= 0.0:
			ft["t"] = float(ft["t"]) + delta / float(ft.get("dur", STEP_TIME))
			if float(ft["t"]) >= 1.0:
				ft["t"] = -1.0
				ft["planted"] = ft["to"]

	if locked:
		return
	var speed: float = _velocity.length()
	# Distance-driven gait: a foot steps once the body has carried it a stride's worth away from
	# where it belongs, and lands about half a stride ahead, so each step covers a full stride.
	# The stride grows with speed (fewer, longer steps instead of fast tiny ones), and the step
	# takes about as long as the body needs to cover half a stride, so the feet keep pace with
	# the body (no sliding, no gliding).
	var half: float = clampf(speed * GAIT_STRIDE_PER_SPEED, STEP_TRIGGER, GAIT_STRIDE_MAX)
	var trigger: float = half
	var step_time: float = STEP_TIME * 1.4
	var lead_in: Vector3 = Vector3.ZERO
	if speed > 0.05:
		# Lands where its home will be when the step ends, plus half a stride in the direction
		# of travel; it steps again once the body has carried it half a stride behind.
		step_time = clampf(2.0 * half / speed * 0.4, GAIT_STEP_MIN, GAIT_STEP_MAX)
		lead_in = _velocity * step_time + _velocity.normalized() * half * clampf(speed / 0.6, 0.0, 1.0)
	var homes: Dictionary = {}
	var errs: Dictionary = {}
	var stepping: int = 0
	for side: String in ["lead", "rear"]:
		var ft: Dictionary = _feet[side]
		if float(ft["t"]) >= 0.0:
			stepping += 1
		var here: Vector3 = _foot_home(side)
		var home: Vector3 = here + lead_in
		home.y = 0.07
		homes[side] = home
		var p: Vector3 = ft["planted"]
		errs[side] = Vector2(here.x - p.x, here.z - p.z).length()
	# First step from rest: lead foot when going forward or left, rear foot going back or right.
	# After that the feet alternate.
	var first: String = "lead" if (-local_vel.z - local_vel.x * 0.6) >= 0.0 else "rear"
	if _last_step_side != "" and speed > 0.2:
		first = "rear" if _last_step_side == "lead" else "lead"
	var order: Array[String] = [first, "rear" if first == "lead" else "lead"]
	for side: String in order:
		var ft: Dictionary = _feet[side]
		if kick_foot.has(side) or float(ft["t"]) >= 0.0:
			continue
		var err: float = errs[side]
		if err < trigger:
			continue
		# One foot at a time, except: the next foot may lift once the other is most of the way
		# down (an even rhythm instead of stop-start), or at once if it's about to be out of reach.
		if stepping > 0 and err < GAIT_REACH and not _other_nearly_down(side):
			continue
		ft["from"] = ft["planted"]
		ft["to"] = homes[side]
		ft["t"] = 0.0
		ft["dur"] = step_time
		_last_step_side = side
		stepping += 1
		break


func _other_nearly_down(side: String) -> bool:
	var other: Dictionary = _feet["rear" if side == "lead" else "lead"]
	return float(other["t"]) < 0.0 or float(other["t"]) >= GAIT_OVERLAP


# =========================================================================== hit reaction springs

## Physical kick to the springs from a landed (or blocked) strike.
func on_hit(zone: int, damage: int, move_id: int, counter: bool, blocked: bool) -> void:
	var s: float = clampf(float(damage) / 90.0, 0.25, 2.0) * (1.5 if counter else 1.0)
	if reduced_motion:
		s *= 0.5
	if not blocked:
		# Tone drop: the arms go loose and get thrown back, seeded from the hit (no randomness).
		_tone = maxf(_tone, clampf(s * 0.6, 0.0, 1.0))
		var seed_value: float = float(damage * 31 + move_id * 7 + zone)
		var side: float = sin(seed_value * 12.9898) # -1..1, same every time for the same hit
		var kick: Vector3 = Vector3(side * 0.6, -0.4, 1.4) * s
		_hand_v["lead"] = (_hand_v["lead"] as Vector3) + kick
		_hand_v["rear"] = (_hand_v["rear"] as Vector3) + kick * Vector3(-1, 1, 0.8)
	if blocked:
		_spr_rot_v += Vector3(1.2, 0, 0) * s
		_spr_off_v += Vector3(0, 0, 0.5) * s
		_spr_hands_v += Vector3(0, 0, 1.4) * s
		return
	match zone:
		MoveDB.ZONE_HEAD:
			if move_id == MoveDB.LEAD_HOOK:
				# Left hook lands on the right side of the face and turns the head away.
				_spr_head_v += Vector3(1.5, 11.0, 6.0) * s
				_spr_rot_v += Vector3(0.5, 3.0, 1.5) * s
				_spr_off_v += Vector3(-0.25, 0, 0.3) * s
			elif move_id == MoveDB.LEAD_HEAD_KICK:
				# Lead shin lands on the other side of the head (like a left hook, but bigger).
				_spr_head_v += Vector3(2.0, 12.0, 8.0) * s
				_spr_rot_v += Vector3(0.6, 3.2, 2.2) * s
				_spr_off_v += Vector3(-0.35, -0.05, 0.2) * s
			elif move_id == MoveDB.HEAD_KICK:
				# Shin across the side of the head: big sideways whip of head and shoulders.
				_spr_head_v += Vector3(2.0, -13.0, -9.0) * s
				_spr_rot_v += Vector3(0.6, -3.5, -2.6) * s
				_spr_off_v += Vector3(0.4, -0.05, 0.2) * s
			elif move_id == MoveDB.REAR_HOOK:
				_spr_head_v += Vector3(1.5, -11.0, -6.0) * s
				_spr_rot_v += Vector3(0.5, -3.0, -1.5) * s
				_spr_off_v += Vector3(0.25, 0, 0.3) * s
			elif move_id == MoveDB.LEAD_UPPERCUT or move_id == MoveDB.REAR_UPPERCUT \
					or move_id == MoveDB.REAR_KNEE:
				# Chin driven straight up.
				_spr_head_v += Vector3(14.0, 0, 0) * s
				_spr_rot_v += Vector3(3.5, 0, 0) * s
				_spr_off_v += Vector3(0, 0.25, 0.3) * s
			else:
				# Straight shots snap the head back; the hands flinch up to cover.
				_flinch = 0.42
				_spr_head_v += Vector3(10.0, 0, 0) * s
				_spr_rot_v += Vector3(3.0, 0, 0) * s
				_spr_off_v += Vector3(0, 0, 0.6) * s
		MoveDB.ZONE_BODY:
			# Folds forward around the shot and gets driven back.
			var push: float = 1.8 if move_id == MoveDB.TEEP else 0.8
			_spr_rot_v += Vector3(-5.0, 0, 0) * s
			_spr_head_v += Vector3(-2.5, 0, 0) * s
			_spr_off_v += Vector3(0, -0.4, push) * s
			if move_id == MoveDB.BODY_KICK:
				# Round kick to the ribs: folds sideways over the liver.
				_spr_rot_v += Vector3(0, -1.2, -2.2) * s
				_spr_off_v += Vector3(0.35, 0, 0) * s
			elif move_id == MoveDB.LEAD_BODY_KICK:
				_spr_rot_v += Vector3(0, 1.1, 2.0) * s
				_spr_off_v += Vector3(-0.3, 0, 0) * s
		_:
			# Leg kick buckles the lead leg.
			_buckle_v += 5.0 * s
			_spr_rot_v += Vector3(0, -1.0, 1.5) * s


func set_weight_class(k: int) -> void:
	weight_class = k
	_body.scale = WEIGHT_SCALE[k]


## Big hit: off balance. Lean with the push; past the save line a hand reaches out.
func on_stagger(eff: int, save: bool) -> void:
	var s: float = clampf(float(eff) / 1000.0, 0.2, 1.2) * (0.5 if reduced_motion else 1.0)
	_spr_rot_v += Vector3(4.0, 0, 0) * s
	_spr_off_v += Vector3(0, -0.3, 0.9) * s
	_tone = maxf(_tone, clampf(s * 0.8, 0.0, 1.0))
	if save:
		_save = 0.65


## Slammed into the fence: rattled, and bounced back off it toward the middle.
func on_cage() -> void:
	var s: float = 0.5 if reduced_motion else 1.0
	_tone = maxf(_tone, 0.6 * s)
	_spr_rot_v += Vector3(-3.0, 0, 0) * s
	_spr_off_v += Vector3(0, -0.2, -0.8) * s


func _step_springs(delta: float, f: FighterState) -> void:
	_flinch = maxf(0.0, _flinch - delta)
	_save = maxf(0.0, _save - delta)
	var rocked: float = clampf(1.0 - float(f.hp_head) / (Cfg.MAX_HP_HEAD * 0.3), 0.0, 1.0)
	_tone = maxf(rocked * 0.5, _tone - delta * 1.6)
	var c: float = 2.0 * sqrt(SPRING_K) * SPRING_ZETA
	var cs: float = 2.0 * sqrt(SPRING_K_SHIFT) * 0.6
	var steps: int = clampi(int(ceil(delta / (1.0 / 240.0))), 1, 8)
	var h: float = delta / float(steps)
	for _i: int in steps:
		_spr_rot_v += (-SPRING_K * _spr_rot - c * _spr_rot_v) * h
		_spr_rot += _spr_rot_v * h
		_spr_head_v += (-SPRING_K * _spr_head - c * _spr_head_v) * h
		_spr_head += _spr_head_v * h
		_spr_off_v += (-SPRING_K_SHIFT * _spr_off - cs * _spr_off_v) * h
		_spr_off += _spr_off_v * h
		_spr_hands_v += (-SPRING_K * _spr_hands - c * _spr_hands_v) * h
		_spr_hands += _spr_hands_v * h
		# Damaged legs recover from a buckle more slowly.
		var leg_k: float = SPRING_K * lerpf(0.45, 1.0, float(f.hp_legs) / float(Cfg.MAX_HP_LEGS))
		_buckle_v += (-leg_k * _buckle - 2.0 * sqrt(leg_k) * 0.5 * _buckle_v) * h
		_buckle += _buckle_v * h
	_spr_rot = _spr_rot.limit_length(0.9)
	_spr_head = _spr_head.limit_length(1.1)
	_spr_off = _spr_off.limit_length(0.35)
	_spr_hands = _spr_hands.limit_length(0.2)
	_buckle = clampf(_buckle, -0.5, 1.2)


# =========================================================================== ragdoll

## Swap the animated mannequin for physics bodies and launch them away from the attacker.
func start_ragdoll(from_world: Vector3, zone: int, damage: int, counter: bool) -> void:
	clear_ragdoll()
	_ragdoll = Node3D.new()
	_ragdoll.name = "Ragdoll%d" % (index + 1)
	_ragdoll_parent.add_child(_ragdoll)

	var masses: Dictionary = {"pelvis": 11.0, "chest": 16.0, "head": 5.5,
		"lead_upper": 2.2, "rear_upper": 2.2, "lead_fore": 1.8, "rear_fore": 1.8,
		"lead_thigh": 8.0, "rear_thigh": 8.0, "lead_shin": 4.5, "rear_shin": 4.5}
	for part: String in masses:
		_rag_bodies[part] = _make_rag_body(part, float(masses[part]) * WEIGHT_MASS[weight_class])
	# Extra meshes ride on their parent bodies.
	_attach_mesh("neck", "chest")
	_attach_mesh("lead_glove", "lead_fore")
	_attach_mesh("rear_glove", "rear_fore")
	_attach_mesh("lead_foot", "lead_shin")
	_attach_mesh("rear_foot", "rear_shin")

	var P: Transform3D = _pivot.global_transform
	var B: Transform3D = _body.global_transform
	_cone("pelvis", "chest", P * Vector3(0, 0.12, 0), 0.5, 0.3)
	_cone("chest", "head", _head_pivot.global_position, 0.6, 0.5)
	for side: String in ["lead", "rear"]:
		var shoulder: Vector3 = P * (SHOULDER_LEAD if side == "lead" else SHOULDER_REAR)
		var elbow: Vector3 = _joint_world[side + "_elbow"]
		var hip: Vector3 = B * (HIP_LEAD if side == "lead" else HIP_REAR)
		var knee: Vector3 = _joint_world[side + "_knee"]
		_cone("chest", side + "_upper", shoulder, 1.3, 0.6)
		_bend_hinge(side + "_upper", side + "_fore", shoulder, elbow,
			(_rag_bodies[side + "_fore"] as Node3D).global_position * 2.0 - elbow,
			_joint_world[side + "_elbow_pole"], ELBOW_MAX_BEND)
		_cone("pelvis", side + "_thigh", hip, 1.0, 0.4)
		_bend_hinge(side + "_thigh", side + "_shin", hip, knee,
			(_rag_bodies[side + "_shin"] as Node3D).global_position * 2.0 - knee,
			_joint_world[side + "_knee_pole"], KNEE_MAX_BEND)

	_init_self_collision()

	# Launch: the whole body carries the fighter's momentum and tips away from the punch;
	# the struck part gets the big impulse.
	var away: Vector3 = global_position - from_world
	away.y = 0
	away = away.normalized() if away.length() > 0.01 else global_transform.basis.z
	var power: float = (1.6 if counter else 1.0) * clampf(float(damage) / 80.0, 0.6, 2.0)
	power /= WEIGHT_MASS[weight_class] # heavies get moved less
	_rag_power = power
	_rag_time = 0.0
	_caught = false
	for part: String in _rag_bodies:
		var rb: RigidBody3D = _rag_bodies[part]
		rb.linear_velocity = _velocity * 0.8 + away * 0.6
	var struck: String = ["head", "chest", "lead_shin"][clampi(zone, 0, 2)]
	var impulse: Vector3 = (away * 9.0 + Vector3.UP * 1.5) * power
	if zone == MoveDB.ZONE_LEGS:
		impulse = (away * 3.0 + global_transform.basis.x * 6.0) * power # legs swept out
	(_rag_bodies[struck] as RigidBody3D).apply_central_impulse(impulse)
	(_rag_bodies["chest"] as RigidBody3D).apply_central_impulse(away * 6.0 * power)
	_rag_blend = -1.0
	_body.visible = false


# ---------------------------------------------------------------- ragdoll self-collision

const JOINTED_PAIRS: Array = [["pelvis", "chest"], ["chest", "head"],
	["chest", "lead_upper"], ["chest", "rear_upper"], ["lead_upper", "lead_fore"],
	["rear_upper", "rear_fore"], ["pelvis", "lead_thigh"], ["pelvis", "rear_thigh"],
	["lead_thigh", "lead_shin"], ["rear_thigh", "rear_shin"]]
var _pending_pairs: Array = [] # [RigidBody3D, RigidBody3D] currently excepted because they overlapped
var _hinges: Array = []        # [upper name, lower name, HingeJoint3D] for tests/debug


func _init_self_collision() -> void:
	_pending_pairs.clear()
	var names: Array = _rag_bodies.keys()
	for a: int in names.size():
		for b: int in range(a + 1, names.size()):
			var na: String = names[a]
			var nb: String = names[b]
			if _is_jointed(na, nb):
				continue # the joint already handles neighbours
			var ra: RigidBody3D = _rag_bodies[na]
			var rb: RigidBody3D = _rag_bodies[nb]
			if _capsule_gap(ra, rb) < 0.01:
				ra.add_collision_exception_with(rb)
				_pending_pairs.append([ra, rb])


func _is_jointed(a: String, b: String) -> bool:
	for p: Array in JOINTED_PAIRS:
		if (p[0] == a and p[1] == b) or (p[0] == b and p[1] == a):
			return true
	return false


## Re-enable collision between parts as soon as they've separated.
func _update_self_collision() -> void:
	var keep: Array = []
	for pair: Array in _pending_pairs:
		var ra: RigidBody3D = pair[0]
		var rb: RigidBody3D = pair[1]
		if _capsule_gap(ra, rb) > 0.02:
			ra.remove_collision_exception_with(rb)
		else:
			keep.append(pair)
	_pending_pairs = keep


## Surface gap between two capsule bodies (negative = overlapping).
static func _capsule_gap(a: RigidBody3D, b: RigidBody3D) -> float:
	var ca: CapsuleShape3D = a.get_meta("capsule")
	var cb: CapsuleShape3D = b.get_meta("capsule")
	var ax: Vector3 = a.global_transform.basis.y.normalized() * maxf(0.0, ca.height * 0.5 - ca.radius)
	var bx: Vector3 = b.global_transform.basis.y.normalized() * maxf(0.0, cb.height * 0.5 - cb.radius)
	var d: float = _segment_distance(a.global_position - ax, a.global_position + ax,
		b.global_position - bx, b.global_position + bx)
	return d - ca.radius - cb.radius


## Closest distance between segments p1-q1 and p2-q2.
static func _segment_distance(p1: Vector3, q1: Vector3, p2: Vector3, q2: Vector3) -> float:
	var d1: Vector3 = q1 - p1
	var d2: Vector3 = q2 - p2
	var r: Vector3 = p1 - p2
	var a: float = d1.dot(d1)
	var e: float = d2.dot(d2)
	var f: float = d2.dot(r)
	var s: float = 0.0
	var t: float = 0.0
	if a <= 1e-8 and e <= 1e-8:
		return r.length()
	if a <= 1e-8:
		t = clampf(f / e, 0.0, 1.0)
	else:
		var c: float = d1.dot(r)
		if e <= 1e-8:
			s = clampf(-c / a, 0.0, 1.0)
		else:
			var b: float = d1.dot(d2)
			var denom: float = a * e - b * b
			s = clampf((b * f - c * e) / denom, 0.0, 1.0) if denom > 1e-8 else 0.0
			t = (b * s + f) / e
			if t < 0.0:
				t = 0.0
				s = clampf(-c / a, 0.0, 1.0)
			elif t > 1.0:
				t = 1.0
				s = clampf((b - c) / a, 0.0, 1.0)
	return ((p1 + d1 * s) - (p2 + d2 * t)).length()


func clear_ragdoll() -> void:
	if _ragdoll != null:
		_ragdoll.queue_free()
	_ragdoll = null
	_rag_bodies.clear()
	_rag_from.clear()
	_pending_pairs.clear()
	_hinges.clear()
	_rag_mesh.clear()
	_rag_blend = -1.0
	_getup_active = false
	if _body != null:
		_body.visible = true


## The head mesh (blood marks hang off it). While ragdolled, the head's ragdoll piece.
func head_node() -> Node3D:
	if _ragdoll != null and _rag_mesh.has("head"):
		return _rag_mesh["head"]
	return _parts.get("head")


func is_ragdolled() -> bool:
	return _ragdoll != null


## Centre of the ragdoll's chest (camera follows it during knockdowns).
func ragdoll_focus() -> Vector3:
	if _ragdoll != null and _rag_bodies.has("chest"):
		return (_rag_bodies["chest"] as RigidBody3D).global_position
	return global_position + Vector3.UP * 1.1


func _make_rag_body(part: String, mass: float) -> RigidBody3D:
	var src: MeshInstance3D = _parts[part]
	var xf: Transform3D = src.global_transform
	var scl: Vector3 = xf.basis.get_scale()
	var rb: RigidBody3D = RigidBody3D.new()
	rb.mass = mass
	rb.linear_damp = 0.15
	rb.angular_damp = 1.5
	rb.continuous_cd = true
	rb.collision_layer = LAYER_RAGDOLL
	# Collides with the world, the other fighter AND its own limbs (no clipping through itself).
	# Parts that start out overlapping (a forearm resting against the chest in the guard) get a
	# temporary exception that is lifted as soon as they separate; see _update_self_collision.
	rb.collision_mask = LAYER_WORLD | LAYER_RAGDOLL
	var pm: PhysicsMaterial = PhysicsMaterial.new()
	pm.friction = 0.9
	pm.bounce = 0.05
	rb.physics_material_override = pm
	_ragdoll.add_child(rb)
	rb.global_transform = Transform3D(xf.basis.orthonormalized(), xf.origin)

	var mesh: MeshInstance3D = MeshInstance3D.new()
	mesh.mesh = src.mesh
	mesh.material_override = src.material_override
	mesh.transform = Transform3D(Basis.from_scale(scl), Vector3.ZERO)
	rb.add_child(mesh)
	_rag_mesh[part] = mesh
	mesh.visible = not (_human != null and HumanBody.SURFACE.has(part)) # the skin draws it

	var cs: CollisionShape3D = CollisionShape3D.new()
	var shape: CapsuleShape3D = CapsuleShape3D.new()
	var cm: CapsuleMesh = src.mesh
	shape.radius = cm.radius * minf(scl.x, scl.z)
	shape.height = maxf(cm.height * scl.y, shape.radius * 2.0 + 0.01)
	cs.shape = shape
	rb.add_child(cs)
	rb.set_meta("capsule", shape)
	rb.set_meta("mesh", mesh)
	return rb


func _attach_mesh(part: String, onto: String) -> void:
	var src: MeshInstance3D = _parts[part]
	var rb: RigidBody3D = _rag_bodies[onto]
	var mesh: MeshInstance3D = MeshInstance3D.new()
	mesh.mesh = src.mesh
	mesh.material_override = src.material_override
	rb.add_child(mesh)
	mesh.global_transform = src.global_transform
	_rag_mesh[part] = mesh
	mesh.visible = not (_human != null and HumanBody.SURFACE.has(part))


func _cone(a: String, b: String, at: Vector3, swing: float, twist: float) -> void:
	var rb_a: RigidBody3D = _rag_bodies[a]
	var rb_b: RigidBody3D = _rag_bodies[b]
	var j: ConeTwistJoint3D = ConeTwistJoint3D.new()
	_ragdoll.add_child(j)
	# Twist axis (local X) runs along the child limb.
	var dir: Vector3 = rb_b.global_position - at
	if dir.length() < 0.001:
		dir = Vector3.UP
	j.global_transform = Transform3D(_basis_from_x(dir), at)
	j.set_param(ConeTwistJoint3D.PARAM_SWING_SPAN, swing)
	j.set_param(ConeTwistJoint3D.PARAM_TWIST_SPAN, twist)
	j.exclude_nodes_from_collision = true
	j.node_a = j.get_path_to(rb_a)
	j.node_b = j.get_path_to(rb_b)


## Topple + self-preservation while ragdolled (handoff sections 4.5 / 4.6):
##  - legs keep some tone at first, more for weak knockdowns, so he tips over like a falling
##    pole instead of folding instantly; the tone fades out (strength ramp)
##  - just before he lands, the arms reach for the floor (catch-fall)
func _ragdoll_muscles(delta: float) -> void:
	_rag_time += delta
	var weak: float = clampf(1.4 - _rag_power, 0.0, 1.0) # 1 = weak knockdown, 0 = huge shot
	var fade: float = smoothstep(0.0, 0.5 + 0.5 * weak, _rag_time)
	var leg_damp: float = lerpf(4.0 + 8.0 * weak, 1.5, fade)
	for part: String in ["lead_thigh", "rear_thigh", "lead_shin", "rear_shin", "pelvis"]:
		(_rag_bodies[part] as RigidBody3D).angular_damp = leg_damp
	if _caught or _rag_time > 1.4:
		return
	var chest: RigidBody3D = _rag_bodies["chest"]
	var vy: float = chest.linear_velocity.y
	var h: float = chest.global_position.y
	if vy < -0.4 and h < 1.0:
		var ttg: float = maxf(0.0, h - 0.25) / -vy # time until the chest hits the canvas
		if ttg < 0.3:
			_caught = true
			var fall_dir: Vector3 = Vector3(chest.linear_velocity.x, 0, chest.linear_velocity.z)
			fall_dir = fall_dir.normalized() if fall_dir.length() > 0.05 else Vector3.ZERO
			var reach: Vector3 = (Vector3.DOWN * 0.6 + fall_dir) * (0.4 if reduced_motion else 0.9)
			for side: String in ["lead", "rear"]:
				(_rag_bodies[side + "_fore"] as RigidBody3D).apply_central_impulse(reach)
				(_rag_bodies[side + "_upper"] as RigidBody3D).apply_central_impulse(reach * 0.5)


# Elbows and knees are one-way hinges: they bend, they never bend backwards.
const ELBOW_MAX_BEND: float = deg_to_rad(140.0)
const KNEE_MAX_BEND: float = deg_to_rad(138.0)
const MIN_BEND: float = deg_to_rad(2.0)


## Hinge between an upper and lower limb, limited from almost straight to max_bend.
## (Godot's hinge limit is measured as -rotation of body B about the joint's Z axis; verified
## with a physics test, so the limits below are mirrored accordingly.)
func _bend_hinge(upper: String, lower: String, root_pt: Vector3, joint_pt: Vector3, end_pt: Vector3,
		pole: Vector3, max_bend: float) -> void:
	var u: Vector3 = (joint_pt - root_pt).normalized()
	var l: Vector3 = (end_pt - joint_pt).normalized()
	var n: Vector3 = u.cross(l)
	if n.length() < 0.001:
		n = pole.cross(u) # straight limb: the bend plane comes from the IK pole
	n = n.normalized()
	var bend0: float = u.angle_to(l)
	var j: HingeJoint3D = HingeJoint3D.new()
	_ragdoll.add_child(j)
	var z: Vector3 = n
	var x: Vector3 = u.cross(z).normalized()
	var y: Vector3 = z.cross(x).normalized()
	j.global_transform = Transform3D(Basis(x, y, z), joint_pt)
	j.set_flag(HingeJoint3D.FLAG_USE_LIMIT, true)
	# Allowed rotation of the lower limb about +n: straighten to MIN_BEND .. bend to max_bend.
	j.set_param(HingeJoint3D.PARAM_LIMIT_LOWER, bend0 - max_bend)
	j.set_param(HingeJoint3D.PARAM_LIMIT_UPPER, bend0 - MIN_BEND)
	j.exclude_nodes_from_collision = true
	j.node_a = j.get_path_to(_rag_bodies[upper])
	j.node_b = j.get_path_to(_rag_bodies[lower])
	j.set_meta("axis_local", (_rag_bodies[upper] as Node3D).global_transform.basis.inverse() * n)
	_hinges.append([upper, lower, j])


func _begin_getup() -> void:
	_read_landing()
	_getup_active = true
	for part: String in _rag_bodies:
		(_rag_bodies[part] as RigidBody3D).angular_damp = 2.0


## Physics get-up: every part keeps its mass, gravity and collisions, and its "muscles" pull it
## toward the animated get-up pose with strength that ramps up. Hands and knees really push on
## the canvas; early on he sags under gravity until the strength comes back.
func _drive_getup() -> void:
	var strength: float = smoothstep(0.0, 0.3, _getup_g)
	var w: float = 0.04 + 0.26 * strength # per-step blend toward the muscle-driven velocity
	for part: String in _rag_bodies:
		var rb: RigidBody3D = _rag_bodies[part]
		var src: MeshInstance3D = _parts[part]
		var tgt: Transform3D = src.global_transform
		var want_v: Vector3 = (tgt.origin - rb.global_position) * GETUP_TRACK_GAIN
		rb.linear_velocity = rb.linear_velocity.lerp(want_v, w)
		var q_t: Quaternion = tgt.basis.orthonormalized().get_rotation_quaternion()
		var q_c: Quaternion = rb.global_transform.basis.orthonormalized().get_rotation_quaternion()
		var q: Quaternion = (q_t * q_c.inverse()).normalized()
		if q.w < 0.0:
			q = -q
		var ang: float = 2.0 * acos(clampf(q.w, -1.0, 1.0))
		var s: float = sqrt(maxf(0.0, 1.0 - q.w * q.w))
		var axis: Vector3 = Vector3(q.x, q.y, q.z) / s if s > 0.0001 else Vector3.ZERO
		rb.angular_velocity = rb.angular_velocity.lerp(axis * ang * GETUP_TRACK_GAIN, w)


## Read how and where he landed: which get-up to use, where, and which way he's lying.
func _read_landing() -> void:
	var chest: RigidBody3D = _rag_bodies["chest"]
	var fwd: Vector3 = -chest.global_transform.basis.z # torso front
	var right: Vector3 = chest.global_transform.basis.x
	if fwd.y > 0.5:
		_lie_kind = 0      # on his back
	elif fwd.y < -0.5:
		_lie_kind = 1      # face down
	else:
		_lie_kind = 2 if right.y > 0.0 else 3 # on a side
	var pelvis: Vector3 = (_rag_bodies["pelvis"] as RigidBody3D).global_position
	var local_p: Vector3 = to_local(pelvis)
	# Where the lying pose would put the pelvis on its own, then shift it onto the ragdoll's.
	var anim_pelvis: Vector3 = LIE_POS[_lie_kind] + Basis.from_euler(LIE_ROT[_lie_kind]) * Vector3(0, HIP_Y, 0)
	_lie_offset = Vector3(local_p.x - anim_pelvis.x, 0, local_p.z - anim_pelvis.z).limit_length(1.5)
	# Heading on the floor: on his back he sits up facing his feet; face down he pushes up
	# facing the way his head points.
	var up_axis: Vector3 = chest.global_transform.basis.y # pelvis -> head
	var head_dir: Vector3 = global_transform.basis.inverse() * Vector3(up_axis.x, 0, up_axis.z)
	var facing: Vector3 = -head_dir if _lie_kind == 0 else head_dir
	_getup_yaw = atan2(-facing.x, -facing.z) if facing.length() > 0.05 else 0.0
	_lie_offset = Vector3(local_p.x, 0, local_p.z).limit_length(1.5)


func _begin_ragdoll_blend() -> void:
	_rag_from.clear()
	for part: String in _rag_bodies:
		var rb: RigidBody3D = _rag_bodies[part]
		rb.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
		rb.freeze = true
		_rag_from[part] = rb.global_transform
	_rag_blend = 0.0


## Blend each physics body from where it landed to the animated get-up pose.
func _drive_ragdoll_blend(t: float) -> void:
	var e: float = t * t * (3.0 - 2.0 * t)
	for part: String in _rag_bodies:
		var rb: RigidBody3D = _rag_bodies[part]
		var src: MeshInstance3D = _parts[part]
		var target: Transform3D = src.global_transform
		target = Transform3D(target.basis.orthonormalized(), target.origin)
		var from: Transform3D = _rag_from[part]
		rb.global_transform = from.interpolate_with(target, e)


# =========================================================================== limbs

var _joint_world: Dictionary = {}


var ik_debug: Dictionary = {} # last solved joints per limb (for tests): [root, joint, end]


# Joint limits for the animated rig (the ragdoll has its own physics joints). Without them a
# pole that points the wrong way, a spring overshoot or the torso turning over a kick can bend
# a knee backwards or swing a leg behind the hips.
const KNEE_MIN_FWD: float = -0.1    # knee bend vs the pelvis' forward: forward or sideways only
const THIGH_BACK_MAX: float = 0.4   # thigh may point at most ~24 degrees behind straight down
const ELBOW_MIN_DOT: float = -0.05  # elbow bend vs outward / down / back
const HAND_BEHIND_MAX: float = 0.12 # hand at most this far behind its shoulder (m)
const HAND_CROSS_MAX: float = 0.12  # hand at most this far past the body's centre line (m)
const HAND_ABOVE_MAX: float = 0.45
const HAND_BELOW_MAX: float = 0.8


func _place_arm(side: String, shoulder: Vector3, hand: Vector3, pole: Vector3, limited: bool = false) -> void:
	var pts: Array[Vector3] = _ik(shoulder, hand, UPPER_ARM, FOREARM, pole)
	if limited:
		var outward: Vector3 = Vector3(-1, 0, 0) if side == "lead" else Vector3(1, 0, 0)
		var allowed: Vector3 = (outward + Vector3(0, -0.6, 0.4)).normalized()
		pts[0] = _limit_bend(shoulder, pts[0], pts[1], UPPER_ARM, allowed, ELBOW_MIN_DOT, _limit_side, side + "_elbow")
	ik_debug[side + "_arm"] = [shoulder, pts[0], pts[1]]
	# Twist-free frames: the upper arm takes its twist from the chest, the forearm from the
	# upper arm, so the skin between them only ever bends (never wrings - see _seg_framed).
	var up_b: Basis = _seg_framed(_parts[side + "_upper"], shoulder, pts[0], (_parts["chest"] as Node3D).basis.orthonormalized(), Vector3.DOWN)
	_seg_framed(_parts[side + "_fore"], pts[0], pts[1], up_b, Vector3.UP)
	(_parts[side + "_glove"] as Node3D).position = pts[1]
	_joint_world[side + "_elbow"] = _pivot.to_global(pts[0])
	_joint_world[side + "_elbow_pole"] = _pivot.global_transform.basis * pole


func _place_leg(side: String, hip: Vector3, foot: Vector3, pole: Vector3, limited: bool = false) -> void:
	var pts: Array[Vector3] = _ik(hip, foot, THIGH, SHIN, pole)
	if limited:
		# Work in the pelvis frame: it turns over on kicks, so "forward" for the knee turns with it.
		var fwd: Vector3 = (_pivot.transform.basis * Vector3(0, 0, -1)).normalized()
		pts[0] = _limit_bend(hip, pts[0], pts[1], THIGH, fwd, KNEE_MIN_FWD, _limit_side, side + "_knee")
		# Hip: the thigh can't swing far behind the pelvis. Rotate the whole leg forward about
		# the hip's side axis if it does (lengths stay the same; the foot gives way).
		var thigh: Vector3 = (pts[0] - hip).normalized()
		var back_amt: float = thigh.dot(-fwd)
		if back_amt > THIGH_BACK_MAX:
			var axis: Vector3 = (_pivot.transform.basis * Vector3(1, 0, 0)).normalized()
			var excess: float = asin(clampf(back_amt, -1.0, 1.0)) - asin(THIGH_BACK_MAX)
			# Rotate so the thigh moves toward forward (sign picked by testing both).
			var r1: Basis = Basis(axis, excess)
			var r2: Basis = Basis(axis, -excess)
			var r: Basis = r1 if (r1 * thigh).dot(-fwd) < (r2 * thigh).dot(-fwd) else r2
			pts[0] = hip + r * (pts[0] - hip)
			pts[1] = hip + r * (pts[1] - hip)
	ik_debug[side + "_leg"] = [hip, pts[0], pts[1]]
	var pelvis_b: Basis = (_pivot.transform.basis * (_parts["pelvis"] as Node3D).basis).orthonormalized()
	var th_b: Basis = _seg_framed(_parts[side + "_thigh"], hip, pts[0], pelvis_b, Vector3.DOWN)
	var sh_b: Basis = _seg_framed(_parts[side + "_shin"], pts[0], pts[1], th_b, Vector3.UP)
	_seg_framed(_parts[side + "_foot"], pts[1] + Vector3(0, -0.03, 0.04), pts[1] + Vector3(0, -0.05, -0.14), sh_b,
		Vector3(0, 0, 1))
	_joint_world[side + "_knee"] = _body.to_global(pts[0])
	_joint_world[side + "_knee_pole"] = _body.global_transform.basis * pole


## Keeps a solved middle joint (knee/elbow) on the allowed side: if its bend direction points
## too far away from `allowed`, it is swung around the root-end line (lengths unchanged).
static func _limit_bend(a: Vector3, joint: Vector3, end: Vector3, l1: float, allowed: Vector3,
		min_dot: float, keep: Dictionary = {}, key: String = "") -> Vector3:
	var line: Vector3 = end - a
	if line.length() < 0.001:
		return joint
	var dir: Vector3 = line.normalized()
	var off: Vector3 = joint - a
	var along: float = off.dot(dir)
	var bend: Vector3 = off - dir * along
	var h: float = bend.length()
	if h < 0.005:
		return joint # straight limb: nothing to limit
	var b: Vector3 = bend / h
	var ok: Vector3 = allowed - dir * allowed.dot(dir) # allowed direction within the bend plane
	if ok.length() < 0.001:
		return joint
	ok = ok.normalized()
	if b.dot(ok) >= min_dot:
		return joint
	# Rotate the bend toward the allowed side until it sits on the limit.
	var side: Vector3 = dir.cross(ok).normalized()
	var s: float = 1.0 if b.dot(side) >= 0.0 else -1.0
	# Near straight-backwards either side is as close, and picking by sign alone flips the joint
	# from one limit edge to the other in a single frame (looks like a snapped limb). Stay on the
	# side it was on unless it's clearly on the other.
	if key != "" and keep.has(key) and absf(b.dot(side)) < 0.6:
		s = float(keep[key])
	if key != "":
		keep[key] = s
	var limit_angle: float = acos(clampf(min_dot, -1.0, 1.0))
	var nb: Vector3 = (ok * cos(limit_angle) + side * s * sin(limit_angle)).normalized()
	return a + dir * along + nb * h


## Keeps a hand inside a sane envelope around its shoulder (pivot space), so spring overshoot
## and hit reactions can't fling it behind the back or across the body.
static func _limit_hand(side: String, shoulder: Vector3, hand: Vector3,
		cross_max: float = HAND_CROSS_MAX) -> Vector3:
	var h: Vector3 = hand
	h.z = minf(h.z, shoulder.z + HAND_BEHIND_MAX)
	h.y = clampf(h.y, shoulder.y - HAND_BELOW_MAX, shoulder.y + HAND_ABOVE_MAX)
	if side == "lead":
		h.x = minf(h.x, cross_max)
	else:
		h.x = maxf(h.x, -cross_max)
	return h


## Two-bone IK: returns [joint, end]. The joint bends toward `pole`.
static func _ik(a: Vector3, target: Vector3, l1: float, l2: float, pole: Vector3) -> Array[Vector3]:
	var to: Vector3 = target - a
	var dist: float = clampf(to.length(), 0.05, l1 + l2 - 0.002)
	var dir: Vector3 = to.normalized() if to.length() > 0.0001 else Vector3.FORWARD
	var end: Vector3 = a + dir * dist
	var x: float = (l1 * l1 - l2 * l2 + dist * dist) / (2.0 * dist)
	var h: float = sqrt(maxf(0.0, l1 * l1 - x * x))
	var bend: Vector3 = pole - dir * pole.dot(dir)
	if bend.length() < 0.001:
		bend = dir.cross(Vector3.RIGHT)
	bend = bend.normalized()
	return [a + dir * x + bend * h, end]


## Like _seg, but the capsule's twist about its own axis follows a parent frame instead of being
## whatever the shortest turn from "up" gives. `parent` is the parent part's rotation (same space
## as a and b), `rest_dir` the direction (in the parent's frame) this part points with no bend.
## The part's frame = the parent's frame, swung (no twist) from rest_dir to the actual direction.
## The swing is only undefined when the part points exactly opposite its rest direction (an arm
## or thigh straight up), which joint limits keep it well away from.
## Why: the shortest-turn-from-up frame flips its twist by up to 180 degrees in one frame for
## limbs pointing down (measured), and the skinned body's joints then wring into a thin
## "candy wrapper" and pop back - the joints growing and shrinking.
## Returns the part's frame (no scale), for its children.
static func _seg_framed(mi: MeshInstance3D, a: Vector3, b: Vector3, parent: Basis, rest_dir: Vector3) -> Basis:
	var d: Vector3 = b - a
	var length: float = d.length()
	mi.position = (a + b) * 0.5
	var rest: Basis = parent.orthonormalized() * _rest_basis(rest_dir)
	if length < 0.0001:
		return rest
	var dir: Vector3 = d / length
	var ry: Vector3 = rest.y.normalized()
	var q: Quaternion
	if ry.dot(dir) < -0.9999:
		q = Quaternion(rest.x.normalized(), PI)
	else:
		q = Quaternion(ry, dir)
	var frame: Basis = (Basis(q) * rest).orthonormalized()
	var nominal: float = (mi.mesh as CapsuleMesh).height
	mi.basis = frame * Basis.from_scale(Vector3(1, maxf(0.3, length / nominal + 0.15), 1))
	return frame


## A frame whose Y axis points along `rest_dir` (unit, one of the main axes), turned the fixed way
## (so every frame derived from it has the same twist every time).
static func _rest_basis(rest_dir: Vector3) -> Basis:
	if rest_dir.is_equal_approx(Vector3.UP):
		return Basis.IDENTITY
	if rest_dir.is_equal_approx(Vector3.DOWN):
		return Basis(Vector3.RIGHT, PI)
	return Basis(Quaternion(Vector3.UP, rest_dir.normalized()))


## Stretches a Y-axis capsule between two points.
static func _seg(mi: MeshInstance3D, a: Vector3, b: Vector3) -> void:
	var d: Vector3 = b - a
	var length: float = d.length()
	mi.position = (a + b) * 0.5
	if length < 0.0001:
		return
	var dir: Vector3 = d / length
	var q: Quaternion
	if dir.dot(Vector3.UP) < -0.9999:
		q = Quaternion(Vector3.RIGHT, PI)
	else:
		q = Quaternion(Vector3.UP, dir)
	var nominal: float = (mi.mesh as CapsuleMesh).height
	mi.basis = Basis(q) * Basis.from_scale(Vector3(1, maxf(0.3, length / nominal + 0.15), 1))


static func _basis_from_x(x_dir: Vector3) -> Basis:
	var x: Vector3 = x_dir.normalized()
	var up: Vector3 = Vector3.UP if absf(x.dot(Vector3.UP)) < 0.95 else Vector3.FORWARD
	var z: Vector3 = x.cross(up).normalized()
	var y: Vector3 = z.cross(x).normalized()
	return Basis(x, y, z)


# =========================================================================== colours / helpers

func _colour(f: FighterState, flash: bool) -> void:
	var head_dmg: float = 1.0 - float(f.hp_head) / float(Cfg.MAX_HP_HEAD)
	_head_mat.albedo_color = Color.WHITE if flash else SKIN.lerp(Color(0.75, 0.12, 0.12), head_dmg)
	var body_dmg: float = 1.0 - float(f.hp_body) / float(Cfg.MAX_HP_BODY)
	_skin_mat.albedo_color = SKIN.lerp(Color(0.7, 0.2, 0.25), body_dmg * 0.8)
	var leg_dmg: float = 1.0 - float(f.hp_legs) / float(Cfg.MAX_HP_LEGS)
	_leg_mat.albedo_color = SKIN.lerp(Color(0.45, 0.2, 0.45), leg_dmg)


static func _mat(col: Color) -> StandardMaterial3D:
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = 0.8
	return m


static func _capsule(radius: float, height: float, mat: StandardMaterial3D, parent: Node3D) -> MeshInstance3D:
	var mi: MeshInstance3D = MeshInstance3D.new()
	var c: CapsuleMesh = CapsuleMesh.new()
	c.radius = radius
	c.height = maxf(height, radius * 2.0)
	mi.mesh = c
	mi.material_override = mat
	parent.add_child(mi)
	return mi


static func _sphere(radius: float, mat: StandardMaterial3D, parent: Node3D) -> MeshInstance3D:
	var mi: MeshInstance3D = MeshInstance3D.new()
	var s: SphereMesh = SphereMesh.new()
	s.radius = radius
	s.height = radius * 2.0
	mi.mesh = s
	mi.material_override = mat
	parent.add_child(mi)
	return mi
