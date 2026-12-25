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
const Cage := preload("res://sim/Cage.gd")
const MoveDB := preload("res://sim/MoveDB.gd")
const StrikePoses := preload("res://world/StrikePoses.gd")
const HumanBody := preload("res://world/HumanBody.gd")
const MotionClips := preload("res://world/MotionClips.gd")
const GuardPoses := preload("res://world/GuardPoses.gd")
const GuardCover := preload("res://sim/GuardCover.gd")
const CornerWalk := preload("res://world/CornerWalk.gd")
const Footprint := preload("res://world/Footprint.gd")
const FenceContact := preload("res://world/FenceContact.gd")
const GuardMotion := preload("res://world/GuardMotion.gd")
const BalanceSway := preload("res://world/BalanceSway.gd")
const GloveMesh := preload("res://world/GloveMesh.gd")
const DelayedKO := preload("res://world/DelayedKO.gd")
const BodyShape := preload("res://world/BodyShape.gd")
const SolidContact := preload("res://world/SolidContact.gd")
const Reaction := preload("res://sim/Reaction.gd")

# Reaction events (sim/Reaction.gd). Signals: anything (animation, sound, UI) can connect to these
# without the rig or the sim knowing about it, e.g.
#     rig.knocked_down.connect(func(i: int, kneeling: bool) -> void: print(i, kneeling))
# They fire from update_visual when the fighter's reaction state changes, so they follow the sim
# exactly (also in replays) and fire once per change.
signal reaction_changed(fighter: int, from_state: int, to_state: int)
signal knocked_down(fighter: int, kneeling: bool)  # a counted knockdown: a knee or the canvas
signal swept(fighter: int)                         # leg kick took his feet (not a knockdown)
signal ko_started(fighter: int)                    # knocked out
signal recovered(fighter: int)                     # back on his feet (grace period starts)
signal kneeled(fighter: int)                       # on one knee, no count (body shots, or a leg sweep's knee)
signal leg_swept(fighter: int, outcome: int)       # a leg kick swept him: FightSim.SWEEP_KNEE / _STUMBLE / _RAGDOLL
## Print every reaction change to the Output panel (debugging; flip to true while testing).
const LOG_REACTIONS: bool = false
# Hips and shoulders (handoff 4 phase 1 part B). The torso turn of a strike or step is shared: the
# hips take HIP_YAW_SHARE of it and the shoulders the rest on top, so a punch drives from the hips
# with the shoulders turning further (the "separation" real strikers have), and the legs hang off
# the turning pelvis instead of off a fixed point. Gloves are unaffected (reach / hits unchanged).
const HIP_YAW_SHARE: float = 0.55
# A standing leg never straightens past this share of its length: when a step stretches the
# stance the pelvis sinks instead (knees bend), so the feet stay on the canvas instead of hopping.
const LEG_REACH_SHARE: float = 0.965
const STAND_REACH_SHARE: float = 0.985 # ... the standing leg of a kick may be this straight
const HIP_DROP_MAX: float = 0.16
const HIP_DROP_RISE: float = 0.35   # m/s the pelvis comes back up once the stance shortens
const SHOULDER_EXTRA_YAW: float = 0.2 # shoulders turn this much further than the torso pose
const KICK_HIP_SHARE: float = 0.75  # a kick turns the hips right over: the pelvis takes more of the turn
const HEAD_LEVEL: float = 0.35      # the head stays this much more upright than a leaning chest
const WALK_HIP_COUNTER: float = 1.6  # hips swing this much against the walk clip's shoulder turn
const CLIP_BLEND_PER_S: float = 4.0 # clip weights ease in over ~0.25 s...
const CLIP_FADE_PER_S: float = 10.0 # ...and out over ~0.1 s
## Animation step 2: draw the fighter as one skinned humanoid body (false = the old capsules).
const USE_HUMAN_BODY: bool = true
const HeadMove := preload("res://sim/HeadMove.gd")
const FighterState := preload("res://sim/FighterState.gd")
const FightSim := preload("res://sim/FightSim.gd") # sweep outcome ids

const SKIN: Color = Color(0.86, 0.68, 0.55)

# Proportions (metres)
const HIP_Y: float = 0.88
const UPPER_ARM: float = 0.31
const FOREARM: float = 0.25          # elbow to wrist; the hand (GloveMesh.HAND) makes it 0.3 to the middle of the fist
const THIGH: float = 0.45
const SHIN: float = 0.44
# Pivot (hip) space. Local -Z faces the opponent; orthodox stance, lead side = -X.
const SHOULDER_LEAD: Vector3 = Vector3(-0.2, 0.5, -0.02)
const SHOULDER_REAR: Vector3 = Vector3(0.2, 0.5, 0.03)
const NECK: Vector3 = Vector3(0, 0.6, 0)
const GUARD_LEAD: Vector3 = Vector3(-0.13, 0.64, -0.3)
const GUARD_REAR: Vector3 = Vector3(0.12, 0.62, -0.2)
# (Hands of the raised guards and of every block: GuardPoses.gd.)
# Body (feet) space.
const HIP_LEAD: Vector3 = Vector3(-0.11, HIP_Y, 0.0)
const HIP_REAR: Vector3 = Vector3(0.11, HIP_Y, 0.0)
const FOOT_LEAD: Vector3 = Vector3(-0.18, 0.07, -0.29) # weight-transfer pass: stance 0.52 -> 0.6 m long (reference GIF)
const CHECK_LIFT_FRAMES: int = 20 # how long the shin stays up after a low-guard tap with no leg kick on its way
# The shin check (a leg kick is coming): where the lead foot goes, for a rear-leg kick (from outside) and a
# lead-leg one (from inside), and which way the knee points.
const CHECK_FOOT_OUT: Vector3 = Vector3(-0.27, 0.5, -0.31)
const CHECK_FOOT_IN: Vector3 = Vector3(-0.07, 0.5, -0.36)
const CHECK_KNEE_OUT: Vector3 = Vector3(-0.75, 0.55, -1.0)
const CHECK_KNEE_IN: Vector3 = Vector3(0.05, 0.55, -1.0)
const CHECK_HIPS: Vector3 = Vector3(0.055, 0.0, 0.0) # weight over the standing foot
const CHECK_UP_PER_S: float = 9.0
const CHECK_DOWN_PER_S: float = 6.0
# Blocks (GuardPoses.gd says which one answers what).
const PRESSURE_COMING: float = 0.2  # one strike on its way at him...
const PRESSURE_LANDED: float = 0.25 # ...and what it adds when it lands, on the guard or not
const PRESSURE_FADE: float = 0.55   # per s: about two seconds after the last one he opens up again
const UNCROSS_CLEAR: float = 0.16 # the fists this far apart sideways are clear of each other (m)
const UNCROSS_UNDER: Vector3 = Vector3(0, -0.16, -0.12)
const BLOCK_HOLD: float = 0.14       # s he stays in a block once the strike has gone
const CHECK_HOLD: float = 0.22
const BODY_HOLD: float = 0.26        # ...a body block stays folded a little longer
const BEATEN_HOLD: float = 0.3       # ...and one that got past it: he is caught where he was, then lets go
const BRUSH_FADE: float = 6.0        # 1/s: an arm brushed off his ribs comes back
const RIBS_UNDER: float = 0.12       # m: a round body kick lands this far below the middle of his ribs when it goes in under the arm...
const RIBS_BEHIND: float = 0.03      # ...and this far round toward his back when it goes in behind it
# A round body kick comes in from the side: how far round him (rad, 0 = square on his front) the shin meets
# his ribs, or the forearm in front of them.
const SHORT_LEGS: float = 1.7       # how much of what his legs lack in length the hips make up at the end of their range
const SIDE_RIBS: float = 1.15
const SIDE_ARM: float = 0.95
const SIDE_BEHIND: float = 1.45
const RIBS_HALF: Vector2 = Vector2(0.16, 0.115) # half the width and depth of his trunk there (m)
const SIDE_SINK: float = 0.03        # the shin sinks in this far
const SLIDES_IN: float = 0.08         # s: ...and then it shoves the arm up and goes on under it to the ribs
const SLIDES_FROM: float = 0.25      # (share of that before the leg moves in: the arm has to get out of its way)
const ELBOW_AT: float = 0.2         # a half-stopped kick gets the forearm down here, near the elbow (0..1)
const ELBOW_UNDER: float = 0.035     # m, from below
const OVER_LEG: float = 0.135        # m an arm keeps between its bones and a shin that got past it: it lies on the leg
const OVER_LEG_FROM: float = 0.15    # ...and starts to give this much earlier
const OVER_LEG_UP: float = 24.0      # rad/s the upper arm is shoved up round the shoulder...
const ARM_MEETS: float = 0.03          # m: a kick this little short of the arm goes on until it touches
const TRUNK_HALF: Vector3 = Vector3(0.165, 0.2, 0.115) # half the width, height and depth of a chest or a pelvis (middleweight)
const HELD_OFF_MAX: float = 0.3
const HELD_OFF_RISE: float = 6.0      # m/s
const HELD_OFF_FALL: float = 1.5
const RIBS_GIVE: float = 0.02         # m the middle of a shin stays outside his skin: it presses in no further
const ARM_SOFT: float = 0.8           # ...and this share of the two together is as near as bone gets to bone in a block
const ARM_GIVES: float = 10.0       # ...slower when that arm took part of the kick: it was set against it
const OVER_LEG_DOWN: float = 4.0     # ...and comes back down
const HAND_STAYS: float = 0.85       # (hands free they are up by his head: it is mostly the elbow that gives)
const FOLDED: float = 0.18            # m from the shoulder to the fist, folded as tight as an arm goes
const OVER_LEG_MAX: float = 0.34     # m an elbow is shoved up at most
const ELBOW_AHEAD: float = 0.04      # m it stays in front of its shoulder on the way up, however far he is folded over
const BODY_GIVE_FADE: float = 5.0    # 1/s: ...and he takes longer to straighten up from the blow
const BLOCK_OMEGA: float = 40.0      # how fast the hands go to meet a strike...
const KICK_BLOCK_OMEGA: float = 30.0 # ...a head kick takes longer to arrive, and the arms have further to go
const SHELL_OMEGA: float = 28.0      # ...and into the plain raised guard
const GUARD_OMEGA: float = 24.0      # ...and home
const GUARD_TRUNK_OMEGA: float = 26.0
const GIVE_FADE: float = 8.0         # 1/s: how a block recovers from what landed on it
const FOREARM_RADIUS: float = 0.042
const GUARD_HEAD_ON: float = 0.7     # the head keeps facing him while the trunk turns behind the guard
# Tired guard: hands sink to the chest, elbows flare, the high block slips a little too.
const TIRED_GUARD_DROP: Vector3 = Vector3(0.0, -0.19, 0.06)
const TIRED_BLOCK_DROP: Vector3 = Vector3(0.0, -0.06, 0.02)
const SHAKY_DROP: Vector3 = Vector3(0.0, -0.045, 0.01) # a guard about to break (Cfg.GUARD_SHAKY)
const SHAKY_M: float = 0.007
const SHAKY_BLEND_PER_S: float = 4.0
var _shaky: float = 0.0
var _wince: Dictionary = {} # a checked kick still hurting: side, t (s since), dur, s (how bad)
const TIRED_BLEND_PER_S: float = 0.9 # how fast the look follows the stamina (no snapping)
const FOOT_REAR: Vector3 = Vector3(0.19, 0.07, 0.31)

# Shuffle footwork
const STEP_TRIGGER: float = 0.12     # foot steps once it's this far from where it should be (was 0.07: stutter)
const STEP_TIME: float = 0.11
const STEP_LIFT: float = 0.03        # low: feet skim the canvas
const SHOVE_STRIDE_PER_SPEED: float = 0.18 # shoved: half a stride per m/s
const SHOVE_STRIDE_MAX: float = 0.24
const STANCE_MIN_LEN: float = 0.34    # lead foot at least this far in front of the rear foot
const STANCE_MAX_LEN: float = 0.88    # ... and at most this far (footwork pass: was 0.9, read as a lunge)
const STANCE_MIN_WIDTH: float = 0.18  # feet stay this far apart sideways (never cross)
const STANCE_MIN_APART: float = 0.5   # ... and this far from each other all told
const STANCE_MAX_WIDTH: float = 0.72  # ... and no further (circling doesn't spread the legs)
const STEP_REACH_DROP: float = 0.08  # a step may only land where the leg reaches with the hips this low
const HIP_OVER_FEET: float = 0.4      # footwork pass: hips follow this share of the feet's travel off their spots
const HIP_OVER_FEET_MAX: float = 0.1  # ... at most this far (m)
const STEP_HIP_TRAVEL: float = 1.0   # a step may reach where the hips will be when it lands (this share of the way)
const REAR_HEEL_STANCE: float = 0.03  # rear heel off the canvas in stance (on the ball of the foot)
const REAR_HEEL_PUSH: float = 0.02   # ... and this much more while advancing (it pushes off)
const LEAD_HEEL_PUSH: float = 0.015  # lead heel lift while backing off
const REAR_TOE_OUT: float = -0.5     # rad: rear foot turned out ~29 deg (toes toward the rear side)
const LEAD_TOE_IN: float = -0.08     # rad: lead toes a touch in, toward the centre line
const FOOT_PIVOT_MAX: float = 1.2    # strike pivots on top of the stance angle stop here
const KICK_PIVOT_MAX: float = 1.75   # ... a kick's standing foot comes right round: heel toward the opponent
const BALL_AHEAD: float = 0.08       # m the ball of the foot is in front of the ankle: a kick's standing foot turns on it
const BALL_RATE: float = 8.0         # per s: how fast it goes over to turning on the ball (and back, cut short)
const HIP_TRAVEL_YAW: float = 0.09   # rad per m/s sideways: hips turn toward the way he is stepping
const HIP_TRAVEL_MAX: float = 0.13
const TRAVEL_HIP_OMEGA: float = 14.0 # the hips turn first...
const TRAVEL_SHOULDER_OMEGA: float = 7.0 # ...the shoulders follow a beat later
const STANCE_SINK: float = 0.025     # hips sit this much lower in stance (knees never straight); eased out during strikes
const STANCE_SINK_RATE: float = 0.35 # m/s the stance sink eases in / out
# Weight-transfer pass (owner's reference GIF): one foot is always on the canvas. Each foot travels
# from STRIDE ahead of its spot to STRIDE behind it; the second foot lifts as the first one lands.
const STRIDE_PER_SPEED: float = 0.093 # m ahead / behind per m/s of walking speed
const STRIDE_MIN: float = 0.07
const STRIDE_MAX: float = 0.15
const STRIDE_TIME_DIST: float = 0.3  # a step takes this / speed seconds, within the two below
const STRIDE_TIME_MIN: float = 0.17
const STRIDE_TIME_MAX: float = 0.22
const STEP_LAND: float = 0.84        # share of a step spent in the air: then the foot is down, taking weight
const STEP_OVERLAP: float = 0.92     # the other foot may lift from here (after the first has landed: never both in the air)
const STEP_STRETCHED: float = 0.26   # ...or sooner if it is left this far behind (walking into a strike)
const STEP_IN_BY: float = 0.55       # share of its time in the air by which a foot left out of the leg's reach is back in it
const STEP_START_SPEED: float = 0.3  # m/s in the sim: setting off (or turning round) steps at once
const STUMBLE_CROUCH: float = 0.1    # m: a knocked-down fighter fights for balance this much lower than he stood (the wider stance popped him up)
const RAG_LYING_DAMP: float = 8.0    # flat on the canvas: at 5 a limb was sometimes still sinking when the get-up began
const STEP_VEL_RATE: float = 45.0     # per s: how closely the feet follow the real speed
const TURN_RATE_MAX: float = 3.0      # rad/s of body turn a step allows for
const STEP_TURN_AHEAD: float = 1.4    # ...looking this many steps ahead (it has to hold until the foot moves again)
const STEP_RETARGET: float = 3.0     # m/s a landing spot moves while the foot is in the air (direction changed)
const HEEL_PEEL_FROM: float = 0.3    # a planted foot further behind its hip than this comes up on its ball...
const HEEL_PEEL_RATE: float = 0.4    # ...by this much per metre
const HEEL_PEEL_MAX: float = 0.08
# Each leg steps in its own way (owner: "the legs are moving together"): the lead foot is picked up,
# reaches out and plants early; the rear one folds, heel first, and is drawn in after it.
const SWING_LIFT_PER_M: float = 0.13  # a longer step comes up higher ...
const SWING_LIFT_MIN: float = 0.025  # ... between a skim and a real pick-up
const SWING_LIFT_MAX: float = 0.07
const SWING_REAR_HEEL: float = 0.05  # m the rear heel leads its toes while it swings
const TOE_UP: float = 0.025          # the front foot's toes come up a touch before it lands
const FOOT_TWIST_MAX: float = 0.4    # rad: a planted foot keeps its own direction until the body has turned this far
const HIP_BLADE: float = -0.38       # rad: hips stand turned to the rear side (never square), squaring up into strikes
const SHOULDER_BLADE: float = -0.2   # the shoulders turn with them, less far
const BLADE_JAB: float = 0.5         # the jab keeps this much of it (thrown side-on, lead shoulder in front)
const BLADE_OMEGA: float = 26.0
const HIP_DROP_RATE: float = 0.9     # m/s the pelvis may sink (it used to drop in one frame)
const HIP_LOAD: float = 0.028        # m: hips load over the standing foot, then ride onto the landing one
const STAND_RISE: float = 0.01       # m
const HIP_ROLL: float = 0.08         # rad: the hip of the stepping leg dips
const PUSH_DIP_PER_ACC: float = 0.002 # m per m/s2: knees bend into a start / stop / change of direction
const PUSH_DIP_MAX: float = 0.03
const STEP_FOLLOW: float = 0.08      # the trailing foot follows (instead of the same foot again) past this
const GAIT_REACH: float = 0.4        # a planted foot this far behind steps no matter what
# Shoved (knockback still sliding out in the sim, e.g. a momentum teep): the feet shuffle back at
# once with quick steps aimed where the body is going, instead of waiting for the smoothed
# velocity (~7 frames late) and leaving the front leg stretched out in front ("superman").
const SHOVE_MIN: float = 0.04        # m of slide still to come before it counts as a shove
const SHOVE_STEP_TIME: float = 0.13
const SHOVE_OVERLAP: float = 0.3     # the other foot may lift once this one is 30% through
const SHOVE_MAX_LAG: float = 0.16    # while shoved a planted foot skids rather than trail further
const SHOVE_CATCH_UP: float = 0.8    # ... this much (m/s) faster than he slides, if it was further off when the shove came
# Punching rework: moving vs planted punches (blend by _punch_move, from the sim's speed).
const MOVING_PUNCH_TURN: float = 0.7   # hips / shoulders turn 70% as far on a moving punch
const MOVING_PUNCH_STEP: float = 0.35  # and the keyed hip step-in is mostly gone (the walk carries him)
const PLANTED_PUNCH_EXTRA: float = 0.12 # planted: 12% more turn and drive through the hips
const PUNCH_MOVE_RATE: float = 8.0     # blend speed (per s): no snaps when he starts / stops walking
# Strikes carry the way he is moving (look only): stepping in, the chest goes in behind the punch;
# giving ground, he punches off the back foot with the chest back; circling, he leans with the step.
# A kick keeps the travel it was thrown with until it lands.
const DRIVE_LEAN: float = 0.05         # rad of lean at full punch-walking speed
const DRIVE_SHIFT: float = 0.025       # m the hips ride with it
const DRIVE_SIDE_LEAN: float = 0.05
const DRIVE_KICK: float = 0.05         # m a kick's hips travel on with the step it came out of
const DRIVE_OMEGA: float = 14.0
# No two strikes are the same to the millimetre (an even, repeatable spread; no randomness).
const VARY_TURN: float = 0.06
const VARY_TILT: float = 0.025
const HOOK_ROUND: float = 0.75         # a hook lands this far round the side of the head (0 = straight in front)
const UPPERCUT_UNDER: float = 0.07     # m under the middle of the head an uppercut lands ...
const UPPERCUT_RISE: float = 0.75      # ... coming up this steeply (0 = straight in)
const MAX_FRAME_DELTA: float = 1.0 / 20.0
const SHORT_PATH_MAX: float = 0.12   # m, the most a strike thrown out of range is shortened over its whole path
const AIM_START: float = 0.25       # strike clock: start pulling the glove onto the target...
const AIM_END: float = 2.5          # ...and let go of it during the recovery
const HEAD_RADIUS: float = 0.105
const RIBS_RADIUS: float = 0.13
const GLOVE_RADIUS: float = GloveMesh.HALF_LEN # middle of the fist to the knuckle face
const THIGH_RADIUS: float = 0.08
const SHIN_RADIUS: float = 0.062
const KICK_AIM_START: float = 0.35
const KICK_AIM_FULL: float = 1.0
const KICK_AIM_OVERLAP: float = 0.05 # a kick sinks in a little further than a punch
const KICK_OMEGA: float = 70.0      # how tightly the kicking foot follows its path
## The springs trail a moving target by 2 / omega seconds. Strikes are read this many frames ahead of the
## sim's clock to make up for it, so the limb is on its path, at full speed, when the sim lands it.
const LIMB_AHEAD: float = 1.7
## Share of a strike's follow-through that is left once it has met something: the rest went into the target.
const FOLLOW_HIT: float = 0.15
# Punch into punch (_roll_on), in ticks: the glove sits on him this long before the body goes on into the next one...
# (One that misses swings through first: the next one takes over when the sim starts it.)
const ROLL_HOLD: float = 2.0
const ROLL_FREEZE: float = 3.0    # ...of an impact freeze that is about this long
const ROLL_MOST: float = 9.0      # no sooner than this before the sim can start it
const ROLL_EASY: float = 0.5      # it starts off at this share of an even pace...
const ROLL_ARRIVES: float = 1.35   # ...and is at its quickest as it gets there (frames of the wind-up a tick)
const ROLL_AS_FAR: float = 0.55   # and never further into its wind-up than this before it does
const FOLLOW_KICK: float = 0.18
const FOLLOW_BODY_KICK: float = 0.04 # (his arms and ribs stop it)
const FOLLOW_BLOCK: float = 0.12
## A strike that lands stops his turn with it; one that meets nothing takes him on through (_carry_on).
const HIT_TURN_ON: float = 0.25        # share of the turn after the impact that is left when it landed
const LOW_TURN_ON: float = 0.28        # ...and of a low kick, give or take
const LOW_TURN_VARY: float = 0.18
const LOW_ROOM: float = 0.12           # m the hips stay back from a low kick up close, so the leg still lands long
const LOW_CHECKED: Vector3 = Vector3(0.06, 0.14, 0.45) # into a raised shin: m the hips stay back, share of the turn and of the lean he keeps off it
const MISS_TURN: Dictionary = {        # rad he is carried round further by a miss
	MoveDB.JAB: 0.14, MoveDB.CROSS: 0.2, MoveDB.BODY_JAB: 0.12, MoveDB.BODY_CROSS: 0.18, MoveDB.LEAD_HOOK: 0.45, MoveDB.REAR_HOOK: 0.45,
	MoveDB.LEAD_UPPERCUT: 0.28, MoveDB.REAR_UPPERCUT: 0.3, MoveDB.REAR_LEG_KICK: 0.42, MoveDB.LEAD_LEG_KICK: 0.36, MoveDB.BODY_KICK: 0.5,
	MoveDB.LEAD_BODY_KICK: 0.44, MoveDB.HEAD_KICK: 0.3, MoveDB.LEAD_HEAD_KICK: 0.3}
const MISS_FALLS_IN: float = 0.05      # m his weight goes on after a straight punch, a teep or a knee that met nothing
const MISS_STEPS_IN: float = 0.05      # ...and of a teep or a knee (always less than what the sim says it was short: KICK_SHORT_EXTRA)
const MISS_KNEE_UP: float = 0.1        # m a knee that met nothing goes on up
const MISS_RISES: float = 0.2         # m an uppercut goes on up
const MISS_IN: float = 14.0            # per s
const KICK_REACH_SHARE: float = 0.98  # a kick aims no further out than this share of the leg
const SHIN_CONTACT_MAX: float = 0.27   # up close a low kick lands this far up the shin: the leg stays long
const LEG_KICK_SIDE: float = 1.2       # rad off straight ahead: the side of the thigh a low kick lands on
const SWEEP_LOW: float = 0.45          # with his other leg in hand it goes lower: this far from the thigh to the shin (the knee, near enough)
const LOW_OFF_RATE: float = 3.0        # m/s a low kick is eased out onto the skin of his thigh (4 twitches)...
const LOW_OFF_ROOM: float = 0.85       # m between them for that: chest to chest it was pushed right off him
const LOW_OFF_GUARD: float = 2.0       # ...into a guard no faster than this: it twitched off the shin
const LOW_OFF_MAX: float = 0.12        # ...and m it is moved at most
const LEG_KICK_SINK: float = 0.0       # m the shin is aimed into the thigh
const LEG_KICK_LOW: float = 0.08       # m under the middle of the thigh
const PUNCH_REACH_SHARE: float = 0.97
const STAY_BACK: Dictionary = {MoveDB.JAB: 0.18, MoveDB.CROSS: 0.22} # m the chest waits behind a straight punch at most (_chest_waits)
const STAY_STRAIGHT: float = 1.0      # ...so that this share of the arm is out when it lands
const STAY_BIG: float = 0.7           # ...and more for a man bigger than the middleweight (his arms are longer, his range is not)
const STAY_RATE: float = 3.0          # m/s
const STAY_CLOSE: float = 0.07        # (up close every punch sits back this far as it is)
const REACH_IN: float = 0.2             # m the chest goes in after a punch at most when the arm alone is too short for it
const REACH_IN_RATE: float = 5.0        # m/s
const REACH_IN_OUT: float = 1.5         # ...and back
const AIR_HOLD: float = 1.7           # a straight punch that is out of range keeps its arm out until here (2 = last active frame)
const AIR_STRAIGHT: float = 1.1      # share of the arm it goes out to (a little over: the hand follows its path a frame behind)...
const AIR_ARC: float = 0.8            # ...and a hook or an uppercut
const STAYS_ON: float = 0.06            # m a limb goes along with what it has hit
const LONG_LOW: Vector2 = Vector2(0.88, 0.975)  # a low kick lands with the leg this long (1 = locked), from close in to the end of its range...
const LONG_BODY: Vector2 = Vector2(0.92, 0.975) # ...and a round body kick...
const LONG_FROM: float = 0.9            # ...close in = this far between them (m)...
const SHORT_WAIT: float = 0.32          # ...at a man out of range the hips hold back up to this far (m), so the leg can still go right out...
const ROUND_WAIT: float = 0.2           # ...the hips hold back this far for it at most (m)...
const ROUND_WAIT_SPEED: float = 2.5     # ...and move this fast (m/s)
const STAYS_ON_RIBS: float = 0.1        # ...a shin across his ribs further: he folds over it and takes it with him
const LIMB_SPEED_MAX: float = 14.0  # m/s, the most a limb carries out of a contact
# What a striking limb meets, as it is drawn (SolidContact): how thick the shin is on its way down (share of the way from the knee, m),
# the foot, and how far each may press in.
const SHIN_SKIN: Array = [[0.2, 0.062], [0.4, 0.062], [0.6, 0.05], [0.8, 0.042], [1.0, 0.04]]
const FOOT_SKIN: float = 0.042
const TOE_SKIN: float = 0.03
const HEAD_KICK_OVER: float = 0.05     # m a head kick comes in higher than the middle of the head
const OVER_ARMS: Vector3 = Vector3(0, 0.6, 0) # a round kick to the head gets round his arms and shoulder upwards
const KICK_IN_MAX: float = 0.12        # m the hips go in after a kick at most when the leg alone is too short for it
const LETS_GO: float = 3.0             # m/s
const LETS_GO_HAND: float = 8.0
const BRINGS_ON: float = 0.16          # m a kick that counts is brought on at most, until it touches
const SLIDES: float = 4.0              # m/s: what he meets moves a kicking foot off its path this fast at most, on top of the kick's own speed
const LEG_GIVES: float = 0.008
const GLOVE_GIVES: float = 0.012
const GLOVE_THUMB: Vector3 = Vector3(-0.064, 0.0, -0.02) # its thickest part (right hand, glove space: GloveMesh.THUMB)
const GLOVE_THUMB_R: float = 0.024
const KICK_MEETS: Array[String] = ["head", "neck", "chest", "pelvis", "lead_upper", "rear_upper", "lead_thigh", "rear_thigh", "lead_shin", "rear_shin", "lead_fore", "rear_fore"]
const ZONE_SKIN: Array = [["head", "neck"], ["chest", "pelvis"], ["lead_thigh", "rear_thigh", "lead_shin", "rear_shin"]]
const RIBS_KICK_MEETS: Array[String] = ["head", "neck", "chest", "pelvis", "lead_upper", "rear_upper", "lead_thigh", "rear_thigh"] # (his forearm: _shin_off_arm, _over_the_leg)
const PUNCH_MEETS: Array[String] = ["head", "neck", "chest", "pelvis", "lead_upper", "rear_upper", "lead_fore", "rear_fore", "lead_thigh", "rear_thigh"]
const SOLE_MEETS: Array[String] = ["head", "neck", "chest", "pelvis", "lead_thigh", "rear_thigh"]
const KNEE_CLEAR_OF: Array[String] = ["chest", "pelvis"]
const KNEE_PASSES: Array[String] = ["chest", "pelvis", "lead_thigh", "rear_thigh"] # (on its way up: his front leg is in the way)
const SHIN_CONTACT_FROM_FOOT: float = 0.14 # round kicks land with the lower shin, this far up from the foot
const AIM_OVERLAP: float = 0.02     # sink in a touch on contact
const AIM_CROSS_MAX: float = 0.5    # how far past the centre line an aimed punch may finish
# Dynamic striking (handoff 4 phase 3). A strike is shaped by the real distance to the target, and it
# only reaches the target when the sim will count it:
#   HIT     - aimed onto the head / ribs / thigh (as before)
#   BLOCK   - the right guard is up: lands on the nearest glove of that guard, not through it
#   EVADE   - a slip / duck the strike doesn't punish: goes through where the head was
#   SHORT   - out of range: stops short of the target by as much as the sim says it is out
# Before the strike lands this is a prediction from the sim state (distance, lunge still to come,
# guard, head movement on the impact frame); once the sim has decided, its answer is used.
const OUT_PENDING: int = 0
const OUT_HIT: int = 1
const OUT_BLOCK: int = 2
const OUT_EVADE: int = 3
const OUT_SHORT: int = 4
const SHORT_MARGIN: float = 0.03     # a strike that's out of range stops at least this far short
const SHORT_HOOK: float = 0.045      # ...and the right hook a bit more: it comes round past his chin
const SHORT_MAX: float = 0.15       # ...and at most this much more than its range (m)
const FOOT_DRAG_MAX: float = 0.025 # m/frame a planted foot may be dragged along by a strike (no skating)
const ARC_SHORT_EXTRA: float = 0.05  # ...a missed hook or uppercut too (it comes across or up past the chin)
const KNEE_RADIUS: float = 0.07       # kneecap
const KNEE_OVERLAP: float = 0.02      # a landed knee sinks in this far
const KNEE_HIPS_IN: float = 0.14      # m the hips may drive further than the key pose to get the knee there...
const KNEE_HIPS_BACK: float = 0.44    # ...or hold back when he is closer (or out of range)
const KNEE_CLEAR_BACK: float = 0.44     # ...and at most this far while the knee is still coming up past his belly
const KNEE_STEP_FROM: float = 0.05    # strike clock: the standing foot leaves the canvas...
const KNEE_STEP_TO: float = 0.7       # ...and is down and taking his weight
const KNEE_STEP_LIFT: float = 0.05
const KNEE_STAND_UNTIL: float = 2.5   # it stays there until the knee is on its way down
const KNEE_UP_FROM: float = 0.08      # strike clock: the thigh starts to swing
const KNEE_FOLD_MIN: float = 0.8      # rad between thigh and shin: a knee folds no tighter
const KNEE_HIPS_RATE: float = 2.6     # m/s the hips follow it at most...
const KNEE_WAITS: float = 0.3         # m they wait at most for the knee to get past his front leg
const KNEE_BACK_RATE: float = 6.0     # ...and give way (his head may be coming down on it)
const KNEE_HIPS_RELEASE: float = 1.6  # m/s: a knee cut short (it dropped him) lets the hips go this fast, not at once
const KNEE_TOE_DOWN: float = 0.12     # the foot of a raised knee hangs, toes down
const KICK_SHORT_EXTRA: float = 0.09 # ...a kick a little more (the shin and foot sweep across the target)
const EVADE_DIP_OVER: float = 0.09
const EVADE_KICK_OVER: float = 0.2 # a kick into a duck goes this far over where the head was
const ADAPT_MIN_DIST: float = 0.5    # straight shots never aim closer than this (centre to centre, m)
const ADAPT_FAR_SPAN: float = 0.2    # the last 20 cm of a strike's range: extend, lean and step in
const ADAPT_CLOSE_FROM: float = 0.12 # closer than 12 cm inside its range a strike starts to shorten...
const ADAPT_CLOSE_SPAN: float = 0.2  # ...fully 32 cm inside: arm / leg bent, hips back over the rear leg
const STEP_IN_MAX: float = 0.1       # long range: the front foot steps in this far (look only)
# A planted strike's step-in (_press_over): how fast his hips go in over his feet and back (m/s).
const OVER_IN: float = 3.0
const OVER_BACK: float = 1.6
const OVER_HOLDS: float = 0.08        # m in over them: no tidying step under him meanwhile
const OVER_TRAIL: float = 0.05        # m in over them from which the back foot trails along...
const OVER_TRAILS: float = 0.8        # ...by this share of it
const FOOT_MOD_RATE: float = 18.0    # heel / pivot / step-in follow at this rate (no snaps on cancels)
const KICK_FOOT_MOD_RATE: float = 60.0 # the kicking foot drops its stance heel / turn-out this fast
const POLE_OMEGA: float = 28.0       # how fast elbows / knees turn to a new direction
const WEIGHT_OMEGA: float = 16.0     # weight shift follows the steps through a spring (no wobble)

# Hit-reaction springs (stiffness, damping ratio < 1 = a little wobble)
const SPRING_K: float = 170.0
const SPRING_ZETA: float = 0.45
const SPRING_K_SHIFT: float = 120.0

# Ragdoll
const GETUP_FRAMES: int = 110        # last frames of a knockdown spent getting up (~1.8 s)
const GETUP_BLEND_TIME: float = 0.3    # the same after a count: he walks to his corner first
const RAGDOLL_BLEND_TIME: float = 0.15 # final hand-over from physics to the animated rig
const BELL_BLEND_TIME: float = 0.7    # the bell saved him while he was down: no get-up, he is just helped up
var _blend_time: float = RAGDOLL_BLEND_TIME
const KNEEL_TRACK_GAIN: float = 9.0    # the same on the knee (body-shot kneel)
const GETUP_TRACK_GAIN: float = 14.0   # how hard the muscles pull parts toward the get-up pose
const LAYER_WORLD: int = 1
const LAYER_RAGDOLL: int = 2

var index: int = 0
var _reaction: int = -1 # last reaction state seen (-1 = none yet: no signal on the first frame)
var color: Color = Color.RED
var reduced_motion: bool = false
## The other fighter's rig: punches aim at its actual head / ribs so a punch that lands is a
## punch that visibly touches (set by the arena).
var opponent: Node3D = null
var sim_state: FighterState = null # this fighter's sim state (the opponent's rig reads it)
var _aim_w: Dictionary = {}
var _outcome: int = OUT_PENDING   # what the sim decided about the current strike
var _out_move: int = -1
var _out_frame: int = -1
var _foot_mod: Dictionary = {"lead": Vector3.ZERO, "rear": Vector3.ZERO} # x heel lift, y pivot, z step-in
var _over_feet: float = 0.0 # m his hips are in over his planted feet behind a strike: _press_over
var _teep_held: float = 0.0 # m his hips were held back as a teep's sole touched: _teep_hips
var _ball: Dictionary = {"lead": 0.0, "rear": 0.0} # 0..1: this foot turns on its ball (a kick's standing foot), see _on_ball
var strike_debug: Dictionary = {}  # last frame's strike plan (tests)
# Head movement: the sim's head position (FighterState.head_x / head_y), -1..1 each way, as shown.
var _slip: Dictionary = {}          # "h": Vector3(x = his right, y = forward, 0), on a spring
var _slip_v: Dictionary = {}
var _slip_arm: float = 0.0          # 0..1 a strike is out: the arms and shoulders belong to it
const SLIP_OMEGA: float = 90.0      # follows the sim within ~1 frame, without its hard starts and stops
const SLIP_QUICK_OMEGA: float = 320.0 # a quick slip is out in 4 frames: no time to lag behind it
# What a full slip does with the body. Sideways: weight onto that foot, shoulders tip and turn (the one
# he slips toward goes back), knees give.
const SLIP_TILT: float = 0.4
const SLIP_TURN: float = 0.26
const SLIP_SHIFT: float = 0.1
const SLIP_SINK: float = 0.05
const SLIP_HUNCH: float = 0.1
# Dipping forward: bends at the hips AND the knees, hips back to balance it.
const SLIP_DRIVE: float = 0.08
const DIP_RISE: float = 0.45
const DIP_LEAN: float = 0.44
const DIP_SINK: float = 0.25
const DIP_HIPS: float = 0.05
# Leaning back: the weight goes onto the bent back leg and the trunk tips a little from there; the
# chin stays down, the hands drop a touch.
const BACK_LEAN: float = 0.33
const BACK_HIPS: float = 0.1
const BACK_SINK: float = 0.07
const BACK_TURN: float = -0.12
const BACK_CHIN: float = 0.2
const BACK_HANDS: float = 0.13
const HEAD_IN_PIVOT: Vector3 = Vector3(0, 0.76, -0.01) # NECK to the middle of the head
var _chest_back: float = 0.0      # how far it waits now (m)
var _aim_snap: Dictionary = {}    # punch put onto a moving target this frame (see CONTACT_SNAP)
const CONTACT_SNAP: float = 0.85
const EVADE_CLEAR: float = 0.04    # an evaded strike passes at least this far from the head (m)
const PUNISH_HOOK_TURN: float = 0.35 # extra shoulder turn of a hook chasing a head slipping into it
var _punish_follow: float = 0.0
var _kick_hip_w: float = 0.0
# A caught kick (the sim's caught_leg): the shin lies in the catcher's hand at one spot both rigs work out
# the same way (_hold_spot), so hand and leg stay together however the two of them move.
const HOLD_AT: Vector3 = Vector3(0.29, 0.97, -0.33) # that spot, in front of the catcher on the side the leg came in
const HOLD_LEG: float = 0.7           # ...never further from the kicker's hip than this (m)
const HOLD_SHIN: float = 0.14         # up the shin from the foot
const HOLD_IN: float = 9.0            # per s: the hand closes on it, the leg settles into it
const HOLD_OUT: float = 7.0
const HOLD_BACK: Vector3 = Vector3(0.45, -1.0, 0.15) # back of that hand: palm up and in, under the calf
const HOLD_LEAN: Vector3 = Vector3(-0.09, -0.05, 0.07) # chest over it, knees bent, that shoulder down
const DROP_LEAD: Vector3 = Vector3(-0.44, 0.22, -0.16) # the kicker's arms fly out for balance...
const DROP_REAR: Vector3 = Vector3(0.44, 0.18, 0.0)
const HELD_ROT: Vector3 = Vector3(0.1, 0.24, 0.0)      # ...and he squares up behind the leg he has out there
const HELD_OFF: Vector3 = Vector3(0.0, -0.01, 0.05)
var _hold_w: float = 0.0          # catcher: how much that hand has the leg
var _hold_side: String = ""
var _hold_id: int = -1
const HELD_SPEED: float = 4.1     # m/s
var _held_foot: Vector3 = Vector3.INF
var _held_w: float = 0.0          # kicker: how much the leg is where the hand has it
var _held_hands: float = 0.0      # ...and his arms do what a man on one leg does with them
var _other_leg: Dictionary = {}   # catcher: the leg he kicks away while he holds the other one: _leg_to_kick
var _leg_gone: String = ""        # ...once he is falling, which way and how fast it goes (m/s): _leg_taken
var _leg_goes: Vector3 = Vector3.ZERO
var _leg_grip: float = 1.0
var _stood_on: String = ""        # kicker: that leg, as it goes from under him (on_swept, _launch_ragdoll)
var _palm: Dictionary = {}        # side -> {"dir", "back", "w", "bend"}: an open hand (pushing, holding a leg)
const PUSH_WIDE: float = 0.105    # m each palm is off the middle of his chest
const PUSH_HIGH: float = 0.07     # ...and above it
const PUSH_BEND: float = 1.0      # rad the wrist is laid back to put the palm on him
const KNEE_HEAD_RISE: float = 0.4 # a knee to the face may come up this far over its own hip
var _sole: Dictionary = {}        # side -> how far the toes are pulled up so a teep lands with the sole
# Momentum teep: the hips go where a straight leg needs them (see _teep_hips).
const TEEP_STRAIGHT: float = 0.965  # share of the leg's length it uses: straight, not locked
const TEEP_HIPS_IN: float = 0.19    # m forward at most (all of it only against a man leaning back)
const TEEP_HIPS_BACK: float = 0.1  # m back at most
const TEEP_HIPS_RATE: float = 1.4   # m/s
const TEEP_LOWER: float = 0.18      # m further down his trunk when he leans back from it
const TEEP_STAND_BACK: float = 0.42   # any other teep that lands (high ones too): the hips only hold back, at most this far (m)...
const TEEP_STAND_RATE: float = 3.6    # ...this fast (m/s)...
const TEEP_SINK: float = 0.4          # he sinks this share of it into the standing knee (right body teep, off the front foot)...
const TEEP_SINK_HIGH: float = 0.35    # ...and this in a high one (the left body teep none: his back foot is under him already)
# Closer than this (m, for a man of his own size) a right body teep starts with the front foot stepping back:
const TEEP_ROOM_FROM: float = 1.1
const TEEP_ROOM_SHARE: float = 1.2    # ...by this share of what is missing...
const TEEP_ROOM_MAX: float = 0.25     # ...at most this far (m)...
const TEEP_ROOM_BACK: float = 0.5     # ...the hips may go back this share of the step further...
const TEEP_SINK_ROOM: float = 0.25    # ...and he sinks less into that knee (all the way back)
const TEEP_STAND_LEG: float = 0.955   # the standing leg is never longer than this share
const TEEP_STAND_STRAIGHT: float = 0.965 # ...for a leg this long as the sole touches: the push opens the rest
var _teep_shift: float = 0.0
var _teep_sinks: float = 0.0
const SOLE_BALL: float = 0.045    # m: ...the ball of the foot, this far up from the ankle, is what lands
const SOLE_THICK: float = 0.022
const SOLE_SINK: float = 0.012
const SOLE_REACH: float = 0.07
const FOOT_RADIUS: float = 0.045
const KNEE_GIVE_RATE: float = 3.6 # m/s it drops out of the way of a head falling onto it
var _knee_give: float = 0.0
var _knee_head: int = -1          # the strike (_strike_n) whose knee is going for the head
var _knee_shift: float = 0.0      # how far a knee strike is moving the hips from their key pose (see _aim_knee)
var _stand: Dictionary = {}       # a knee strike's standing foot: {side, at (body space), from (world), s}
var _human: HumanBody = null     # skinned body (built from the first standing pose)
var _human_wait: int = 0
var _rag_mesh: Dictionary = {}    # part -> its ragdoll piece (the skin follows these when down)
var outside_cage: bool = false # a menu figure standing outside the cage: the fence does not hold him in
var guard_style: String = "standard" # how this fighter carries his hands (GuardPoses.STYLES, look only)
var _pressure: float = 0.0        # how much has been coming at him lately (0..1, look only)
var _under_fire: bool = false
var _idle: GuardMotion = null     # the guard between exchanges
var _walk_w: float = 0.0          # walk clip weight
var stroll: CornerWalk = CornerWalk.new() # back to his corner after a knockdown or a round (CornerWalk.gd)
var _block_kind: int = 0          # which guard or block he is in (GuardPoses), 0 = hands free
var _block_arm: String = "rear"   # the arm nearest the strike it answers
var _uncross: bool = false        # his forearms are still crossed from the last block
var _block_hold: float = 0.0
var _block_give: float = 0.0      # what just landed on it, fading
var _beaten: float = 0.0          # s: a strike got past this guard a moment ago (the pose it caught him in stays)
var _slid: float = 0.0             # 0..1: how far a half-stopped kick of his has slid past the arm
var _ride: Dictionary = {"lead": 0.0, "rear": 0.0} # rad each upper arm is lifted by a leg that got past it
var _ride_hand: float = 1.0        # how much of that the hand goes along with
var _riding: Dictionary = {"lead": 0.0, "rear": 0.0} # 1 = up and out to his side, -1 = up and in (it was inside the leg), 0 = no leg there
var _brush: float = 0.0           # how far that strike pushed the near arm off his ribs
var _arms_low: float = 0.0        # how far his arms are down into the low guard (the sim's arms_low)
var _arms_open: Dictionary = {"lead": 0.0, "rear": 0.0} # ...and how far each is off his ribs
var _check_w: float = 0.0         # how far the shin is up for a leg kick
var _check_in: float = 0.0        # 0 = from outside (his rear leg), 1 = from inside
var _guard_trunk: Dictionary = {"rot": Vector3.ZERO, "off": Vector3.ZERO}
var _guard_trunk_v: Dictionary = {"rot": Vector3.ZERO, "off": Vector3.ZERO}
var _guard_backs: Dictionary = {} # side -> way the back of that hand faces while guarding
var _shorts_mat: StandardMaterial3D
var _tired: float = 0.0          # smoothed fatigue 0..1 (guard sag, hunch)
# Heavy breathing (phase 4)
const BREATH_CLEAR_SHARE: float = 0.5   # heavy breathing lasts until the tank is back to 50%
const BREATH_RATE_MIN: float = 3.4      # rad/s of the breath clock: winded, but settling
const BREATH_RATE_MAX: float = 6.5      # rad/s: just emptied the tank
const BREATH_RATE_UP: float = 6.0       # rad/s per s the pace can rise (never while recovering)
const BREATH_RATE_DOWN: float = 0.5     # rad/s per s it settles while he recovers
const BREATH_ROT: float = 0.03          # chest heave (shoulder roll, rad)
const BREATH_LIFT: float = 0.014        # chest heave (lift, m)
const BREATH_FADE_PER_S: float = 1.5
var _winded: bool = false
var _breath_phase: float = 0.0
var _breath_rate: float = BREATH_RATE_MIN
var _breath_w: float = 0.0
var _breath_prev_stam: int = -1
# Stagger stumble (phase 4)
const STAG_SHOWS: float = 0.4         # size (BalanceSway) of the worst stagger that isn't off balance in the sim...
const OFF_SHOWS: float = 0.3          # ...and of the lightest one that is; the worst is 1
const STAG_STEP_EAGER: float = 0.5   # feet step at up to half the usual distance off their spot
const STAG_STEP_LIFT: float = 2.0    # and lift up to 3x as high (scrambling, not skimming)
var _stag_t: float = 0.0          # seconds left of the stumble
var _stag_dur: float = 0.0
var _stag_s: float = 0.0          # how bad (0..1)
var _stag_side: float = 1.0       # which way the first sway goes (alternates)
var _stag_way: Vector3 = Vector3.ZERO # which way he is going (world, length 1; zero = straight back)
var _sway: BalanceSway = BalanceSway.new() # what that looks like

var weight_class: int = 1
const WEIGHT_SCALE: Array[Vector3] = [Vector3(0.94, 0.97, 0.94), Vector3.ONE, Vector3(1.13, 1.03, 1.13)]
const WEIGHT_MASS: Array[float] = [0.85, 1.0, 1.2]
var _flinch: float = 0.0          # forearms snap up to the face after a frontal head shot
var _save: float = 0.0            # a hand reaches out to catch balance in a big stagger
var _rag_time: float = 0.0        # seconds since the ragdoll started
var _part_vel: Dictionary = {}     # each body part's world velocity last frame (carried into the ragdoll)
var _part_prev: Dictionary = {}
var _rag_power: float = 1.0       # how hard the knockdown was (weak ones topple slowly)
var _caught: bool = false         # catch-fall already done this knockdown
# Body-shot kneel, played by the active ragdoll (see _start_kneel_ragdoll).
var _kneel_rag: bool = false       # the ragdoll is holding a knee (not a knockdown)
var _kneel_total: int = 1          # frames the kneel lasts (from the sim, when it started)
var _kneel_t: float = 0.0          # seconds since it started
var _kneel_slack: float = 0.0      # seconds left of muscles knocked loose by a shot on the knee
var _stumble_total: int = Cfg.STUMBLE_FRAMES # frames the current stumble lasts (a sweep's is longer)
var _stumble_prev: int = 0
var kneel_debug: Dictionary = {}   # tests
# Stumble-down (active ragdoll): after a hard hit the ragdoll keeps its muscles for a moment,
# fights for balance with catch steps and wobbles, then loses it and goes down. Techniques from
# the active-ragdoll toolkit (posture drive with a per-kg torque cap, pelvis support, foot drive
# for catch steps, knees giving way), applied to this rig's own ragdoll.
var _stumble_dur: float = 0.0      # seconds of fighting for balance (0 = straight down: sweeps)
var _gives: bool = false           # knocked out: nobody fights for anything, his legs give under him bit by bit
var _stumble_rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _stumble_count: int = 0
var _stumble_phase: float = 0.0    # wobble phase (random per knockdown)
var _stumble_wobble_hz: float = 2.0
var _stand_h: float = 0.0          # pelvis height when he was hit
var _fall_dir: Vector3 = Vector3.ZERO # horizontal direction the hit drove him
var _stumble_from: Vector3 = Vector3.ZERO # where the stumble started (pelvis, world)
var _ko_long: bool = false          # delayed KO (phase 3): out on his feet for the sim's ko_stumble
var _ko_fight: DelayedKO = null     # ...and what he does about it, how he steps, swings and goes (see DelayedKO.gd)
var _ko_side: Dictionary = {}       # arm -> [the way it bends at the elbow, its stance] for the muscles
var _rag_rest: Dictionary = {}      # [parent, child] -> child's rotation the muscles pull toward
# His normal standing guard (joint rotations + pelvis height), kept up to date while he stands
# normally. A knockdown's stumble fights to get back to this, not to the crouched hit reaction
# of the frame he went down on (holding that read as squatting down, then falling).
var _stand_pose: Dictionary = {}
var _stand_pose_h: float = 0.0
var _step: Dictionary = {}          # current catch step: {"leg", "from", "to", "t"}
var _step_next: float = 0.0         # time (s since the hit) the next catch step may start
var _plant: Dictionary = {}         # leg -> where that foot is planted (world)
var stumble_debug: Dictionary = {}  # tests: steps taken, strength, ...
## false = the old knockdown: straight down, limp (tests compare against it).
var stumble_knockdowns: bool = true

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
# A feint comes back unhurried: the body, hands and leg run on a little, then ease home over its lock.
const FEINT_ACTION_OMEGA: float = 18.0
const FEINT_HAND_OMEGA: float = 15.0
const FEINT_KICK_OMEGA: float = 16.0
const FEINT_HIP_RATE: float = 5.0    # per second: the hips of a pulled kick turn back in
const FEINT_EASE: float = 6.0        # frames at the end of the lock in which that wears off
var _act: Dictionary = {"rot": Vector3.ZERO, "off": Vector3.ZERO, "ws": Vector3.ZERO, "tw": Vector3.ZERO}
var _act_v: Dictionary = {"rot": Vector3.ZERO, "off": Vector3.ZERO, "ws": Vector3.ZERO, "tw": Vector3.ZERO}

# Feet
var _feet: Dictionary = {}      # side -> {planted, from, to, t}
var _prev_render_pos: Vector3 = Vector3.ZERO
var _velocity: Vector3 = Vector3.ZERO
var _yaw_last: float = 0.0
var _yaw_rate: float = 0.0 # rad/s the body is turning (circling): steps land where the stance will be by then
var _step_vel: Vector3 = Vector3.ZERO # the same, hardly smoothed: the feet react to this one
var _shoved: bool = false # knockback still sliding out (feet shuffle, see SHOVE_*)
var _punch_move: float = 0.0    # 0 planted punch .. 1 punch on the move (blends the two looks)
var _punch_planted: float = 0.0 # 1 = the sim counts this punch as planted (extra weight)
# Flow between strikes: what the current strike adds to the body, and where the body and limbs were
# when it started, so a strike cutting into another one carries on from there.
var _strike_id: int = -1
var _strike_ticks: int = 0
var _knee_up: Dictionary = {}     # side -> where a round kick's knee points once the leg is up (see KNEE_UP_REAR)
var _strike_n: int = 0
var _low_held: bool = false                   # ...with his other leg in one hand (StrikePoses.LOW_HOLDING)
var _low_style: Dictionary = {}              # how this low kick is thrown (StrikePoses.low_kick_style), empty for any other strike
# Rolling out of one punch into the next (AGENT_NOTES "Punching flow"): once the one that landed has sat on him for
# ROLL_HOLD and the next one is queued, the body is already on its way into that one, while the sim still has the impact
# freeze and the end of the first to play. Look only: the sim alone says when the next one starts and when it lands.
var _look: FighterState = FighterState.new() # what is drawn meanwhile: this fighter, throwing the next one
var _rolling: Dictionary = {}                # {"id", "fr": how far into its wind-up, "v": frames of it a tick} or empty
var _joined: Dictionary = {}                 # the real one has started: {"fr", "v"} it was joined at
# A few more on a man who is going down, or out (FightSim._follow_punches): look only, on the ragdoll he is by now.
var _ko_n: int = -1                          # the strike (_strike_n) that did it, -1 while he is still in the fight
var _after_look: float = 0.0                 # 0..1: he goes by where that one lies, not by where the sim has him
var _after: Dictionary = {}                  # the one on its way now: {"n", "part", "on": it gets there, "done"}
var _held: bool = false                      # the punch on its way is one he keeps to himself (_after_held)
var _held_id: int = MoveDB.NONE
var _held_ticks: int = 0
var _after_bend: float = 0.0                 # how far he bends over after him (rad)
var _after_in: Vector3 = Vector3.ZERO        # m he has gone in after him, on top of where the sim has him
var _raw_id: int = -1                        # the sim's strike a frame ago...
var _raw_ticks: int = 0
var _home_t: float = 0.0                     # ...and ticks since it met something (or missed)
var _key_rot: Vector3 = Vector3.ZERO
var _key_off: Vector3 = Vector3.ZERO
var _key_rot_v: Vector3 = Vector3.ZERO    # how fast those two are changing (per second): the next strike carries on with it
var _key_off_v: Vector3 = Vector3.ZERO
var _wound_in: float = 0.0                # 0..1: how turned / moving the body was as this strike began
var _fm_shown: float = 0.0                # the move frame this strike was last drawn at
var _hips_wait: float = 0.0               # m the hips of a round kick are held back: LONG_LOW, LONG_BODY
var _on_arm: Vector3 = Vector3.ZERO       # where a half-stopped kick met his forearm
var _kick_in: float = 0.0                 # how far they are in, and how far they should be
var _kick_lacks: float = 0.0
var _touched: int = -1                    # the strike that has been on him: from there on it does not go after him
var _low_kick: Dictionary = {}           # side -> that leg is out on a low kick, or on its way home from one
var _low_off: Dictionary = {}            # ...and how far it is off its path to stay out of his thigh (body space)
var _again: Dictionary = {}               # what settle_again needs to place this frame's limb once more
var _placed: Dictionary = {}              # side -> what _gloves_apart needs to place this frame's arm once more
var _through: Dictionary = {}             # a miss that carries him on: _carry_on
var _solid: Dictionary = {}               # where a striking limb really is, held off his skin: _solid_leg, _solid_glove
var _met: Dictionary = {}                 # where this strike met him: _plan_target
var _limb_at: Dictionary = {}             # {"n", "p"}: where the striking limb was put on its path last frame
var _from: Dictionary = {}
var _drive: Dictionary = {"d": Vector3.ZERO}   # x forward, y sideways: travel shown in the strike
var _drive_v: Dictionary = {"d": Vector3.ZERO}
var _shoulder_yaw: float = 0.0     # shoulders' extra turn on top of the torso pose (pivot space)
var _hip_counter: float = 0.0      # extra hip yaw from the walk (hips swing against the shoulders)
var _held_off: float = 0.0         # m a landed round kick is held back by the body folding over it
var _hip_drop: float = 0.0         # how far the pelvis sinks so long steps stay in reach of both feet
var _prev_local_v: Vector3 = Vector3.ZERO
var _lean: Vector3 = Vector3.ZERO
var _sink: float = 0.0
var _sim_spd_last: float = 0.0 # footwork pass: the sim's speed last tick (m/s) ...
var _braking: bool = false     # ... and whether it is slowing down
var _travel: Dictionary = {"hip": Vector3.ZERO, "sh": Vector3.ZERO} # footwork pass: hip / shoulder turn into travel
var _travel_v: Dictionary = {"hip": Vector3.ZERO, "sh": Vector3.ZERO}
var _last_step_side: String = ""
var _walk_dir: Vector3 = Vector3.ZERO # direction of the last walking step (zero = standing)
var _blade: Dictionary = {"w": Vector3.RIGHT}  # x: how bladed the hips are (0 square .. 1)
var _blade_v: Dictionary = {"w": Vector3.ZERO}
var _roll: Dictionary = {"r": Vector3.ZERO}    # x: pelvis roll toward the stepping leg
var _roll_v: Dictionary = {"r": Vector3.ZERO}
var _push_dip: Dictionary = {"d": Vector3.ZERO}
var _push_dip_v: Dictionary = {"d": Vector3.ZERO}
var _pair_follow: String = ""   # the foot that must follow the step just taken ("" = none)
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
var _gu: Dictionary = {}         # this get-up: {spot, keys, hand, walks} (see _plan_getup); empty = none
var _sim_was: Vector3 = Vector3.ZERO # where the sim had him last frame
var _stray: Vector3 = Vector3.ZERO # how far he got up from where the sim has him; he walks it off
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
	var glove_mat: ShaderMaterial = GloveMesh.material(color)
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
		_parts[side + "_glove"] = _make_glove(side, glove_mat, _pivot)
		_parts[side + "_thigh"] = _capsule(0.08, THIGH + 0.1, shorts_mat, _body)
		_parts[side + "_shin"] = _capsule(0.062, SHIN + 0.08, _leg_mat, _body)
		_parts[side + "_foot"] = _capsule(0.045, 0.22, _leg_mat, _body)
		_feet[side] = {"planted": Vector3.ZERO, "from": Vector3.ZERO, "to": Vector3.ZERO, "t": -1.0, "yaw": 0.0, "peel": 0.0}

	for part: String in COLLIDER_PARTS:
		var body: AnimatableBody3D = AnimatableBody3D.new()
		body.top_level = true          # placed in world space every physics frame
		body.sync_to_physics = true    # moves as a kinematic body, so it pushes ragdolls with velocity
		body.collision_layer = LAYER_WORLD
		body.collision_mask = 0
		var cs: CollisionShape3D = CollisionShape3D.new()
		var src: MeshInstance3D = _parts[part]
		if part.ends_with("_glove"):
			cs.shape = _glove_shape()
		else:
			var cap: CapsuleShape3D = CapsuleShape3D.new()
			cap.radius = (src.mesh as CapsuleMesh).radius
			cap.height = (src.mesh as CapsuleMesh).height
			cs.shape = cap
		body.add_child(cs)
		body.set_meta("capsule", cs.shape)
		add_child(body)
		_limb_colliders[part] = body
	_reset_fists()


## Snap everything to the current position (fight start, new round, teleports).
func reset_pose(world_pos: Vector3, facing_target: Vector3) -> void:
	clear_ragdoll()
	_gu = {}
	_stray = Vector3.ZERO
	kneel_debug = {}
	_reaction = -1 # restart / new round: start fresh, no stale "recovered"
	_stag_t = 0.0
	_sway.reset()
	_stumble_prev = 0
	position = world_pos
	_face(facing_target)
	_prev_render_pos = world_pos
	_velocity = Vector3.ZERO
	_step_vel = Vector3.ZERO
	_yaw_rate = 0.0
	_yaw_last = _body_yaw()
	# Upright first: after a knockout the body node is still lying down, and the feet are placed by it.
	_body.rotation = Vector3.ZERO
	_body.position = Vector3.ZERO
	for side: String in ["lead", "rear"]:
		var f: Dictionary = _feet[side]
		f["planted"] = _body.global_transform * (FOOT_LEAD if side == "lead" else FOOT_REAR)
		f["t"] = -1.0
		f["yaw"] = _body_yaw()
		f["peel"] = 0.0
	_walk_dir = Vector3.ZERO
	_pair_follow = ""
	_hip_drop = 0.0
	_outcome = OUT_PENDING
	_out_move = -1
	_out_frame = -1
	_foot_mod = {"lead": Vector3.ZERO, "rear": Vector3.ZERO}
	_ball = {"lead": 0.0, "rear": 0.0}
	_strike_id = -1
	_strike_n = 0
	_rolling = {}
	_joined = {}
	_raw_id = -1
	_ko_n = -1
	_after = {}
	_held = false
	_after_bend = 0.0
	_after_in = Vector3.ZERO
	_after_look = 0.0
	_other_leg = {}
	_leg_gone = ""
	_stood_on = ""
	_met = {}
	_solid = {}
	_through = {}
	_touched = -1
	_kick_in = 0.0
	_kick_lacks = 0.0
	_hips_wait = 0.0
	_limb_at = {}
	_key_rot = Vector3.ZERO
	_knee_up = {}
	_key_off = Vector3.ZERO
	_drive = {"d": Vector3.ZERO}
	_drive_v = {"d": Vector3.ZERO}
	_slip.clear()
	_slip_v.clear()
	_spr_rot = Vector3.ZERO; _spr_rot_v = Vector3.ZERO
	_spr_head = Vector3.ZERO; _spr_head_v = Vector3.ZERO
	_spr_off = Vector3.ZERO; _spr_off_v = Vector3.ZERO
	_spr_hands = Vector3.ZERO; _spr_hands_v = Vector3.ZERO
	_buckle = 0.0; _buckle_v = 0.0
	_jolts.clear()
	_flinch = 0.0
	_shaky = 0.0
	_wince.clear()
	_lie_kind = 0
	_lie_offset = Vector3.ZERO
	_tone = 0.0
	_smooth_ready = false
	_act = {"rot": Vector3.ZERO, "off": Vector3.ZERO, "ws": Vector3.ZERO, "tw": Vector3.ZERO}
	_act_v = {"rot": Vector3.ZERO, "off": Vector3.ZERO, "ws": Vector3.ZERO, "tw": Vector3.ZERO}
	if _idle != null:
		_idle.reset(fposmod(color.h * 3.7, 1.0))
	stroll.reset()
	_block_kind = GuardPoses.NONE
	_block_hold = 0.0
	_uncross = false
	_pressure = 0.0
	_under_fire = false
	_block_give = 0.0
	_beaten = 0.0
	_brush = 0.0
	_slid = 0.0
	_ride = {"lead": 0.0, "rear": 0.0}
	_riding = {"lead": 0.0, "rear": 0.0}
	_check_w = 0.0
	_guard_trunk = {"rot": Vector3.ZERO, "off": Vector3.ZERO}
	_guard_trunk_v = {"rot": Vector3.ZERO, "off": Vector3.ZERO}
	_reset_fists()


# =========================================================================== per frame

## alpha: 0..1 progress from the previous sim tick to the current one (render interpolation).
func update_visual(f: FighterState, world_pos: Vector3, opp_pos: Vector3, alpha: float,
		delta: float, flash: bool, impact_shake: bool = false) -> void:
	# A long frame (loading, window dragged, slow machine) must not blow the springs up: the
	# stiff ones go unstable if integrated in steps that are too big.
	delta = minf(delta, MAX_FRAME_DELTA)
	_time += delta
	_frame_delta = delta
	_fist_want = {}
	_palm = {}
	_guard_backs = {}
	_again = {}
	_placed = {}
	sim_state = f
	_track_reaction(f)
	var od: FighterState = _opp_state()
	if od == null or f.is_ko == 1 or f.kd_timer > 0 or not (od.is_ko == 1 or od.kd_timer > 0 and od.kd_kind == 0 and f.walk_t == 0):
		if _ko_n >= 0 and _after_in != Vector3.ZERO and _ragdoll == null:
			_stray += _after_in # (off to his corner: from where he really stands)
			_sim_was = world_pos
		_ko_n = -1
		_after_in = Vector3.ZERO
		_after_bend = lerpf(_after_bend, 0.0, 1.0 - exp(-3.5 * delta))
		_after_look = move_toward(_after_look, 0.0, AFTER_LOOK_PER_S * delta)
	elif _ko_n < 0:
		_ko_n = _strike_n
	if _ko_n >= 0:
		_after_moves(delta, world_pos)
		world_pos += _after_in
	if _after_look > 0.0 and bool(opponent.call("is_ragdolled")):
		var lies: Vector3 = opponent.call("ragdoll_focus")
		opp_pos = opp_pos.lerp(Vector3(lies.x, opp_pos.y, lies.z), 0.7 * smoothstep(0.0, 1.0, _after_look))
	var drawn: FighterState = _roll_on(f, alpha, delta)
	if _after_held(f, drawn): # nobody left where it would go: it stays home
		if drawn == f:
			_look.copy_from(f)
			drawn = _look
		drawn.move_id = MoveDB.NONE
	_track_outcome(drawn)
	if not _gu.is_empty() and not (f.is_ko == 0 and ((f.kd_timer > 0 and f.kd_kind != 1) or (f.kd_timer == 0 and f.slip_timer > 0))):
		# Up: from here the rig stands where he got up, and walks from there to where the sim has him.
		if bool(_gu["walks"]) and f.is_ko == 0:
			_stray = (_gu["spot"] as Transform3D).origin - world_pos
			_stray.y = 0.0
		_gu = {}
	if _stray != Vector3.ZERO:
		# (Walking to his corner anyway: he makes it up on the way, not at a run.)
		var going: float = Vector2(world_pos.x - _sim_was.x, world_pos.z - _sim_was.z).length() / maxf(delta, 0.0001) if f.walk_t > 0 else 0.0
		_sim_was = world_pos
		_stray = _stray.move_toward(Vector3.ZERO, maxf(0.12, STRAY_WALK - going) * delta)
		world_pos += _stray
	else:
		_sim_was = world_pos
	position = world_pos
	var up: bool = f.is_ko == 0 and f.kd_timer == 0 and f.slip_timer == 0 and f.kneel_timer == 0 and _ragdoll == null and _gu.is_empty()
	stroll.calm = reduced_motion
	var yaw: float = stroll.face(f, world_pos, opp_pos, _body_yaw(), up, delta, _opp_state(), opponent != null and opponent.stroll.thing != "")
	_face(world_pos - Vector3(sin(yaw), 0.0, cos(yaw)))
	if impact_shake and not reduced_motion:
		# Tiny tremor on the fighter who got hit while the impact freeze holds.
		position += global_transform.basis.x * 0.014 * sin(_time * 95.0)
	if delta > 0.0:
		var v: Vector3 = (world_pos - _prev_render_pos) / delta
		v.y = 0
		if v.length() > 8.0: # teleport, not movement
			v = Vector3.ZERO
		_velocity = _velocity.lerp(v, clampf(delta * 12.0, 0.0, 1.0))
		_step_vel = _step_vel.lerp(v, clampf(delta * STEP_VEL_RATE, 0.0, 1.0))
		var yr: float = wrapf(_body_yaw() - _yaw_last, -PI, PI) / delta
		_yaw_rate = lerpf(_yaw_rate, clampf(yr, -TURN_RATE_MAX, TURN_RATE_MAX), clampf(delta * 20.0, 0.0, 1.0))
	_yaw_last = _body_yaw()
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
	# Body-shot kneel: the active ragdoll takes the knee; hands back once he's up (or when it turns
	# into something else: a knockdown takes over the same ragdoll, a counted knee blends to its pose).
	if f.kneel_timer > 0 and f.is_ko == 0 and not down and _ragdoll == null and not _kneel_rag:
		_play_anim(ANIM_SWEEP_KNEE if f.kneel_sweep == 1 else ANIM_HIT_BODY_KNEEL)
		_start_kneel_ragdoll(f.kneel_timer, f.kneel_sweep == 1)
	if _ragdoll != null and _rag_blend < 0.0 and _kneel_rag:
		if f.kneel_timer == 0 and not down:
			_play_anim(ANIM_GETUP_KNEEL)
			_begin_ragdoll_blend()
	elif _ragdoll != null and _rag_blend < 0.0:
		if getting_up and not _getup_active:
			_begin_getup()
		elif _getup_active and (_getup_g >= 0.97 or not down):
			_begin_ragdoll_blend()
			if f.slip_timer == 0:
				_blend_time = GETUP_BLEND_TIME # after a count nothing is waiting for him (a sweep hands over quickly)
		elif not down and not _getup_active:
			_begin_ragdoll_blend() # saved by the bell: up quickly
			_blend_time = BELL_BLEND_TIME

	_pose(drawn, alpha, delta, down, getting_up)
	_after_lands(drawn)
	if _getup_active and _rag_blend < 0.0 and delta > 0.0:
		for part_g: String in RAG_MASSES:
			var goal: Transform3D = _part_goal(part_g)
			if _goal_was.has(part_g):
				var turned: Quaternion = (goal.basis * (_goal_was[part_g] as Transform3D).basis.inverse()).get_rotation_quaternion()
				if turned.w < 0.0:
					turned = -turned
				_goal_v[part_g] = [((goal.origin - (_goal_was[part_g] as Transform3D).origin) / delta).limit_length(GETUP_FASTEST),
					(Vector3(turned.x, turned.y, turned.z) * 2.0 / delta).limit_length(GETUP_FASTEST * 2.0)]
			_goal_was[part_g] = goal
	elif not _goal_was.is_empty():
		_goal_was.clear()
		_goal_v.clear()
	if _ragdoll == null and not down and not getting_up and Reaction.of(f) == Reaction.State.NORMAL \
			and f.move_id == MoveDB.NONE and f.evade_type == 0 and f.head_zone == 0 and f.blocking == 0 and _velocity.length() < 0.6:
		_remember_stand_pose()
	if _ragdoll == null and delta > 0.0:
		# Remember how fast each part was really moving, so a knockdown carries that motion
		# (a punching arm keeps going, the snapped-back head keeps going) instead of starting
		# every part at the same speed.
		for part: String in RAG_MASSES:
			var pos: Vector3 = (_parts[part] as Node3D).global_position
			if _part_prev.has(part):
				_part_vel[part] = (pos - (_part_prev[part] as Vector3)) / delta
			_part_prev[part] = pos
	else:
		_part_prev.clear()

	if _ragdoll != null and _rag_blend >= 0.0:
		_rag_blend = minf(1.0, _rag_blend + delta / _blend_time)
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
				BodyShape.read(_human)
	_colour(f, flash)


## Keep the limb colliders on the animated limbs (physics step, so their motion has velocity).
func _physics_process(delta: float) -> void:
	if _ragdoll != null and not _pending_pairs.is_empty():
		_update_self_collision()
	if _ragdoll != null and _rag_blend < 0.0:
		if _kneel_rag:
			_drive_kneel(delta)
		elif _getup_active:
			_drive_getup()
		else:
			_ragdoll_muscles(delta)
			_feet_from_under()
			_legs_give_like_legs()
			_seat_comes_down()
			_slides_down()
			_leg_taken()
			_hands_meet_canvas(delta)
		_ankles(delta)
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
		if shape is CapsuleShape3D and src.mesh is CapsuleMesh:
			var cap: CapsuleShape3D = shape
			var cm: CapsuleMesh = src.mesh
			cap.radius = cm.radius * minf(scl.x, scl.z)
			cap.height = maxf(cm.height * scl.y, cap.radius * 2.0 + 0.01)


func _face(target: Vector3) -> void:
	var to: Vector3 = target - global_position
	to.y = 0
	if to.length() > 0.01:
		look_at(global_position + to, Vector3.UP) # -Z faces the opponent


# Get-up key poses, on the floor where he lies ("the spot": origin under his hips, -Z the way he will come
# up facing, metres). Every get-up starts from the pose he is really lying in and goes through these:
#   on his back / side: rolls onto one hip and plants that hand -> props himself up on the arm ->
#       hips off the canvas on hand and far foot, the other leg swept under him -> one knee, hand down
#   face down: hands under his shoulders -> pushes the chest up -> hands and knees -> one knee, hand down
#   slumped on his knees or against the fence: straight to one knee, hand down
# and then all of them: drives up off that hand and his legs -> back in his stance.
# at: when (0..1 of the get-up), hip: middle of the pelvis, tr: trunk pitch (+ = leaning back), turn, roll
# (- = to his right), lf / rf: ankles, lk / rk: which way the knees point, lh / rh: gloves.
# Written for the right hand doing the work; _mirror_key swaps it over.
const GU_HAND_BACK: Vector3 = Vector3(0.52, 0.06, 0.34)   # planted beside and behind him, propping him up
const GU_HAND_FRONT: Vector3 = Vector3(0.36, 0.06, -0.4)  # planted in front, pushing him up off the knee
const GU_BACK: Array = [
	{"at": 0.15, "hip": Vector3(0.02, 0.16, 0), "tr": Vector3(1.25, 0, -0.5), "lf": Vector3(-0.15, 0.07, -0.6), "rf": Vector3(0.1, 0.07, -0.5),
		"lk": Vector3(-0.1, 1, 0), "rk": Vector3(0.5, 1, 0), "lh": Vector3(0.02, 0.42, 0.1), "rh": GU_HAND_BACK},
	{"at": 0.31, "hip": Vector3(0, 0.17, 0.02), "tr": Vector3(0.55, 0, -0.35), "lf": Vector3(-0.17, 0.07, -0.46), "rf": Vector3(0.04, 0.08, -0.34),
		"lk": Vector3(-0.1, 1, -0.1), "rk": Vector3(1, 0.5, -0.3), "lh": Vector3(-0.17, 0.5, -0.24), "rh": GU_HAND_BACK},
	{"at": 0.47, "hip": Vector3(-0.02, 0.35, -0.04), "tr": Vector3(0.25, 0, -0.68), "lf": Vector3(-0.17, 0.07, -0.42), "rf": Vector3(0.1, 0.09, 0.02),
		"lk": Vector3(-0.2, 0.6, -1), "rk": Vector3(0.8, 0, -0.8), "lh": Vector3(-0.2, 0.62, -0.3), "rh": GU_HAND_BACK},
]
const GU_FRONT: Array = [
	{"at": 0.15, "hip": Vector3(0, 0.15, 0), "tr": Vector3(-1.5, 0, 0), "lf": Vector3(-0.14, 0.07, 0.85), "rf": Vector3(0.14, 0.07, 0.8),
		"lk": Vector3(-0.2, -1, 0), "rk": Vector3(0.2, -1, 0), "lh": Vector3(-0.34, 0.06, -0.4), "rh": GU_HAND_FRONT},
	{"at": 0.28, "hip": Vector3(0, 0.22, 0.02), "tr": Vector3(-1.1, 0, 0), "lf": Vector3(-0.14, 0.07, 0.78), "rf": Vector3(0.14, 0.07, 0.75),
		"lk": Vector3(-0.2, -1, 0), "rk": Vector3(0.2, -1, 0), "lh": Vector3(-0.34, 0.06, -0.4), "rh": GU_HAND_FRONT},
	{"at": 0.44, "hip": Vector3(0, 0.5, 0.04), "tr": Vector3(-1.35, 0, 0), "lf": Vector3(-0.13, 0.07, 0.46), "rf": Vector3(0.14, 0.07, 0.48),
		"lk": Vector3(-0.1, -0.6, -1), "rk": Vector3(0.1, -0.6, -1), "lh": Vector3(-0.34, 0.06, -0.4), "rh": GU_HAND_FRONT},
]
# (The front knee goes up outside the ribs: straight ahead it runs into his own chest, bent over as he is.)
const GU_KNEE: Dictionary = {"at": 0.65, "hip": Vector3(0.03, 0.45, 0.06), "tr": Vector3(-0.92, 0, -0.38), "lf": Vector3(-0.24, 0.07, -0.34), "rf": Vector3(0.17, 0.08, 0.4),
	"lk": Vector3(-0.8, 0.3, -1), "rk": Vector3(0.1, -0.3, -1), "lh": Vector3(-0.1, 0.5, -0.42), "rh": GU_HAND_FRONT}
const GU_LOAD: Dictionary = {"at": 0.77, "hip": Vector3(0.02, 0.48, 0.03), "tr": Vector3(-0.95, 0, -0.32), "lf": Vector3(-0.22, 0.07, -0.34), "rf": Vector3(0.18, 0.09, 0.38),
	"lk": Vector3(-0.6, 0.1, -1), "rk": Vector3(0.1, -0.1, -1), "lh": Vector3(-0.12, 0.56, -0.42), "rh": GU_HAND_FRONT}
const GU_DRIVE: Dictionary = {"at": 0.88, "hip": Vector3(0, 0.7, 0.0), "tr": Vector3(-0.55, 0, -0.08), "lf": Vector3(-0.18, 0.07, -0.31), "rf": Vector3(0.19, 0.09, 0.33),
	"lk": Vector3(-0.2, 0, -1), "rk": Vector3(0.2, 0, -1), "lh": Vector3(-0.17, 0.85, -0.38), "rh": Vector3(0.24, 0.6, -0.36)}
const GETUP_FASTEST: float = 4.0     # m/s the muscles carry a part along with the get-up pose at most
const GU_HAND_LIFT: float = 0.2     # m the glove is picked up when the hand is moved to a new spot
const GU_LET_GO: float = 0.77        # the pushing hand leaves the canvas from here; he turns to his man from here too
const GU_FOOT_LIFT: float = 0.07     # m a foot is picked up when it has somewhere to go
const GU_FENCE_ROOM: float = 0.1     # m between anything he puts down and the fence
const STRAY_WALK: float = 1.3        # m/s he walks off the way the stumble took him, once he is up (nothing slides on the canvas)

# Flash knockdown: drops to one knee, glove on the canvas, then stands back up (no ragdoll).
const GU_TAKE_KNEE: Dictionary = {"off": Vector3(0, -0.45, 0.02), "rot": Vector3(-0.32, 0, 0),
	"lf": Vector3(-0.17, 0.07, -0.34), "rf": Vector3(0.16, 0.07, 0.45), "kp": Vector3(0, 0.2, -1),
	"lh": Vector3(-0.22, 0.09, -0.42), "rh": Vector3(0.1, 0.5, -0.28)}


## p: 0 -> 1 over the knee knockdown count.
func _pose_take_knee(p: float, hurt: bool = false) -> void:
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
	if hurt:
		# Winded: folded further over the body, heaving.
		rot.x -= 0.22 * on_knee
		off.y += sin(_time * 4.2) * 0.012 * on_knee
		rot.x += sin(_time * 4.2) * 0.04 * on_knee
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
		_place_leg(side, hip, _off_the_fence(foot, 0.0), pole)
	for side: String in ["lead", "rear"]:
		var key: String = "lh" if side == "lead" else "rh"
		var hand_body: Vector3 = (a[key] as Vector3).lerp(b[key], t)
		if hurt and side == "rear":
			hand_body = hand_body.lerp(KNEEL_CLUTCH, clampf(on_knee * 1.3, 0.0, 1.0)) # holding the side
		var hand_piv: Vector3 = _pivot.to_local(_body.to_global(hand_body))
		var shoulder: Vector3 = SHOULDER_LEAD if side == "lead" else SHOULDER_REAR
		var elbow_pole: Vector3 = Vector3(-0.6 if side == "lead" else 0.6, -0.5, 0.4)
		_place_arm(side, shoulder, hand_piv, elbow_pole)
		_hand[side] = hand_piv
		_hand_v[side] = Vector3.ZERO


## g: 0 -> 1 over the get-up (the sim's clock).
func _pose_getup(g: float) -> void:
	if _gu.is_empty():
		_plan_getup()
	var keys: Array = _gu["keys"]
	var k: int = 0
	while k < keys.size() - 2 and g > float(keys[k + 1]["at"]):
		k += 1
	var a: Dictionary = keys[k]
	var b: Dictionary = keys[k + 1]
	var t: float = clampf((g - float(a["at"])) / (float(b["at"]) - float(a["at"])), 0.0, 1.0)
	t = lerpf(t, t * t * (3.0 - 2.0 * t), 0.7)
	# He gets up on the spot where he lies, and turns to his man as he drives up off the canvas.
	var here: Transform3D = Transform3D(global_transform.basis.orthonormalized(), global_position).affine_inverse() * (_gu["spot"] as Transform3D)
	var yaw0: float = here.basis.get_euler().y
	var settle: float = smoothstep(GU_LET_GO, 1.0, g)
	var yaw: float = lerp_angle(yaw0, 0.0, settle)
	_body.rotation = Vector3(0, yaw, 0)
	# A sweep has to put him back where the sim has him; after a count he walks there (_stray).
	_body.position = here.origin * (1.0 if bool(_gu["walks"]) else 1.0 - settle)
	var q: Quaternion = (a["q"] as Quaternion).slerp(b["q"], t)
	_pivot.basis = Basis(q)
	_pivot.position = (a["hip"] as Vector3).lerp(b["hip"], t)
	var waist: Quaternion = (a["waist"] as Quaternion).slerp(b["waist"], t)
	(_parts["pelvis"] as Node3D).basis = Basis(waist) * Basis.from_scale((_parts["pelvis"] as Node3D).basis.get_scale())
	_head_pivot.basis = Basis((a["head"] as Quaternion).slerp(b["head"], t))
	for side: String in ["lead", "rear"]:
		var n: String = side[0]
		var hip: Vector3 = _pivot.transform * (Basis(waist) * ((HIP_LEAD if side == "lead" else HIP_REAR) - Vector3(0, HIP_Y, 0)))
		var from: Vector3 = a[n + "f"]
		var to: Vector3 = b[n + "f"]
		# Feet are picked up and put down, one after the other when both have to move.
		var w: float = smoothstep(0.0, 0.7, t) if side == "lead" else smoothstep(0.3, 1.0, t)
		var foot: Vector3 = from.lerp(to, w)
		foot.y += GU_FOOT_LIFT * sin(PI * w) * clampf(Vector2(to.x - from.x, to.z - from.z).length() * 3.0, 0.0, 1.0)
		if settle > 0.0:
			# Turning round: each foot steps to where the turn puts it instead of swivelling on the canvas.
			var fs: float = smoothstep(0.0, 0.6, settle) if side == "lead" else smoothstep(0.35, 1.0, settle)
			var behind: float = wrapf(lerp_angle(yaw0, 0.0, fs) - yaw, -PI, PI)
			foot = Basis(Vector3.UP, behind) * foot
			foot.y += GU_FOOT_LIFT * sin(PI * fs) * clampf(absf(wrapf(yaw0, -PI, PI)), 0.0, 1.0)
		_place_leg(side, hip, foot, (a[n + "k"] as Vector3).lerp(b[n + "k"], t))
		var h_from: Vector3 = a[n + "h"]
		var h_to: Vector3 = b[n + "h"]
		var h_at: Vector3 = h_from.lerp(h_to, t)
		if h_from.y < 0.12 and h_to.y < 0.12 and k > 0:
			# From one spot on the canvas to another: picked up and put down early, to push off again.
			var hw: float = smoothstep(0.0, 0.85, t)
			h_at = h_from.lerp(h_to, hw)
			h_at.y += GU_HAND_LIFT * sin(PI * hw) * clampf(h_from.distance_to(h_to) * 4.0, 0.0, 1.0)
		var hand: Vector3 = _pivot.transform.affine_inverse() * h_at
		var shoulder: Vector3 = SHOULDER_LEAD if side == "lead" else SHOULDER_REAR
		_place_arm(side, shoulder, hand, (a[n + "e"] as Vector3).lerp(b[n + "e"], t))
		_hand[side] = hand
		_hand_v[side] = Vector3.ZERO


## Works out this get-up from how he is lying right now: which way round, which hand does the work, and
## the key poses to go through, the first being exactly the pose the ragdoll is in.
func _plan_getup() -> void:
	var pelvis: Transform3D = (_rag_bodies["pelvis"] as Node3D).global_transform if _ragdoll != null else (_parts["pelvis"] as Node3D).global_transform
	var chest: Transform3D = (_rag_bodies["chest"] as Node3D).global_transform if _ragdoll != null else (_parts["chest"] as Node3D).global_transform
	var front: Vector3 = -chest.basis.z.normalized()
	var spine: Vector3 = chest.basis.y.normalized() # hips -> head
	var facing: Vector3
	var route: Array
	var hand: float = -1.0 if chest.basis.x.normalized().y > 0.2 else 1.0 # the arm on the side he lies on
	if spine.y > 0.45:
		_lie_kind = 0 # slumped on his knees or against the fence, not flat
		route = []
		facing = front if front.y > -0.7 else spine
	elif front.y < -0.25:
		_lie_kind = 1
		route = GU_FRONT
		facing = spine
	else:
		_lie_kind = 0 if front.y > 0.5 else (3 if hand > 0.0 else 2)
		route = GU_BACK
		facing = -spine
	facing.y = 0.0
	if facing.length() < 0.05:
		facing = -global_transform.basis.z
	var spot: Transform3D = Transform3D(Basis(Vector3.UP, atan2(-facing.x, -facing.z)).scaled(_body.scale),
		Vector3(pelvis.origin.x, 0.0, pelvis.origin.z))
	var keys: Array = []
	for key: Dictionary in route + [GU_KNEE, GU_LOAD, GU_DRIVE]:
		keys.append(_getup_key(key, hand))
	keys.append({"at": 1.0, "hip": Vector3(0, HIP_Y, 0), "q": Quaternion.IDENTITY, "head": Quaternion.IDENTITY, "waist": Quaternion.IDENTITY,
		"lf": FOOT_LEAD, "rf": FOOT_REAR, "lk": Vector3(-0.3, 0, -1), "rk": Vector3(0.3, 0, -1),
		"lh": GUARD_LEAD + Vector3(0, HIP_Y, 0), "rh": GUARD_REAR + Vector3(0, HIP_Y, 0),
		"le": Vector3(-0.5, -1, 0.3), "re": Vector3(0.5, -1, 0.3)})
	spot.origin += _clear_of_fence(spot, keys)
	keys.push_front(_lying_key(spot, pelvis, chest))
	_gu = {"spot": spot, "keys": keys, "hand": "rear" if hand > 0.0 else "lead",
		"walks": sim_state != null and sim_state.slip_timer == 0}


## A key pose ready to play, for the hand that does the work.
static func _getup_key(key: Dictionary, hand: float) -> Dictionary:
	var out: Dictionary = {"at": key["at"], "le": Vector3(-0.6, -0.5, 0.4), "re": Vector3(0.6, -0.5, 0.4)}
	var tr: Vector3 = key["tr"]
	var flip: Vector3 = Vector3(hand, 1, 1)
	for n: String in ["l", "r"]:
		var from: String = n if hand > 0.0 else ("r" if n == "l" else "l")
		out[n + "h"] = (key[from + "h"] as Vector3) * flip
		# From one knee on he is always in his own stance: left foot in front, whichever hand is down.
		var own_legs: bool = float(key["at"]) >= float(GU_KNEE["at"])
		out[n + "f"] = key[n + "f"] if own_legs else (key[from + "f"] as Vector3) * flip
		out[n + "k"] = key[n + "k"] if own_legs else (key[from + "k"] as Vector3) * flip
	out["hip"] = (key["hip"] as Vector3) * flip
	out["q"] = (Basis(Vector3.BACK, tr.z * hand) * Basis(Vector3.UP, tr.y * hand) * Basis(Vector3.RIGHT, tr.x)).get_rotation_quaternion()
	# Lying back his chin is on his chest, leaning forward he looks up at his man.
	out["head"] = Quaternion(Vector3.RIGHT, clampf(-tr.x * 0.5, -0.45, 0.5))
	# Bent over, he bends at the waist too: the hips stay more upright, so the legs can come under him.
	out["waist"] = Quaternion(Vector3.RIGHT, clampf(-tr.x * 0.4, -0.25, 0.4) if route_bends(key) else 0.0)
	return out


static func route_bends(key: Dictionary) -> bool:
	return (key["hip"] as Vector3).y > 0.3 or float((key["tr"] as Vector3).x) > 0.0


## The pose the ragdoll is in, as a key pose.
func _lying_key(spot: Transform3D, pelvis: Transform3D, chest: Transform3D) -> Dictionary:
	var inv: Transform3D = spot.affine_inverse()
	var turn: Basis = spot.basis.orthonormalized().inverse()
	var trunk: Basis = (turn * chest.basis).orthonormalized()
	var out: Dictionary = {"at": 0.0, "q": trunk.get_rotation_quaternion(), "hip": inv * pelvis.origin - trunk * Vector3(0, 0.02, 0)}
	out["waist"] = (chest.basis.orthonormalized().inverse() * pelvis.basis.orthonormalized()).get_rotation_quaternion()
	out["head"] = (chest.basis.orthonormalized().inverse() * part_node("head").global_transform.basis.orthonormalized()).get_rotation_quaternion()
	for side: String in ["lead", "rear"]:
		var n: String = side[0]
		var shin: Transform3D = part_node(side + "_shin").global_transform.orthonormalized()
		var fore: Transform3D = part_node(side + "_fore").global_transform.orthonormalized()
		var s: float = _body.scale.y
		var ankle: Vector3 = inv * (shin * Vector3(0, SHIN * 0.5 * s, 0))
		var knee: Vector3 = inv * (shin * Vector3(0, -SHIN * 0.5 * s, 0))
		var hip: Vector3 = (out["hip"] as Vector3) + trunk * ((HIP_LEAD if side == "lead" else HIP_REAR) - Vector3(0, HIP_Y, 0))
		out[n + "f"] = ankle
		out[n + "k"] = _bend_dir(hip, knee, ankle, Vector3(0, 1, -0.3))
		var glove: Vector3 = inv * part_node(side + "_glove").global_position
		var elbow: Vector3 = inv * (fore * Vector3(0, -FOREARM * 0.5 * s, 0))
		var shoulder: Vector3 = (out["hip"] as Vector3) + trunk * (SHOULDER_LEAD if side == "lead" else SHOULDER_REAR)
		out[n + "h"] = glove
		out[n + "e"] = trunk.inverse() * _bend_dir(shoulder, elbow, glove, trunk * Vector3(-0.6 if side == "lead" else 0.6, -0.5, 0.4))
	return out


## Which way a middle joint sticks out of the line from `a` to `b` (`other` if the limb is straight).
static func _bend_dir(a: Vector3, mid: Vector3, b: Vector3, other: Vector3) -> Vector3:
	var line: Vector3 = (b - a).normalized()
	var out: Vector3 = (mid - a) - line * (mid - a).dot(line)
	return out.normalized() if out.length() > 0.02 else other.normalized()


## How far the whole get-up has to move so that nothing he puts down is in or beyond the fence.
func _clear_of_fence(spot: Transform3D, keys: Array) -> Vector3:
	var room: float = Cfg.RING_RADIUS_MM * 0.001 * cos(PI / 8.0) - GU_FENCE_ROOM
	var shift: Vector3 = Vector3.ZERO
	for _pass: int in 2: # (a corner is two walls)
		for wall: int in 8:
			var ang: float = TAU * (float(wall) + 0.5) / 8.0
			var out: Vector3 = Vector3(sin(ang), 0, cos(ang))
			var over: float = 0.0
			for key: Dictionary in keys:
				for p: Vector3 in [key["lh"], key["rh"], key["lf"], key["rf"], (key["hip"] as Vector3) + (key["q"] as Quaternion) * Vector3(0, 0.76, 0)]:
					over = maxf(over, (spot * p + shift).dot(out) - room)
			shift -= out * over
	return shift

func _pose(f: FighterState, alpha: float, delta: float, down: bool, getting_up: bool) -> void:
	_fence_near = []
	_fence_arm = []
	if f.kneel_timer > 0 and f.kd_timer == 0 and f.is_ko == 0:
		# Kneel: the pose the active ragdoll's muscles follow. Body shots: clutching the ribs. A leg
		# sweep's knee: not winded, the lead glove reaching down for the canvas (the take-knee pose).
		_update_feet(delta, {}, true)
		_kick.clear()
		_pose_take_knee(clampf(1.0 - (float(f.kneel_timer) - alpha) / float(_kneel_total), 0.0, 1.0),
			f.kneel_sweep == 0)
		_act = {"rot": Vector3.ZERO, "off": Vector3.ZERO, "ws": Vector3.ZERO, "tw": Vector3.ZERO}
		_act_v = {"rot": Vector3.ZERO, "off": Vector3.ZERO, "ws": Vector3.ZERO, "tw": Vector3.ZERO}
		return
	if f.kd_timer > 0 and f.kd_kind == 1 and f.is_ko == 0 and (_ragdoll == null or _rag_blend >= 0.0):
		_update_feet(delta, {}, true)
		_kick.clear()
		_pose_take_knee(clampf(1.0 - (float(f.kd_timer) - alpha) / float(Cfg.KNOCKDOWN_KNEE_FRAMES), 0.0, 1.0))
		_act = {"rot": Vector3.ZERO, "off": Vector3.ZERO, "ws": Vector3.ZERO, "tw": Vector3.ZERO} # stand up into a neutral stance
		_act_v = {"rot": Vector3.ZERO, "off": Vector3.ZERO, "ws": Vector3.ZERO, "tw": Vector3.ZERO}
		return
	if getting_up:
		_update_feet(delta, {}, true)
		_kick.clear()
		_pose_getup(_getup_g)
		_act = {"rot": Vector3.ZERO, "off": Vector3.ZERO, "ws": Vector3.ZERO, "tw": Vector3.ZERO} # stand up into a neutral stance
		_act_v = {"rot": Vector3.ZERO, "off": Vector3.ZERO, "ws": Vector3.ZERO, "tw": Vector3.ZERO}
		return
	var style: Dictionary = GuardPoses.STYLES[guard_style]
	var lead_hand: Vector3 = GUARD_LEAD + (style["hands"][0] as Vector3)
	var rear_hand: Vector3 = GUARD_REAR + (style["hands"][1] as Vector3)
	# ---- the guard: up, and shaped by what is coming (the sim decides what it stops, GuardPoses how it looks)
	_update_block(f, down, delta)
	var block: Dictionary = {}
	if _block_kind != GuardPoses.NONE:
		block = GuardPoses.pose(_block_kind, _block_arm, _apart())
		lead_hand = block["lead"]
		rear_hand = block["rear"]
		if _block_kind == GuardPoses.HIGH:
			lead_hand += style["high"][0]
			rear_hand += style["high"][1]
		elif _block_kind == GuardPoses.RIBS or _block_kind == GuardPoses.LOW:
			_arms_where_they_are(block)
			lead_hand = block["lead"]
			rear_hand = block["rear"]
		if _block_give > 0.0:
			if _block_arm == "lead":
				lead_hand += (block["give"] as Vector3) * _block_give
			else:
				rear_hand += (block["give"] as Vector3) * _block_give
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
	# ---- a guard that is nearly gone: the hands sink, drift apart and shake with the effort of holding it up
	var shaky: float = clampf(1.0 - float(f.guard) / float(Cfg.GUARD_SHAKY), 0.0, 1.0) if f.guard_broken == 0 and f.blocking != 0 else 0.0
	_shaky = move_toward(_shaky, shaky, SHAKY_BLEND_PER_S * delta)
	if _shaky > 0.0:
		var shake: float = SHAKY_M * _shaky * (0.4 if reduced_motion else 1.0)
		lead_hand += SHAKY_DROP * _shaky + Vector3(-0.02 * _shaky, sin(_time * 47.0) * shake, sin(_time * 39.0) * shake)
		rear_hand += SHAKY_DROP * 0.8 * _shaky + Vector3(0.02 * _shaky, sin(_time * 43.0 + 1.3) * shake, sin(_time * 51.0) * shake)
	var home_lead: Vector3 = lead_hand
	var home_rear: Vector3 = rear_hand
	# (Elbows hang in front of the ribs, the lead one a touch wider; tired they drift out a little.)
	var lead_elbow: Vector3 = Vector3(-0.1 - 0.25 * tw, -1, 0.1)
	var rear_elbow: Vector3 = Vector3(0.2 + 0.25 * tw, -1, 0.2)
	_guard_backs = {}
	if not block.is_empty():
		lead_elbow = block["lead_elbow"]
		rear_elbow = block["rear_elbow"]
		_guard_backs = {"lead": block["lead_back"], "rear": block["rear_back"]}
	if not GuardPoses.is_answer(_block_kind):
		lead_elbow.x -= float(style["elbow"])
		rear_elbow.x += float(style["elbow"])
	var lead_knee: Vector3 = Vector3(-0.3, 0, -1)
	var rear_knee: Vector3 = Vector3(0.3, 0, -1)
	var kick_foot: Dictionary = {} # side -> body-space foot override while kicking
	var foot_mod_target: Dictionary = {"lead": Vector3.ZERO, "rear": Vector3.ZERO}
	var kick_snap_side: String = ""
	var kick_snap_w: float = 0.0
	var kick_snap_at: Vector3 = Vector3.ZERO
	var kick_lands: float = 0.0 # 1 while a kick that hits is on him
	var past_arms: bool = false # ...its shin is up and they are knocked aside by it (_incoming_punch)
	var punch_path: Dictionary = {} # the punching hand's keyed path round its impact: see _on_path
	strike_debug = {}
	_kick_hip_w = maxf(0.0, _kick_hip_w - FEINT_HIP_RATE * delta) if _feint_home(f) > 0.0 else 0.0
	var sole_lands: bool = false
	var sole_goal: Dictionary = {} # a teep on its way: toes pulled up (see _sole)
	var knee_drive: Dictionary = {} # a knee strike on its way: see _aim_knee
	var stay_back: float = 0.0 # a straight punch: how far the chest may wait for the arm (m)
	var teep_drive: Dictionary = {} # a momentum teep about to land: see _teep_hips
	var rot: Vector3 = Vector3.ZERO
	var off: Vector3 = Vector3.ZERO
	var striking: bool = false
	var chain: Vector3 = Vector3.ZERO # x: hips ahead of the torso's turn, y: shoulders behind it (rad)
	var unwound: float = 0.0          # 0..1: how far a strike's recovery has brought him back into his stance
	if tw > 0.0:
		# Shoulders roll forward and knees soften.
		rot.x -= 0.1 * tw
		off.y += -0.025 * tw
		off.z += 0.02 * tw
	# ---- heavy breathing (phase 4): starts once he's tired (below the fatigue line or gassed) and
	# lasts until the tank is back to BREATH_CLEAR_SHARE. Its own phase clock, so a change of pace
	# never jumps; the pace only rises while he's spending, and only slows while he recovers.
	var breath_w: float = _update_breath(f, delta)
	if breath_w > 0.001:
		var breath: float = sin(_breath_phase)
		rot.x -= BREATH_ROT * breath_w * breath
		off.y += BREATH_LIFT * breath_w * breath

	# ---- knocked off balance: he goes the way he was hit, fights it with hips, trunk and arms, and the feet scramble
	# to get under him (quicker, higher steps in _update_feet) - longer and bigger the worse it was.
	_off_balance(f, alpha, delta, down)
	rot += _sway.rot
	off += _sway.off
	if _sway.arms > 0.0:
		lead_hand = lead_hand.lerp(_sway.lead, _sway.arms)
		rear_hand = rear_hand.lerp(_sway.rear, _sway.arms)
		lead_elbow = lead_elbow.normalized().lerp(BalanceSway.ELBOW * Vector3(-1, 1, 1), _sway.arms)
		rear_elbow = rear_elbow.normalized().lerp(BalanceSway.ELBOW, _sway.arms)

	# ---- his kick was checked: he folds a little over the leg and keeps his weight on the other one
	var wince: float = 0.0
	if not _wince.is_empty():
		_wince["t"] = float(_wince["t"]) + delta
		var wu_t: float = float(_wince["t"]) / float(_wince["dur"])
		if wu_t >= 1.0 or down:
			_wince.clear()
		else:
			wince = float(_wince["s"]) * smoothstep(0.0, 0.18, wu_t) * (1.0 - smoothstep(0.45, 1.0, wu_t))
			var wm: float = -1.0 if _wince["side"] == "lead" else 1.0
			off += Vector3(-0.045 * wm, -0.07, 0.03) * wince
			rot += Vector3(-0.22, 0.0, 0.08 * wm) * wince
			lead_hand += Vector3(0, -0.06, 0) * wince
			rear_hand += Vector3(0, -0.08, 0) * wince
	_wince_now = wince

	if _after_bend > 0.001: # over a man who is going down: from the hips, the knees giving
		rot.x -= _after_bend
		off += Vector3(0, -0.16, 0.12) * _after_bend

	# ---- stumble on damaged legs: the knee gives, he dips and lurches forward
	# (a leg sweep's stumble is longer and deeper: the leg was taken, not just tired)
	if f.stumble > _stumble_prev:
		_stumble_total = maxi(f.stumble, 1)
	_stumble_prev = f.stumble
	if f.stumble > 0:
		var sp: float = sin(PI * (1.0 - (float(f.stumble) - alpha) / float(_stumble_total)))
		var deep: float = clampf(float(_stumble_total) / float(Cfg.STUMBLE_FRAMES), 1.0, SWEEP_STUMBLE_DEPTH)
		if reduced_motion:
			deep = lerpf(1.0, deep, 0.5)
		off.y -= 0.07 * sp * deep
		off.z -= 0.04 * sp * deep
		rot.x -= 0.14 * sp * deep
		rot.z += 0.06 * sp * deep

	# ---- the guard between exchanges is never still (GuardMotion), and the walk clip on top of the steps
	var speed_now: float = Vector2(_velocity.x, _velocity.z).length()
	var busy: bool = f.move_id != MoveDB.NONE or stroll.on or f.hitstun > 0 or f.blockstun > 0 or f.evade_type != 0 or f.head_zone != 0 \
		or f.caught_leg > 0 or f.guard_broken > 0
	if _idle == null:
		_idle = GuardMotion.new()
		_idle.reset(fposmod(color.h * 3.7, 1.0)) # the two fighters are never in step
	var fire: bool = GuardPoses.coming(_opp_state(), f) != MoveDB.NONE
	_pressure *= exp(-PRESSURE_FADE * delta)
	if fire and not _under_fire:
		_pressure = minf(1.0, _pressure + PRESSURE_COMING)
	_under_fire = fire
	_idle.step(delta, busy or down, f.blocking != 0, fire, global_transform.basis.inverse() * _velocity, smoothstep(0.3, 0.9, _pressure), _apart(), tw, reduced_motion)
	if not busy and not down:
		rot += style["rot"]
	off += _idle.off
	rot += _idle.rot
	lead_hand += _idle.lead
	rear_hand += _idle.rear
	# In over ~0.25 s, out over ~0.1 s (a strike or a block must not wait for the clip).
	var walk_target: float = 0.0 if busy else clampf(speed_now / 0.5, 0.0, 1.0)
	_walk_w = move_toward(_walk_w, walk_target, (CLIP_BLEND_PER_S if walk_target > _walk_w else CLIP_FADE_PER_S) * delta)
	var walk_hip_y: float = 0.0
	var ww: float = _walk_w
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
	# ---- strolling back to his corner, or standing in it
	stroll.carry(delta)
	if stroll.arms > 0.0:
		var hang: float = smoothstep(0.0, 1.0, stroll.arms)
		lead_hand = lead_hand.lerp(stroll.hand("lead", tw), hang)
		rear_hand = rear_hand.lerp(stroll.hand("rear", tw), hang)
		lead_elbow = lead_elbow.normalized().lerp(stroll.elbow("lead").normalized(), hang)
		rear_elbow = rear_elbow.normalized().lerp(stroll.elbow("rear").normalized(), hang)
		if hang > 0.4:
			_guard_backs = {"lead": stroll.hand_back("lead"), "rear": stroll.hand_back("rear")}
	if stroll.legs > 0.0:
		rot += stroll.trunk()
		off += stroll.hips_at()
		walk_hip_y += stroll.hips()

	# ---- stance feet (footwork pass, from the reference video): the rear foot is turned out and
	# up on its ball, the lead toes point a touch in. Advancing, the rear heel comes up further (it
	# pushes); backing off, the lead heel does. Tired fighters go flat-footed.
	var lv0: Vector3 = global_transform.basis.inverse() * _velocity
	var adv: float = clampf(-lv0.z / 1.2, 0.0, 1.0)
	var ret: float = clampf(lv0.z / 1.0, 0.0, 1.0)
	var heel_k: float = 1.0 - 0.6 * tw
	foot_mod_target["rear"] = Vector3((REAR_HEEL_STANCE + REAR_HEEL_PUSH * adv) * heel_k + _idle.heels.y, REAR_TOE_OUT, 0.0)
	foot_mod_target["lead"] = Vector3(LEAD_HEEL_PUSH * ret * heel_k + _idle.heels.x, LEAD_TOE_IN, 0.0)
	if stroll.on:
		foot_mod_target = {"lead": Vector3(0, float(stroll.toe["lead"]), 0), "rear": Vector3(0, float(stroll.toe["rear"]), 0)}
	var base_foot: Dictionary = foot_mod_target.duplicate()

	# ---- strikes, evaluated at a fractional frame so 144 Hz screens stay smooth
	if f.move_id != MoveDB.NONE:
		striking = true
		var m: Dictionary = MoveDB.get_move(f.move_id)
		var pace: float = _drawn_pace(f, m, alpha) # move frames per frame
		var fm: float = _drawn_frame(f, m, alpha)
		# The look of the strike comes from its key poses in StrikePoses.gd, stretched to the
		# sim's frames (presentation only: the sim alone decides when it lands).
		var wu: float = float(m["windup"])
		var ac: float = float(m["active"])
		var rc: float = float(m["recovery"])
		var sc: float = StrikePoses.clock(fm, wu, ac, rc)
		var tm: Vector3 = Vector3(wu, ac, rc)
		var sl: float = StrikePoses.clock(fm + LIMB_AHEAD * pace, wu, ac, rc) # the limbs' clock
		var lead_f: float = StrikePoses.BODY_LEAD_FRAMES * pace * lerpf(1.0 - _wound_in, 1.0, smoothstep(0.0, 0.7 * wu, fm))
		var sb: float = StrikePoses.clock(fm + lead_f, wu, ac, rc)
		var id: int = f.move_id
		unwound = smoothstep(2.1, 3.0, sc)
		var torso_yaw: float = (_act["rot"] as Vector3).y
		if id != _strike_id or f.move_ticks < _strike_ticks:
			# A new strike carries on from wherever the last one left the body and the limbs. (Hands are
			# kept as they face the opponent: the last punch comes straight home while the shoulders
			# turn back under it, instead of being swung out wide by them.)
			var per: float = 1.0 / (60.0 * pace) # per second -> per move frame
			# (Still turned from the last strike, the body starts this one without its head start, and gains it on the way.)
			_wound_in = clampf(maxf(_key_rot.length() / 0.5, _key_rot_v.length() / 5.0), 0.0, 1.0)
			lead_f = StrikePoses.BODY_LEAD_FRAMES * pace * (1.0 - _wound_in)
			sb = StrikePoses.clock(fm + lead_f, wu, ac, rc)
			var ahead_b: float = lead_f
			_from = {"rot_v": _key_rot_v * per, "off_v": _key_off_v * per,
				"rot": _key_rot - _key_rot_v * per * ahead_b, "off": _key_off - _key_off_v * per * ahead_b,
				"lead_hand_v": (_hand_v["lead"] as Vector3).rotated(Vector3.UP, torso_yaw) * per,
				"rear_hand_v": (_hand_v["rear"] as Vector3).rotated(Vector3.UP, torso_yaw) * per,
				"lead_foot_v": (_kick_v.get("lead", Vector3.ZERO) as Vector3) * per if _kick.has("lead") else Vector3.ZERO,
				"rear_foot_v": (_kick_v.get("rear", Vector3.ZERO) as Vector3) * per if _kick.has("rear") else Vector3.ZERO,
				"lead_hand": (_hand["lead"] as Vector3).rotated(Vector3.UP, torso_yaw),
				"rear_hand": (_hand["rear"] as Vector3).rotated(Vector3.UP, torso_yaw),
				"lead_foot": _kick["lead"] if _kick.has("lead") else _body.to_local(_foot_world("lead")),
				"rear_foot": _kick["rear"] if _kick.has("rear") else _body.to_local(_foot_world("rear"))}
			_strike_n += 1
			_low_style = {}
			var him: FighterState = _opp_state()
			_low_held = MoveDB.is_leg_kick(id) and him != null and him.caught_leg > 0
			if MoveDB.is_leg_kick(id) and not _low_held:
				var walks: float = float(Cfg.WALK_FWD_MM * Cfg.VEL_SCALE)
				_low_style = StrikePoses.low_kick_style(_strike_n, _strike_id == id, _strike_id != -1, clampf(float(f.move_momentum) / walks, 0.0, 1.0),
					clampf(float(f.vel_side) / walks, -1.0, 1.0), smoothstep(0.8, 1.0, _apart() * 1000.0 / float(m["range_mm"])))
		if not _low_style.is_empty():
			sb = StrikePoses.low_kick_clock(_low_style, sb)
			sl = StrikePoses.low_kick_clock(_low_style, sl)
		_strike_id = id
		_strike_ticks = f.move_ticks
		# Punching rework: a punch thrown on the move (the sim keeps the feet walking) turns the
		# hips and shoulders less and doesn't step in or pivot the feet (the gait has them);
		# a planted punch (the sim's move_planted) puts a bit more hip and shoulder into it.
		var pm_target: float = 0.0
		var planted_w: float = 0.0
		if MoveDB.is_punch(id):
			var spd16: float = float(absi(f.vel_fwd) + absi(f.vel_side))
			var walk16: float = float(Cfg.WALK_FWD_MM * Cfg.VEL_SCALE * Cfg.PUNCH_WALK_PERMILLE / 1000)
			pm_target = clampf((spd16 - float(Cfg.PLANT_SPEED)) / (walk16 - float(Cfg.PLANT_SPEED)), 0.0, 1.0)
			planted_w = 1.0 if f.move_planted == 1 else 0.0
		if f.move_ticks <= 1:
			# A new strike picks its look from how he is moving as it starts.
			_punch_move = pm_target
			_punch_planted = planted_w * (1.0 - pm_target)
		_punch_move = move_toward(_punch_move, pm_target, delta * PUNCH_MOVE_RATE)
		_punch_planted = move_toward(_punch_planted, planted_w * (1.0 - _punch_move), delta * PUNCH_MOVE_RATE)
		# Distance (phase 3): the keyed reach follows where the target will really be at impact,
		# so a close shot is shorter with the elbow / knee bent and a long one goes all the way out.
		var plan: Dictionary = _strike_plan(f, m, fm)
		var range_m: float = float(int(m["range_mm"]) + HeadMove.surge_reach(f, id)) * 0.001
		var d_imp: float = float(plan["impact_dist"])
		# Leg kicks keep their full-range swing: the low sweep only lands on time if it comes from
		# full extension (a shorter path got the shin there a frame late: check_reach 3.1 cm).
		var shape_dist: float = range_m if MoveDB.is_leg_kick(f.move_id) else d_imp
		var reach_z: float = -(clampf(shape_dist, ADAPT_MIN_DIST, range_m) - 0.3)
		if int(plan["mode"]) == OUT_SHORT:
			# Out of range: the whole keyed path stops short (not just the aimed end of it), so a
			# kick's sweep can't brush the target on the way in.
			reach_z += minf(float(plan["shortfall"]), SHORT_PATH_MAX) + (KICK_SHORT_EXTRA if MoveDB.is_kick(f.move_id) else 0.0)
		var env: float = StrikePoses.envelope(sb)
		# (The right body teep stands on the front foot: too close, that foot steps back first to make room for the leg.)
		var makes_room: float = 0.0
		if id == MoveDB.REAR_TEEP and f.move_surge == 0:
			makes_room = float(_stand["room"]) if _stand.get("n", -1) == _strike_n else clampf((TEEP_ROOM_FROM - d_imp / _scale_of(self)) * TEEP_ROOM_SHARE, 0.0, TEEP_ROOM_MAX)
		if (MoveDB.is_knee(id) or makes_room > 0.02) and sc < KNEE_STAND_UNTIL:
			var st_side: String = "rear" if int(m["limb"]) == MoveDB.LIMB_LEAD_LEG else "lead"
			if _stand.get("n", -1) != _strike_n:
				_stand = {"n": _strike_n, "side": st_side, "room": makes_room, "from": _foot_world(st_side), "at": StrikePoses.KNEES[id]["stand"] if MoveDB.is_knee(id) else FOOT_LEAD + Vector3(0, 0, makes_room)}
				var leg0: Array = ik_debug.get(("rear" if st_side == "lead" else "lead") + "_leg", [])
				_stand["leg"] = null
				if leg0.size() == 3:
					_stand["leg"] = [((leg0[1] as Vector3) - leg0[0]).normalized(), ((leg0[2] as Vector3) - leg0[1]).normalized()]
			_stand["s"] = sc
		else:
			_stand = {}
		var far: float = clampf((d_imp - (range_m - ADAPT_FAR_SPAN)) / ADAPT_FAR_SPAN, 0.0, 1.0) * env
		var close_raw: float = clampf(((range_m - ADAPT_CLOSE_FROM) - d_imp) / ADAPT_CLOSE_SPAN, 0.0, 1.0)
		var close: float = close_raw * env
		strike_debug = {"mode": plan["mode"], "impact_dist": d_imp, "far": far, "close": close,
			"env": env, "reach_z": reach_z, "move": id}
		var rest_hands: Dictionary = {"lead": lead_hand, "rear": rear_hand}
		var hands_now: Dictionary = {}
		for side: String in ["lead", "rear"]:
			var track: Array = StrikePoses.track(id, side + "_hand", _low_held)
			var from_h: Vector3 = (_from[side + "_hand"] as Vector3).rotated(Vector3.UP, -torso_yaw)
			var from_hv: Vector3 = (_from[side + "_hand_v"] as Vector3).rotated(Vector3.UP, -torso_yaw)
			hands_now[side] = StrikePoses.sample(track, sl, rest_hands[side], reach_z, from_h, torso_yaw, tm, from_hv)
			if MoveDB.is_punch(id) and side == ("lead" if int(m["limb"]) == MoveDB.LIMB_LEAD_HAND else "rear"):
				var k1: Vector3 = StrikePoses.impact(track, rest_hands[side], reach_z, torso_yaw)
				punch_path = {"s": sc, "sl": sl, "past": (hands_now[side] as Vector3) - k1,
					"past_now": StrikePoses.sample(track, sc, rest_hands[side], reach_z, from_h, torso_yaw, tm, from_hv) - k1}
		lead_hand = hands_now["lead"]
		rear_hand = hands_now["rear"]
		for side: String in ["lead", "rear"]:
			var keys: Array = StrikePoses.track(id, side + "_foot", _low_held)
			if not keys.is_empty():
				kick_foot[side] = StrikePoses.sample(keys, sl, FOOT_LEAD if side == "lead" else FOOT_REAR, reach_z,
					_from[side + "_foot"], 0.0, tm, _from[side + "_foot_v"])
				if not _low_style.is_empty():
					var low: Vector2 = StrikePoses.low_kick_foot(_low_style, sl)
					kick_foot[side] = (kick_foot[side] as Vector3) + Vector3(low.x * (1.0 if side == "rear" else -1.0), low.y, 0.0)
		var hips_wait: float = 0.0
		# Kicks land on the real target too: the shin onto the thigh / ribs / head, the teep's sole
		# onto the stomach (as far as the leg reaches).
		if MoveDB.is_kick(id):
			# The kicking hip rides on the pelvis as it turns over and lifts (that's where a
			# kick's reach comes from).
			_kick_hip_w = smoothstep(0.0, 0.6, sc) * (1.0 - smoothstep(2.0, 3.0, sc))
		if opponent != null and MoveDB.is_kick(id) and not MoveDB.is_knee(id):
			var side_k: String = "lead" if int(m["limb"]) == MoveDB.LIMB_LEAD_LEG else "rear"
			if kick_foot.has(side_k):
				var w_k: float = _aim_weight(sl, true)
				var kept_k: float = FOLLOW_BODY_KICK if MoveDB.is_body_round(id) or MoveDB.is_leg_kick(id) else FOLLOW_KICK
				var foot_track: Array = StrikePoses.track(id, side_k + "_foot", _low_held)
				var foot_rest: Vector3 = FOOT_LEAD if side_k == "lead" else FOOT_REAR
				var k1_f: Vector3 = StrikePoses.impact(foot_track, foot_rest, reach_z)
				var now_f: Vector3 = StrikePoses.sample(foot_track, sc, foot_rest, reach_z, _from[side_k + "_foot"], 0.0, tm,
					_from[side_k + "_foot_v"])
				kick_snap_at = now_f
				if _with_sole(id):
					sole_lands = int(plan["mode"]) == OUT_HIT or int(plan["mode"]) == OUT_BLOCK
					sole_goal[side_k] = smoothstep(0.35, 0.8, sc) * (1.0 - smoothstep(2.1, 2.6, sc))
				if w_k > 0.0:
					var aim_k: Vector3 = _kick_aim(id, side_k, m, plan)
					# (Never further than the leg goes: against that limit the foot would hang in the air.)
					var hip_k: Vector3 = (ik_debug[side_k + "_leg"] as Array)[0] if ik_debug.has(side_k + "_leg") else HIP_LEAD
					if not sole_lands: # (a teep that lands brings the hips along instead: _teep_hips)
						aim_k = hip_k + (aim_k - hip_k).limit_length((THIGH + SHIN) * KICK_REACH_SHARE)
					var low_k: bool = MoveDB.is_leg_kick(id) and not _low_held
					if (low_k or MoveDB.is_body_round(id)) and int(plan["mode"]) != OUT_EVADE:
						# The further off he is, the longer the leg: right out at the end of its range, and at a man just past it. What it
						# meets sooner, or has to stay short of, holds the hips back instead of folding the knee.
						var to: Vector3 = aim_k - (hip_k - Vector3(0, 0, _hips_wait))
						var long_k: Vector2 = LONG_LOW if low_k else LONG_BODY
						var leg_k: float = (THIGH + SHIN) * lerpf(long_k.x, long_k.y, clampf((d_imp - LONG_FROM) / (range_m - LONG_FROM), 0.0, 1.0))
						var short_k: bool = int(plan["mode"]) == OUT_SHORT
						hips_wait = clampf(sqrt(maxf(leg_k * leg_k - to.x * to.x - to.y * to.y, 0.0)) + to.z, 0.0, SHORT_WAIT if short_k else ROUND_WAIT) * w_k
						if low_k:
							hips_wait *= smoothstep(0.75, LONG_FROM, d_imp) # (toe to toe there is no room for a long leg)
					kick_foot[side_k] = _on_path(kick_foot[side_k], (kick_foot[side_k] as Vector3) - k1_f, aim_k, w_k, sl, sc, int(plan["mode"]), kept_k)
					kick_snap_at = _on_path(now_f, now_f - k1_f, aim_k, _aim_weight(sc, true), sc, sc, int(plan["mode"]), kept_k)
					if sole_lands:
						teep_drive = {"side": side_k, "at": aim_k, "w": w_k if f.caught_leg == 0 else 0.0, "surge": MoveDB.is_teep(id) and f.move_surge != 0, "high": MoveDB.is_high_teep(id), "room": makes_room, "s": sc}
				past_arms = int(plan["mode"]) != OUT_BLOCK and sc > 0.55
				if int(plan["mode"]) == OUT_HIT and int(plan["way"]) != GuardCover.PARTIAL: # (that one slides in off his arm: _kick_aim)
					kick_lands = smoothstep(0.8, 1.0, sc) * (1.0 - smoothstep(1.6, 2.0, sc))
				# A kick that misses is put on its stop-short / clear point on the contact frames (as
				# punches are, see CONTACT_SNAP). Not hits or blocks: the shin then cuts through the guard.
				if int(plan["mode"]) == OUT_SHORT or int(plan["mode"]) == OUT_EVADE \
						or (_with_sole(id) and int(plan["mode"]) == OUT_HIT): # (a sole landing on the stomach has no guard to cut through)
					kick_snap_side = side_k
					kick_snap_w = smoothstep(0.8, 1.0, sc) * (1.0 - smoothstep(1.9, 2.0, sc))
		if opponent != null and MoveDB.is_knee(id):
			knee_drive = {"id": id, "side": "lead" if int(m["limb"]) == MoveDB.LIMB_LEAD_LEG else "rear", "plan": plan,
				"w": smoothstep(0.35, 1.0, sc) * (1.0 - smoothstep(2.0, 2.5, sc)), "s": sc, "from": _stand.get("leg")}
		var rot_keys: Array = StrikePoses.track(id, "rot", _low_held)
		var key_rot: Vector3 = StrikePoses.sample(rot_keys, sb, Vector3.ZERO, reach_z, _from["rot"], 0.0, tm, _from["rot_v"])
		var key_off: Vector3 = StrikePoses.sample(StrikePoses.track(id, "off", _low_held), sb, Vector3.ZERO, reach_z, _from["off"], 0.0, tm, _from["off_v"])
		if not _low_style.is_empty():
			key_rot += StrikePoses.low_kick_trunk(_low_style, sb, 1.0 if id == MoveDB.REAR_LEG_KICK else -1.0)
			key_off.y -= StrikePoses.LOW_SINK * float(_low_style["chop"]) * env
			if opponent != null:
				# (His shin is up in the way: it is met further out and sooner, so the hips don't get to turn right over.)
				var met: float = _shin_is_up()
				key_rot *= Vector3(1.0, 1.0 - LOW_CHECKED.y * met, 1.0 - LOW_CHECKED.z * met)
				key_off.z += LOW_CHECKED.x * met * env
		if delta > 0.0:
			_key_rot_v = (key_rot - _key_rot) / delta
			_key_off_v = (key_off - _key_off) / delta
		_key_rot = key_rot
		_key_off = key_off
		# The hips are a little ahead of the chest, the shoulders a little behind it.
		var s_hip: float = StrikePoses.clock(fm + lead_f + StrikePoses.HIP_LEAD_FRAMES * pace, wu, ac, rc)
		var s_sh: float = StrikePoses.clock(fm + lead_f - StrikePoses.SHOULDER_LAG_FRAMES * pace, wu, ac, rc)
		chain.x = StrikePoses.sample(rot_keys, s_hip, Vector3.ZERO, reach_z, _from["rot"], 0.0, tm, _from["rot_v"]).y - key_rot.y
		chain.y = StrikePoses.sample(rot_keys, s_sh, Vector3.ZERO, reach_z, _from["rot"], 0.0, tm, _from["rot_v"]).y - key_rot.y
		var vary: float = fposmod(float(_strike_n) * 0.618, 1.0) * 2.0 - 1.0
		var on: Vector2 = _carry_on(id, int(plan["mode"]), sc, key_rot.y, StrikePoses.impact(rot_keys, Vector3.ZERO, reach_z).y, delta)
		key_rot.y += on.x
		if on.x != 0.0 and on.y > 0.0:
			for side_o: String in kick_foot: # (the leg goes round with him)
				kick_foot[side_o] = (kick_foot[side_o] as Vector3).rotated(Vector3.UP, on.x)
				kick_snap_at = kick_snap_at.rotated(Vector3.UP, on.x)
		if on.y > 0.0:
			if id == MoveDB.LEAD_UPPERCUT or id == MoveDB.REAR_UPPERCUT:
				key_off.y += MISS_RISES * 0.4 * on.y
				if id == MoveDB.LEAD_UPPERCUT:
					lead_hand.y += MISS_RISES * on.y
				else:
					rear_hand.y += MISS_RISES * on.y
			elif not MISS_TURN.has(id) or MoveDB.is_punch(id) and not MoveDB.is_inside_strike(id):
				var falls: float = MISS_FALLS_IN if MoveDB.is_punch(id) else MISS_STEPS_IN * (1.6 if MoveDB.is_high_teep(id) else 1.0)
				key_off.z -= falls * on.y
				key_rot.x -= MISS_FALLS_IN * on.y
				for side_o: String in kick_foot: # (a leg pushing out at nobody: on past where he would have been)
					kick_foot[side_o] = (kick_foot[side_o] as Vector3) - Vector3(0, 0, falls * on.y)
					kick_snap_at.z -= falls * on.y
				if not knee_drive.is_empty():
					knee_drive["on"] = on.y
		key_rot.y *= 1.0 + VARY_TURN * vary
		key_rot.z += VARY_TILT * (fposmod(float(_strike_n) * 0.382 + 0.3, 1.0) * 2.0 - 1.0) * env
		# Travel shows in the strike: see DRIVE_*.
		var full: float = float(Cfg.WALK_FWD_MM * Cfg.VEL_SCALE * Cfg.PUNCH_WALK_PERMILLE / 1000)
		var going: Vector3 = Vector3(clampf(float(f.vel_fwd) / full, -1.0, 1.0), clampf(float(f.vel_side) / full, -1.0, 1.0), 0.0)
		_follow(_drive, _drive_v, "d", going, DRIVE_OMEGA, delta)
		var drv: Vector3 = _drive["d"]
		if MoveDB.is_kick(id):
			var carry: float = clampf(float(f.move_momentum) / float(Cfg.WALK_FWD_MM * Cfg.VEL_SCALE), -1.0, 1.0) \
				* smoothstep(0.0, 0.5, sb) * (1.0 - smoothstep(0.75, 1.1, sb))
			key_off.z -= DRIVE_KICK * carry
			key_rot.x -= DRIVE_LEAN * carry
		else:
			key_rot.x -= DRIVE_LEAN * drv.x
			key_rot.z -= DRIVE_SIDE_LEAN * drv.y
			key_off += Vector3(DRIVE_SHIFT * drv.y, 0.0, -DRIVE_SHIFT * drv.x)
		if MoveDB.is_punch(id):
			# (At the end of its range a walking punch needs the whole turn and step, or it falls short.)
			var rot_k: float = lerpf(1.0 + PLANTED_PUNCH_EXTRA * _punch_planted, lerpf(MOVING_PUNCH_TURN, 1.0, far), _punch_move)
			key_rot *= rot_k
			chain *= rot_k
			key_off.z *= lerpf(1.0 + PLANTED_PUNCH_EXTRA * _punch_planted, lerpf(MOVING_PUNCH_STEP, 1.0, far), _punch_move)
		rot += key_rot
		_hips_wait = move_toward(_hips_wait, hips_wait, ROUND_WAIT_SPEED * delta)
		key_off.z += _hips_wait
		if not MoveDB.is_kick(id) and key_off.z < 0.0:
			# Up close there's no room to step into a punch: the keyed step-in fades out.
			key_off.z *= 1.0 - close_raw
		off += key_off
		if MoveDB.is_teep(id) and f.move_surge != 0:
			# Momentum teep: walking in, the hips keep travelling through the kick (the sim keeps
			# him walking: _teep_glides) and the chest leans in behind it.
			var surge_w: float = smoothstep(0.2, 1.0, sb) * (1.0 - smoothstep(1.8, 3.0, sb))
			off += Vector3(0, -0.02, -0.08) * surge_w
			rot.x -= 0.06 * surge_w
		# Weight follows the distance: at the end of its range a punch goes all the way out with
		# the front foot stepping in and the hips settling over it (no extra lean: the strike's own
		# key poses already put the arm straight at its range, so leaning further would only bend
		# it); up close the hips sit back over the rear leg, the torso stays upright and the arm
		# stays bent. Kicks push the hips through at range and lean away to make room up close.
		if MoveDB.is_kick(id) and not _with_sole(id):
			off += Vector3(0, 0, -0.07 if MoveDB.is_body_round(id) else -0.04) * far + Vector3(0, 0, 0.18 if MoveDB.is_body_round(id) else (LOW_ROOM if MoveDB.is_leg_kick(id) else 0.05)) * close
			if MoveDB.is_body_round(id):
				# (The sim gives every build the same range: shorter legs, more hip behind them.)
				off.z -= SHORT_LEGS * range_m * maxf(0.0, 1.0 / _body.scale.z - 1.0) * far
			rot.x += 0.04 * close
		else:
			off += Vector3(-0.025, -0.015, 0.0) * far + Vector3(0.01, -0.01, STAY_CLOSE) * close
			rot.x += -0.02 * far + 0.04 * close
			if STAY_BACK.has(id):
				stay_back = maxf(0.0, (float(STAY_BACK[id]) + maxf(0.0, _scale_of(self) - 1.0) * STAY_BIG) * env - STAY_CLOSE * close) # (see _chest_waits)
		# A hook thrown into the slip it punishes follows the head: the shoulders turn further over
		# and the hips drive in, or the slipped head would be out of the arm's reach when the sim
		# counts the punish.
		if (id == MoveDB.LEAD_HOOK or id == MoveDB.REAR_HOOK) and bool(plan["into"]) and int(plan["mode"]) == OUT_HIT:
			var turn_dir: float = -1.0 if id == MoveDB.LEAD_HOOK else 1.0 # the way the hook itself turns
			_punish_follow = minf(1.0, _punish_follow + delta * 30.0)
			rot.y += turn_dir * PUNISH_HOOK_TURN * _punish_follow * env
			off.z -= 0.1 * _punish_follow * env
		else:
			_punish_follow = 0.0
		for side_p: String in ["lead", "rear"]:
			if kick_foot.has(side_p):
				# The kicking leg is animated: no stance heel / turn-out on it (its knee follows
				# the kick's own pole, not a turned-out foot).
				foot_mod_target[side_p] = Vector3.ZERO
				continue
			# On the move the gait owns the feet: no heel lift / pivot / step-in on top of it.
			var feet_k: float = 1.0 - _punch_move
			var stands: bool = MoveDB.is_kick(id) and not MoveDB.is_knee(id)
			var pv: Vector2 = StrikePoses.pivot(id, side_p) * (StrikePoses.stand_envelope(sb) if stands else env) * feet_k
			var pv_max: float = KICK_PIVOT_MAX if stands else FOOT_PIVOT_MAX
			var step_in: float = 0.0
			# Long range: the front foot (the standing foot on a rear-leg kick) steps in.
			if side_p == "lead" and int(m["limb"]) != MoveDB.LIMB_LEAD_LEG:
				step_in = STEP_IN_MAX * far * feet_k
				if MoveDB.is_knee(id):
					step_in = 0.0 # it has its own step: _knee_stand
			elif side_p == "rear" and StrikePoses.STEP_UP.has(id):
				# Lead-leg kick: the back foot steps up under the hips.
				step_in = float(StrikePoses.STEP_UP[id]) * env
			var heel: float = pv.x + (0.02 * far if side_p == "rear" else 0.0)
			if MoveDB.is_leg_kick(id) and not _low_held:
				var round_k: float = StrikePoses.stand_envelope(sb)
				heel += LOW_STAND_HEEL * 4.0 * round_k * (1.0 - round_k) # (up on the ball while it turns, down again once it has)
			# On top of the stance: the heel goes up at least as far as the stance has it, and the
			# pivot turns from the stance angle (a cross turns the rear foot from out to forward).
			var bf: Vector3 = base_foot[side_p]
			foot_mod_target[side_p] = Vector3(maxf(heel, bf.x), clampf(bf.y + pv.y, -pv_max, pv_max), step_in)
		if MoveDB.is_punch(id):
			_fist_want = {"id": id, "side": "lead" if int(m["limb"]) == MoveDB.LIMB_LEAD_HAND else "rear",
				"w": StrikePoses.fist_weight(id, sl)}
		# (Back to the guard's as the hand comes home: still pointing back or out with the glove in front again, they
		# levered the elbow up over the shoulder.)
		var home: float = smoothstep(ELBOW_HOME.x, ELBOW_HOME.y, sl)
		lead_elbow = StrikePoses.pole(id, "lead_elbow", lead_elbow).normalized().lerp(lead_elbow.normalized(), home)
		rear_elbow = StrikePoses.pole(id, "rear_elbow", rear_elbow).normalized().lerp(rear_elbow.normalized(), home)
		lead_knee = StrikePoses.pole(id, "lead_knee", lead_knee)
		rear_knee = StrikePoses.pole(id, "rear_knee", rear_knee)
		for side_u: String in kick_foot:
			_knee_up[side_u] = StrikePoses.pole(id, side_u + "_knee_up", Vector3.ZERO)
	else:
		_stand = {}
		_strike_id = -1
		_key_rot = Vector3.ZERO
		_key_off = Vector3.ZERO
		_key_rot_v = Vector3.ZERO
		_key_off_v = Vector3.ZERO

	# ---- heel lift, foot pivot and step-in follow smoothly (a cancelled strike doesn't snap them)
	for side_m: String in ["lead", "rear"]:
		var cur_m: Vector3 = _foot_mod[side_m]
		# A kicking foot leaves the canvas: its stance turn-out goes quickly so the knee's aim isn't
		# skewed by it.
		var rate_m: float = KICK_FOOT_MOD_RATE if kick_foot.has(side_m) else FOOT_MOD_RATE
		_foot_mod[side_m] = cur_m.lerp(foot_mod_target[side_m], clampf(delta * rate_m, 0.0, 1.0))
		_ball[side_m] = move_toward(float(_ball[side_m]), 1.0 if striking and MoveDB.is_kick(f.move_id) and not MoveDB.is_knee(f.move_id) and not kick_foot.has(side_m) else 0.0,
			BALL_RATE * delta)
	# A pivoting foot turns its knee with it (the rear knee turns in on a cross).
	lead_knee = Basis(Vector3.UP, float((_foot_mod["lead"] as Vector3).y) * 0.7) * lead_knee
	rear_knee = Basis(Vector3.UP, float((_foot_mod["rear"] as Vector3).y) * 0.7) * rear_knee

	# ---- a leg kick into the low guard: the shin comes up to meet it (the check), and stays up until it has gone
	var checking: bool = _block_kind == GuardPoses.CHECK and not striking and f.caught_age == 0
	_check_w = 0.0 if striking else move_toward(_check_w, 1.0 if checking else 0.0, (CHECK_UP_PER_S if checking else CHECK_DOWN_PER_S) * delta)
	if _check_w > 0.0:
		var cu: float = smoothstep(0.0, 1.0, _check_w)
		kick_foot["lead"] = FOOT_LEAD.lerp(CHECK_FOOT_OUT.lerp(CHECK_FOOT_IN, _check_in), cu)
		lead_knee = lead_knee.normalized().lerp(CHECK_KNEE_OUT.lerp(CHECK_KNEE_IN, _check_in).normalized(), smoothstep(0.0, 0.5, cu))
		off += CHECK_HIPS * cu
	# ---- a fresh low-guard tap with none on its way lifts it a moment, knee out to the side
	elif not striking and f.blocking == 2 and _block_kind == GuardPoses.LOW and f.guard_age < CHECK_LIFT_FRAMES:
		var cf: float = (float(f.guard_age) + alpha) / float(CHECK_LIFT_FRAMES)
		var lift: float = sin(PI * clampf(cf, 0.0, 1.0))
		kick_foot["lead"] = FOOT_LEAD + Vector3(-0.08, 0.36, -0.06) * lift
		lead_knee = Vector3(-1, 0.2, -0.6)
	# ---- caught kick: the leg stays trapped, the kicker hops on the standing leg
	var one_leg: bool = f.caught_age > 0 and striking
	_held_hands = move_toward(_held_hands, 1.0 if one_leg else 0.0, delta * 12.0)
	if one_leg:
		var held_l: bool = int(MoveDB.get_move(f.move_id)["limb"]) == MoveDB.LIMB_LEAD_LEG
		if f.caught_leg > 0:
			rot = rot.lerp(HELD_ROT * Vector3(1, -1 if held_l else 1, 1), _held_hands)
			off = off.lerp(HELD_OFF, _held_hands)
			chain *= 1.0 - _held_hands
			off.y += 0.035 * absf(sin(_time * 13.0))
		# His hands: out and down as the leg goes, then home - or up, if he is guarding again.
		var hl: Vector3 = home_lead
		var hr: Vector3 = home_rear
		var gone: float = sin(PI * clampf((float(f.caught_age) - 2.0 + alpha) / float(Cfg.CATCH_DROP_FRAMES), 0.0, 1.0))
		lead_hand = lead_hand.lerp(hl.lerp(DROP_LEAD, gone), _held_hands)
		rear_hand = rear_hand.lerp(hr.lerp(DROP_REAR, gone), _held_hands)
		lead_elbow = Vector3(-0.3, -1, 0.3)
		rear_elbow = Vector3(0.3, -1, 0.3)
		for held_s: String in kick_foot:
			_knee_up[held_s] = (_knee_up.get(held_s, Vector3.ZERO) as Vector3) * (1.0 - _held_hands)
			if f.caught_leg > 0:
				if held_s == "lead":
					lead_knee = Vector3(-0.35, 1, -0.3)
				else:
					rear_knee = Vector3(0.35, 1, -0.3)
	if f.caught_leg <= 0:
		_held_foot = Vector3.INF
	_held_w = move_toward(_held_w, 1.0 if f.caught_leg > 0 and one_leg else 0.0, delta * (HOLD_IN if f.caught_leg > 0 else HOLD_OUT))
	# ---- and the one who caught it: that hand goes down and round the leg, the other one stays home
	var os: FighterState = _opp_state()
	var holding: bool = os != null and os.caught_leg > 0 and os.move_id != MoveDB.NONE and not down and f.hitstun == 0
	if holding:
		_hold_id = os.move_id
		_hold_side = "lead" if MoveDB.catching_hand(os.move_id) == MoveDB.LIMB_LEAD_HAND else "rear"
		if striking and (MoveDB.is_push(f.move_id) or int(MoveDB.get_move(f.move_id)["limb"]) == MoveDB.catching_hand(os.move_id)):
			holding = false # he needs it for that
	_hold_w = move_toward(_hold_w, 1.0 if holding else 0.0, delta * (HOLD_IN if holding else HOLD_OUT))
	if _hold_w > 0.0:
		var hs: float = -1.0 if _hold_side == "lead" else 1.0
		rot += Vector3(HOLD_LEAN.x, 0, -HOLD_LEAN.z * hs) * _hold_w
		off.y += HOLD_LEAN.y * _hold_w

	# ---- head movement (fractional frame too): the whole upper body puts the head where the sim has it.
	# Its own timing, outside the action spring: the sim decides what a punch hits by this position, so
	# what you see must be there too. A punch thrown from a slip goes on top of it.
	var want_h: Vector3 = Vector3(lerpf(float(f.head_px), float(f.head_x), alpha), lerpf(float(f.head_py), float(f.head_y), alpha), 0.0) * 0.001
	if down or f.is_ko == 1:
		want_h = Vector3.ZERO
	if not _slip.has("h"):
		_slip["h"] = want_h
		_slip_v["h"] = Vector3.ZERO
	_settle(_slip, _slip_v, "h", want_h, SLIP_QUICK_OMEGA if f.evade_type != 0 else SLIP_OMEGA, delta)
	_slip_arm = move_toward(_slip_arm, 1.0 if striking and MoveDB.is_punch(f.move_id) and unwound < 0.5 else 0.0, delta * 9.0)
	var h: Vector3 = _slip["h"]
	var slip_pose: Array[Vector3] = _slip_pose(h)
	var evade_rot: Vector3 = slip_pose[0]
	var evade_off: Vector3 = slip_pose[1]
	evade_rot.y *= 1.0 - 0.7 * _slip_arm # the punch turns the shoulders its own way
	evade_off.z -= (SLIP_DRIVE * minf(1.0, h.length()) + BACK_HIPS * 0.6 * maxf(0.0, -h.y)) * _slip_arm # and the hips drive it out of there
	evade_off.y += DIP_SINK * DIP_RISE * maxf(0.0, h.y) * _slip_arm # (up out of a dip)
	evade_rot.x += DIP_LEAN * DIP_RISE * maxf(0.0, h.y) * _slip_arm
	if not striking:
		# Hands: home by the chin as the shoulders tip; leaning back they drop a touch and reach out.
		var hb: float = maxf(0.0, -h.y)
		lead_hand += Vector3(0.0, -BACK_HANDS * hb, -0.05 * hb)
		rear_hand += Vector3(0.0, -BACK_HANDS * 0.7 * hb, -0.02 * hb)
	if f.guard_broken > 0 and not striking:
		# Knocked wide open, then he gets them half way back while he has nothing left to hold them up with.
		var open: float = lerpf(0.9, 0.5, smoothstep(0.35, 1.1, (float(f.guard_break_age) + alpha) / 60.0))
		lead_hand = lead_hand.lerp(Vector3(-0.32, 0.26, -0.15), open)
		rear_hand = rear_hand.lerp(Vector3(0.32, 0.26, -0.1), open)

	# ---- the trunk behind the guard: sat down over a low one, turned and folded into what it blocks
	var g_rot: Vector3 = Vector3.ZERO
	var g_off: Vector3 = Vector3.ZERO
	if not block.is_empty():
		g_rot = (block["rot"] as Vector3) + (block["give_rot"] as Vector3) * _block_give
		g_off = (block["off"] as Vector3) + (block["give_off"] as Vector3) * _block_give
	_follow(_guard_trunk, _guard_trunk_v, "rot", g_rot, BLOCK_OMEGA if striking else GUARD_TRUNK_OMEGA, delta)
	_follow(_guard_trunk, _guard_trunk_v, "off", g_off, BLOCK_OMEGA if striking else GUARD_TRUNK_OMEGA, delta)
	g_rot = _guard_trunk["rot"]

	# ---- transitions: blend the action layer (strikes, head movement, guard posture)
	var feint_w: float = _feint_home(f)
	var act_omega: float = lerpf(ACTION_OMEGA, FEINT_ACTION_OMEGA, feint_w)
	_follow(_act, _act_v, "rot", rot, act_omega, delta)
	_follow(_act, _act_v, "off", off, act_omega, delta)
	_follow(_act, _act_v, "tw", chain, act_omega, delta)
	rot = _act["rot"] + evade_rot + g_rot
	off = _act["off"] + evade_off + _guard_trunk["off"]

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
		# Mid-strike the key poses own the hips (moving them off the feet would cost reach), except
		# on a punch thrown on the move, where the feet keep stepping and the hips ride over them.
		_follow(_act, _act_v, "ws", _weight_shift(local_v, _punch_move if striking else 1.0), WEIGHT_OMEGA, delta)
		off += _act["ws"]
		# Knees bend into a push-off: setting off, stopping, turning round.
		_follow(_push_dip, _push_dip_v, "d",
			Vector3(minf(local_a.length() * PUSH_DIP_PER_ACC, PUSH_DIP_MAX) * (_punch_move if striking else 1.0), 0, 0), 14.0, delta)
		off.y -= (_push_dip["d"] as Vector3).x
	# Bladed stance: hips (and less so shoulders) stand turned to the rear side. A strike squares
	# them up, so its key poses, reach and contact are what they were; the jab keeps some blade.
	var blade_t: float = 1.0 - stroll.legs
	if striking:
		blade_t = BLADE_JAB if f.move_id == MoveDB.JAB or f.move_id == MoveDB.BODY_JAB else 0.0
		# Back into the bladed stance during the recovery, not after it: he's in his stance the
		# moment he can act again, instead of settling into it afterwards.
		blade_t = lerpf(blade_t, 1.0, unwound)
	_follow(_blade, _blade_v, "w", Vector3(blade_t, 0, 0), BLADE_OMEGA, delta)
	var roll_t: float = 0.0
	for side_r: String in ["lead", "rear"]:
		var t_r: float = (_feet[side_r] as Dictionary)["t"]
		if t_r >= 0.0 and not striking:
			roll_t += sin(PI * t_r) * lerpf(HIP_ROLL * 0.5, HIP_ROLL, _leg_slack()) * (1.0 if side_r == "lead" else -1.0)
	_follow(_roll, _roll_v, "r", Vector3(roll_t, 0, 0), WEIGHT_OMEGA, delta)
	# Hips turn toward the way he is stepping (circling, sliding sideways) and the shoulders follow
	# a beat later; a quick change of direction swings them back the same way (footwork pass).
	var ty: float = 0.0 if down else clampf(-local_v.x * HIP_TRAVEL_YAW, -HIP_TRAVEL_MAX, HIP_TRAVEL_MAX)
	_follow(_travel, _travel_v, "hip", Vector3(ty, 0, 0), TRAVEL_HIP_OMEGA, delta)
	_follow(_travel, _travel_v, "sh", _travel["hip"], TRAVEL_SHOULDER_OMEGA, delta)

	# ---- springs on top (physical hit reactions)
	rot += _spr_rot
	off += _spr_off
	if not down:
		_sink = move_toward(_sink, STANCE_SINK * (1.0 - stroll.legs) * (_punch_move if striking else 1.0) * (1.0 - 0.5 * tw), STANCE_SINK_RATE * delta)
		off.y -= _hip_drop + _sink
	off.y -= _buckle * 0.12
	rot.z += _buckle * 0.18

	# ---- flinch: hands snap up to the face; save: lead hand reaches out and down for balance
	if not striking and _flinch > 0.0:
		var fl: float = smoothstep(0.0, 0.12, _flinch) * _flinch_w # quick up, eases off as it expires
		lead_hand = lead_hand.lerp(Vector3(-0.08, 0.76, -0.16), fl)
		rear_hand = rear_hand.lerp(Vector3(0.08, 0.75, -0.15), fl)
	if not striking and _save > 0.0 and f.off_bal == 0: # (off balance both his arms are out already)
		var sv: float = sin(PI * clampf(_save / 0.65, 0.0, 1.0))
		lead_hand = lead_hand.lerp(Vector3(-0.45, 0.05, -0.2), sv)
		rot.x += -0.25 * sv

	# ---- the fence: his hips, his back and his head stop at the chain link, however hard he was hit
	if not down and not getting_up and not outside_cage:
		_fence_near = FenceContact.sides(global_transform * Transform3D(Basis.from_scale(_body.scale), Vector3.ZERO))
	var held_in: Array = _trunk_off_the_fence(rot, off)
	rot = held_in[0]
	off = held_in[1]

	# ---- contact: in the last part of the wind-up and through the active frames, the punching
	# hand is pulled onto the opponent's head / ribs (as far as the arm reaches)
	_aim_w = {"lead": 0.0, "rear": 0.0}
	_aim_snap = {}
	var was_back: float = _chest_back # (eased out over whatever comes next: a knee off a cross)
	_chest_back = 0.0 if down else move_toward(_chest_back, 0.0, (STAY_RATE if _chest_back > 0.0 else REACH_IN_OUT) * delta)
	off.z += _chest_back
	_press_over(f, down, alpha, delta)
	off.z -= _over_feet
	if striking and opponent != null and MoveDB.is_push(f.move_id):
		var both: Dictionary = _push_aim(f, alpha, rot, off)
		if not both.is_empty():
			var pw: float = both["w"]
			lead_hand = lead_hand.lerp(both["lead"], pw)
			rear_hand = rear_hand.lerp(both["rear"], pw)
			_aim_w = {"lead": pw, "rear": pw}
	elif striking and opponent != null and not MoveDB.is_kick(f.move_id):
		var aim: Dictionary = _punch_aim(f, alpha, rot, off)
		var waited: float = _chest_back
		var waits: float = _chest_waits(aim, rot, stay_back)
		_chest_back = move_toward(was_back, waits, (STAY_RATE if waits >= 0.0 else REACH_IN_RATE) * delta)
		if _chest_back != waited:
			off.z += _chest_back - waited
			aim = _punch_aim(f, alpha, rot, off)
		if not aim.is_empty():
			_aim_w[aim["side"]] = float(aim["w"])
			if float(aim["snap"]) > 0.0:
				_aim_snap = aim
			_fist_want["dir"] = aim["dir"]
			_fist_want["dir_w"] = float(aim["w"])
			var keyed: Vector3 = lead_hand if String(aim["side"]) == "lead" else rear_hand
			var w_l: float = _aim_weight(float(punch_path["sl"])) * float(aim["hold"])
			keyed = _on_path(keyed, punch_path["past"], aim["point"], w_l, punch_path["sl"], punch_path["s"], int(aim["mode"]), FOLLOW_HIT, aim["dir"])
			if int(aim["mode"]) == OUT_SHORT:
				keyed = _arm_out(keyed, aim["side"], rot, float(punch_path["sl"]), MoveDB.is_inside_strike(f.move_id))
			if String(aim["side"]) == "lead":
				lead_hand = keyed
			else:
				rear_hand = keyed
			aim["at"] = _on_path((aim["point"] as Vector3) + (punch_path["past_now"] as Vector3), punch_path["past_now"], aim["point"], 1.0,
				punch_path["s"], punch_path["s"], int(aim["mode"]), FOLLOW_HIT, aim["dir"])
			if int(aim["mode"]) == OUT_SHORT:
				aim["at"] = _arm_out(aim["at"], aim["side"], rot, float(punch_path["s"]), MoveDB.is_inside_strike(f.move_id))

	var hold_to: Vector3 = Vector3.ZERO
	if _hold_w > 0.0 and opponent != null:
		# (Under the calf, a little to the outside.)
		var hs2: float = -1.0 if _hold_side == "lead" else 1.0
		var pv: Transform3D = (_body.global_transform * Transform3D(Basis.from_euler(rot), Vector3(0, HIP_Y, 0) + off)).affine_inverse()
		hold_to = pv * (_hold_spot(self, opponent, _hold_id) + global_transform.basis.x * hs2 * 0.035 - Vector3.UP * (SHIN_RADIUS + GloveMesh.RADIUS - 0.018))
		var hw: float = smoothstep(0.0, 1.0, _hold_w)
		_palm[_hold_side] = {"dir": Vector3.ZERO, "back": Vector3(HOLD_BACK.x * hs2, HOLD_BACK.y, HOLD_BACK.z), "w": hw, "bend": WRIST_BEND_MAX}
		if _hold_side == "lead":
			lead_hand = lead_hand.lerp(hold_to, hw)
			lead_elbow = lead_elbow.lerp(Vector3(-0.7, -1, 0.5), hw)
		else:
			rear_hand = rear_hand.lerp(hold_to, hw)
			rear_elbow = rear_elbow.lerp(Vector3(0.7, -1, 0.5), hw)

	# ---- second-order follow for hands: fluid motion with follow-through, no teleports
	if not _smooth_ready:
		_hand["lead"] = lead_hand
		_hand["rear"] = rear_hand
		_hand_v["lead"] = Vector3.ZERO
		_hand_v["rear"] = Vector3.ZERO
		_smooth_ready = true
	var omega: float = GUARD_OMEGA
	if striking and not one_leg:
		omega = 70.0 # fast while striking: no input lag
	elif _block_kind != GuardPoses.NONE:
		omega = SHELL_OMEGA if not GuardPoses.is_answer(_block_kind) else KICK_BLOCK_OMEGA if _block_kind == GuardPoses.KICK_HIGH else BLOCK_OMEGA
	omega = lerpf(omega, minf(omega, FEINT_HAND_OMEGA), feint_w)
	omega *= 1.0 - 0.55 * _tone
	var sag: Vector3 = Vector3(0, -0.16, 0.05) * _tone # loose arms drop
	if _uncross:
		# The forearms come apart past each other: the front one under and round, not through.
		var over: float = clampf(((_hand["lead"] as Vector3).x - (_hand["rear"] as Vector3).x + UNCROSS_CLEAR) / UNCROSS_CLEAR, 0.0, 1.0)
		var under: Vector3 = UNCROSS_UNDER * over
		if _block_arm == "lead":
			lead_hand += under
		else:
			rear_hand += under
		_uncross = over > 0.0 and not striking and _block_kind != GuardPoses.CROSS
	_follow(_hand, _hand_v, "lead", lead_hand + sag, omega, delta)
	_follow(_hand, _hand_v, "rear", rear_hand + sag, omega, delta)
	if _hold_w > 0.0:
		var hsn: float = smoothstep(0.5, 1.0, _hold_w)
		_hand[_hold_side] = (_hand[_hold_side] as Vector3).lerp(hold_to, hsn)
		_hand_v[_hold_side] = (_hand_v[_hold_side] as Vector3) * (1.0 - hsn)
	if not _aim_snap.is_empty():
		var sd: String = _aim_snap["side"]
		_hand[sd] = (_hand[sd] as Vector3).lerp(_aim_snap["at"], float(_aim_snap["snap"]))
		_hand_v[sd] = (_hand_v[sd] as Vector3).lerp(_limb_speed(_aim_snap["at"], _hand_v[sd], delta), float(_aim_snap["snap"]))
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

	if not knee_drive.is_empty():
		var knee_to: float = _aim_knee(knee_drive, rot, off)
		_knee_shift = move_toward(_knee_shift, knee_to, (KNEE_HIPS_RATE if knee_to < _knee_shift else KNEE_BACK_RATE) * delta)
	else:
		_knee_shift = 0.0 if down else move_toward(_knee_shift, 0.0, KNEE_HIPS_RELEASE * delta)
	off.z += _knee_shift
	var hips_to: float = _teep_hips(teep_drive, rot, off)
	if teep_drive.is_empty() and striking and not one_leg and (MoveDB.is_teep(f.move_id) or MoveDB.is_high_teep(f.move_id)) and f.move_surge == 0:
		hips_to = _teep_stretch("rear" if int(MoveDB.get_move(f.move_id)["limb"]) == MoveDB.LIMB_LEAD_LEG else "lead", rot, off)
	_teep_shift = 0.0 if down else move_toward(_teep_shift, hips_to, (TEEP_HIPS_RATE if bool(teep_drive.get("surge", false)) else TEEP_STAND_RATE) * delta)
	off.z += _teep_shift
	_kick_in = 0.0 if down else move_toward(_kick_in, _kick_lacks, (REACH_IN_RATE if _kick_lacks > _kick_in else TEEP_STAND_RATE * 0.5) * delta)
	_kick_lacks = 0.0
	off.z -= _kick_in
	if not teep_drive.is_empty():
		_teep_sinks = _teep_sink(teep_drive)
	off.y -= maxf(0.0, _teep_shift) * _teep_sinks
	held_in = _trunk_off_the_fence(rot, off) # (what he does with his hips to reach the other man can take him back into it)
	rot = held_in[0]
	off = held_in[1]
	_pivot.rotation = rot
	_pivot.position = Vector3(0, HIP_Y, 0) + off
	_head_pivot.rotation = _spr_head + Vector3(rot.x * -0.3 - evade_rot.x * 0.25 - BACK_CHIN * maxf(0.0, -h.y) * 0.5, -evade_rot.y * 0.8 - (g_rot.y + _idle.rot.y) * GUARD_HEAD_ON, ((_act["rot"] as Vector3).z + evade_rot.z + g_rot.z) * -HEAD_LEVEL + rocked * sin(_time * 2.7) * 0.15) + stroll.head
	if not _fence_near.is_empty():
		_head_off_the_fence()
	# ---- hips vs shoulders: the pelvis keeps only its share of the torso's turn (+ the walk swing)
	_hip_counter = walk_hip_y
	var hip_share: float = lerpf(HIP_YAW_SHARE, KICK_HIP_SHARE, _kick_hip_w)
	var pelvis_yaw: float = (rot.y + (_act["tw"] as Vector3).x) * hip_share + _hip_counter + float((_travel["hip"] as Vector3).x)
	var blade_w: float = (_blade["w"] as Vector3).x
	pelvis_yaw += HIP_BLADE * blade_w
	_shoulder_yaw = _shoulder_turn(rot.y)
	# The waist only twists so far: past that the shoulders pull the hips round with them (a hard hook).
	var wound: float = rot.y + _shoulder_yaw - pelvis_yaw
	pelvis_yaw += wound - clampf(wound, -WAIST_TWIST_MAX, WAIST_TWIST_MAX)
	(_parts["pelvis"] as Node3D).rotation = Vector3(0, pelvis_yaw - rot.y, (_roll["r"] as Vector3).x + stroll.hips_level())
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
	if striking and not one_leg:
		_guard_backs = {}
	var held: Dictionary = {}
	for side: String in ["lead", "rear"]:
		held[side] = _limit_hand(side, Basis(Vector3.UP, _shoulder_yaw) * (SHOULDER_LEAD if side == "lead" else SHOULDER_REAR),
			(_hand[side] as Vector3) + hands_jolt, lerpf(HAND_CROSS_MAX, AIM_CROSS_MAX, float(_aim_w.get(side, 0.0))))
	var over: Dictionary = {}
	for side: String in ["lead", "rear"]:
		over[side] = _over_the_leg(side, Basis(Vector3.UP, _shoulder_yaw) * (SHOULDER_LEAD if side == "lead" else SHOULDER_REAR),
			held[side], lead_elbow if side == "lead" else rear_elbow, delta)
		held[side] = (held[side] as Vector3) + (over[side][0] as Vector3)
	var clear: Dictionary = _clear_hands(held, delta)
	_posed_at = Engine.get_process_frames()
	var punch_lands: float = 0.0 # (only once the punch has got there by itself: what is still missing)
	if int(_aim_snap.get("mode", -1)) == OUT_HIT:
		punch_lands = smoothstep(1.0, 1.2, float(punch_path["s"])) * minf(1.0, float(_aim_snap["snap"]) / CONTACT_SNAP)
	var punching: String = "" if not striking or not MoveDB.is_punch(f.move_id) else "lead" if int(MoveDB.get_move(f.move_id)["limb"]) == MoveDB.LIMB_LEAD_HAND else "rear"
	var out_there: Vector3 = Vector3.INF # (the punching glove, placed first: the other one makes room for it)
	for side: String in ["rear", "lead"] if punching == "rear" else ["lead", "rear"]:
		var sh: Vector3 = Basis(Vector3.UP, _shoulder_yaw) * (SHOULDER_LEAD if side == "lead" else SHOULDER_REAR)
		# A hook finishing on the chin crosses the centre line; that's allowed only while aimed.
		var cross_max: float = lerpf(HAND_CROSS_MAX, AIM_CROSS_MAX, float(_aim_w.get(side, 0.0)))
		var limited_hand: Vector3 = _limit_hand(side, sh, (_hand[side] as Vector3) + hands_jolt, cross_max)
		if limited_hand != (_hand[side] as Vector3) + hands_jolt:
			# Pull the spring state in too (and kill the outward velocity) so it doesn't fight the limit.
			_hand[side] = limited_hand - hands_jolt
			_hand_v[side] = (_hand_v[side] as Vector3) * 0.5
		var glove_at: Vector3 = limited_hand + (over[side][0] as Vector3) + (clear[side] as Vector3)
		if side == punching:
			_again["arm"] = [side, sh, glove_at, over[side][1], int(MoveDB.get_move(f.move_id)["zone"]), punch_lands]
			glove_at = _solid_glove(side, sh, glove_at, punch_lands, int(MoveDB.get_move(f.move_id)["zone"]))
		else:
			_solid.erase(side + "_glove")
			_solid.erase(side + "_glove_off")
			glove_at.x = minf(glove_at.x, cross_max) if side == "lead" else maxf(glove_at.x, -cross_max)
			if out_there != Vector3.INF:
				var along: Vector3 = (_knuckles[punching] as Vector3) * (GloveMesh.HALF_LEN - GloveMesh.RADIUS)
				glove_at += _push_out(glove_at, _knuckles[side], out_there - along, out_there + along, GloveMesh.RADIUS - PRESS_MAX * 0.8)
			glove_at = _glove_off_the_fence(side, glove_at)
		if side == punching:
			out_there = glove_at
		_placed[side] = [sh, over[side][1]]
		_place_arm(side, sh, glove_at, over[side][1], true)
	_gloves_apart(opponent != null and int(opponent.get("_posed_at")) != Engine.get_process_frames() - 1) # (one who is still to be posed: make_room)
	_update_press(delta)

	# ---- legs: planted shuffle feet unless kicking / down
	var pelvis_xf: Transform3D = Transform3D(
		(_pivot.transform.basis * (_parts["pelvis"] as Node3D).basis).orthonormalized(), _pivot.position)
	_update_feet(delta, kick_foot, down or getting_up)
	# Sink the pelvis just enough that every foot on the canvas is in reach (a long step bends both
	# knees rather than lifting the planted foot off the floor); come back up slowly.
	if down or getting_up:
		_hip_drop = 0.0
	else:
		var extra: float = -1.0
		var reach: float = lerpf(LEG_REACH_SHARE, CornerWalk.STRAIGHT, stroll.legs)
		for side: String in ["lead", "rear"]:
			if kick_foot.has(side) or _kick.has(side):
				continue
			var hip0: Vector3 = pelvis_xf * ((HIP_LEAD if side == "lead" else HIP_REAR) - Vector3(0, HIP_Y, 0))
			var ft0: Dictionary = _feet[side]
			if float(ft0["t"]) < 0.0:
				# Left behind the hips: the heel peels up and he pushes off the ball of the foot.
				if not stroll.on: # (CornerWalk rolls his feet itself)
					ft0["peel"] = clampf((_body.to_local(ft0["planted"]).z - hip0.z - HEEL_PEEL_FROM) * HEEL_PEEL_RATE, 0.0, HEEL_PEEL_MAX)
			if striking and not kick_foot.is_empty():
				# On one leg: up on the ball of the standing foot, and no higher than that leg is long.
				var stand: Vector3 = _body.to_local(_foot_world(side)) + Vector3(0, (_foot_mod[side] as Vector3).x, -(_foot_mod[side] as Vector3).z) + _on_ball(side)
				extra = maxf(extra, _drop_to_reach(hip0, stand, STAND_REACH_SHARE))
				continue
			if stroll.on and float(ft0["t"]) >= 0.0 and float(ft0["t"]) < STEP_LAND:
				# Strolling, he eases down ahead of the landing, to the height he will need as the foot meets the floor.
				var left0: float = (STEP_LAND - float(ft0["t"])) * float(ft0.get("dur", CornerWalk.STEP_S))
				var lands: Vector3 = _body.to_local((ft0["to"] as Vector3) - _step_vel * left0)
				var soon: float = smoothstep(CornerWalk.REACH_FROM, 1.0, float(ft0["t"]) / STEP_LAND)
				extra = maxf(extra, maxf(0.0, _hip_drop + _drop_to_reach(hip0, lands, reach)) * soon - _hip_drop)
				continue
			extra = maxf(extra, _drop_to_reach(hip0, _body.to_local(_foot_world(side)), reach))
		var want: float = clampf(_hip_drop + extra, 0.0, HIP_DROP_MAX) if extra > -1.0 else 0.0
		if striking and _punch_move < 0.3 and kick_foot.is_empty():
			# Mid-strike the body doesn't sink any further: the standing leg straightens (up on
			# the ball of the foot) so a kick or punch still reaches as far as the sim says.
			want = minf(want, _hip_drop)
		var before: float = _hip_drop
		if want > _hip_drop:
			_hip_drop = move_toward(_hip_drop, want, HIP_DROP_RATE * delta)
		else:
			_hip_drop = move_toward(_hip_drop, want, HIP_DROP_RISE * delta)
		if _hip_drop != before:
			_pivot.position.y -= _hip_drop - before
			pelvis_xf.origin = _pivot.position
		if striking and _punch_move < 0.3:
			# The body can't sink mid-strike, so a planted foot left out of reach is dragged in
			# along the canvas (the rear foot pivots and slides up on a cross) instead of lifting.
			for side: String in ["lead", "rear"]:
				var ft: Dictionary = _feet[side]
				if kick_foot.has(side) or _kick.has(side) or float(ft["t"]) >= 0.0:
					continue
				var hip1: Vector3 = pelvis_xf * ((HIP_LEAD if side == "lead" else HIP_REAR) - Vector3(0, HIP_Y, 0))
				# Up on the ball of the foot first (the strike's own heel lift counts as reach).
				var heel1: Vector3 = Vector3(0, float((_foot_mod[side] as Vector3).x) + float(ft["peel"]), 0)
				heel1.z -= (_foot_mod[side] as Vector3).z # and so does its step-in
				heel1 += _on_ball(side)
				var foot_b: Vector3 = _body.to_local(ft["planted"]) + heel1
				var pulled: Vector3 = _pull_into_reach(hip1, foot_b)
				if pulled != foot_b:
					ft["planted"] = _body.to_global(foot_b.move_toward(pulled, FOOT_DRAG_MAX) - heel1)
		# A foot in the air is swung in faster if the hips have left it behind (a strike thrown at
		# walking pace), so the leg never points at a spot it can't reach.
		for side: String in ["lead", "rear"]:
			var fs: Dictionary = _feet[side]
			var ts: float = float(fs["t"]) / STEP_LAND
			if kick_foot.has(side) or _kick.has(side) or ts < 0.0 or ts > 0.75:
				continue
			var hip2: Vector3 = pelvis_xf * ((HIP_LEAD if side == "lead" else HIP_REAR) - Vector3(0, HIP_Y, 0))
			# (Where it is drawn: up on its ball and stepped in it reaches further.)
			var at: Vector3 = _body.to_local(_foot_world(side)) + Vector3(0, (_foot_mod[side] as Vector3).x, -(_foot_mod[side] as Vector3).z) + _on_ball(side)
			if ts == 0.0:
				fs["share"] = maxf(reach, (at - hip2).length() / (THIGH + SHIN))
			# (It lifts from where it stood, however far behind him that is, and is brought in on the way: not in the first frame.)
			var near: Vector3 = _pull_into_reach(hip2, at, lerpf(float(fs.get("share", reach)), reach, smoothstep(0.0, STEP_IN_BY, ts)))
			if near != at:
				fs["from"] = (fs["from"] as Vector3) + _body.global_transform.basis * (near - at) / (1.0 - _swing_ease(side, ts))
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
				_held_off = 0.0
				# From where the foot was drawn (heel up, turned on its ball, in the middle of a step), not from its spot on the canvas.
				_kick[side] = _body.to_local(_ankle_was[side]) if _ankle_was.has(side) else _body.to_local(_foot_world(side))
				_kick_v[side] = Vector3.ZERO
			_follow(_kick, _kick_v, side, kick_foot[side], lerpf(KICK_OMEGA, KICK_RELEASE_OMEGA, _held_w), delta) # (let go of, it eases back onto its path)
			if side == kick_snap_side and kick_snap_w > 0.0 and f.caught_age == 0:
				_kick[side] = (_kick[side] as Vector3).lerp(kick_snap_at, kick_snap_w)
				_kick_v[side] = (_kick_v[side] as Vector3).lerp(_limb_speed(kick_snap_at, _kick_v[side], delta), kick_snap_w)
			if _held_w > 0.0 and opponent != null:
				# The leg lies in his hand: the shin goes where the hand is.
				var pole_h: Vector3 = lead_knee if side == "lead" else rear_knee
				var spot: Vector3 = _body.global_transform.affine_inverse() * _hold_spot(opponent, self, f.move_id)
				var bent_h: Array[Vector3] = _ik(hip, spot, THIGH, SHIN - HOLD_SHIN, pole_h)
				var held_foot: Vector3 = spot + (spot - bent_h[0]).normalized() * HOLD_SHIN
				# (Pulled down into it from where the kick was stopped, not there at once.)
				if f.caught_leg > 0:
					if _held_foot == Vector3.INF:
						_held_foot = (ik_debug[side + "_leg"] as Array)[2] if ik_debug.has(side + "_leg") else held_foot
					_held_foot = _held_foot.move_toward(held_foot, HELD_SPEED * delta)
					_kick[side] = _held_foot
				_kick_v[side] = (_kick_v[side] as Vector3) * (1.0 - _held_w)
			foot_local = _kick[side]
			if MoveDB.is_body_round(f.move_id) and f.caught_leg == 0:
				if _outcome == OUT_BLOCK:
					foot_local = _shin_off_arm(f.move_id, side, hip, foot_local, lead_knee if side == "lead" else rear_knee)
				elif _outcome == OUT_HIT and not BodyShape.ready(): # (_solid_leg keeps it off his skin)
					var off_him: float = _shin_off_trunk(side, hip, foot_local, lead_knee if side == "lead" else rear_knee)
					_held_off = move_toward(_held_off, off_him, (HELD_OFF_RISE if off_him > _held_off else HELD_OFF_FALL) * delta)
					foot_local += _kick_home(side) * _held_off
		elif down or getting_up:
			foot_local = FOOT_LEAD if side == "lead" else FOOT_REAR
			_kick.erase(side)
		elif _kick.has(side):
			# Kick just ended or was cut short: the foot travels back down to the canvas
			# instead of teleporting to its planted spot.
			var target: Vector3 = _body.to_local(_foot_world(side)) + Vector3(0, (_foot_mod[side] as Vector3).x, -(_foot_mod[side] as Vector3).z) + _on_ball(side)
			var sore: float = _wince_now if _wince.get("side", "") == side else 0.0 # a checked shin: he is slow to put weight on it
			_follow(_kick, _kick_v, side, target + Vector3(0, WINCE_LIFT, 0.03) * sore,
				lerpf(KICK_RELEASE_OMEGA, FEINT_KICK_OMEGA, feint_w) * (smoothstep(-0.03, WINCE_STUCK, float(_wince["t"])) if _wince.get("side", "") == side else 1.0), delta)
			foot_local = _kick[side]
			if (foot_local - target).length() < 0.01:
				_kick.erase(side)
		else:
			foot_local = _body.to_local(_foot_world(side))
			# Strike footwork (look only): heel up on the pushing foot, the front foot steps in at
			# long range (lifting while it travels, so it steps rather than slides).
			var fmod: Vector3 = _foot_mod[side]
			var travel: float = absf(float((foot_mod_target[side] as Vector3).z) - fmod.z)
			foot_local += Vector3(0, fmod.x + clampf(travel * 0.6, 0.0, 0.03), -fmod.z) + _on_ball(side)
		# Coming down from a kick the foot turns back into the stance on the way, not on landing.
		var fm2: Vector3 = _foot_mod[side] if not kick_foot.has(side) else Vector3.ZERO
		var knee_pole: Vector3 = lead_knee if side == "lead" else rear_knee
		if not (kick_foot.has(side) or _kick.has(side) or down or getting_up):
			var ft2: Dictionary = _feet[side]
			var t2: float = ft2["t"]
			var twist: float = _foot_twist(side)
			fm2.y += twist
			knee_pole = Basis(Vector3.UP, twist * 0.5) * knee_pole
			if stroll.on:
				fm2.x = float(stroll.heel[side])
			elif t2 < 0.0:
				fm2.x += float(ft2["peel"])
			else:
				var a2: float = clampf(t2 / STEP_LAND, 0.0, 1.0)
				fm2.x += float(ft2["peel"]) * (1.0 - smoothstep(0.0, 1.0, a2))
				if side == "lead":
					fm2.x -= TOE_UP * sin(PI * smoothstep(0.35, 1.0, a2)) * adv
				else:
					fm2.x += SWING_REAR_HEEL * sin(PI * pow(a2, 0.75)) * float(ft2.get("arc", STEP_LIFT)) / SWING_LIFT_MAX
		var up_pole: Vector3 = _knee_up.get(side, Vector3.ZERO)
		if up_pole != Vector3.ZERO and (kick_foot.has(side) or _kick.has(side)):
			# Goes by where the leg is, not by the clock: the same on the way up, on the way back and
			# when the kick is cut short, at any distance.
			knee_pole = knee_pole.normalized().lerp(up_pole.normalized(),
				smoothstep(-0.8, -0.4, (foot_local - hip).normalized().y))
		if knee_drive.get("side", "") == side and (float(knee_drive["w"]) > 0.0 or float(knee_drive["s"]) < 1.0):
			# A knee strike leads with the knee, not the foot: thigh onto the target, shin hanging from it.
			var kw: float = knee_drive["w"]
			var bones: Array[Vector3] = _knee_leg(knee_drive, hip, foot_local, knee_pole)
			var knee_at: Vector3 = hip + bones[0] * THIGH
			foot_local = knee_at + bones[1] * SHIN
			var leg_line: Vector3 = (foot_local - hip).normalized()
			knee_pole = (knee_at - hip) - leg_line * (knee_at - hip).dot(leg_line)
			_kick[side] = foot_local # the way home starts from here
			_poles[side + "_knee"] = knee_pole.normalized()
			_poles_v[side + "_knee"] = Vector3.ZERO
			_kick_v[side] = (_kick_v[side] as Vector3) * (1.0 - kw)
			fm2.x = KNEE_TOE_DOWN * kw
		if sole_lands and sole_goal.has(side) and float(_sole.get(side, 0.0)) > 0.3:
			foot_local = _sole_clear(hip, foot_local, knee_pole, kick_snap_w, MoveDB.is_high_teep(f.move_id))
		# Leaving the canvas and coming back to it the foot turns into its new line over a few frames.
		var flying: bool = kick_foot.has(side) or _kick.has(side)
		var low_foot: bool = flying and (striking and kick_foot.has(side) and MoveDB.is_leg_kick(f.move_id) or not kick_foot.has(side) and _low_kick.get(side, false))
		if low_foot:
			# A low kick pushes off its toes and comes down on them: the heel goes first and is last, the toes stay on the canvas.
			fm2.x = maxf(fm2.x, clampf(foot_local.y - FOOT_LEAD.y, 0.0, LOW_PEEL))
		var turned: Vector2 = Vector2(fm2.x, fm2.y)
		if flying != bool(_foot_flew.get(side, false)):
			_foot_flew[side] = flying
			_foot_rest_of[side] = (_foot_turn.get(side, turned) as Vector2) - turned
		var rest_of: Vector2 = (_foot_rest_of.get(side, Vector2.ZERO) as Vector2) * exp(-FOOT_TURN_SETTLE * delta)
		_foot_rest_of[side] = rest_of
		fm2.x += rest_of.x
		fm2.y += rest_of.y
		_foot_turn[side] = Vector2(fm2.x, fm2.y)
		# A round kick lands with the shin: the toes point along it, not at the floor ahead.
		var point: float = smoothstep(0.14, 0.34 if low_foot else 0.4, foot_local.y) if flying and striking and MoveDB.is_kick(f.move_id) and not _with_sole(f.move_id) and not MoveDB.is_knee(f.move_id) and f.caught_age == 0 and kick_foot.has(side) else 0.0
		_toes[side] = move_toward(float(_toes.get(side, 0.0)), point, (LOW_TOES_RATE if low_foot else TOES_RATE) * delta)
		_sole[side] = move_toward(float(_sole.get(side, 0.0)), float(sole_goal.get(side, 0.0)), delta * 12.0)
		var in_air: bool = kick_foot.has(side) or _kick.has(side)
		# (Put back on his thigh all at once a low kick twitched, up to 17 cm in a frame: it is eased there instead, and until the
		# foot is down again, or it would jump on the way home.)
		if not in_air:
			_low_kick.erase(side)
			_low_off.erase(side)
		elif striking and kick_foot.has(side):
			_low_kick[side] = MoveDB.is_leg_kick(f.move_id) and int(_other_leg.get("n", -1)) != _strike_n # (not the sweep off a caught leg)
		if in_air and not _low_kick.get(side, false) and knee_drive.get("side", "") != side and _held_w <= 0.0 and _check_w <= 0.0 and not (down or getting_up):
			var lands: float = kick_lands if kick_foot.has(side) else 0.0
			var zone_k: int = int(MoveDB.get_move(f.move_id)["zone"]) if striking else MoveDB.ZONE_BODY
			_again["leg"] = [side, hip, foot_local, knee_pole, float(_sole[side]), lands, zone_k, past_arms, fm2.x, fm2.y, float(_toes[side])]
			foot_local = _solid_leg(side, hip, foot_local, knee_pole, float(_sole[side]), lands, zone_k, past_arms, float(_toes[side]))
		elif in_air and _low_kick.get(side, false) and _held_w <= 0.0 and _check_w <= 0.0 and not (down or getting_up):
			var on_skin: Vector3 = _solid_leg(side, hip, foot_local, knee_pole, 0.0, kick_lands if kick_foot.has(side) else 0.0, MoveDB.ZONE_LEGS, past_arms, float(_toes[side]))
			var his_state: FighterState = _opp_state()
			var lands_free: bool = _apart() > LOW_OFF_ROOM and (_outcome == OUT_HIT or f.move_frame > int(MoveDB.get_move(f.move_id).get("windup", 0)) - 2 and his_state != null
				and his_state.blocking == 0 and float(opponent.get("_check_w")) <= 0.0) # (only as it gets there, with room for it and no guard or shin in the way)
			_low_off[side] = (_low_off.get(side, Vector3.ZERO) as Vector3).move_toward((on_skin - foot_local).limit_length(LOW_OFF_MAX), (LOW_OFF_RATE if lands_free else LOW_OFF_GUARD) * delta)
			foot_local += _low_off[side]
			_solid[side + "_leg"] = foot_local # (goes on from where it is drawn)
		else:
			_solid.erase(side + "_leg")
			_solid.erase(side + "_leg_off")
			_solid.erase(side + "_leg_to")
		_place_leg_inside(side, hip, foot_local, knee_pole, fm2.x, fm2.y, float(_sole[side]), float(_toes[side]), in_air)


## Puts the leg where it goes, none of the foot in the fence. The last word on it: what stops it on the other man
## (_solid_leg) comes first, here and in settle_again.
func _place_leg_inside(side: String, hip: Vector3, foot: Vector3, pole: Vector3, heel: float, pivot: float, sole: float, toes: float, in_air: bool) -> void:
	# Whatever the foot is doing (turning on its ball, coming home from a kick, stepping up), none of it is in the fence.
	foot = _off_the_fence(foot, pivot, in_air)
	var knee_was: Array = (_knee_at.get(side, []) as Array).duplicate()
	_place_leg(side, hip, foot, pole, true, heel, pivot, sole, toes)
	if toes > 0.0:
		# Pointed toes reach further than a flat foot, and another way: as it is drawn, none of it is in the fence.
		for _i: int in 5: # (moved, it points a little differently; away from the fence the first look ends it)
			var past: Vector3 = _drawn_past_fence(side, -global_transform.basis.z)
			if past.length() < 0.001:
				break
			foot += _body.global_transform.basis.inverse() * past
			_knee_at[side] = knee_was.duplicate()
			_place_leg(side, hip, foot, pole, true, heel, pivot, sole, toes)
		if _drawn_past_fence(side).length() > 0.001:
			# In front of him the leg goes where the kick goes: there the toes only point as far as there is room for.
			var bent: float = 0.0
			var step: float = toes * 0.5
			for _i: int in 6:
				_knee_at[side] = knee_was.duplicate()
				_place_leg(side, hip, foot, pole, true, heel, pivot, sole, bent + step)
				if _drawn_past_fence(side).length() <= 0.001:
					bent += step
				step *= 0.5
			_knee_at[side] = knee_was.duplicate()
			_place_leg(side, hip, foot, pole, true, heel, pivot, sole, bent)
	_ankle_was[side] = _body.to_global((ik_debug[side + "_leg"] as Array)[2])


## Strikes that land with the sole.
static func _with_sole(id: int) -> bool:
	return MoveDB.is_teep(id) or MoveDB.is_high_teep(id)


## Heel and toe (from the ankle) with the toes pulled up toward the shin: the sole faces where the leg points.
static func _sole_ends(knee: Vector3, ankle: Vector3) -> Array[Vector3]:
	var leg: Vector3 = (ankle - knee).normalized()
	var toes: Vector3 = (Vector3(0, 1, -0.2) - leg * Vector3(0, 1, -0.2).dot(leg)).normalized()
	return [leg * 0.03 - toes * 0.045, leg * 0.06 + toes * 0.135]


## The sole stops on the surface it lands on: the ankle is held back until the foot, as it is drawn, is
## no more than SOLE_SINK into his head or trunk - and brought the last centimetres onto it when it lands
## (onto, 0..1). Body space.
func _sole_clear(hip: Vector3, foot: Vector3, pole: Vector3, onto: float, at_head: bool) -> Vector3:
	if opponent.call("is_ragdolled") or not BodyShape.ready():
		return foot
	var to: Vector3 = (_body.to_local((_target_point(MoveDB.ZONE_HEAD if at_head else MoveDB.ZONE_BODY)[0] as Vector3)) - foot).normalized()
	var world: Basis = _body.global_transform.basis
	var goes: float = 0.0
	for _i: int in 5:
		var d: Array = _sole_in(hip, foot, pole)
		var into: float = float(d[0]) - SOLE_SINK
		if into > 0.0005:
			var out: Vector3 = world.inverse() * (d[1] as Vector3)
			foot += Vector3(out.x, out.y, maxf(out.z, 0.05)).normalized() * into
		elif onto > 0.0 and into < -0.002 and goes < SOLE_REACH:
			# (How far off it is can only be told close to him: a little at a time.)
			var on: float = minf(clampf(-into, 0.004, 0.02), SOLE_REACH - goes) * onto
			foot += to * on
			goes += on
		else:
			break
	return foot


## How deep the sole is in him with the ankle at `foot` (body space): see SolidContact.deepest.
func _sole_in(hip: Vector3, foot: Vector3, pole: Vector3) -> Array:
	var ends: Array[Vector3] = _sole_ends(_ik(hip, foot, THIGH, SHIN, pole)[0], foot)
	var xf: Transform3D = _body.global_transform
	var pts: PackedVector3Array = PackedVector3Array()
	for e: float in [0.1, 0.45, 0.8]:
		pts.append(xf * (foot + ends[0].lerp(ends[1], e)))
	var r: float = FOOT_SKIN * _scale_of(self)
	return SolidContact.deepest(opponent, pts, PackedFloat32Array([r, r, r]), BodyShape.TRUNK)


## Where a limb wants to be this frame: on its path (`to`), but what he held it off by last frame is only let go of at LETS_GO, so
## sliding over a shoulder or coming free of an arm it neither shakes nor leaps.
func _eased(key: String, to: Vector3) -> Vector3:
	return to + (_solid.get(key + "_off", Vector3.ZERO) as Vector3).move_toward(Vector3.ZERO, (LETS_GO if key.ends_with("_leg") else LETS_GO_HAND) * _frame_delta)


## A kicking leg against his body as it is drawn: the foot goes where its path has it (`foot`, body space) until the shin or the
## foot meets him, and then no further. See SolidContact.
## `lands` 0..1: it hits; the last centimetres are closed as well (his head has just moved, his shoulder was in the way).
func _solid_leg(side: String, hip: Vector3, foot: Vector3, pole: Vector3, sole: float, lands: float, zone: int, past_arms: bool, toes: float = 0.0) -> Vector3:
	var key: String = side + "_leg"
	if opponent == null or not BodyShape.ready() or opponent.call("is_ragdolled"):
		_solid.erase(key)
		_solid.erase(key + "_to")
		return foot
	var striking_zone: int = int(MoveDB.get_move(sim_state.move_id)["zone"]) if sim_state.move_id != MoveDB.NONE else -1
	var k: float = _scale_of(self)
	var xf: Transform3D = _body.global_transform
	var shape: Callable = func(at: Vector3) -> Array:
		var leg: Array[Vector3] = _ik(hip, at, THIGH, SHIN, pole)
		var pts: PackedVector3Array = PackedVector3Array()
		var r: PackedFloat32Array = PackedFloat32Array()
		var w: PackedFloat32Array = PackedFloat32Array()
		for s: Array in SHIN_SKIN:
			pts.append(xf * leg[0].lerp(leg[1], s[0]))
			r.append(float(s[1]) * k)
			w.append(s[0])
		var heel: Vector3 = Vector3(0, -0.03, 0.04)
		var toe: Vector3 = Vector3(0, -0.05, -0.14)
		if sole > 0.0:
			var up: Array[Vector3] = _sole_ends(leg[0], leg[1])
			var flat: Vector3 = toe - heel
			heel = heel.lerp(up[0], sole)
			toe = heel + flat.slerp(up[1] - up[0], sole)
		if toes > 0.0: # (pointed along the shin, as _place_leg draws them: his front is the way the knee points)
			var shin_d: Vector3 = (leg[1] - leg[0]).normalized()
			var t_dir: Vector3 = (shin_d + (pole - shin_d * pole.dot(shin_d)).normalized() * TOES_BENT).normalized()
			var under: Vector3 = (shin_d - t_dir * shin_d.dot(t_dir)).normalized()
			var flat_t: Vector3 = toe - heel
			heel = heel.lerp(under * 0.03 - t_dir * 0.04, toes)
			toe = heel + flat_t.slerp(under * 0.02 + t_dir * 0.18, toes)
		for e: float in [0.1, 0.45, 0.8] if sole > 0.5 else [0.1, 0.45, 0.8, 1.1]:
			pts.append(xf * (leg[1] + heel.lerp(toe, e)))
			r.append((FOOT_SKIN if e < 1.0 else TOE_SKIN) * k)
			w.append(1.0)
		return [pts, r, w]
	var got: Array = SolidContact.carry(opponent, _solid.get(key, foot), _eased(key, foot), shape, xf.basis,
		SOLE_MEETS if past_arms and sole > 0.5 else RIBS_KICK_MEETS if past_arms or sim_state.move_id != MoveDB.NONE and MoveDB.is_body_round(sim_state.move_id) else KICK_MEETS, LEG_GIVES, hip, THIGH + SHIN - 0.002,
		xf.basis * Vector3(0, 0, 0.8) / k if sole > 0.5 else OVER_ARMS if zone == MoveDB.ZONE_HEAD else Vector3.ZERO) # (a sole is held back the way it came, it doesn't slip off him)
	var at: Vector3 = got[0]
	if _solid.has(key + "_to") and _frame_delta > 0.0: # (from over his arm to under it he goes in a few frames, not in one)
		var was: Vector3 = _solid[key]
		at = was + (at - was).limit_length(foot.distance_to(_solid[key + "_to"]) + SLIDES * _frame_delta)
	_solid[key + "_to"] = foot
	if (got[1] or sole > 0.5) and striking_zone >= 0:
		var here: Array = shape.call(at)
		strike_debug["on_him"] = float(SolidContact.deepest(opponent, here[0], here[1], ZONE_SKIN[striking_zone])[0]) > -0.005
	if lands > 0.0 and sole < 0.5 and _touched != _strike_n: # (a sole: _sole_clear has done it)
		var goes: float = 0.0
		while goes < BRINGS_ON * lands:
			var s: Array = shape.call(at)
			if float(SolidContact.deepest(opponent, s[0], s[1], ZONE_SKIN[zone])[0]) > 0.0:
				_touched = _strike_n if _outcome == OUT_HIT else -1
				strike_debug["on_him"] = true
				break
			var mid: Vector3 = xf.affine_inverse() * (s[0] as PackedVector3Array)[3] # (low on the shin)
			var to: Vector3 = _body.to_local(_target_point(zone)[0] as Vector3) - mid
			at = SolidContact.carry(opponent, at, at + to.normalized() * 0.015, shape, xf.basis, RIBS_KICK_MEETS, LEG_GIVES, hip, THIGH + SHIN - 0.002)[0]
			goes += 0.015
		if goes >= BRINGS_ON * lands and at.distance_to(hip) > (THIGH + SHIN) * 0.96:
			_kick_lacks = minf(_kick_in + 0.05, KICK_IN_MAX) # (the leg is out as far as it goes: the hips have to go after it)
	if sole > 0.5 and lands > 0.3 and not strike_debug.get("on_him", false) and at.distance_to(hip) > (THIGH + SHIN) * 0.98:
		_kick_lacks = minf(_kick_in + 0.04, 0.0 if zone == MoveDB.ZONE_HEAD else KICK_IN_MAX * 0.25) # (any more and his standing foot is dragged along)
	if lands > 0.0:
		_kick_lacks = maxf(_kick_lacks, _kick_in)
	_solid[key] = at
	_solid[key + "_off"] = at - foot # (with what it was brought on by: that is let go of gently too)
	return at


## Both of them were striking and the other one was posed after this one: his limb is put back on where the other one is now.
func settle_again() -> void:
	if _ragdoll != null or _again.is_empty():
		return
	var was: float = _frame_delta
	_frame_delta = 0.0 # (nothing else moves on)
	if _again.has("arm"):
		var a: Array = _again["arm"]
		_place_arm(a[0], a[1], _solid_glove(a[0], a[1], a[2], a[5], a[4]), a[3], true)
	if _again.has("leg"):
		var l: Array = _again["leg"]
		_place_leg_inside(l[0], l[1], _solid_leg(l[0], l[1], l[2], l[3], l[4], l[5], l[6], l[7], l[10]), l[3], l[8], l[9], l[4], l[10], true)
	_frame_delta = was
	if _human != null:
		_human.sync({})


## The same for a punching glove (`hand`: its middle, pivot space). The padding gives: _update_press flattens it by as much.
func _solid_glove(side: String, sh: Vector3, hand: Vector3, lands: float, zone: int) -> Vector3:
	var key: String = side + "_glove"
	if opponent != null and _ko_n >= 0 and _strike_n > _ko_n and opponent.call("is_ragdolled"):
		return _limp_glove(key, sh, hand)
	if opponent == null or not BodyShape.ready() or opponent.call("is_ragdolled"):
		_solid.erase(key)
		return hand
	var k: float = _scale_of(self)
	var xf: Transform3D = _pivot.global_transform
	var arm: Vector3 = (_knuckles[side] as Vector3) * (GloveMesh.HALF_LEN - GloveMesh.RADIUS)
	# (His gloves too, past what the padding of the two of them takes up.)
	var his: Array = []
	var meets: Array = PUNCH_MEETS.duplicate()
	for s: String in ["lead", "rear"]:
		if float((opponent.get("_aim_w") as Dictionary).get(s, 0.0)) < 0.5: # (not the one he is hitting with)
			var g: Transform3D = (opponent.get("_parts")[s + "_glove"] as Node3D).global_transform
			var long: Vector3 = g.basis.y.normalized() * (GloveMesh.HALF_LEN - GloveMesh.RADIUS)
			his.append([g.origin - long, g.origin + long, GloveMesh.RADIUS * _scale_of(opponent) - PRESS_MAX * 1.3])
		else:
			meets.erase(s + "_fore") # (two arms on their way past each other)
			meets.erase(s + "_upper")
	# (The thumb stands out of the fist: as it is turned now.)
	var thumb: Vector3 = (_parts[side + "_glove"] as Node3D).transform.basis.orthonormalized() * (GLOVE_THUMB * Vector3(1.0 if side == "rear" else -1.0, 1, 1))
	var r: PackedFloat32Array = [GloveMesh.RADIUS * k, GloveMesh.RADIUS * k, GLOVE_THUMB_R * k]
	var w: PackedFloat32Array = [1.0, 1.0, 1.0]
	var shape: Callable = func(at: Vector3) -> Array:
		return [PackedVector3Array([xf * (at + arm), xf * (at - arm), xf * (at + thumb)]), r, w]
	# (Remembered in the body's space: the pivot turns a long way under a punch.)
	var got: Array = SolidContact.carry(opponent, _pivot.transform.affine_inverse() * (_solid[key] as Vector3) if _solid.has(key) else hand,
		_eased(key, hand), shape, xf.basis, meets, GLOVE_GIVES, sh, UPPER_ARM + FOREARM + GloveMesh.HAND - 0.004, Vector3.ZERO, his)
	var at: Vector3 = got[0]
	if got[1]:
		var here: Array = shape.call(at)
		strike_debug["on_him"] = float(SolidContact.deepest(opponent, here[0], here[1], ZONE_SKIN[zone])[0]) > -0.015 # (or on the glove he has in front of it)
	var goes: float = 0.0
	while goes < BRINGS_ON * lands and _touched != _strike_n: # (as in _solid_leg)
		var s: Array = shape.call(at)
		if float(SolidContact.deepest(opponent, s[0], s[1], ZONE_SKIN[zone])[0]) > 0.0:
			_touched = _strike_n if _outcome == OUT_HIT else -1
			strike_debug["on_him"] = true
			break
		var to: Vector3 = _pivot.to_local(_target_point(zone)[0] as Vector3) - at
		at = SolidContact.carry(opponent, at, at + to.normalized() * 0.015, shape, xf.basis, meets, GLOVE_GIVES, sh, UPPER_ARM + FOREARM + GloveMesh.HAND - 0.004, Vector3.ZERO, his)[0]
		goes += 0.015
	_solid[key] = _pivot.transform * at
	_solid[key + "_off"] = at - hand
	return at


## The same on a man who is already out: his head and chest as round balls, wherever they have sagged to by now.
## In small steps from where the glove was, so that a body shot goes round a hanging head and not through it.
func _limp_glove(key: String, sh: Vector3, hand: Vector3) -> Vector3:
	var at: Vector3 = _pivot.transform.affine_inverse() * (_solid[key] as Vector3) if _solid.has(key) else hand
	var in_way: Array = []
	for part: String in ["head", "chest"]:
		var r: float = (HEAD_RADIUS if part == "head" else RIBS_RADIUS) * _scale_of(opponent) / _scale_of(self)
		in_way.append([_pivot.to_local((opponent.call("part_node", part) as Node3D).global_position), r + GLOVE_RADIUS - AFTER_GIVES])
	var steps: int = clampi(ceili(at.distance_to(hand) / 0.03), 1, 24)
	var step: float = at.distance_to(hand) / steps
	for i: int in steps:
		at = at.move_toward(hand, step)
		for one: Array in in_way:
			var off: Vector3 = at - (one[0] as Vector3)
			if off.length() < float(one[1]):
				at = (one[0] as Vector3) + (off if off.length() > 0.001 else sh - at).normalized() * float(one[1])
	at = sh + (at - sh).limit_length(UPPER_ARM + FOREARM + GloveMesh.HAND - 0.004)
	_solid[key] = _pivot.transform * at
	_solid[key + "_off"] = at - hand
	return at


## Where the shin of a caught kick lies (world): in front of the catcher on the side it came in, as far as
## the kicker's leg reaches.
static func _hold_spot(catcher: Node3D, kicker: Node3D, kick_id: int) -> Vector3:
	var hand: float = -1.0 if MoveDB.catching_hand(kick_id) == MoveDB.LIMB_LEAD_HAND else 1.0
	var at: Vector3 = (catcher.get("_body") as Node3D).global_transform * (HOLD_AT * Vector3(hand, 1, 1))
	var kb: Transform3D = (kicker.get("_body") as Node3D).global_transform
	var hip: Vector3 = kb * (HIP_LEAD if int(MoveDB.get_move(kick_id)["limb"]) == MoveDB.LIMB_LEAD_LEG else HIP_REAR)
	return hip + (at - hip).limit_length(HOLD_LEG * kb.basis.get_scale().y)


## How much further the hip at `hip` must drop for a leg to reach `foot` without straightening
## past LEG_REACH_SHARE (negative: it could rise that much).
static func _drop_to_reach(hip: Vector3, foot: Vector3, share: float = LEG_REACH_SHARE) -> float:
	var r: float = (THIGH + SHIN) * share
	var d: Vector3 = foot - hip
	var flat2: float = d.x * d.x + d.z * d.z
	var down_ok: float = sqrt(maxf(r * r - flat2, 0.0))
	return (-d.y) - down_ok


## `foot` moved along the floor toward the hip just enough to be within LEG_REACH_SHARE of the
## leg's length (unchanged if it already is).
static func _pull_into_reach(hip: Vector3, foot: Vector3, share: float = LEG_REACH_SHARE) -> Vector3:
	var r: float = (THIGH + SHIN) * share
	var dy: float = foot.y - hip.y
	var flat: Vector2 = Vector2(foot.x - hip.x, foot.z - hip.z)
	var max_flat: float = sqrt(maxf(r * r - dy * dy, 0.0))
	if flat.length() <= max_flat:
		return foot
	flat = flat.normalized() * max_flat
	return Vector3(hip.x + flat.x, foot.y, hip.z + flat.y)


## How much a strike is pulled onto its target at strike-clock `sc`: from the end of the wind-up
## through the active frames, let go during the recovery.
static func _aim_weight(sc: float, kick: bool = false) -> float:
	# A leg is heavier and slower to redirect: kicks start homing in earlier so the foot is
	# there on the first active frame.
	var start: float = KICK_AIM_START if kick else AIM_START
	var full: float = KICK_AIM_FULL if kick else 1.0
	return smoothstep(start, full, sc) * (1.0 - smoothstep(2.0, AIM_END, sc))


## What the impact, or its absence, does to his turn: x = rad to add to it (the strike has it at `turn`, and had it at `at_impact` when it
## landed), y = 0..1 how far he is being carried on by a miss.
func _carry_on(id: int, mode: int, sc: float, turn: float, at_impact: float, delta: float) -> Vector2:
	var missed: bool = (mode == OUT_SHORT or mode == OUT_EVADE) and sc >= 0.9
	var way: float = signf(at_impact)
	if int(_through.get("n", -1)) != _strike_n:
		_through = {"n": _strike_n, "w": 0.0}
	_through["w"] = move_toward(float(_through["w"]), 1.0 if missed else 0.0, MISS_IN * delta)
	var from: float = 1.6 if mode == OUT_EVADE and MoveDB.is_kick(id) else 0.9 # (a kick over a head that has gone: past it first)
	var w: float = float(_through["w"]) * smoothstep(from, maxf(1.9, from + 0.5), sc) * (1.0 - smoothstep(2.0 if from < 1.0 else 2.2, 2.8, sc))
	var add: float = way * float(MISS_TURN.get(id, 0.0)) * w
	if _outcome == OUT_HIT or _outcome == OUT_BLOCK:
		# (A low kick is chopped through the leg: the hips go on over it while the shin lies on it.)
		var goes_on: float = HIT_TURN_ON if _low_style.is_empty() or _outcome == OUT_BLOCK or opponent.get("_block_kind") == GuardPoses.CHECK else LOW_TURN_ON + LOW_TURN_VARY * float(_low_style["on"])
		add -= way * maxf(0.0, (turn - at_impact) * way) * (1.0 - goes_on)
	return Vector2(add, w)


## 1 while a pulled strike is on its way home, easing off as he can strike again. 0 = nothing of the kind, or
## something else has hold of him (a hit, a guard he has up again).
func _feint_home(f: FighterState) -> float:
	if f.feint_lock <= 0 or f.move_id != MoveDB.NONE or f.hitstun > 0 or f.blockstun > 0 or f.blocking != 0:
		return 0.0
	return minf(1.0, float(f.feint_lock) / FEINT_EASE)


## Remembers what the sim decided about the current strike (hit, blocked, evaded or whiffed), as
## soon as it has decided. Reset when a new strike starts.
func _track_outcome(f: FighterState) -> void:
	if f.move_id == MoveDB.NONE:
		_outcome = OUT_PENDING
		_out_move = -1
		_out_frame = -1
		return
	if f.move_id != _out_move or f.move_frame < _out_frame:
		_outcome = OUT_PENDING
	_out_move = f.move_id
	_out_frame = f.move_frame
	if _outcome != OUT_PENDING or f.move_hit_done == 0:
		return
	var d: FighterState = _opp_state()
	if f.move_connected == 1:
		_outcome = OUT_BLOCK if d != null and d.blockstun > 0 and d.hitstun == 0 else OUT_HIT
	elif f.move_missed == HeadMove.CLEARED:
		_outcome = OUT_EVADE
	else:
		_outcome = OUT_SHORT


func _opp_state() -> FighterState:
	if opponent == null:
		return null
	return opponent.get("sim_state") as FighterState


## The frame of the strike that is drawn. Combo flow, tiredness and pain stretch or shrink the wind-up: its frames are
## spread over the ticks it really takes, so that they run straight on into the frames after it. (Counted any other way the
## strike went back by up to a frame just before it landed.)
static func _shown_frame(f: FighterState, m: Dictionary, alpha: float) -> float:
	if f.move_windup_pm != 1000 and f.move_frame < int(m["windup"]):
		return maxf(0.0, float(f.move_ticks) - 1.0 + alpha) * _wind_pace(f, m)
	return maxf(0.0, float(f.move_frame) - 1.0 + alpha)


## Move frames per tick right now: see _shown_frame.
static func _wind_pace(f: FighterState, m: Dictionary) -> float:
	var wu: int = int(m["windup"])
	if f.move_windup_pm == 1000 or f.move_frame >= wu:
		return 1.0
	return float(wu - 1) / float(maxi(1, ceili(float(wu * f.move_windup_pm) / 1000.0) - 1))


## What is drawn this frame: `f` as the sim has it, or him already going into the punch he has queued.
func _roll_on(f: FighterState, alpha: float, delta: float) -> FighterState:
	var ticks: float = delta * 60.0
	if f.move_id != _raw_id or f.move_ticks < _raw_ticks: # another strike (or none)
		_joined = {}
		if not _rolling.is_empty() and int(_rolling["id"]) == f.move_id and f.move_frame < int(MoveDB.get_move(f.move_id)["windup"]):
			var v: float = _rolling["v"]
			_joined = {"fr": float(_rolling["fr"]) + v * (ticks - alpha), "v": v}
		elif not _rolling.is_empty():
			_strike_ticks = 1 << 30 # something else came of it: carries on from wherever he is now
		_rolling = {}
		_home_t = 0.0
	_raw_id = f.move_id
	_raw_ticks = f.move_ticks
	if f.move_id == MoveDB.NONE or f.move_hit_done == 0:
		_home_t = 0.0
		return f
	_home_t += ticks
	var next: int = f.buffered_move
	var goes: bool = MoveDB.is_punch(f.move_id) and f.move_connected == 1 and next != MoveDB.NONE and MoveDB.is_punch(next) and f.buffer_frames > 0 \
		and f.hitstun == 0 and f.kd_timer == 0 and f.is_ko == 0
	if not goes:
		if not _rolling.is_empty(): # called off (the guard went up): his hands come home from there
			if _ko_n >= 0 and not _after.is_empty() and not bool(_after["done"]):
				_after["on"] = false # (too late for another one at a man who is out)
			_look.copy_from(f)
			_look.move_id = MoveDB.NONE
			return _look
		return f
	var fl: int = MoveDB.flow(f.move_id, next)
	if fl == MoveDB.FLOW_AWKWARD:
		return f
	var m: Dictionary = MoveDB.get_move(next)
	var wu: float = float(m["windup"])
	if _rolling.is_empty():
		var m0: Dictionary = MoveDB.get_move(f.move_id)
		var after: int = FightSim.punch_chain_after(f, fl, _ko_n >= 0)
		if after == FightSim.NEVER:
			return f
		var left: float = float(int(m0["windup"]) + int(m0["active"]) + after - f.move_frame) # until it can cut in
		if _home_t < 4.0:
			left += maxf(0.0, ROLL_FREEZE - _home_t) # (the impact freeze)
		if left > ROLL_MOST or _home_t < ROLL_HOLD:
			return f
		_strike_ticks = 1 << 30 # (also when it is the same punch again)
		var pm: int = FightSim._punch_chain_windup(next, fl, 0)
		_rolling = {"id": next, "fr": 0.0, "v": ROLL_EASY * (wu - 1.0) / maxf(4.0, left + ceilf(wu * float(pm) * 0.001) - 1.0), "pm": pm}
	else:
		_rolling["fr"] = minf(float(_rolling["fr"]) + float(_rolling["v"]) * ticks, wu * ROLL_AS_FAR)
	var o: FighterState = _opp_state()
	_look.copy_from(f)
	_look.move_id = next
	_look.move_frame = 0
	_look.move_ticks = 0
	_look.move_windup_pm = int(_rolling["pm"])
	_look.move_flow = fl
	_look.move_hit_done = 0
	_look.move_connected = 0
	_look.move_missed = 0
	_look.move_feint = 0
	_look.move_way = GuardCover.STOPPED
	_look.move_step = 0
	_look.move_aim_x = o.seen_x if o != null else 0
	_look.move_aim_y = o.seen_y if o != null else 0
	return _look


## _shown_frame, for a punch he has rolled into: from how far along it already was, up to the same place at the same time.
func _drawn_frame(f: FighterState, m: Dictionary, alpha: float) -> float:
	if f == _look:
		return float(_rolling["fr"]) if not _rolling.is_empty() else 0.0
	if _joined.is_empty() or f.move_frame >= int(m["windup"]):
		return _shown_frame(f, m, alpha)
	return _join_at(f, m, (maxf(0.0, float(f.move_ticks) - 1.0 + alpha)))


func _drawn_pace(f: FighterState, m: Dictionary, alpha: float) -> float:
	if f == _look:
		return float(_rolling["v"]) if not _rolling.is_empty() else 1.0
	if _joined.is_empty() or f.move_frame >= int(m["windup"]):
		return _wind_pace(f, m)
	var t: float = maxf(0.0, float(f.move_ticks) - 1.0 + alpha)
	return maxf(0.1, _join_at(f, m, t + 0.5) - _join_at(f, m, t - 0.5))


## `t`: ticks since the sim started it. Leaves at the speed it came in with, and runs into the contact frames at theirs.
func _join_at(f: FighterState, m: Dictionary, t: float) -> float:
	var wu: float = float(m["windup"])
	var all: float = maxf(1.0, ceilf(wu * float(f.move_windup_pm) * 0.001) - 1.0)
	var y: float = clampf(t / all, -0.2, 1.0)
	var from: float = _joined["fr"]
	return from * (2.0 * y * y * y - 3.0 * y * y + 1.0) + float(_joined["v"]) * all * (y * y * y - 2.0 * y * y + y) \
		+ (wu - 1.0) * (3.0 * y * y - 2.0 * y * y * y) + ROLL_ARRIVES * all * (y * y * y - y * y) + maxf(0.0, t - all)


## What the current strike will do, for the look: {"mode": OUT_*, "shortfall": metres it falls
## short, "impact_dist": centre distance expected at impact (m)}. `fm` is the move's fractional
## frame. Uses the sim's answer once there is one, otherwise predicts it from the sim state the
## same way FightSim._check_hit decides (range incl. the lunge still to come, head movement on
## the impact frame, the right guard).
func _strike_plan(f: FighterState, m: Dictionary, fm: float) -> Dictionary:
	var d: FighterState = _opp_state()
	var range_mm: float = float(m["range_mm"])
	if d == null:
		return {"mode": OUT_HIT, "shortfall": 0.0, "impact_dist": range_mm * 0.001, "way": GuardCover.STOPPED}
	var wu: float = float(m["windup"])
	# Knockback still to slide out (FightSim moves it over the next frames) counts: during an impact
	# freeze two fighters can be in range on paper while the push is about to separate them.
	var dist: float = Vector2(float(d.pos_x - f.pos_x), float(d.pos_y - f.pos_y)).length()
	# The wind-up in sim ticks (combo flow / fatigue stretch it) and the step-in still to come,
	# worked out exactly as FightSim._phase_movement applies it (integer mm per tick).
	var wind_ticks: int = maxi(1, int(wu) * f.move_windup_pm / 1000)
	var lunge_left: float = 0.0
	var to_go: int = maxi(0, wind_ticks - f.move_ticks) if f.move_frame < int(wu) and f.hitstun == 0 else 0
	if HeadMove.walks_in(f):
		lunge_left = float(HeadMove.step_in(f)[0] * to_go)
		if f.move_surge == 1: # (walking on through his push kick until it is there)
			# He moves twice more between the end of the wind-up and the first tick it can land in, and goes on while it still can:
			# just out of reach at first, he is there a frame or two later.
			var a_tick: float = roundf(float(f.vel_fwd) / float(Cfg.VEL_SCALE))
			var ticks: int = maxi(0, wind_ticks + 2 - f.move_ticks) if _outcome == OUT_PENDING and f.hitstun == 0 else 0
			var late: int = maxi(0, wind_ticks + int(m["active"]) + 1 - f.move_ticks) if ticks > 0 or _outcome == OUT_PENDING else 0
			lunge_left += a_tick * ticks
			var lacks: float = float(HeadMove.between(f, d, int(dist - lunge_left), to_go) - HeadMove.reach_of(f, f.move_id))
			if lacks > 0.0 and late > ticks and lacks <= a_tick * (late - ticks):
				lunge_left += ceilf(lacks / a_tick) * a_tick
	# (Planted, his body makes the step-in without his feet; and the other man may be in over his own.)
	var impact: float = float(HeadMove.between(f, d, int(maxf(dist - lunge_left, float(Cfg.MIN_SEPARATION_MM))), to_go))
	var plan: Dictionary = {"mode": OUT_HIT, "shortfall": 0.0, "impact_dist": impact * 0.001, "into": false, "surge": f.move_surge != 0, "way": f.move_way}
	var mode: int = _outcome
	range_mm = float(HeadMove.reach_of(f, f.move_id))
	# Head movement, asked the way the sim will: his head as it will be then, against where this was thrown.
	var to_impact: int = maxi(0, wind_ticks + 1 - f.move_ticks) if mode == OUT_PENDING else 0
	# (One more than that: in the frame that decides it, his head moves first and is looked at after.)
	var then: Array[int] = HeadMove.predict(d, to_impact + 1 if mode == OUT_PENDING else 0)
	var res: int = HeadMove.outcome(f.move_id, int(impact), int(range_mm), f.move_aim_x, f.move_aim_y, then[0], then[1], d, f)
	var lean: float = float(HeadMove.lean_mm(then[1])) if int(m["zone"]) == MoveDB.ZONE_HEAD else 0.0
	var away: float = float(HeadMove.kicked_away(f.move_id, int(impact), int(range_mm), d, to_impact)) # (his own kick takes him back)
	plan["head"] = Vector3(then[0], then[1], 0) * 0.001
	plan["aim"] = Vector3(f.move_aim_x, f.move_aim_y, 0) * 0.001
	plan["into"] = res == HeadMove.INTO
	if MoveDB.is_knee(f.move_id):
		if _outcome == OUT_PENDING:
			_knee_head = _strike_n if res == HeadMove.INTO else -1
			if float(fm) <= 1.0:
				_knee_give = 0.0
		plan["into"] = _knee_head == _strike_n # (once it has landed he is on his way up again: it stays on the face)
	if mode == OUT_PENDING:
		var zone: int = int(m["zone"])
		if (impact > range_mm and not (MoveDB.is_knee(f.move_id) and res == HeadMove.INTO)) or res == HeadMove.PULLED or away > 0.0:
			mode = OUT_SHORT
		elif res == HeadMove.CLEARED:
			mode = OUT_EVADE
		elif res == HeadMove.INTO:
			mode = OUT_BLOCK if MoveDB.is_knee(f.move_id) and d.blocking == 1 and d.guard_broken == 0 else OUT_HIT
		elif MoveDB.is_push(f.move_id):
			mode = OUT_HIT
		elif d.blocking != 0 and d.guard_broken == 0 and not MoveDB.is_leg_kick(f.move_id):
			plan["way"] = GuardCover.way(d, f.move_id, zone, to_impact)
			mode = OUT_BLOCK if int(plan["way"]) == GuardCover.STOPPED else OUT_HIT
		else:
			mode = OUT_HIT
	plan["mode"] = mode
	if mode == OUT_SHORT:
		# Capped: far out of range the strike just runs out of reach; pulling a leg back further
		# than this folds the knee the wrong way (check_joints, knee at 1.8 m).
		plan["shortfall"] = minf(maxf(impact + lean - range_mm, away) * 0.001, SHORT_MAX) + SHORT_MARGIN + (SHORT_HOOK if f.move_id == MoveDB.REAR_HOOK else 0.0)
	if _after_strike(f):
		_after_plan(int(m["zone"]), plan)
	return plan


## The step-in a planted strike makes without his feet (HeadMove.press): the hips go in over the front foot as it is thrown and
## come back as the hand or leg does. It is there by the time the strike is, whatever the one before it left.
func _press_over(f: FighterState, down: bool, alpha: float, delta: float) -> void:
	var want: float = 0.0
	if not down and f.move_id != MoveDB.NONE and not (f == _look):
		var o: FighterState = _opp_state()
		var there: bool = o != null and o.kd_timer == 0 and o.is_ko == 0
		if not there: # (at a man going down his feet go in: FightSim._follow_punches. Only back from the one that put him there.)
			want = minf(_over_feet, float(HeadMove.press(f)) * 0.001 / _scale_of(self)) if f.move_hit_done == 1 else 0.0
		else:
			want = float(HeadMove.press(f)) * 0.001 / _scale_of(self)
			if f.move_frame < int(MoveDB.get_move(f.move_id)["windup"]) and not HeadMove.walks_in(f):
				want = lerpf(float(maxi(0, HeadMove.press(f, -1))) * 0.001 / _scale_of(self), want, alpha)
				# (Out of another strike he is in over them already: from there.)
				want = maxf(want, minf(_over_feet, float(HeadMove.press(f, 99)) * 0.001 / _scale_of(self)))
			if o != null:
				want = minf(want, maxf(0.0, (_apart() - float(Cfg.MIN_SEPARATION_MM) * 0.001) / _scale_of(self)))
	elif f == _look:
		want = _over_feet
	var was: float = _over_feet
	_over_feet = 0.0 if down else move_toward(_over_feet, want, (OVER_IN if want > _over_feet else OVER_BACK) * delta)
	var trails: Dictionary = _feet["rear"]
	if _over_feet > maxf(was, OVER_TRAIL) and MoveDB.is_punch(f.move_id) and float(trails["t"]) < 0.0 and absi(f.vel_side) < Cfg.PLANT_SPEED:
		# (Far in, the back leg would run out: that foot comes along on its toes from the start, not all at once at the end.)
		trails["planted"] = (trails["planted"] as Vector3) - global_transform.basis.z * (_over_feet - maxf(was, OVER_TRAIL)) * OVER_TRAILS * _scale_of(self)


## Is this one of the punches he throws at a man who is already out?
func _after_strike(f: FighterState) -> bool:
	return _ko_n >= 0 and _strike_n > _ko_n and f.move_id != MoveDB.NONE and MoveDB.is_punch(f.move_id) and bool(opponent.call("is_ragdolled"))


## Where it goes and whether it gets there: head or chest, whichever of them is still up where a fist can get at it.
## Decided until it lands; one that can't get there stops short of him.
func _after_plan(zone: int, plan: Dictionary) -> void:
	var side: String = "lead" if int(MoveDB.get_move(_out_move)["limb"]) == MoveDB.LIMB_LEAD_HAND else "rear"
	if int(_after.get("n", -1)) != _strike_n:
		_after = {"n": _strike_n, "part": "head" if zone == MoveDB.ZONE_HEAD else "chest", "on": false, "done": false, "off": 0.0}
		opponent.call("let_arms_through")
	if _outcome == OUT_PENDING:
		var got: Array = _after_best(side, _after["part"])
		var best: float = got[1]
		_after["part"] = got[0]
		_after["on"] = best < (AFTER_REACH if _after_ticks() > 2.0 else AFTER_REACH_LAST)
		_after["off"] = best
	plan["zone"] = MoveDB.ZONE_HEAD if _after["part"] == "head" else MoveDB.ZONE_BODY
	plan["way"] = GuardCover.STOPPED
	plan["mode"] = OUT_HIT if bool(_after["on"]) else OUT_SHORT
	plan["shortfall"] = 0.0 if bool(_after["on"]) else minf(float(_after["off"]), SHORT_MAX) + SHORT_MARGIN + 0.1


## The part of him that hand can get at, and how much it lacks (m). It stays with `first` unless that is plainly out of reach.
func _after_best(side: String, first: String) -> Array:
	var from: Vector3 = _pivot.global_transform * (SHOULDER_LEAD if side == "lead" else SHOULDER_REAR)
	var arm: float = (UPPER_ARM + FOREARM + GloveMesh.HAND) * _scale_of(self)
	var best: float = INF
	var goes_for: String = first
	for part: String in [first, "chest" if first == "head" else "head"]:
		var at: Vector3 = _after_where(part)
		var over: float = maxf(0.0, from.distance_to(at) - (HEAD_RADIUS if part == "head" else RIBS_RADIUS) - arm) \
			+ maxf(0.0, AFTER_LOWEST - at.y) * 4.0
		if over < best - 0.08:
			best = over
			goes_for = part
	return [goes_for, best]


## A punch at a man who has gone down out of its reach: he sees that and keeps his hands home instead of hitting the air.
## Can come at any moment before it is there, and holds for the rest of that punch.
func _after_held(f: FighterState, drawn: FighterState) -> bool:
	if f.move_id != _held_id or f.move_ticks < _held_ticks:
		_held = false
	_held_id = f.move_id
	_held_ticks = f.move_ticks
	if _ko_n < 0 or drawn.move_id == MoveDB.NONE or not MoveDB.is_punch(drawn.move_id) or not bool(opponent.call("is_ragdolled")):
		return false
	if _held or drawn.move_hit_done == 1 or (_strike_n <= _ko_n and f.move_hit_done == 1 and drawn == f): # (the last is the knockout itself)
		return _held
	var m: Dictionary = MoveDB.get_move(drawn.move_id)
	var lacks: float = _after_best("lead" if int(m["limb"]) == MoveDB.LIMB_LEAD_HAND else "rear", "head" if int(m["zone"]) == MoveDB.ZONE_HEAD else "chest")[1]
	lacks -= clampf(AFTER_IN - _after_in.length(), 0.0, AFTER_IN_SPEED * _after_ticks() / 60.0) # (he goes in after him meanwhile)
	if lacks > AFTER_HOLD:
		if not _after.is_empty() and not bool(_after["done"]): # (one that is done got there: that was the punch before)
			_after["on"] = false
		if drawn != f:
			return true # (only rolling into it: looked at again when it starts)
		_held = true
	return _held


## Ticks until the punch on its way at him is there.
func _after_ticks() -> float:
	if sim_state.move_id == MoveDB.NONE or sim_state.move_hit_done == 1:
		return 6.0 if not _rolling.is_empty() else 0.0
	return maxf(0.0, float(int(MoveDB.get_move(sim_state.move_id)["windup"]) * sim_state.move_windup_pm) * 0.001 + 1.0 - float(sim_state.move_ticks))


## Where that part of him will be when it is: he is falling.
func _after_where(part: String) -> Vector3:
	var node: Node3D = opponent.call("part_node", part)
	var t: float = minf(_after_ticks(), 8.0) / 60.0
	var v: Vector3 = (node as RigidBody3D).linear_velocity if node is RigidBody3D else Vector3.ZERO
	return node.global_position + v * t + Vector3.DOWN * 2.5 * t * t


## How far he can go in that way before their hips meet.
func _after_room(world_pos: Vector3, way: Vector3) -> float:
	var hips: Vector3 = (opponent.call("part_node", "pelvis") as Node3D).global_position
	return (hips - world_pos).dot(way.normalized()) - AFTER_HIPS * _scale_of(self)

## He goes with the man he is hitting: turns to where that one is by now, in after him and down over him.
func _after_moves(delta: float, world_pos: Vector3) -> void:
	var hitting: bool = _strike_n > _ko_n and sim_state.move_id != MoveDB.NONE and not _held and bool(opponent.call("is_ragdolled"))
	var bend: float = 0.0
	if hitting:
		var at: Vector3 = _after_where(_after.get("part", "head"))
		var to: Vector3 = (at - world_pos) * Vector3(1, 0, 1)
		if at.y > AFTER_LOWEST * 0.8:
			bend = clampf((SHOULDER_UP * _scale_of(self) - at.y) * 1.3, 0.0, AFTER_BEND)
			var want: Vector3 = to.normalized() * clampf(minf(to.length() - AFTER_STANDS * _scale_of(self), _after_room(world_pos, to)), 0.0, AFTER_IN)
			if want.length() > _after_in.length():
				_after_in = _after_in.move_toward(want, AFTER_IN_SPEED * delta)
	# A man who sags on the spot comes at him hips first: he gives way instead of standing in him.
	if _strike_n > _ko_n and bool(opponent.call("is_ragdolled")):
		var hips: Vector3 = (opponent.call("part_node", "pelvis") as Node3D).global_position
		var from: Vector3 = (world_pos - hips) * Vector3(1, 0, 1)
		var gap: float = (from + _after_in).length()
		# (Once he is done he clears out half a step, or that one folds up over his front knee.)
		var room: float = (AFTER_HIPS if hitting else AFTER_CLEAR) * _scale_of(self)
		if (opponent.call("part_node", "head") as Node3D).global_position.y > AFTER_LOWEST and gap < room and from.length() > 0.05:
			var back: Vector3 = _after_in.move_toward(_after_in + from.normalized() * (room - gap), AFTER_BACK_SPEED * delta).limit_length(AFTER_IN if hitting else AFTER_OUT)
			var at_x: int = int((world_pos.x + back.x) * 1000.0)
			var at_y: int = int((world_pos.z + back.z) * 1000.0)
			if Cage.gap(at_x, at_y) >= mini(AFTER_FENCE_MM, Cage.gap(int(world_pos.x * 1000.0), int(world_pos.z * 1000.0))): # (not into the fence)
				_after_in = back
	# Not with his face into him: as near as that, he bends no further and comes up a little.
	if bend > 0.0:
		var face: float = _after_face()
		if face < AFTER_FACE:
			bend = clampf(_after_bend - (AFTER_FACE - face) * 4.0, 0.0, bend)
	_after_bend = lerpf(_after_bend, bend, 1.0 - exp(-(16.0 if bend > _after_bend else 3.5) * delta))
	if bool(opponent.call("is_ragdolled")):
		_after_look = move_toward(_after_look, 1.0, (AFTER_LOOK_HIT_PER_S if hitting else AFTER_LOOK_PER_S) * delta)


## Room (m) between his head and the head or chest of the man he is bent over.
func _after_face() -> float:
	var mine: Vector3 = part_node("head").global_position
	var room: float = INF
	for part: String in ["head", "chest"]:
		room = minf(room, mine.distance_to((opponent.call("part_node", part) as Node3D).global_position)
			- HEAD_RADIUS * _scale_of(self) - (HEAD_RADIUS if part == "head" else RIBS_RADIUS) * _scale_of(opponent))
	return room


## The glove is on him: he gives where it lands, as much as a limp man would.
func _after_lands(f: FighterState) -> void:
	if _after.is_empty() or int(_after["n"]) != _strike_n or bool(_after["done"]) or _outcome != OUT_HIT or not _after_strike(f):
		return
	if not bool(_after["on"]) or f.move_frame > int(MoveDB.get_move(f.move_id)["windup"]) + int(MoveDB.get_move(f.move_id)["active"]) + 1:
		_after["done"] = true
		_after["on"] = false # he went down out of its way
		return
	var side: String = "lead" if int(MoveDB.get_move(f.move_id)["limb"]) == MoveDB.LIMB_LEAD_HAND else "rear"
	var glove: Vector3 = part_node(side + "_glove").global_position
	var at: Vector3 = (opponent.call("part_node", _after["part"]) as Node3D).global_position
	var gap: float = glove.distance_to(at) - (HEAD_RADIUS if _after["part"] == "head" else RIBS_RADIUS) * _scale_of(opponent) - GLOVE_RADIUS * _scale_of(self)
	if gap > AFTER_TOUCH:
		return
	_after["done"] = true
	var way: Vector3 = (_part_vel.get(side + "_fore", Vector3.ZERO) as Vector3)
	if way.length() < 0.5:
		way = at - glove
	opponent.call("after_blow", _after["part"], glove.lerp(at, 0.5), way.normalized(), float(MoveDB.get_move(f.move_id)["damage"]))


## Did the last of them get there? (For the camera.)
func after_landed() -> bool:
	return not _held and not _after.is_empty() and bool(_after["on"])


## The other man is still punching: his arms go by their own rules (after_blow), not as bars that sweep him aside.
## Nor do his head and chest, bent over him: a body nothing can stop threw him off at 9 m/s (_after_face keeps them apart).
func let_arms_through() -> void:
	if _ragdoll == null or opponent == null:
		return
	var limbs: Dictionary = opponent.get("_limb_colliders")
	for part: String in limbs:
		if part in ["head", "chest"] or part.ends_with("_upper") or part.ends_with("_fore") or part.ends_with("_glove"):
			for mine: String in _rag_bodies:
				if [_rag_bodies[mine], limbs[part]] not in _pending_pairs:
					(_rag_bodies[mine] as RigidBody3D).add_collision_exception_with(limbs[part])
					_pending_pairs.append([_rag_bodies[mine], limbs[part]])
	_arm_in = AFTER_ARM_IN


## Hit when he is already out: nobody is holding him together, so the part it lands on goes, and the rest follows.
func after_blow(part: String, at: Vector3, way: Vector3, damage: float) -> void:
	if _ragdoll == null or not _rag_bodies.has(part):
		return
	var rb: RigidBody3D = _rag_bodies[part]
	var hard: float = clampf(damage / 60.0, 0.5, 1.4) * (0.45 if sim_state != null and sim_state.ko_stumble > 0 else 1.0)
	var goes: float = (AFTER_HEAD_GOES if part == "head" else AFTER_BODY_GOES) * hard
	goes = clampf(goes - maxf(0.0, rb.linear_velocity.dot(way)) * 0.5, 0.0, goes) # (not on and on: he is going that way already)
	rb.apply_impulse(way * goes * rb.mass, at - rb.global_position)
	if part == "head":
		var chest: RigidBody3D = _rag_bodies["chest"]
		chest.apply_central_impulse(way * goes * 0.12 * chest.mass)


## Where the head would be with the sim's head at `h` (world): an evaded strike goes through where it
## was thrown at.
func head_line_world(h: Vector3 = Vector3.ZERO) -> Vector3:
	return _body.global_transform * (Vector3(0, HIP_Y - _hip_drop, 0) + HEAD_IN_PIVOT + _slip_reach(h))


## How far (world) the head still has to go to be where the sim will have it at `h`.
func head_to_come(h: Vector3) -> Vector3:
	return _body.global_transform.basis * (_slip_reach(h) - _slip_reach(_slip.get("h", Vector3.ZERO)))


## The point a strike lands on for its plan (world) and that surface's radius. Once it has landed that is
## the place where it met him: the limb stays on him for a few centimetres, finishes its own movement
## and goes home; it does not chase what it has just knocked away. (A shin sliding off a forearm into the ribs is still on its way.)
func _plan_target(zone: int, plan: Dictionary, striking_from: Vector3, striking_kick: bool = false) -> Array:
	var live: Array = _plan_target_live(zone, plan, striking_from, striking_kick)
	var mode: int = int(plan["mode"])
	if _outcome == OUT_PENDING or (mode != OUT_HIT and mode != OUT_BLOCK) or int(plan["way"]) == GuardCover.PARTIAL:
		return live
	if int(_met.get("n", -1)) != _strike_n:
		_met = {"n": _strike_n, "at": live[0], "r": live[1]}
	return [(_met["at"] as Vector3) + ((live[0] as Vector3) - (_met["at"] as Vector3)).limit_length(STAYS_ON_RIBS if striking_kick and zone == MoveDB.ZONE_BODY and mode == OUT_HIT else STAYS_ON), _met["r"]]


func _plan_target_live(zone: int, plan: Dictionary, striking_from: Vector3, striking_kick: bool = false) -> Array:
	var mode: int = int(plan["mode"])
	if mode == OUT_EVADE:
		var line: Vector3 = opponent.call("head_line_world", plan["aim"])
		line.y += EVADE_DIP_OVER * maxf(0.0, (plan["head"] as Vector3).y) # a dipped head goes under it
		if striking_kick and (plan["head"] as Vector3).y > 0.2:
			# A ducked head drops toward the kicker, into the slope of the shin: kick over it.
			line.y += EVADE_KICK_OVER
		# Through the spot the head left - but never through the head itself: a shallow slip leaves
		# the head near that spot, so the strike passes beside it, on the side away from the head.
		var head: Vector3 = (opponent.get("_parts")["head"] as Node3D).global_position
		var away: Vector3 = line - head
		var clear: float = HEAD_RADIUS + GLOVE_RADIUS + EVADE_CLEAR
		if away.length() < clear:
			var dir_a: Vector3 = away.normalized() if away.length() > 0.01 else Vector3.UP
			line = head + dir_a * clear
		return [line, 0.0]
	if zone == MoveDB.ZONE_LEGS and (mode == OUT_BLOCK or mode == OUT_HIT) and not opponent.call("is_ragdolled"):
		# From his thigh over to his shin as that comes up in its way. (Not whatever his guard says: with the hands low and
		# the shin still up that was a glove, and the low kick went up to his chest after it.)
		var thigh: Array = _target_point(zone)
		var shin: Array = opponent.call("check_contact")
		var up: float = _shin_is_up()
		return [(thigh[0] as Vector3).lerp(shin[0], up), lerpf(thigh[1], shin[1], up)]
	if mode == OUT_BLOCK and zone != MoveDB.ZONE_LEGS:
		return opponent.call("block_contact", striking_from)
	var tp: Array = _target_point(zone)
	if zone == MoveDB.ZONE_HEAD and plan.has("head") and not opponent.call("is_ragdolled"):
		# The head is moving: aim where it will be at impact, or the glove arrives late.
		tp[0] = (tp[0] as Vector3) + (opponent.call("head_to_come", plan["head"]) as Vector3)
	if zone == MoveDB.ZONE_BODY and mode == OUT_HIT and striking_kick and not opponent.call("is_ragdolled"):
		# A guard that didn't stop it: in under the arm, round behind it, or off the forearm into the ribs.
		var back: Basis = (opponent.get("_parts")["chest"] as Node3D).global_transform.basis.orthonormalized()
		match int(plan["way"]):
			GuardCover.UNDER:
				tp[0] = (tp[0] as Vector3) - back.y * RIBS_UNDER
			GuardCover.AROUND:
				# (A thicker leg than his own needs more room under that arm.)
				var thicker: float = maxf(0.0, _body.scale.x / (opponent.get("_body") as Node3D).scale.x - 1.0)
				tp[0] = (tp[0] as Vector3) - back.y * RIBS_UNDER * (0.4 + 1.2 * thicker) + back.z * RIBS_BEHIND
			GuardCover.PARTIAL:
				tp[0] = (tp[0] as Vector3) - back.y * RIBS_UNDER * 0.5 # (once it is past the arm, see _kick_aim)
	return tp


## Which guard or block he is in right now. Follows the strike on its way to him, stays through the impact and
## a moment after it, then goes back to the plain guard.
func _update_block(f: FighterState, down: bool, delta: float) -> void:
	_block_give *= exp(-(BODY_GIVE_FADE if GuardPoses.is_body(_block_kind) else GIVE_FADE) * delta)
	if _block_give < 0.01:
		_block_give = 0.0
	_slid = minf(1.0, _slid + delta / SLIDES_IN) if f.move_hit_done == 1 and f.move_way == GuardCover.PARTIAL else 0.0
	_beaten = 0.0 if down or f.move_id != MoveDB.NONE else maxf(0.0, _beaten - delta)
	_brush *= exp(-BRUSH_FADE * delta)
	if f.blocking == 2 or _beaten <= 0.0:
		_arms_low = float(f.arms_low) * 0.001
		for s: int in 2:
			_arms_open["lead" if s == GuardCover.LEAD else "rear"] = float(GuardCover.open(f, s)) * 0.001
	if _beaten > 0.0 and _block_kind != GuardPoses.NONE:
		return # it caught him like this
	var guard: int = 0 if down or f.guard_broken > 0 else f.blocking
	if guard == 0:
		_block_kind = GuardPoses.NONE
		_block_hold = 0.0
		return
	var id: int = GuardPoses.coming(_opp_state(), f)
	var kind: int = guard
	if id != MoveDB.NONE and f.move_id == MoveDB.NONE:
		kind = GuardPoses.block_for(guard, id, opponent.get("_knee_head") == opponent.get("_strike_n"))
		if GuardPoses.is_late(kind) and GuardPoses.ticks_left(_opp_state(), f) > GuardPoses.LATE_TICKS:
			kind = guard
	if GuardPoses.is_answer(kind):
		_block_kind = kind
		_block_arm = "lead" if kind == GuardPoses.CHECK else GuardPoses.near_side(id) # (it is always the lead shin)
		_block_hold = CHECK_HOLD if kind == GuardPoses.CHECK else BODY_HOLD if GuardPoses.is_body(kind) else BLOCK_HOLD
		if kind == GuardPoses.CHECK and _check_w <= 0.0:
			_check_in = 1.0 if id == MoveDB.LEAD_LEG_KICK else 0.0
		return
	if f.blockstun == 0:
		_block_hold -= delta
	if _block_hold <= 0.0 or f.move_id != MoveDB.NONE or GuardPoses.guard_of(_block_kind) != guard:
		_uncross = _block_kind == GuardPoses.CROSS
		_block_kind = guard


## A low guard as the sim has it: arms still on their way down are still up, one that is off his ribs is off them.
func _arms_where_they_are(block: Dictionary) -> void:
	var up: Dictionary = GuardPoses.pose(GuardPoses.HIGH, _block_arm, _apart())
	var low: float = smoothstep(0.0, 0.62, _arms_low)
	for side: String in ["lead", "rear"]:
		var out: float = pow(float(_arms_open[side]), 1.5) + (_brush if side == _block_arm else 0.0)
		var s: float = 1.0 if side == "rear" else -1.0
		block[side] = (up[side] as Vector3).lerp(block[side], low) + GuardPoses.OPEN_ARM * Vector3(s, 1, 1) * out
		block[side + "_elbow"] = (up[side + "_elbow"] as Vector3).lerp(block[side + "_elbow"], low) + Vector3(-0.2 * s, 0.2, -0.8) * out


## A round kick that got to his ribs is still there when he folds over it: his arm comes down onto the leg and is
## shoved up by it, never through it. Returns [how much further the hand goes, where the elbow points] (pivot space).
func _over_the_leg(side: String, sh: Vector3, hand: Vector3, pole: Vector3, delta: float) -> Array:
	var o: FighterState = _opp_state()
	var knee_in: bool = o != null and o.move_id != MoveDB.NONE and MoveDB.is_knee(o.move_id)
	var on: bool = o != null and (MoveDB.is_body_round(o.move_id) or knee_in) and o.move_hit_done == 1 and o.move_connected == 1 \
		and o.caught_leg == 0 and int(opponent.get("_outcome")) != OUT_BLOCK and sim_state.move_id == MoveDB.NONE
	var arm: Array[Vector3] = _ik(sh, hand, UPPER_ARM, FOREARM + GloveMesh.HAND, pole)
	var goal: float = 0.0
	var keep: float = OVER_LEG if opponent == null else OVER_LEG * (opponent.get("_body") as Node3D).scale.x / _body.scale.x # (how thick that leg is, in his own scale)
	var out: float = -1.0 if side == "lead" else 1.0
	var up: Vector3 = _pivot.global_transform.basis.inverse() * Vector3.UP
	up = up.normalized()
	if on:
		_ride_hand = 1.0 if o.move_way != GuardCover.STOPPED else HAND_STAYS
		var key: String = ("lead" if int(MoveDB.get_move(o.move_id)["limb"]) == MoveDB.LIMB_LEAD_LEG else "rear") + "_leg"
		var leg: Array = (opponent.get("ik_debug") as Dictionary).get(key, [])
		if leg.size() == 3:
			var space: Node3D = opponent.get("_body")
			var knee: Vector3 = _pivot.to_local(space.to_global(leg[1]))
			var foot: Vector3 = _pivot.to_local(space.to_global(leg[2]))
			var near: float = INF
			var at: Vector3 = foot
			for bone: Array in [[sh, arm[0]], [arm[0], hand]]:
				for his: Array in [[knee, foot], [_pivot.to_local(space.to_global(leg[0])), knee]].slice(0, 2 if knee_in else 1): # (a knee: the thigh behind it too)
					var q: PackedVector3Array = Geometry3D.get_closest_points_between_segments(bone[0], bone[1], his[0], his[1])
					if q[0].distance_to(q[1]) < near:
						near = q[0].distance_to(q[1])
						at = q[1]
			var w: float = 1.0 - smoothstep(keep, keep + OVER_LEG_FROM, near)
			if float(_riding[side]) == 0.0 and near < keep + OVER_LEG_FROM:
				# (Round this arm, the leg came in behind it: it is on the outside. Otherwise by where the elbow is.)
				var outside: bool = (arm[0].x - at.x) * out > 0.0 and o.move_way != GuardCover.PARTIAL
				_riding[side] = 1.0 if outside or (o.move_way == GuardCover.AROUND and side == GuardPoses.near_side(o.move_id)) else -1.0
			if near < keep or float(_ride[side]) > 0.3 or o.move_way == GuardCover.PARTIAL:
				w = 1.0
			elif o.move_way == GuardCover.AROUND and side == GuardPoses.near_side(o.move_id):
				w = 1.0 # (the leg came in behind this one: it is on it already)
			goal = clampf(((at - arm[0]).dot(up) + keep) * w, 0.0, OVER_LEG_MAX)
	else:
		if float(_ride[side]) <= 0.0:
			_riding[side] = 0.0
	# The elbow goes up round the shoulder and out to its own side, the forearm goes with it.
	var e: Vector3 = arm[0] - sh
	var hangs: float = acos(clampf(-e.dot(up) / UPPER_ARM, -1.0, 1.0))
	goal = maxf(0.0, acos(clampf(-(e.dot(up) + goal) / UPPER_ARM, -0.3, 1.0)) - hangs)
	_ride[side] = move_toward(float(_ride[side]), goal, ((ARM_GIVES if on and o.move_way == GuardCover.PARTIAL else OVER_LEG_UP) if goal > float(_ride[side]) else OVER_LEG_DOWN) * delta)
	var lift: float = _ride[side]
	if lift < 0.001:
		return [Vector3.ZERO, pole]
	var flat: Vector3 = e - up * e.dot(up) + (Vector3(out * 0.12, 0.0, 0.0) if float(_riding[side]) >= 0.0 else Vector3(-out * 0.12, 0.0, 0.1)) * minf(1.0, lift)
	flat -= up * flat.dot(up)
	if float(_riding[side]) >= 0.0:
		# (Folded over the leg his elbow hangs right under the shoulder, or behind it: up it still goes in front of him.)
		var ahead: Vector3 = _pivot.transform.basis.inverse() * Vector3.FORWARD
		ahead = (ahead - up * ahead.dot(up)).normalized()
		flat += ahead * maxf(0.0, ELBOW_AHEAD - flat.dot(ahead)) * minf(1.0, lift)
	flat = flat.normalized()
	var elbow: Vector3 = sh - up * cos(hangs + lift) * UPPER_ARM + flat * sin(hangs + lift) * UPPER_ARM
	var moved: Vector3 = elbow - arm[0]
	if _ride_hand == 1.0:
		return [moved, (elbow - sh.lerp(hand + moved, 0.5)).normalized()]
	# His arm stopped it: the hand is up by his head, and goes mostly up with the elbow. Never into the head: that
	# would throw it out on whichever side is nearer, across his face as often as not. In front of the face instead.
	var lifted: Vector3 = up * moved.dot(up)
	moved = lifted * _ride_hand + (moved - lifted) * 0.25
	var hb: Basis = _head_pivot.transform.basis
	var head: Vector3 = _head_pivot.position + hb * Vector3(0, 0.16, -0.01)
	for _i: int in 5:
		var inside: float = _push_out(hand + moved, _knuckles[side], head - hb.y * 0.03, head + hb.y * 0.03, HEAD_RADIUS + 0.004).length()
		if inside < 0.001:
			break
		moved.z -= inside
	# Nor folded onto his own shoulder, where the elbow has no side to be on: the fist stays this far in front of it.
	var fold: Vector3 = hand + moved - sh
	var room: float = FOLDED * FOLDED - fold.x * fold.x - fold.y * fold.y
	if room > 0.0:
		moved.z = minf(moved.z, sh.z - hand.z - sqrt(room))
	# The elbow never turns in and up past what an elbow does (check_joints).
	var line: Vector3 = (hand + moved - sh).normalized()
	var bend: Vector3 = elbow - sh.lerp(hand + moved, 0.5)
	bend -= line * bend.dot(line)
	var open: Vector3 = Vector3(out, -0.6, 0.4)
	open = (open - line * open.dot(line)).normalized()
	return [moved, (bend - open * minf(0.0, bend.dot(open))).normalized()]


## Metres between the two fighters.
func _apart() -> float:
	return 1.5 if opponent == null else Vector2(opponent.position.x - position.x, opponent.position.z - position.z).length()


## The spot on his raised shin that meets a leg kick (world), and its radius.
func check_contact() -> Array:
	var leg: Array = ik_debug["lead_leg"]
	return [_body.to_global((leg[1] as Vector3).lerp(leg[2], (GuardPoses.POSES[GuardPoses.CHECK] as Dictionary)["at"])), SHIN_RADIUS]


## How much the opponent's shin, not his thigh, is what a leg kick meets (0..1).
func _shin_is_up() -> float:
	return smoothstep(0.25, 0.75, float(opponent.get("_check_w")))


## What stops a strike coming from `from` (world): the point on his guard it lands on, and that surface's radius.
func block_contact(from: Vector3) -> Array:
	var look: Dictionary = GuardPoses.POSES.get(_block_kind, GuardPoses.POSES[GuardPoses.HIGH])
	var by: String = look["by"] if _joint_world.has(_block_arm + "_elbow") else "glove"
	if by == "shin":
		var leg: Array = ik_debug["lead_leg"]
		return [_body.to_global((leg[1] as Vector3).lerp(leg[2], look["at"])), SHIN_RADIUS]
	if by == "fore":
		var arm: Array = ik_debug[_block_arm + "_arm"]
		return [_pivot.to_global((arm[1] as Vector3).lerp(arm[3], look["at"])), FOREARM_RADIUS]
	var side: String = _block_arm
	if not GuardPoses.is_answer(_block_kind):
		# The plain guard: whichever glove is nearer.
		side = "lead" if part_node("lead_glove").global_position.distance_to(from) <= part_node("rear_glove").global_position.distance_to(from) else "rear"
	var at: Vector3 = (_parts[side + "_glove"] as Node3D).global_position
	return [at, glove_support(side, (at - from).normalized())]


## The opponent's point a strike to `zone` lands on (world space) and that target's radius.
func _target_point(zone: int) -> Array:
	var parts: Dictionary = opponent.get("_parts")
	if opponent.call("is_ragdolled"):
		# On a knee (body-shot kneel) the visible body is the ragdoll: aim at its parts.
		var rag: Dictionary = opponent.get("_rag_bodies")
		if rag.has("head") and rag.has("chest") and rag.has("lead_thigh"):
			parts = rag
	if zone == MoveDB.ZONE_HEAD:
		return [(parts["head"] as Node3D).global_position, HEAD_RADIUS]
	if zone == MoveDB.ZONE_BODY:
		var chest: Node3D = parts["chest"]
		return [chest.global_position - chest.global_transform.basis.y.normalized() * 0.1, RIBS_RADIUS]
	var leg: String = _leg_to_kick()
	var thigh: Node3D = parts[leg + "_thigh"]
	if int(_other_leg.get("n", -1)) == _strike_n:
		return [thigh.global_position.lerp((parts[leg + "_shin"] as Node3D).global_position, SWEEP_LOW), THIGH_RADIUS]
	return [thigh.global_position, THIGH_RADIUS]


## Which of his legs a leg kick goes for: the front one, or the one he stands on while this fighter holds the other
## (all the way through that kick, also once he is falling).
func _leg_to_kick() -> String:
	var o: FighterState = _opp_state()
	if o != null and o.caught_leg > 0 and o.move_id != MoveDB.NONE:
		_other_leg = {"n": _strike_n, "leg": "rear" if int(MoveDB.get_move(o.move_id)["limb"]) == MoveDB.LIMB_LEAD_LEG else "lead"}
	return _other_leg["leg"] if int(_other_leg.get("n", -1)) == _strike_n else "lead"


## Where the kicking foot should be (body space) for the kick to land on its target: round kicks
## put the lower shin on it (the foot carries on a little past, across the body), the teep puts
## the sole on it.
func _kick_aim(id: int, side: String, m: Dictionary, plan: Dictionary) -> Vector3:
	var from_w: Vector3 = _body.global_transform * (HIP_LEAD if side == "lead" else HIP_REAR)
	var tp: Array = _plan_target(int(m["zone"]), plan, from_w, true)
	var t: Vector3 = _body.global_transform.affine_inverse() * (tp[0] as Vector3)
	if bool(plan.get("surge", false)) and int(plan["mode"]) == OUT_HIT:
		# Leaning back takes his ribs away but not his belly: a momentum teep at full stretch lands lower on him.
		var spine: Vector3 = _body.global_transform.basis.inverse() * (opponent.get("_parts")["chest"] as Node3D).global_transform.basis.y.normalized()
		t -= spine * TEEP_LOWER * smoothstep(0.05, 0.3, -spine.z)
	var hip: Vector3 = HIP_LEAD if side == "lead" else HIP_REAR
	var dir: Vector3 = (t - hip).normalized()
	var contact: Vector3 = t - dir * (float(tp[1]) + SHIN_RADIUS - KICK_AIM_OVERLAP)
	if MoveDB.is_body_round(id) and (int(plan["mode"]) == OUT_HIT or int(plan["mode"]) == OUT_BLOCK) and not opponent.call("is_ragdolled"):
		var on: Vector3 = Vector3(dir.x, 0, dir.z).normalized()
		var out: Vector3 = on.cross(Vector3.UP) * (1.0 if side == "rear" else -1.0) # the side the leg swings in from
		var a: float = SIDE_ARM if int(plan["mode"]) == OUT_BLOCK else SIDE_BEHIND if int(plan["way"]) == GuardCover.AROUND else SIDE_RIBS
		var n: Vector3 = out * sin(a) - on * cos(a)
		# (Sizes are in metres and the two of them may be built differently: worked out in the world, not in his own scale.)
		var world: Basis = _body.global_transform.basis
		var his: Vector3 = (opponent.get("_body") as Node3D).scale
		var shin: float = SHIN_RADIUS * _body.scale.x
		var nw: Vector3 = (world * n).normalized()
		var thick: float = float(tp[1])
		if int(plan["mode"]) == OUT_HIT:
			# (His trunk is wider than it is deep, and he may be turned or folded: measured the way he stands.)
			var cb: Basis = (opponent.get("_parts")["chest"] as Node3D).global_transform.basis.orthonormalized()
			thick = Vector2(nw.dot(cb.x) * RIBS_HALF.x * his.x, nw.dot(cb.z) * RIBS_HALF.y * his.z).length()
		var meet: Vector3 = t + world.inverse() * (nw * (thick + shin - SIDE_SINK))
		var arm_w: Array[Vector3] = [] # (his forearm, when it is in the way)
		var fore: Array = (opponent.get("ik_debug") as Dictionary).get(GuardPoses.near_side(id) + "_arm", [])
		if fore.size() > 2 and (int(plan["mode"]) == OUT_BLOCK or int(plan["way"]) == GuardCover.PARTIAL):
			arm_w = [(opponent.get("_pivot") as Node3D).to_global(fore[1]), (opponent.get("_pivot") as Node3D).to_global(fore[2])]
		if int(plan["mode"]) == OUT_HIT and int(plan["way"]) == GuardCover.PARTIAL and _slid < 1.0:
			# Onto the forearm first, and on past it into the ribs.
			var bones: Array = (opponent.get("ik_debug") as Dictionary)[GuardPoses.near_side(id) + "_arm"]
			var elbow_at: Vector3 = (opponent.get("_pivot") as Node3D).to_global((bones[1] as Vector3).lerp(bones[3], ELBOW_AT)) - Vector3(0.0, ELBOW_UNDER, 0.0)
			var on_arm: Vector3 = _body.global_transform.affine_inverse() * elbow_at \
				+ world.inverse() * ((world * (out * sin(SIDE_ARM) - on * cos(SIDE_ARM))).normalized() * (FOREARM_RADIUS * his.x + shin))
			on_arm.y = maxf(on_arm.y, meet.y - 0.03) # (never down at his hip)
			if _slid <= 0.0:
				_on_arm = _body.to_global(on_arm)
			else:
				on_arm = _body.to_local(_on_arm) # (from where it met the arm: it does not go after it)
			meet = on_arm.lerp(meet, smoothstep(SLIDES_FROM, 1.0, _slid))
		# The shin goes through that point whatever the knee is doing: the foot is that much further along it.
		var from: Vector3 = (ik_debug[side + "_leg"] as Array)[0] if ik_debug.has(side + "_leg") else hip
		var up_pole: Vector3 = _knee_up.get(side, Vector3.UP)
		var foot: Vector3 = meet + on * SHIN_CONTACT_FROM_FOOT
		for k: int in 3:
			var knee: Vector3 = _ik(from, foot, THIGH, SHIN, up_pole)[0]
			foot = meet + (meet - knee).normalized() * SHIN_CONTACT_FROM_FOOT
			if arm_w.size() == 2 and _slid < 0.5:
				# (None of the shin goes into any of the forearm, however long his legs are and however near he stands.)
				var q: PackedVector3Array = Geometry3D.get_closest_points_between_segments(_body.to_global(knee), _body.to_global(foot), arm_w[0], arm_w[1])
				var into: float = FOREARM_RADIUS * his.x + shin - q[0].distance_to(q[1])
				if into > -ARM_MEETS: # (and a finger's breadth short of it, it goes on until it touches)
					var apart: Vector3 = (world * (out * sin(SIDE_ARM) - on * cos(SIDE_ARM))).normalized()
					var gap: Vector3 = (q[0] - q[1]).normalized()
					var off_arm: Vector3 = world.inverse() * ((gap if gap.dot(apart) > 0.0 else apart) * into)
					meet += off_arm
					foot += off_arm
		return foot
	if MoveDB.is_leg_kick(id) and int(plan["mode"]) == OUT_HIT and not opponent.call("is_ragdolled"):
		# A long leg swung round into the side of the thigh: the shin lies across it and the foot goes on past.
		var on_l: Vector3 = Vector3(dir.x, 0, dir.z).normalized()
		var out_l: Vector3 = on_l.cross(Vector3.UP) * (1.0 if side == "rear" else -1.0)
		var down_l: Vector3 = _body.global_transform.basis.inverse() * (opponent.get("_parts")[_leg_to_kick() + "_thigh"] as Node3D).global_transform.basis.y.normalized()
		var meet_l: Vector3 = t - down_l * signf(down_l.y) * LEG_KICK_LOW * (1.0 - _shin_is_up()) \
			+ (out_l * sin(LEG_KICK_SIDE) - on_l * cos(LEG_KICK_SIDE)) * (float(tp[1]) + SHIN_RADIUS - LEG_KICK_SINK)
		var from_l: Vector3 = (ik_debug[side + "_leg"] as Array)[0] if ik_debug.has(side + "_leg") else hip
		var up_shin: float = clampf((THIGH + SHIN) * 0.97 - (meet_l - from_l).length(), SHIN_CONTACT_FROM_FOOT, SHIN_CONTACT_MAX)
		var foot_l: Vector3 = meet_l + on_l * up_shin
		for k: int in 3:
			var knee_l: Vector3 = _ik(from_l, foot_l, THIGH, SHIN, _knee_up.get(side, Vector3.UP))[0]
			foot_l = meet_l + (meet_l - knee_l).normalized() * up_shin
		# (Toe to toe there is no room for that: the shin just goes into the front of it.)
		return (contact + out_l * -SHIN_CONTACT_FROM_FOOT).lerp(foot_l, smoothstep(0.42, 0.6, (meet_l - from_l).length()))
	if int(plan["mode"]) == OUT_SHORT:
		# Out of range: the kick runs out of leg before the target, by as much as the sim says.
		# (Less forward reach, i.e. back toward this fighter; the sweep across stays.)
		contact.z += float(plan["shortfall"]) + KICK_SHORT_EXTRA
	if _with_sole(id):
		return contact - dir * SOLE_THICK - Vector3(0, SOLE_BALL, 0)
	# Round kicks sweep across: rear leg toward the lead side (-x), lead leg the other way.
	var sweep: Vector3 = Vector3(-1, 0, 0) if side == "rear" else Vector3(1, 0, 0)
	if (id == MoveDB.HEAD_KICK or id == MoveDB.LEAD_HEAD_KICK) and int(plan["mode"]) == OUT_HIT:
		contact.y += HEAD_KICK_OVER # (over his shoulder, not through it)
	return contact + sweep * SHIN_CONTACT_FROM_FOOT


## An arm that stopped a round kick stays solid until the leg is home: the foot goes back round it, not through it.
func _shin_off_arm(id: int, side: String, hip: Vector3, foot: Vector3, pole: Vector3) -> Vector3:
	var arm: Array = (opponent.get("ik_debug") as Dictionary).get(GuardPoses.near_side(id) + "_arm", []) if opponent != null else []
	if arm.size() < 3 or opponent.call("is_ragdolled"):
		return foot
	var his: Node3D = opponent.get("_pivot")
	var a: Vector3 = _body.to_local(his.to_global(arm[1]))
	var b: Vector3 = _body.to_local(his.to_global(arm[2]))
	var room: float = (FOREARM_RADIUS * (opponent.get("_body") as Node3D).scale.x / _body.scale.x + SHIN_RADIUS) * ARM_SOFT
	var home: Vector3 = _kick_home(side)
	for k: int in 2:
		var leg: Array[Vector3] = _ik(hip, foot, THIGH, SHIN, pole)
		var q: PackedVector3Array = Geometry3D.get_closest_points_between_segments(leg[0], leg[1], a, b)
		var gap: Vector3 = q[0] - q[1]
		var into: float = room - gap.length()
		if into <= 0.0:
			break
		var along: float = clampf((q[0] - leg[0]).length() / SHIN, 0.35, 1.0) # (pressed near the knee the foot has further to go)
		foot += (gap.normalized() if gap.dot(home) > 0.0 and gap.length() > 0.005 else home) * into / along
	return foot


## A round kick that landed on the body stays on the outside of it as he folds over the leg: how far (m) the foot is
## held back, the way it came in, so that no part of the shin is deeper in his chest or hips than RIBS_GIVE.
func _shin_off_trunk(side: String, hip: Vector3, foot: Vector3, pole: Vector3) -> float:
	var back: float = 0.0
	if opponent == null or opponent.call("is_ragdolled"):
		return back
	var home: Vector3 = _kick_home(side)
	var ratio: float = _body.scale.x
	var half: Vector3 = (TRUNK_HALF * (opponent.get("_body") as Node3D).scale.x) + Vector3.ONE * RIBS_GIVE
	for k: int in 3:
		var leg: Array[Vector3] = _ik(hip, foot + home * back, THIGH, SHIN, pole)
		var more: float = 0.0
		for part: String in ["chest", "pelvis"]:
			var n: Node3D = opponent.call("part_node", part)
			var turn: Basis = n.global_transform.basis.orthonormalized().inverse()
			var d: Vector3 = turn * (_body.global_transform.basis.orthonormalized() * home) / half
			for e: int in 9:
				# Out of an ellipsoid along that line.
				var share: float = e / 8.0
				var u: Vector3 = turn * (_body.to_global(leg[0].lerp(leg[1], share)) - n.global_position) / half
				var c: float = u.length_squared() - 1.0
				if c < 0.0:
					var b: float = u.dot(d)
					var a: float = d.length_squared()
					more = maxf(more, (-b + sqrt(b * b - a * c)) / a / ratio / maxf(share, 0.35))
		back += more
		if more < 0.002:
			break
	return minf(back, HELD_OFF_MAX)


## The way a round kick came in from (body space).
static func _kick_home(side: String) -> Vector3:
	return Vector3(1.0 if side == "rear" else -1.0, 0.0, 1.0).normalized()

## A teep's last part. The leg goes out straight, so the hips decide where the sole gets to: how far (m)
## they go in behind it (-), or hold back so the leg can open (+).
func _teep_hips(drive: Dictionary, rot: Vector3, off: Vector3) -> float:
	if drive.is_empty():
		return 0.0
	var base: Vector3 = HIP_LEAD if String(drive["side"]) == "lead" else HIP_REAR
	var hip: Vector3 = Vector3(0, HIP_Y, 0) + off + Basis.from_euler(rot) * (base - Vector3(0, HIP_Y, 0))
	var to: Vector3 = _sole_clear(hip, drive["at"], Vector3(0, 1, -0.6), 0.0, bool(drive["high"])) - hip # (where the sole will stop)
	# (The sole touches with the knee still a little bent; from there his hips give no more ground, so the leg opens as
	# the other man goes back, and then the hips come after it: that is the push.)
	var pushing: bool = float(drive["s"]) >= 1.0
	var leg: float = (THIGH + SHIN) * (TEEP_STRAIGHT if bool(drive["surge"]) or bool(drive["high"]) or pushing else TEEP_STAND_STRAIGHT)
	var ahead: float = sqrt(maxf(leg * leg - to.x * to.x - to.y * to.y, 0.0))
	if not bool(drive["surge"]):
		# (Sinking takes the hip further from where the sole goes: counted in, or the leg comes up short.)
		var sink: float = _teep_sink(drive)
		var back: float = 0.0
		var most: float = TEEP_STAND_BACK + TEEP_ROOM_BACK * float(drive["room"])
		for _i: int in 4:
			var up: float = to.y + back * sink
			back = clampf(to.z + sqrt(maxf(leg * leg - to.x * to.x - up * up, 0.0)), 0.0, most)
		back = minf(back, _teep_room("rear" if String(drive["side"]) == "lead" else "lead", rot, off, sink, most))
		if not bool(drive["high"]):
			if pushing:
				back = minf(back, _teep_held)
			else:
				_teep_held = maxf(back, _teep_shift)
			back = maxf(back, _teep_stretch("rear" if String(drive["side"]) == "lead" else "lead", rot, off))
		return back * float(drive["w"])
	return clampf(to.z + ahead, -TEEP_HIPS_IN, TEEP_HIPS_BACK) * float(drive["w"])


static func _teep_sink(drive: Dictionary) -> float:
	if bool(drive["surge"]):
		return 0.0
	if bool(drive["high"]):
		return TEEP_SINK_HIGH
	return lerpf(TEEP_SINK, TEEP_SINK_ROOM, float(drive["room"]) / TEEP_ROOM_MAX) if String(drive["side"]) == "rear" else 0.0


## How far (m) the hips can go back over the standing foot before that leg runs out: past it the foot would be dragged
## along. He sinks into that knee a little as they go (_teep_sink).
func _teep_room(stand: String, rot: Vector3, off: Vector3, sink: float, most: float) -> float:
	var base: Vector3 = HIP_LEAD if stand == "lead" else HIP_REAR
	var hip: Vector3 = Vector3(0, HIP_Y, 0) + off + Basis.from_euler(rot) * (base - Vector3(0, HIP_Y, 0))
	var foot: Vector3 = _body.to_local(_foot_world(stand)) + Vector3(0, (_foot_mod[stand] as Vector3).x, -(_foot_mod[stand] as Vector3).z) + _on_ball(stand)
	var leg: float = (THIGH + SHIN) * TEEP_STAND_LEG
	var room: float = most
	for _i: int in 4:
		var up: float = hip.y - room * sink - foot.y
		room = clampf(foot.z + sqrt(maxf(leg * leg - up * up - (hip.x - foot.x) * (hip.x - foot.x), 0.0)) - hip.z, 0.0, most)
	return room


## How far (m) the hips have to stay back for the standing foot to be left where it is (stepping back into a teep,
## that foot is a long way behind him: going all the way through would drag it along).
func _teep_stretch(stand: String, rot: Vector3, off: Vector3) -> float:
	var base: Vector3 = HIP_LEAD if stand == "lead" else HIP_REAR
	var hip: Vector3 = Vector3(0, HIP_Y - _hip_drop, 0) + off + Basis.from_euler(rot) * (base - Vector3(0, HIP_Y, 0))
	var foot: Vector3 = _body.to_local(_foot_world(stand)) + Vector3(0, (_foot_mod[stand] as Vector3).x, -(_foot_mod[stand] as Vector3).z) + _on_ball(stand)
	var leg: float = (THIGH + SHIN) * TEEP_STAND_LEG
	var up: float = hip.y - foot.y
	return clampf(foot.z - sqrt(maxf(leg * leg - up * up - (hip.x - foot.x) * (hip.x - foot.x), 0.0)) - hip.z, 0.0, TEEP_STAND_BACK)


## A knee strike's last part. The thigh has one length, so the hips decide where the knee gets to:
## finds the spot on his body (or on the guard that stops it, or short of him when the sim says so),
## puts the direction of the thigh and the shin into `drive` and returns how far the hips have to
## go forward (-) or hold back (+) for the kneecap to be exactly there.
func _aim_knee(drive: Dictionary, rot: Vector3, off: Vector3) -> float:
	var look: Dictionary = StrikePoses.KNEES[drive["id"]]
	var plan: Dictionary = drive["plan"]
	var s_in: float = float(drive["s"])
	var w: float = lerpf(s_in, smoothstep(0.0, 1.0, s_in), 0.2) if s_in < 1.0 else float(drive["w"])
	var base: Vector3 = HIP_LEAD if String(drive["side"]) == "lead" else HIP_REAR
	var hip: Vector3 = Vector3(0, HIP_Y, 0) + off + Basis.from_euler(rot) * (base - Vector3(0, HIP_Y, 0))
	var tp: Array
	if int(plan["mode"]) == OUT_BLOCK:
		tp = _plan_target(MoveDB.ZONE_BODY, plan, _body.global_transform * hip, true)
	else:
		tp = _target_point(MoveDB.ZONE_BODY)
		tp[0] = (tp[0] as Vector3) + (opponent.get("_parts")["chest"] as Node3D).global_transform.basis.y.normalized() \
			* (0.1 - float(look["drop"])) + global_transform.basis.x * float(look["across"])
	var to_body: Transform3D = _body.global_transform.affine_inverse()
	var t: Vector3 = to_body * (tp[0] as Vector3)
	var spine: Vector3 = (to_body.basis * (opponent.get("_parts")["chest"] as Node3D).global_transform.basis.y).normalized()
	var radius: float = float(tp[1]) * _scale_of(opponent) / _scale_of(self)
	var chest: Vector3 = to_body * (opponent.get("_parts")["chest"] as Node3D).global_position
	var low: Vector3 = chest - spine * 0.3
	var high: Vector3 = chest + spine * 0.17
	var short: bool = int(plan["mode"]) == OUT_SHORT
	var to_head: bool = bool(plan["into"]) and not short
	if to_head:
		# His face is over the knee: it comes up into it from below and in front, off to neither side.
		var hd: Vector3 = to_body * ((_target_point(MoveDB.ZONE_HEAD)[0] as Vector3) + (opponent.call("head_to_come", plan["head"]) as Vector3))
		t = hd + Vector3(0, -0.62, 0.78) * (HEAD_RADIUS * _scale_of(opponent) / _scale_of(self) + KNEE_RADIUS - KNEE_OVERLAP)
	var at: Vector3 = t
	var aside: float = clampf(at.x - hip.x, -0.2, 0.2)
	at.x = hip.x + aside
	at.y = hip.y + clampf(at.y - hip.y, -0.02, KNEE_HEAD_RISE if to_head else float(look["rise"]))
	var touch: float = radius + KNEE_RADIUS - KNEE_OVERLAP
	if to_head:
		pass
	elif int(plan["mode"]) == OUT_BLOCK:
		at.z += touch
	else:
		# Straight in at that height until the kneecap meets his trunk, however far he is bent over.
		at.z += 0.8
		for _i: int in 12:
			at.z -= maxf(0.0, at.distance_to(Geometry3D.get_closest_point_to_segment(at, low, high)) - touch)
		at.z = _knee_meets(at, KNEE_CLEAR_OF)
	if short:
		at.z += float(plan["shortfall"]) + KICK_SHORT_EXTRA - MISS_STEPS_IN * float(drive.get("on", 0.0))
		at.y += MISS_KNEE_UP * float(drive.get("on", 0.0))
	var rise: float = at.y - hip.y
	var ahead: float = sqrt(THIGH * THIGH - rise * rise - aside * aside)
	var shift: float = clampf(at.z + ahead - hip.z, 0.0 if short else -KNEE_HIPS_IN, KNEE_HIPS_BACK)
	if to_head:
		# His head may be coming down on it faster than the hips can make room: then the knee gives way.
		var face: Vector3 = to_body * (_target_point(MoveDB.ZONE_HEAD)[0] as Vector3)
		var keep: float = HEAD_RADIUS * _scale_of(opponent) / _scale_of(self) + KNEE_RADIUS - KNEE_OVERLAP
		var neck: Vector3 = spine * 0.06
		var need: float = 0.0
		while need < 0.3:
			var r2: float = rise - need
			var kneecap: Vector3 = Vector3(hip.x + aside, hip.y + r2, hip.z + shift - sqrt(THIGH * THIGH - r2 * r2 - aside * aside))
			if kneecap.distance_to(Geometry3D.get_closest_point_to_segment(kneecap, face - neck, face + neck)) >= keep - 0.01:
				break
			need += 0.02
		# Once it has landed it is on its way down again anyway.
		need = maxf(need, 0.2 * smoothstep(1.15, 2.0, float(drive["s"])))
		_knee_give = maxf(_knee_give, move_toward(_knee_give, need, KNEE_GIVE_RATE * _frame_delta))
		rise -= _knee_give
		ahead = sqrt(THIGH * THIGH - rise * rise - aside * aside)
	else:
		_knee_give = 0.0
	drive["thigh"] = Vector3(aside, rise, -ahead).normalized()
	var shin: Vector3 = (look["shin"] as Vector3).normalized()
	var back: Vector3 = -(drive["thigh"] as Vector3)
	var fold: float = back.angle_to(shin)
	if fold < KNEE_FOLD_MIN:
		shin = back.slerp(shin, KNEE_FOLD_MIN / maxf(fold, 0.1)).normalized() # a high knee: the shin opens with it
	drive["shin"] = shin
	# On its way up and back down the leg is not there yet (or not any more): the hips wait until the
	# knee is past his belly.
	var now: Vector3 = hip + Vector3(0, 0, shift * w)
	var side: String = drive["side"]
	var foot: Vector3 = _kick.get(side, FOOT_LEAD if side == "lead" else FOOT_REAR)
	var knee: Vector3 = now + _knee_leg(drive, now, foot, StrikePoses.pole(drive["id"], side + "_knee", Vector3.FORWARD))[0] * THIGH
	var need: float = maxf(touch - knee.distance_to(Geometry3D.get_closest_point_to_segment(knee, low, high)), _knee_in(knee, KNEE_PASSES) - KNEE_OVERLAP)
	var wait: float = 0.0
	if need > 0.0 and (w < 1.0 or short):
		wait = need / 0.7
		while wait < KNEE_WAITS and _knee_in(knee + Vector3(0, 0, wait), KNEE_PASSES) > KNEE_OVERLAP:
			wait += 0.015
	return minf(shift * w + wait, maxf(shift * w, KNEE_CLEAR_BACK))


## How deep (m) a kneecap at `at` (body space) is in these parts of him as he is drawn.
func _knee_in(at: Vector3, parts: Array) -> float:
	if opponent == null or not BodyShape.ready() or opponent.call("is_ragdolled"):
		return -1.0
	return SolidContact.deepest(opponent, PackedVector3Array([_body.global_transform * at]), PackedFloat32Array([KNEE_RADIUS * _scale_of(self)]), parts)[0]


## Straight in at the height of `at` (body space; it is on the capsule of his trunk there): the z where the kneecap meets his skin.
func _knee_meets(at: Vector3, parts: Array) -> float:
	if opponent == null or not BodyShape.ready() or opponent.call("is_ragdolled"):
		return at.z
	var z: float = at.z + 0.12
	for _i: int in 24:
		if _knee_in(Vector3(at.x, at.y, z), parts) >= KNEE_OVERLAP:
			break
		z -= 0.01
	return z


## The thigh's and the shin's direction in a knee strike (body space). Going up, one swing from wherever
## the leg was when it started, the heel folding up under him first; coming down, back into the key poses.
func _knee_leg(drive: Dictionary, hip: Vector3, foot: Vector3, pole: Vector3) -> Array[Vector3]:
	var s: float = drive["s"]
	var thigh: Vector3 = drive["thigh"]
	var shin: Vector3 = drive["shin"]
	if s <= 2.0 and drive["from"] != null:
		var from: Array = drive["from"]
		var u: float = clampf((s - KNEE_UP_FROM) / (1.0 - KNEE_UP_FROM), 0.0, 1.0)
		var up: float = lerpf(u, smoothstep(0.0, 1.0, u), 0.25) # (all the way, a quick one out of a jab whips)
		var heel: Vector3 = Vector3(shin.x, -0.45, 0.9).normalized()
		var th: Vector3 = (from[0] as Vector3).slerp(thigh, up)
		var sh: Vector3 = (from[1] as Vector3).slerp(heel, smoothstep(0.0, 0.6, s)).slerp(shin, smoothstep(0.45, 1.0, s))
		var open: float = (-th).angle_to(sh)
		return [th, sh if open >= KNEE_FOLD_MIN else (-th).slerp(sh, KNEE_FOLD_MIN / maxf(open, 0.1)).normalized()]
	var bent: Array[Vector3] = _ik(hip, foot, THIGH, SHIN, pole)
	var w: float = drive["w"]
	return [(bent[0] - hip).normalized().slerp(thigh, w), (bent[1] - bent[0]).normalized().slerp(shin, w)]

## Where the punching glove should be to touch the opponent this frame (pivot space), and how
## much to blend toward it. Empty when there's nothing to aim at.
func _punch_aim(f: FighterState, alpha: float, rot: Vector3, off: Vector3) -> Dictionary:
	var m: Dictionary = MoveDB.get_move(f.move_id)
	var limb: int = int(m["limb"])
	if limb > MoveDB.LIMB_REAR_HAND:
		return {}
	var wu: float = float(m["windup"])
	var fm: float = _drawn_frame(f, m, alpha)
	fm = maxf(fm, _fm_shown)
	var sc: float = StrikePoses.clock(fm, wu, float(m["active"]), float(m["recovery"]))
	var w: float = _aim_weight(sc)
	if w <= 0.0:
		return {}
	var side: String = "lead" if limb == MoveDB.LIMB_LEAD_HAND else "rear"
	var plan: Dictionary = _strike_plan(f, m, fm)
	# Hooks and uppercuts that meet nothing swing through: the fist lets go of the target and finishes its own arc.
	# One that lands stops on him like any other.
	var arc: bool = MoveDB.is_inside_strike(f.move_id)
	var hold: float = 1.0 - smoothstep(1.35, 2.0, sc) if arc and _outcome != OUT_PENDING and int(plan["mode"]) != OUT_HIT and int(plan["mode"]) != OUT_BLOCK else 1.0
	w *= hold
	# This frame's torso placement (the pivot node itself is only updated further down).
	var piv: Transform3D = _body.global_transform * Transform3D(Basis.from_euler(rot), Vector3(0, HIP_Y, 0) + off)
	# The arm root, turned with the shoulders (as _pose places it).
	var sh: Vector3 = Basis(Vector3.UP, _shoulder_turn(rot.y)) * (SHOULDER_LEAD if side == "lead" else SHOULDER_REAR)
	var tp: Array = _plan_target(int(plan.get("zone", m["zone"])), plan, piv * sh)
	var target: Vector3 = tp[0]
	var radius: float = tp[1]
	var t_local: Vector3 = piv.affine_inverse() * target
	var dir: Vector3 = (t_local - sh).normalized()
	# Glove surface just touching the target surface (hit, or the guard on a block); through the
	# empty spot on a slip; short of it when out of range.
	if int(plan["mode"]) == OUT_HIT and (f.move_id == MoveDB.LEAD_UPPERCUT or f.move_id == MoveDB.REAR_UPPERCUT):
		# An uppercut comes up under the chin with the elbow bent, not straight into the face.
		var up: Vector3 = piv.basis.inverse() * Vector3.UP
		t_local -= up * UPPERCUT_UNDER
		dir = (dir + up * UPPERCUT_RISE).normalized()
	elif int(plan["mode"]) == OUT_HIT and (f.move_id == MoveDB.LEAD_HOOK or f.move_id == MoveDB.REAR_HOOK):
		# A hook comes round onto the side of the jaw, not straight into the face.
		var across: Vector3 = piv.basis.inverse() * global_transform.basis.x * (1.0 if side == "lead" else -1.0)
		dir = (dir + across.normalized() * HOOK_ROUND).normalized()
	# Where the glove really ends in that direction depends on how the fist is turned.
	var reach_out: float = GLOVE_RADIUS
	if int(plan["mode"]) == OUT_HIT or int(plan["mode"]) == OUT_BLOCK:
		radius *= _scale_of(opponent) / _scale_of(self)
		reach_out = _reach_along(side, sh, t_local - dir * (radius + GLOVE_RADIUS), dir, w)
	var point: Vector3 = t_local - dir * (radius + reach_out - AIM_OVERLAP)
	if int(plan["mode"]) == OUT_HIT and (f.move_id == MoveDB.LEAD_UPPERCUT or f.move_id == MoveDB.REAR_UPPERCUT):
		# Up from under the chin: close what daylight aiming low has left between the glove and the jaw.
		var up_to: Vector3 = piv.affine_inverse() * target - point
		var on: Vector3 = up_to.normalized()
		point += on * maxf(0.0, up_to.length() - radius - _reach_along(side, sh, point, dir, w, on) + AIM_OVERLAP)
	if int(plan["mode"]) == OUT_EVADE:
		point = t_local
	elif int(plan["mode"]) == OUT_SHORT:
		point -= dir * (float(plan["shortfall"]) + (ARC_SHORT_EXTRA if arc else 0.0))
	# Contact frames: a punch that lands (or is blocked) is put the rest of the way onto its target,
	# because the glove spring can't always catch up - when the prediction changes late (the guard
	# drops a frame before impact) or the target moves fast (a punished slip). Only up to the end of
	# the active frames; the recovery is the spring's again. (CPU fights measured ~6% of landed
	# punches 3-10 cm short before this.)
	var contact: bool = int(plan["mode"]) == OUT_HIT or int(plan["mode"]) == OUT_BLOCK
	# And a slipped punch goes exactly where it was thrown, past the head: if he slips at the last moment
	# the glove was already on its way to the face, and the spring would let it brush through him.
	var past: bool = int(plan["mode"]) == OUT_EVADE
	contact = contact or past
	# (Not for one that falls short: put exactly on its stop point the glove came too close on an uppercut -
	# check_strike_contact, 0.4 cm. The spring's lag is what keeps it clear.)
	var snap: float = (1.0 if past or _outcome == OUT_HIT else CONTACT_SNAP) * smoothstep(0.8, 1.0, sc) * (1.0 - smoothstep(1.9, 2.0, sc)) * hold if contact else 0.0
	return {"side": side, "point": point, "w": w, "hold": hold, "mode": plan["mode"], "snap": snap, "dir": dir}


## A striking limb on its way through the target. `keyed`: where its key poses have it, `past`: that, measured
## from their impact pose (behind it on the way in, beyond it after). The whole path is moved (by w) so that it
## goes through `point` at impact: the limb keeps the speed the keys give it instead of being drawn to a stop
## there. Once it has met something (`now`, the sim's own clock) only part of the follow-through is left.
func _on_path(keyed: Vector3, past: Vector3, point: Vector3, w: float, s: float, now: float, mode: int, hit: float = FOLLOW_HIT,
		ahead: Vector3 = Vector3(0, 0, -1)) -> Vector3:
	var out: Vector3 = keyed + (point - (keyed - past)) * w
	if mode == OUT_SHORT:
		out -= ahead * maxf(0.0, (out - point).dot(ahead)) * w # an arc may bulge past the place it stops short of
	elif mode == OUT_EVADE and hit != FOLLOW_HIT: # (a kick: punches pass FOLLOW_HIT)
		out -= ahead * maxf(0.0, (out - point).dot(ahead)) * w
		out.y -= past.y * 0.85 * w # over (or past) a head that has gone: up first, then across
		if s > 1.0:
			out -= past * 0.5 * w * (1.0 - smoothstep(1.6, 2.2, s)) # and not on into where it went
	if s > 1.0 and now >= 1.0 and (mode == OUT_HIT or mode == OUT_BLOCK):
		var kept: float = lerpf(hit if mode == OUT_HIT else FOLLOW_BLOCK, 1.0, smoothstep(1.6, 2.2, s))
		out -= past * (1.0 - kept) * w
	return out


## A straight punch gets there with the arm, not with the chest: how far back the chest stays (m, at most `most`) so
## that the arm is as good as straight when the glove touches. 0 when the arm has no length to spare.
func _chest_waits(aim: Dictionary, rot: Vector3, most: float) -> float:
	if aim.is_empty() or int(aim["mode"]) == OUT_EVADE:
		return 0.0
	# (And the other way round: a punch that lands while he leans or drifts off takes the chest in with it, or the arm is too short.)
	var least: float = -REACH_IN if int(aim["mode"]) == OUT_HIT or int(aim["mode"]) == OUT_BLOCK else 0.0
	var sh: Vector3 = Basis(Vector3.UP, _shoulder_turn(rot.y)) * (SHOULDER_LEAD if aim["side"] == "lead" else SHOULDER_REAR)
	var to: Vector3 = Basis.from_euler(rot) * ((aim["point"] as Vector3) - sh)
	var arm: float = (UPPER_ARM + FOREARM + GloveMesh.HAND) * STAY_STRAIGHT
	return clampf(sqrt(maxf(arm * arm - to.x * to.x - to.y * to.y, 0.0)) + to.z + _chest_back, least, most) * float(aim["w"])


## A punch out of range: the arm is at full length as the punch ends, not before (it would hang there), and then
## it is already on its way home. A hook or an uppercut (`arc`) stays bent.
func _arm_out(hand: Vector3, side: String, rot: Vector3, s: float, arc: bool) -> Vector3:
	var sh: Vector3 = Basis(Vector3.UP, _shoulder_turn(rot.y)) * (SHOULDER_LEAD if side == "lead" else SHOULDER_REAR)
	var full: float = AIR_ARC if arc else AIR_STRAIGHT
	var out: float = lerpf(0.5, full, pow(clampf((s - 0.15) / 0.85, 0.0, 1.0), 1.4)) - full * 0.3 * smoothstep(1.05 if arc else AIR_HOLD, 2.3 if arc else 2.6, s)
	return sh + (hand - sh).limit_length((UPPER_ARM + FOREARM + GloveMesh.HAND) * out)


## Speed of the limb along the path it is held to (`at`: this frame's place on it); `was` when that is not known yet.
func _limb_speed(at: Vector3, was: Vector3, delta: float) -> Vector3:
	var v: Vector3 = was
	if int(_limb_at.get("n", -1)) == _strike_n and int(_limb_at["frame"]) == Engine.get_process_frames() - 1 and delta > 0.0:
		v = ((at - (_limb_at["p"] as Vector3)) / delta).limit_length(LIMB_SPEED_MAX)
	_limb_at = {"n": _strike_n, "p": at, "frame": Engine.get_process_frames()}
	return v


## Push-off: where the two palms go (pivot space) and how much they are there: on his chest either side of
## the breastbone, following it out as far as the arms are long.
func _push_aim(f: FighterState, alpha: float, rot: Vector3, off: Vector3) -> Dictionary:
	var m: Dictionary = MoveDB.get_move(f.move_id)
	var wu: float = float(m["windup"])
	var fm: float = _shown_frame(f, m, alpha)
	var sc: float = StrikePoses.clock(fm, wu, float(m["active"]), float(m["recovery"]))
	# The hands open on the way out and close again on the way home.
	var open: float = smoothstep(0.15, 0.6, sc) * (1.0 - smoothstep(2.1, 2.7, sc))
	for side: String in ["lead", "rear"]:
		_palm[side] = {"dir": Vector3(0, 1, -0.45).normalized(), "back": Vector3(0.25 if side == "lead" else -0.25, 1, 0), "w": open, "bend": PUSH_BEND}
	var w: float = _aim_weight(sc)
	if w <= 0.0 or opponent.call("is_ragdolled"):
		return {}
	var plan: Dictionary = _strike_plan(f, m, fm)
	var piv: Transform3D = (_body.global_transform * Transform3D(Basis.from_euler(rot), Vector3(0, HIP_Y, 0) + off)).affine_inverse()
	var chest: Node3D = opponent.get("_parts")["chest"]
	var k: float = _scale_of(opponent)
	var up: Vector3 = chest.global_transform.basis.y.normalized()
	var back: Vector3 = global_transform.basis.z.normalized() # toward me
	var out: Dictionary = {"w": w}
	# (Over the top of a low guard, onto the upper chest.)
	var high: float = PUSH_HIGH + (0.09 if _opp_state() != null and _opp_state().blocking == 2 else 0.0)
	var deep: float = 0.105 * k \
		+ (GloveMesh.RADIUS + 0.008) * _scale_of(self)
	if int(plan["mode"]) == OUT_SHORT:
		deep += float(plan["shortfall"])
	for side: String in ["lead", "rear"]:
		var aside: float = -PUSH_WIDE if side == "lead" else PUSH_WIDE
		out[side] = piv * (chest.global_position + up * high * k + global_transform.basis.x.normalized() * aside + back * deep)
	return out


## The shoulders' extra turn on top of the torso's (pivot space) for a torso turned `yaw`.
func _shoulder_turn(yaw: float) -> float:
	return yaw * SHOULDER_EXTRA_YAW + (_act["tw"] as Vector3).y + float((_travel["sh"] as Vector3).x) \
		+ SHOULDER_BLADE * (_blade["w"] as Vector3).x


## Weight transfer while walking: the hips ride over the planted foot while the other one
## steps, with a small bob, and lead slightly in the direction of travel.
func _weight_shift(local_v: Vector3, feet_share: float = 1.0) -> Vector3:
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
		w.y += STAND_RISE * _leg_slack() * k # up and over the standing leg: it lengthens while the stepping one folds
		# Push-off: the hips load over the standing foot as the other one leaves, then ride onto
		# the foot that lands.
		w -= global_transform.basis.inverse() * _walk_dir * HIP_LOAD * sin(TAU * clampf(t, 0.0, 1.0)) * feet_share
	# Footwork pass: the hips ride over the feet. When the lead foot steps out (advancing) the hips
	# follow it forward onto that foot; stepping back they settle over the rear foot first. Keeps
	# the legs bent under him instead of the pelvis sinking into a lunge.
	var mid: Vector3 = (_body.to_local(_foot_world("lead")) + _body.to_local(_foot_world("rear"))) * 0.5
	var home_mid: Vector3 = (FOOT_LEAD + FOOT_REAR) * 0.5
	w.z += clampf((mid.z - home_mid.z) * HIP_OVER_FEET, -HIP_OVER_FEET_MAX, HIP_OVER_FEET_MAX) * feet_share
	w.x += clampf((mid.x - home_mid.x) * HIP_OVER_FEET * 0.5, -0.03, 0.03) * feet_share
	return w


## Critically damped spring: moves store[key] toward target smoothly (no overshoot, no lag spikes).
## The same spring worked out exactly, for ones too stiff to step through at a low frame rate.
static func _settle(store: Dictionary, vel: Dictionary, key: String, target: Vector3, omega: float, delta: float) -> void:
	var d: Vector3 = (store[key] as Vector3) - target
	var c: Vector3 = (vel[key] as Vector3) + d * omega
	var e: float = exp(-omega * delta)
	store[key] = target + (d + c * delta) * e
	vel[key] = ((vel[key] as Vector3) - c * omega * delta) * e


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
	return _room_to_stand(side, _body.global_transform * ((FOOT_LEAD if side == "lead" else FOOT_REAR) + _sway.spot(side)))


## A spot for a foot (world) with the whole print of it inside the fence, once the body has turned `turn` rad further.
func _room_to_stand(side: String, at: Vector3, turn: float = 0.0) -> Vector3:
	if outside_cage:
		return at
	return at + Footprint.short_of_fence(at, _body_yaw() + turn + float((_foot_mod[side] as Vector3).y), _body.scale.x,
		global_transform.basis.x.rotated(Vector3.UP, turn))


## The same for a foot as it is drawn (body space), its toes turned `pivot` from straight ahead. `in_air`: a kick, held
## back only from what is behind and beside him.
func _off_the_fence(foot: Vector3, pivot: float, in_air: bool = false) -> Vector3:
	if outside_cage:
		return foot
	var short: Vector3 = Footprint.short_of_fence(_body.global_transform * foot, _body_yaw() + pivot, _body.scale.x,
		global_transform.basis.x, -global_transform.basis.z if in_air else Vector3.ZERO)
	return foot if short == Vector3.ZERO else foot + _body.global_transform.basis.inverse() * short


## How far a foot as it is drawn now has to move to be inside the fence (world). facing: as in Footprint.
func _drawn_past_fence(side: String, facing: Vector3 = Vector3.ZERO) -> Vector3:
	if outside_cage:
		return Vector3.ZERO
	var drawn: Transform3D = (_parts[side + "_foot"] as Node3D).global_transform.orthonormalized()
	return Footprint.short_as_turned(drawn.origin - drawn.basis.y * Footprint.MIDDLE * _body.scale.x,
		Basis(drawn.basis.x, drawn.basis.z, -drawn.basis.y), _body.scale.x, global_transform.basis.x, facing)


var _fence_near: Array = []       # the sides of the cage he can touch from where he stands (FenceContact.sides)
var _fence_arm: Array = []        # ...the same in the trunk's space, for his arms
var _elbow_round: Dictionary = {} # side -> which way round that elbow is held off the fence


## His trunk as it would be posed, with none of it in the fence: [rot, off]. (His hips and shoulders turned as they are.)
func _trunk_off_the_fence(rot: Vector3, off: Vector3) -> Array:
	if _fence_near.is_empty():
		return [rot, off]
	var chest: Node3D = _parts["chest"]
	var turned: Basis = Basis(Vector3.UP, _shoulder_turn(rot.y))
	var back: PackedVector3Array = Transform3D(turned * Basis.from_scale(chest.scale), chest.position) * FenceContact.skin("chest")
	for shoulder: Vector3 in [SHOULDER_LEAD, SHOULDER_REAR]:
		for to: Vector3 in [Vector3.LEFT, Vector3.RIGHT, Vector3.FORWARD, Vector3.BACK]:
			back.append(turned * shoulder + to * FenceContact.SHOULDER_R)
	var held: Array = FenceContact.hold_trunk(_fence_near, rot, Vector3(0, HIP_Y, 0) + off, (_parts["pelvis"] as Node3D).transform * FenceContact.skin("pelvis"), back)
	return [held[0], off + (held[1] as Vector3)]


## Once the trunk is posed: the head comes up off the chain link on its neck. And the fence as his arms see it.
func _head_off_the_fence() -> void:
	var trunk: Basis = _pivot.basis
	_head_pivot.basis = FenceContact.hold_head(_fence_near, _head_pivot.basis, trunk, _pivot.position + trunk * NECK,
		(_parts["head"] as Node3D).transform * FenceContact.skin("head"))
	for side: Array in _fence_near:
		_fence_arm.append([(side[0] as Vector3) * trunk, float(side[1]) - _pivot.position.dot(side[0])])


## A glove (its middle, pivot space) that is not punching, kept inside the fence.
func _glove_off_the_fence(side: String, at: Vector3) -> Vector3:
	if _fence_arm.is_empty():
		return at
	var half: Vector3 = (_knuckles[side] as Vector3) * (GloveMesh.HALF_LEN - GloveMesh.RADIUS)
	at += FenceContact.hold_ball(_fence_arm, at + half, GloveMesh.RADIUS)
	return at + FenceContact.hold_ball(_fence_arm, at - half, GloveMesh.RADIUS)


## An elbow pushed back at the chain link goes round the line from shoulder to wrist until it is clear of it: out to the side or
## down, the nearer way, and the same way for as long as it is held.
func _elbow_off_the_fence(side: String, shoulder: Vector3, elbow: Vector3, wrist: Vector3, allowed: Vector3) -> Vector3:
	var held: bool = false
	var line: Vector3 = (wrist - shoulder).normalized()
	var mid: Vector3 = shoulder + line * (elbow - shoulder).dot(line)
	for wall: Array in _fence_arm:
		var way: Vector3 = wall[0]
		var room: float = float(wall[1]) - FenceContact.ELBOW_R * way.length() - mid.dot(way)
		var bend: Vector3 = elbow - mid
		var through: Vector3 = way - line * way.dot(line)
		var most: float = bend.length() * through.length()
		if bend.dot(way) <= room or most < 0.001:
			continue
		var past: float = through.signed_angle_to(bend, line) # (from straight at the fence to where it is)
		var clear: float = acos(clampf(room / most, -1.0, 1.0))
		if not _elbow_round.has(side):
			_elbow_round[side] = signf(past) if absf(past) > 0.3 else signf(through.signed_angle_to(allowed - line * allowed.dot(line), line))
		elbow = mid + bend.rotated(line, clear * float(_elbow_round[side]) - past)
		held = true
	if not held:
		_elbow_round.erase(side)
	return elbow


## Where a foot's spot will be once the body has turned `turn` rad further.
func _turned_home(side: String, turn: float) -> Vector3:
	return _room_to_stand(side, _body.global_transform * (Basis(Vector3.UP, turn) * ((FOOT_LEAD if side == "lead" else FOOT_REAR) + _sway.spot(side))), turn)


func _foot_world(side: String) -> Vector3:
	var ft: Dictionary = _feet[side]
	var t: float = ft["t"]
	if t < 0.0:
		return (ft["planted"] as Vector3) + Vector3(0, float(ft["peel"]), 0)
	# In the air for STEP_LAND of the step, then down and taking weight before the other one lifts.
	var a: float = clampf(t / STEP_LAND, 0.0, 1.0)
	var e: float = CornerWalk.ease_in_out(a) if stroll.on else _swing_ease(side, a)
	var p: Vector3 = (ft["from"] as Vector3).lerp(ft["to"], e)
	# The lead foot is highest halfway, the rear one early on (the knee folds, then it glides in).
	var up: float = sin(PI * (a if side == "lead" else pow(a, 0.75)))
	p.y += up * float(ft.get("arc", STEP_LIFT)) * float(ft.get("lift", 1.0)) + float(ft["peel"]) * (1.0 - (smoothstep(0.0, CornerWalk.HEEL_GONE, a) if stroll.on else e))
	return p


## The standing foot of a kick turns on its ball: the toes keep their place on the canvas and the heel swings round
## toward the opponent, taking the ankle with it. How far (m, body space) that puts the ankle from its planted spot.
func _on_ball(side: String) -> Vector3:
	if float(_ball[side]) <= 0.0:
		return Vector3.ZERO
	var toe: Vector3 = Vector3(0, 0, -BALL_AHEAD)
	var turned: float = float((_foot_mod[side] as Vector3).y)
	return (Basis(Vector3.UP, REAR_TOE_OUT if side == "rear" else LEAD_TOE_IN) * toe - Basis(Vector3.UP, turned) * toe) * float(_ball[side])


## Is he kicking with his back leg out of a walk forward, and still on his way in?
func _glides_on() -> bool:
	return sim_state != null and sim_state.move_id != MoveDB.NONE and MoveDB.is_kick(sim_state.move_id) and not MoveDB.is_knee(sim_state.move_id) \
		and int(MoveDB.get_move(sim_state.move_id)["limb"]) == MoveDB.LIMB_REAR_LEG and sim_state.vel_fwd > 0 \
		and sim_state.move_momentum >= Cfg.PLANT_SPEED and MoveDB.is_committed(sim_state.move_id, sim_state.move_frame)


## How far along its step a foot is at `a` (0..1 of its time in the air): the lead foot darts out
## and plants, the rear foot starts slower and catches up.
static func _swing_ease(side: String, a: float) -> float:
	var x: float = pow(a, 0.9 if side == "lead" else 1.12)
	return x * x * (3.0 - 2.0 * x)


func _body_yaw() -> float:
	var z: Vector3 = global_transform.basis.z
	return atan2(z.x, z.z)


## How far a foot points away from its stance direction (rad): a planted foot stays put while the
## body turns above it, pivots on its ball past FOOT_TWIST_MAX, and swings back in line as it steps.
func _foot_twist(side: String) -> float:
	var ft: Dictionary = _feet[side]
	var by: float = _body_yaw()
	var tw: float = wrapf(float(ft["yaw"]) - by, -PI, PI)
	if absf(tw) > FOOT_TWIST_MAX:
		tw = clampf(tw, -FOOT_TWIST_MAX, FOOT_TWIST_MAX)
		ft["yaw"] = by + tw
	if float(ft["t"]) >= 0.0:
		tw *= 1.0 - smoothstep(0.0, STEP_LAND, float(ft["t"]))
	return tw


## The standing foot of a knee strike: one short step to a spot under the hips, then it holds the canvas
## until the knee comes down (the walking steps leave it alone until then).
func _knee_stand(ft: Dictionary) -> void:
	var a: float = clampf((float(_stand["s"]) - KNEE_STEP_FROM) / (KNEE_STEP_TO - KNEE_STEP_FROM), 0.0, 1.0)
	if a >= 1.0 and _stand.has("down"):
		return
	var from: Vector3 = _stand["from"]
	var to: Vector3 = _room_to_stand(str(_stand["side"]), _body.global_transform * (_stand["at"] as Vector3))
	var p: Vector3 = from.lerp(to, smoothstep(0.0, 1.0, a))
	p.y += KNEE_STEP_LIFT * sin(PI * a)
	ft["planted"] = p
	ft["t"] = -1.0
	ft["yaw"] = _body_yaw()
	ft["peel"] = 0.0
	_pair_follow = ""
	if a >= 1.0:
		_stand["down"] = true


## Feet stay planted on the canvas and step when the body has moved away from them.
## Only one foot moves at a time, the one in the direction of travel first: a step-drag shuffle.
func _update_feet(delta: float, kick_foot: Dictionary, locked: bool) -> void:
	if stroll.on and not locked and kick_foot.is_empty():
		stroll.feet(delta, _body.global_transform, _step_vel, _yaw_rate, _feet, _body_yaw())
		_pair_follow = ""
		_walk_dir = _step_vel.normalized() if _step_vel.length() > CornerWalk.MOVING else Vector3.ZERO
		return
	var local_vel: Vector3 = global_transform.basis.inverse() * _velocity
	for side: String in ["lead", "rear"]:
		var ft: Dictionary = _feet[side]
		if locked or kick_foot.has(side):
			# Kicking or down: the foot is animated; re-plant it under the body afterwards.
			ft["planted"] = _foot_home(side)
			ft["t"] = -1.0
			ft["yaw"] = _body_yaw()
			ft["peel"] = 0.0
			if kick_foot.has(side):
				_pair_follow = ""
			continue
		if _stand.get("side", "") == side:
			_knee_stand(ft)
			continue
		if side == "lead" and _glides_on() and float(ft["t"]) < 0.0:
			# Kicking with the back leg while he walks in: the foot he stands on goes along under him, skimming the canvas. (The
			# back foot, under a left kick, steps up by itself: that is the walk he was in.)
			ft["planted"] = _room_to_stand(side, (ft["planted"] as Vector3) + Vector3(_step_vel.x, 0.0, _step_vel.z) * delta)
			continue
		if float(ft["t"]) >= 0.0:
			ft["t"] = float(ft["t"]) + delta / float(ft.get("dur", STEP_TIME))
			if float(ft["t"]) >= 1.0:
				ft["t"] = -1.0
				ft["planted"] = ft["to"]
				ft["yaw"] = _body_yaw()
				ft["peel"] = 0.0

	if locked:
		_pair_follow = ""
		_walk_dir = Vector3.ZERO
		return
	# Steps follow how fast he is really moving right now (_step_vel: hardly smoothed, and zero when
	# the opponent or the fence is in the way), so setting off and turning round show at once.
	var step_vel: Vector3 = _step_vel
	local_vel = global_transform.basis.inverse() * step_vel
	var speed: float = step_vel.length()
	# Fighter's footwork (step and follow): the foot on the side you're going steps first (lead
	# foot forward or toward the lead side, rear foot back or toward the rear side), then the
	# other foot follows the same distance, so the stance is always back to shape and the feet
	# never cross, bunch up or pass each other. Distance-driven: the pair starts once the body
	# has carried the feet a step's worth off their spots.
	var half: float = clampf(speed * STRIDE_PER_SPEED, STRIDE_MIN, STRIDE_MAX) if speed > 0.05 else STEP_TRIGGER
	var trigger: float = half
	if _stag_t > 0.0:
		# Staggered: the feet scramble to get back under him - they go sooner (phase 4).
		trigger *= 1.0 - STAG_STEP_EAGER * _stag_s
	var step_time: float = STEP_TIME * 1.4
	var lead_in: Vector3 = Vector3.ZERO
	var dir: Vector3 = Vector3.ZERO
	if speed > 0.05:
		step_time = clampf(STRIDE_TIME_DIST / speed, STRIDE_TIME_MIN, STRIDE_TIME_MAX)
		dir = step_vel.normalized()
		lead_in = step_vel * step_time * STEP_LAND
	# Footwork pass: the sim's own speed tells a stop before the smoothed velocity does. Braking,
	# a step only travels as far as he will still slide (BRAKE), not a full walking step's worth -
	# or the trailing foot lands past its spot and the feet need extra tidy-up steps.
	var travel: float = speed * step_time * STEP_LAND
	if sim_state != null:
		var sim_spd: float = Vector2(sim_state.vel_fwd, sim_state.vel_side).length() \
			/ float(Cfg.VEL_SCALE) * 60.0 * 0.001
		if absf(sim_spd - _sim_spd_last) > 0.0001:
			_braking = sim_spd < _sim_spd_last
			_sim_spd_last = sim_spd
		if _braking and speed > 0.05:
			var brake_acc: float = float(Cfg.BRAKE) / float(Cfg.VEL_SCALE) * 3600.0 * 0.001
			travel = minf(travel, sim_spd * sim_spd / (2.0 * brake_acc))
			lead_in = dir * travel
	# Shoved: go by the slide the sim still has to apply (exact, no smoothing lag).
	var shove: Vector3 = Vector3.ZERO
	if sim_state != null:
		shove = Vector3(float(sim_state.push_x), 0.0, float(sim_state.push_y)) * 0.001
	_shoved = shove.length() > SHOVE_MIN
	if _shoved:
		# The sim slides a quarter of what's left per frame, at most PUSH_SLIDE_MAX_MM.
		var shove_speed: float = minf(shove.length() * 0.25, Cfg.PUSH_SLIDE_MAX_MM * 0.001) * 60.0
		speed = maxf(speed, shove_speed)
		dir = shove.normalized()
		step_time = SHOVE_STEP_TIME
		lead_in = dir * minf(shove.length(), shove_speed * step_time * 2.0) # covers the other foot's step too
		local_vel = global_transform.basis.inverse() * (dir * shove_speed)
		half = clampf(speed * SHOVE_STRIDE_PER_SPEED, STEP_TRIGGER, SHOVE_STRIDE_MAX)
		trigger = 0.02 # keep shuffling while the slide lasts
		# A hard shove is faster than any step: planted feet skid along the canvas so a leg is
		# never left stretched out in front of the body.
		for s3: String in ["lead", "rear"]:
			var ft3: Dictionary = _feet[s3]
			if float(ft3["t"]) >= 0.0 or kick_foot.has(s3):
				continue
			var home3: Vector3 = _foot_home(s3)
			var p3: Vector3 = ft3["planted"]
			var lag: Vector3 = Vector3(p3.x - home3.x, 0.0, p3.z - home3.z)
			if lag.length() > SHOVE_MAX_LAG:
				var keep3: Vector3 = lag.normalized() * SHOVE_MAX_LAG
				# (A foot he already had a long way behind him comes along a little faster than he goes, not all at once.)
				ft3["planted"] = p3.move_toward(_room_to_stand(s3, Vector3(home3.x + keep3.x, p3.y, home3.z + keep3.z)), (shove_speed + SHOVE_CATCH_UP) * delta)
	var ahead: float = half * clampf(speed / 0.6, 0.0, 1.0)
	if speed > 0.05:
		ahead *= minf(1.0, travel / maxf(speed * step_time * STEP_LAND, 0.001)) # braking: no reaching out ahead
	# A foot in the air keeps aiming at where it is needed: change direction mid-step and it comes
	# down where the body is going now, not where it was going.
	for s4: String in ["lead", "rear"]:
		var ft4: Dictionary = _feet[s4]
		var t4: float = ft4["t"]
		if t4 < 0.0 or t4 > STEP_LAND * (1.0 if _shoved else 0.8):
			continue
		var left: float = maxf(0.0, STEP_LAND - t4) / STEP_LAND
		var o4: Dictionary = _feet["rear" if s4 == "lead" else "lead"]
		var turn4: float = _yaw_rate * step_time * (left + STEP_TURN_AHEAD - 1.0)
		var aim: Vector3 = _turned_home(s4, turn4) + lead_in * left + dir * ahead
		aim = _keep_stance(s4, aim, o4["to"] if float(o4["t"]) >= 0.0 else o4["planted"], dir * travel * left, turn4)
		ft4["to"] = (ft4["to"] as Vector3).move_toward(aim, STEP_RETARGET * (3.0 if _shoved else 1.0) * delta)
	var errs: Dictionary = {}
	var stepping: int = 0
	for side: String in ["lead", "rear"]:
		var ft: Dictionary = _feet[side]
		if float(ft["t"]) >= 0.0:
			stepping += 1
		var here: Vector3 = _foot_home(side)
		var p: Vector3 = ft["planted"]
		var d: Vector3 = Vector3(here.x - p.x, 0, here.z - p.z)
		if dir != Vector3.ZERO:
			# Moving: a foot that's ahead of its spot in the direction of travel (it stepped out
			# in front) is fine; only being left behind or off to the side counts.
			var along: float = d.dot(dir)
			errs[side] = maxf(along, 0.0) + (d - dir * along).length()
		else:
			errs[side] = d.length()
	# Which foot leads a step in this direction (body space: -z toward the opponent, -x the
	# lead side).
	var leader: String = "lead" if (-local_vel.z - local_vel.x * 0.6) >= 0.0 else "rear"
	var side: String = ""
	var is_follow: bool = false
	# Setting off or turning round: push off and step at once instead of waiting to be carried
	# off the feet (that wait is what stretched the stance and dropped the hips).
	var set_off: bool = false
	if speed <= 0.05:
		_walk_dir = Vector3.ZERO
	elif speed >= STEP_START_SPEED and not _braking and _walk_dir.dot(dir) < 0.3:
		set_off = true
		_pair_follow = ""
	if _pair_follow != "":
		# Second half of the pair: the other foot follows once the first one is nearly down.
		var fol: Dictionary = _feet[_pair_follow]
		if float(fol["t"]) >= 0.0 or kick_foot.has(_pair_follow):
			_pair_follow = ""
		elif _other_nearly_down(_pair_follow) or (float(errs[_pair_follow]) > STEP_STRETCHED \
				and float((_feet["rear" if _pair_follow == "lead" else "lead"] as Dictionary)["t"]) > STEP_OVERLAP * 0.5):
			if float(errs[_pair_follow]) >= STEP_FOLLOW or speed > 0.2:
				side = _pair_follow
				is_follow = true
			_pair_follow = ""
	elif stepping == 0:
		var need: bool = set_off or float(errs["lead"]) >= trigger or float(errs["rear"]) >= trigger
		if speed <= 0.05 and not kick_foot.is_empty():
			need = false # (standing on that foot with the other one up: it is put right once he has both down again)
		if speed <= 0.05 and _over_feet > OVER_HOLDS:
			need = false # (in over them behind a punch: the back foot trails on its toes until his weight is back, then one step)
		if need:
			if speed > 0.05:
				side = leader
				# Turning round with one foot still planted far out the other way: that one comes in first.
				var o1: String = "rear" if leader == "lead" else "lead"
				if set_off and float(errs[o1]) > maxf(trigger, float(errs[leader]) + 0.08):
					side = o1
			else:
				# Settling after stopping: the foot furthest off its spot, but the feet still take
				# turns (the one that didn't just step goes first if it's off too).
				side = "lead" if float(errs["lead"]) >= float(errs["rear"]) else "rear"
				var o2: String = "rear" if side == "lead" else "lead"
				if side == _last_step_side and float(errs[o2]) >= STEP_FOLLOW:
					side = o2
			if kick_foot.has(side):
				side = "rear" if side == "lead" else "lead"
	# A foot left far behind (pushed back, lunge) steps no matter what.
	if side == "":
		for s2: String in ["lead", "rear"]:
			if float((_feet[s2] as Dictionary)["t"]) < 0.0 and not kick_foot.has(s2) \
					and float(errs[s2]) >= GAIT_REACH and stepping == 0:
				side = s2
	if side == "" or side == _stand.get("side", "") or (side == "lead" and _glides_on()):
		return
	var ft: Dictionary = _feet[side]
	var other: String = "rear" if side == "lead" else "lead"
	var turn: float = _yaw_rate * step_time * STEP_TURN_AHEAD
	var to: Vector3 = _turned_home(side, turn) + lead_in
	to += dir * ahead
	if is_follow or stepping > 0:
		pass
	elif speed <= 0.05:
		_pair_follow = other # settling step: the other foot tidies up after it if it needs to
	elif side == leader:
		_pair_follow = other # the other foot closes up behind it
	if speed > 0.05:
		_walk_dir = dir
	to.y = 0.07
	ft["from"] = ft["planted"]
	var oft: Dictionary = _feet[other]
	# Shape the stance against where the other foot is going, not where it is mid-step.
	var other_at: Vector3 = oft["to"] if float(oft["t"]) >= 0.0 else _foot_world(other)
	# The hips keep travelling while the foot is in the air: it only has to reach where they will be.
	ft["to"] = _keep_stance(side, to, other_at, dir * travel * STEP_HIP_TRAVEL, turn)
	ft["t"] = 0.0
	ft["dur"] = step_time
	var len_m: float = Vector2(ft["to"].x - ft["from"].x, ft["to"].z - ft["from"].z).length()
	ft["arc"] = clampf(len_m * SWING_LIFT_PER_M, SWING_LIFT_MIN, SWING_LIFT_MAX) if _stag_t <= 0.0 else STEP_LIFT
	ft["lift"] = 1.0 + STAG_STEP_LIFT * _stag_s if _stag_t > 0.0 else 1.0
	_last_step_side = side


## Where a foot may land so the stance keeps its shape relative to the other foot (body axes):
## lead foot in front of the rear one by STANCE_MIN_LEN..STANCE_MAX_LEN and at least
## STANCE_MIN_WIDTH to its side, so the feet never cross, bunch up or splay out.
func _keep_stance(side: String, to_world: Vector3, other_world: Vector3,
		hip_travel: Vector3 = Vector3.ZERO, turn: float = 0.0) -> Vector3:
	# Shaped in the axes the body will have once the foot is down (`turn` rad from now).
	var ahead: Basis = Basis(Vector3.UP, turn)
	var t: Vector3 = ahead.inverse() * _body.to_local(to_world)
	var o: Vector3 = ahead.inverse() * _body.to_local(other_world)
	if side == "lead":
		t.z = clampf(t.z, o.z - STANCE_MAX_LEN, o.z - STANCE_MIN_LEN)
		t.x = clampf(t.x, o.x - STANCE_MAX_WIDTH, o.x - STANCE_MIN_WIDTH)
	else:
		t.z = clampf(t.z, o.z + STANCE_MIN_LEN, o.z + STANCE_MAX_LEN)
		t.x = clampf(t.x, o.x + STANCE_MIN_WIDTH, o.x + STANCE_MAX_WIDTH)
	# (At its shortest and its narrowest at once, turning round on a diagonal, there was next to nothing left of it: then it stays longer.)
	var long: float = sqrt(maxf(STANCE_MIN_APART * STANCE_MIN_APART - (t.x - o.x) * (t.x - o.x), 0.0))
	t.z = minf(t.z, o.z - long) if side == "lead" else maxf(t.z, o.z + long)
	t = ahead * t
	# ... and within reach of its hip with the knees bent (the pelvis can only sink so far), so
	# a long step never ends with the leg too short for the floor.
	var hip: Vector3 = (HIP_LEAD if side == "lead" else HIP_REAR) \
		+ Vector3(_pivot.position.x, -STEP_REACH_DROP, _pivot.position.z) \
		+ _body.global_transform.basis.inverse() * Vector3(hip_travel.x, 0.0, hip_travel.z)
	t.y = 0.07
	t = _pull_into_reach(hip, t)
	var w: Vector3 = _body.to_global(t)
	w.y = 0.07
	return _room_to_stand(side, w, turn) # (the fence behind him: the stance closes up by what is missing)


## 1 = the legs have bend to spare, 0 = the pelvis already has to sink to keep both feet in reach (or
## a strike holds it up): then no lifting the hips, and the other foot needn't wait as long.
func _leg_slack() -> float:
	if sim_state != null and sim_state.move_id != MoveDB.NONE:
		return 0.0
	return 1.0 - clampf(_hip_drop / 0.03, 0.0, 1.0)


func _other_nearly_down(side: String) -> bool:
	var other: Dictionary = _feet["rear" if side == "lead" else "lead"]
	return float(other["t"]) < 0.0 or float(other["t"]) >= (SHOVE_OVERLAP if _shoved \
		else lerpf(STEP_LAND, STEP_OVERLAP, _leg_slack()))


# =========================================================================== hit reaction springs

## Physical kick to the springs from a landed (or blocked) strike.
## `through`: he punches through it (FightSim "absorbed"): his body takes it, his arms stay on their strike.
## `eff`: how hard it was for HIM (the sim's power against his weight, legs, balance and how rattled he is); -1 = a fresh man's.
func on_hit(zone: int, damage: int, move_id: int, counter: bool, blocked: bool, through: bool = false, way: int = 0, eff: int = -1) -> void:
	if way != GuardCover.STOPPED and not blocked:
		# It got past his guard: he is caught in what he was doing about it.
		_beaten = BEATEN_HOLD
		if not GuardPoses.is_answer(_block_kind):
			_block_kind = GuardPoses.LATE_HIGH if way == GuardCover.OVER else GuardPoses.RIBS if MoveDB.is_body_round(move_id) and _arms_low > 0.0 else GuardPoses.LATE_LOW
			_block_arm = GuardPoses.near_side(move_id)
		_block_give = GuardPoses.weight_of(move_id) * (0.35 if reduced_motion else 0.7)
		_brush = 0.4 if way == GuardCover.AROUND else 0.15 if way == GuardCover.PARTIAL else 0.0
	if _kneel_rag and _ragdoll != null and _rag_blend < 0.0 and not blocked:
		_kneel_hit(zone, damage, counter)
	var s: float = clampf(float(damage) / 90.0, 0.25, 2.0) * (1.5 if counter else 1.0)
	# A light shot moves the head and little else; from a good cross on he takes all of it.
	var felt: float = 1.0 if blocked else _felt(damage, eff)
	if not blocked:
		s *= lerpf(LIGHT_SHOWS_BODY if zone == MoveDB.ZONE_BODY else LIGHT_SHOWS, 1.0, felt)
	_pressure = minf(1.0, _pressure + PRESSURE_LANDED)
	var hard: float = s # how hard it landed, whatever the reduced motion setting shows of it
	if reduced_motion:
		s *= 0.5
	if through:
		s *= HIT_THROUGH # set behind his own punch: the head still goes, the trunk gives less
		hard *= HIT_THROUGH
	var was: Array[Vector3] = [_spr_head_v, _spr_rot_v, _spr_off_v]
	if not blocked and not through:
		# Tone drop: the arms go loose and get thrown back, seeded from the hit (no randomness).
		_tone = maxf(_tone, clampf(s * 0.6, 0.0, 1.0))
		var seed_value: float = float(damage * 31 + move_id * 7 + zone)
		var side: float = sin(seed_value * 12.9898) # -1..1, same every time for the same hit
		var kick: Vector3 = Vector3(side * 0.6, -0.4, 1.4) * s
		_hand_v["lead"] = (_hand_v["lead"] as Vector3) + kick
		_hand_v["rear"] = (_hand_v["rear"] as Vector3) + kick * Vector3(-1, 1, 0.8)
	if blocked:
		_block_give = GuardPoses.weight_of(move_id) * (0.5 if reduced_motion else 1.0)
		_spr_rot_v += Vector3(1.2, 0, 0) * s
		_spr_off_v += Vector3(0, 0, 0.5) * s
		_spr_hands_v += Vector3(0, 0, 1.4) * s
		_carry_through(was, zone, hard, true, _from_below(move_id))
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
					or MoveDB.is_knee(move_id):
				# Chin driven straight up.
				_spr_head_v += Vector3(14.0, 0, 0) * s
				_spr_rot_v += Vector3(3.5, 0, 0) * s
				_spr_off_v += Vector3(0, 0.25, 0.3) * s
			else:
				# Straight shots snap the head back; the hands flinch up to cover.
				# (Not when he punches through it: his hands would jump up as his own punch ends.)
				if through:
					_flinch = 0.0
				elif _flinch <= 0.0 or felt >= _flinch_w:
					_flinch = lerpf(FLINCH_LIGHT_S, FLINCH_S, felt)
					_flinch_w = lerpf(FLINCH_LIGHT, 1.0, felt)
				_spr_head_v += Vector3(10.0, 0, 0) * s
				_spr_rot_v += Vector3(3.0, 0, 0) * s
				_spr_off_v += Vector3(0, 0, 0.6) * s
		MoveDB.ZONE_BODY:
			# Folds forward around the shot and gets driven back.
			var push: float = 1.8 if MoveDB.is_teep(move_id) else 0.8
			_spr_rot_v += Vector3(-5.0, 0, 0) * s
			_spr_head_v += Vector3(-2.5, 0, 0) * s
			_spr_off_v += Vector3(0, -0.4, push) * s
			if MoveDB.is_knee(move_id):
				# A knee under the ribs: lifts him, then he doubles over it, turned a little off the side it hit.
				var ks: float = 1.0 if move_id == MoveDB.LEAD_KNEE else -1.0
				_spr_rot_v += Vector3(-1.6, 0.5 * ks, 0.7 * ks) * s
				_spr_off_v += Vector3(-0.08 * ks, 0.55, 0.2) * s
			elif move_id == MoveDB.BODY_KICK:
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
	_carry_through(was, zone, hard, false, _from_below(move_id))


# How much of a shot shows, by how hard it was for him (the sim's eff: jab 204, cross 386, hooks 480-520 on a fresh man).
const FELT_FROM: float = 0.21        # up to here it is a light one: the head gives, the guard and the feet stay...
const FELT_FULL: float = 0.47        # ...and from here on he takes it with his whole body
const LIGHT_SHOWS: float = 0.5       # share of the old reaction a light one still gets: it did land...
const LIGHT_SHOWS_BODY: float = 0.8  # ...and to the body, where a jab never moved him much
const FLINCH_S: float = 0.42         # s his hands jump up to his face after a hard straight...
const FLINCH_LIGHT_S: float = 0.16   # ...and after a light one, when they only twitch
const FLINCH_LIGHT: float = 0.18     # (this much of the way)
var _flinch_w: float = 1.0


## 0 = a light shot .. 1 = one that goes through him.
static func _felt(damage: int, eff: int) -> float:
	var e: float = float(eff) * 0.001 if eff >= 0 else float(damage) / float(Cfg.BALANCE_POWER_DAMAGE)
	return smoothstep(FELT_FROM, FELT_FULL, e)


## His kick was checked (FightSim "checked"): shin on shin. `bad` 0 = a touch, 1 = solid, 2 = a bad one. The leg bounces
## back off it and gives when it comes down; the worse it was, the more he folds over it.
func on_checked(move_id: int, bad: int) -> void:
	var s: float = CHECK_HURTS[clampi(bad, 0, 2)] * (0.5 if reduced_motion else 1.0)
	var side: String = "lead" if int(MoveDB.get_move(move_id)["limb"]) == MoveDB.LIMB_LEAD_LEG else "rear"
	var m: float = -1.0 if side == "lead" else 1.0
	if _kick.has(side):
		_kick_v[side] = (_kick_v[side] as Vector3) * 0.2 + Vector3(0.9 * m, 0.25, 1.3) * s
	_wince = {"side": side, "t": 0.0, "dur": WINCE_S[clampi(bad, 0, 2)], "s": s}
	_buckle_v += 3.2 * s
	_spr_rot_v += Vector3(-1.5, 0.8 * m, 0.7 * m) * s
	_spr_off_v += Vector3(0, -0.35, 0.25) * s
	_tone = maxf(_tone, 0.25 * s)


## The guard gives way (FightSim "guard_break"): the arms are knocked open and he rocks back a moment. Not a stagger: the
## feet hold. Where the arms are after that: `guard_broken` in _pose.
func on_guard_break() -> void:
	var s: float = 0.5 if reduced_motion else 1.0
	_hand_v["lead"] = (_hand_v["lead"] as Vector3) + Vector3(-2.2, -0.8, 1.2) * s
	_hand_v["rear"] = (_hand_v["rear"] as Vector3) + Vector3(2.2, -0.8, 1.2) * s
	_tone = maxf(_tone, 0.7 * s)
	_spr_rot_v += Vector3(2.6, 0, 0) * s
	_spr_head_v += Vector3(2.5, 0, 0) * s
	_spr_off_v += Vector3(0, -0.25, 0.6) * s


const CHECK_HURTS: Array[float] = [0.35, 0.8, 1.35] # a touch, solid, a bad one
const WINCE_S: Array[float] = [0.3, 0.5, 0.8]        # s he favours the leg...
const WINCE_STUCK: float = 0.11                      # s the shins stay together before his comes away
const WINCE_LIFT: float = 0.18                       # m ...and holds that foot off the canvas (per unit of CHECK_HURTS)
var _wince_now: float = 0.0

# How a shot goes through him (look only: damage, balance and knockdowns are the sim's).
const HIT_THROUGH: float = 0.7       # share of a shot that shows on a man punching through it
const HURT_TONE: float = 0.4         # still hurt: how loose he stays while he fights on (1 = limp)
const HIT_TO_NEXT: float = 0.035     # s from the struck part to the next one (head -> shoulders, ribs -> head)...
const HIT_TO_HIPS: float = 0.075     # ...and on down to the hips and knees
const HIT_TRUNK: float = 1.5         # how much of a shot of about 90 damage goes into the trunk...
const HIT_TRUNK_GROWS: float = 0.75  # the trunk's share grows with the shot (0 = same share for all): a jab
									 # snaps the head, a hook goes through the shoulders into the legs
const HIT_TRUNK_MOST: float = 1.9    # ...up to this many times
const HIT_KNEES_FROM: float = 0.75   # shots harder than this (~ 70 damage) bend the knees too...
const HIT_KNEES: float = 2.2         # ...by this much (m/s downward per 1 of strength over it)
const HIT_KNEES_MOST: float = 1.7
const HIT_LOOSE: float = 0.45        # a hard shot leaves him looser: he comes back slower, not snapped back
var _jolts: Array = []               # shots on their way through him: [s until it gets there, head, trunk turn, trunk shift]


## Uppercuts and knees come up under him.
static func _from_below(move_id: int) -> bool:
	return move_id == MoveDB.LEAD_UPPERCUT or move_id == MoveDB.REAR_UPPERCUT or MoveDB.is_knee(move_id)


## Spreads what a shot just did to the springs over the body: `was` is their speeds before it. The struck
## part has it now, the rest gets it as it arrives, turned to where the shot really came from.
func _carry_through(was: Array[Vector3], zone: int, hard: float, blocked: bool, below: bool) -> void:
	var came: Basis = Basis.IDENTITY
	if opponent != null:
		var at: Vector3 = _body.global_transform.basis.orthonormalized().inverse() * (opponent.global_position - global_position)
		if Vector2(at.x, at.z).length() > 0.05:
			came = Basis(Vector3.UP, clampf(atan2(-at.x, -at.z), -1.2, 1.2))
	var head: Vector3 = came * (_spr_head_v - was[0])
	var turn: Vector3 = came * (_spr_rot_v - was[1])
	var shift: Vector3 = came * (_spr_off_v - was[2])
	_spr_head_v = was[0]
	_spr_rot_v = was[1]
	_spr_off_v = was[2]
	var grow: float = minf(HIT_TRUNK * pow(maxf(hard, 0.05), HIT_TRUNK_GROWS), HIT_TRUNK_MOST)
	if below:
		grow = minf(grow, 1.0) # the fist or knee is still under him: he goes up off it, not down through it
	turn *= grow
	shift *= grow
	if zone == MoveDB.ZONE_HEAD and not blocked:
		_spr_head_v += head
		_jolts.append([HIT_TO_NEXT, Vector3.ZERO, turn, shift * 0.4])
		var knees: float = 0.0 if below else minf(maxf(0.0, hard - HIT_KNEES_FROM) * HIT_KNEES, HIT_KNEES_MOST) * (0.5 if reduced_motion else 1.0)
		_jolts.append([HIT_TO_HIPS, Vector3.ZERO, Vector3.ZERO, shift * 0.6 + Vector3.DOWN * knees])
	else:
		# To the body (or onto the guard): the trunk takes it, the head follows.
		_spr_rot_v += turn
		_spr_off_v += shift
		_jolts.append([HIT_TO_NEXT, head, Vector3.ZERO, Vector3.ZERO])


func set_weight_class(k: int) -> void:
	weight_class = k
	_body.scale = WEIGHT_SCALE[k]


## A leg kick swept him (FightSim "swept" event). The knee and the fall are played from the sim's
## timers like any kneel / knockdown; the stumble gets a lurch here: the leg goes out from under
## him, he dips, sways and a hand reaches out for balance.
## `held`: his kick was caught, and it is the leg he stood on that goes.
func on_swept(outcome: int, held: bool = false) -> void:
	_stood_on = ("rear" if int(MoveDB.get_move(_strike_id)["limb"]) == MoveDB.LIMB_LEAD_LEG else "lead") if held and _strike_id != MoveDB.NONE else ""
	leg_swept.emit(index, outcome)
	if outcome == FightSim.SWEEP_STUMBLE:
		_play_anim(ANIM_SWEEP_STUMBLE)
		var s: float = 0.5 if reduced_motion else 1.0
		_spr_off_v += Vector3(0, -0.55, 0.3) * s
		_spr_rot_v += Vector3(2.5, 0, 1.5 * _stag_side) * s
		_save = 0.7
		_stag_s = maxf(_stag_s if _stag_t > 0.0 else 0.0, SWEEP_STUMBLE_SWAY * s)
		_stag_dur = float(Cfg.SWEEP_STUMBLE_FRAMES) / 60.0 + 0.2
		_stag_t = _stag_dur
		_stag_side = -_stag_side
		_stag_way = Vector3.ZERO


## How far through losing his balance he is, and what it does to him (BalanceSway). A stagger runs on the rig's own clock
## (on_stagger); off balance in the sim, on the sim's.
func _off_balance(f: FighterState, alpha: float, delta: float, down: bool) -> void:
	_stag_t = maxf(0.0, _stag_t - delta)
	var size: float = STAG_SHOWS * _stag_s
	if f.off_bal > 0:
		var motion: float = 0.5 if reduced_motion else 1.0
		var sev: float = float(f.off_sev) * 0.001
		_stag_dur = float(f.off_total) / 60.0
		_stag_t = maxf(0.001, (float(f.off_bal) - alpha) / 60.0)
		_stag_s = lerpf(0.4, 1.0, sev) * motion
		_stag_way = Vector3(float(f.off_x), 0.0, float(f.off_y)) * 0.001
		size = lerpf(OFF_SHOWS, 1.0, sev) * motion
	var going: bool = _stag_t > 0.0 and not down
	var way: Vector3 = Vector3(0, 0, 1)
	if _stag_way.length() > 0.1:
		way = _body.global_transform.basis.orthonormalized().inverse() * _stag_way.normalized()
	_sway.step(delta, 1.0 - _stag_t / maxf(0.001, _stag_dur) if going else 1.0, size if going else 0.0, way, _stag_side,
		f.move_id != MoveDB.NONE, f.blocking != 0)


## Big hit: off balance. Lean the way it drove him (way, world; zero = back); past the save line a hand reaches out.
func on_stagger(eff: int, save: bool, way: Vector3 = Vector3.ZERO) -> void:
	# (From nothing at the flinch line: a shot just over it isn't suddenly a stumble.)
	var over: float = smoothstep(float(Cfg.BALANCE_FLINCH) - 40.0, float(Cfg.BALANCE_FLINCH) + 160.0, float(eff))
	var s: float = clampf(float(eff) / 1000.0, 0.2, 1.2) * over * (0.5 if reduced_motion else 1.0)
	var to: Vector3 = Vector3(0, 0, 1)
	if way.length() > 0.1:
		to = _body.global_transform.basis.orthonormalized().inverse() * way.normalized()
	# (The jolt itself is mostly straight back: the shot's own twist is in on_hit already, and the rest of the way over is _sway's.)
	var jolt: Vector3 = to.lerp(Vector3(0, 0, 1), 0.6)
	_spr_rot_v += Vector3(4.0 * jolt.z, 0, -4.0 * jolt.x) * s
	_spr_off_v += Vector3(0.9 * jolt.x, -0.3, 0.9 * jolt.z) * s
	_stag_way = way
	_tone = maxf(_tone, clampf(s * 0.8, 0.0, 1.0))
	if save:
		_save = 0.65
	# Stumble: from the flinch line (just staggered) to the fall line (nearly down).
	var sev: float = clampf(float(eff - Cfg.BALANCE_FLINCH) / float(Cfg.BALANCE_FALL - Cfg.BALANCE_FLINCH), 0.05, 1.0)
	_stag_s = maxf(_stag_s if _stag_t > 0.0 else 0.0, sev * (0.5 if reduced_motion else 1.0))
	_stag_dur = 0.35 + 0.55 * sev
	_stag_t = _stag_dur
	_stag_side = -_stag_side


## Heavy breathing weight (0..1) this frame; advances the breath clock.
func _update_breath(f: FighterState, delta: float) -> float:
	var share: float = float(f.stamina) / float(maxi(1, f.max_stamina))
	if f.is_gassed() or f.fatigue_pm() > 0:
		_winded = true
	elif share >= BREATH_CLEAR_SHARE:
		_winded = false
	# How hard: full at empty / gassed, easing to a lighter (still visible) heave at 50%.
	var depth: float = 1.0 if f.is_gassed() else clampf((BREATH_CLEAR_SHARE - share) / BREATH_CLEAR_SHARE, 0.0, 1.0)
	var target_w: float = lerpf(0.55, 1.0, depth) if _winded else 0.0
	_breath_w = move_toward(_breath_w, target_w, BREATH_FADE_PER_S * delta)
	var target_rate: float = lerpf(BREATH_RATE_MIN, BREATH_RATE_MAX, depth)
	var recovering: bool = _breath_prev_stam >= 0 and f.stamina > _breath_prev_stam
	_breath_prev_stam = f.stamina
	if target_rate > _breath_rate and not recovering:
		_breath_rate = move_toward(_breath_rate, target_rate, BREATH_RATE_UP * delta)
	elif target_rate < _breath_rate:
		_breath_rate = move_toward(_breath_rate, target_rate, BREATH_RATE_DOWN * delta)
	if _breath_w <= 0.001:
		_breath_rate = BREATH_RATE_MIN # next time starts from a calm pace and builds with spending
	_breath_phase = fmod(_breath_phase + _breath_rate * delta, TAU)
	return _breath_w


## Slammed into the fence: rattled, and bounced back off it toward the middle.
func on_cage() -> void:
	var s: float = 0.5 if reduced_motion else 1.0
	_tone = maxf(_tone, 0.6 * s)
	_spr_rot_v += Vector3(-3.0, 0, 0) * s
	_spr_off_v += Vector3(0, -0.2, -0.8) * s


## Shoved off with both hands: the chest goes, the head and arms come after it, and the feet have to catch up
## (the sim slides him; _update_feet steps him back under himself).
func on_pushed(power: int, braced: bool) -> void:
	var s: float = clampf(float(power) / 620.0, 0.2, 1.4) * (0.5 if reduced_motion else 1.0)
	_spr_rot_v += Vector3(2.6, 0, 0) * s
	_spr_head_v += Vector3(-5.0, 0, 0) * s
	_spr_off_v += Vector3(0, -0.35, 1.1) * s
	if not braced:
		_tone = maxf(_tone, 0.4 * s)
		_hand_v["lead"] = (_hand_v["lead"] as Vector3) + Vector3(-1.6, -0.6, -1.8) * s
		_hand_v["rear"] = (_hand_v["rear"] as Vector3) + Vector3(1.6, -0.6, -1.8) * s


func _step_springs(delta: float, f: FighterState) -> void:
	_flinch = maxf(0.0, _flinch - delta)
	_save = maxf(0.0, _save - delta)
	var rocked: float = clampf(1.0 - float(f.hp_head) / (Cfg.MAX_HP_HEAD * 0.3), 0.0, 1.0)
	_tone = maxf(maxf(rocked * 0.5, float(f.hurt_pm()) * 0.001 * HURT_TONE), _tone - delta * 1.6)
	var c: float = 2.0 * sqrt(SPRING_K) * SPRING_ZETA
	var cs: float = 2.0 * sqrt(SPRING_K_SHIFT) * 0.6
	var steps: int = clampi(int(ceil(delta / (1.0 / 240.0))), 1, 8)
	var h: float = delta / float(steps)
	# Rattled, his trunk is held up less firmly.
	var firm: float = 1.0 - HIT_LOOSE * clampf(_tone, 0.0, 1.0)
	var firm_c: float = sqrt(firm)
	for _i: int in steps:
		for i: int in range(_jolts.size() - 1, -1, -1):
			var jolt: Array = _jolts[i]
			jolt[0] = float(jolt[0]) - h
			if float(jolt[0]) <= 0.0:
				_spr_head_v += jolt[1]
				_spr_rot_v += jolt[2]
				_spr_off_v += jolt[3]
				_jolts.remove_at(i)
		_spr_rot_v += (-SPRING_K * firm * _spr_rot - c * firm_c * _spr_rot_v) * h
		_spr_rot += _spr_rot_v * h
		_spr_head_v += (-SPRING_K * _spr_head - c * _spr_head_v) * h
		_spr_head += _spr_head_v * h
		_spr_off_v += (-SPRING_K_SHIFT * firm * _spr_off - cs * firm_c * _spr_off_v) * h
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
func start_ragdoll(from_world: Vector3, zone: int, damage: int, counter: bool, move_id: int = -1) -> void:
	var from_knee: bool = _kneel_rag and _ragdoll != null
	if from_knee:
		# Already a ragdoll holding a knee (body-shot kneel): the same bodies just go limp into the
		# knockdown, no rebuild, no jump.
		_kneel_rag = false
		_getup_active = false
		for part_k: String in _rag_bodies:
			var rbk: RigidBody3D = _rag_bodies[part_k]
			rbk.freeze = false
			rbk.angular_damp = float(RAG_ANGULAR_DAMP.get(part_k, 1.5))
	else:
		_build_ragdoll()
	_launch_ragdoll(from_world, zone, damage, counter, from_knee, move_id)


## Builds the physics ragdoll from the current animated pose (bodies, joints, self-collision) and
## records the standing pose its muscles hold. Hidden animated body from here on.
func _build_ragdoll() -> void:
	clear_ragdoll()
	_gu = {}
	_jolts.clear()
	_stag_t = 0.0 # the stumble is over: he is going down
	_ragdoll = Node3D.new()
	_ragdoll.name = "Ragdoll%d" % (index + 1)
	_ragdoll_parent.add_child(_ragdoll)

	for part: String in RAG_MASSES:
		_rag_bodies[part] = _make_rag_body(part, float(RAG_MASSES[part]) * WEIGHT_MASS[weight_class])
		(_rag_bodies[part] as RigidBody3D).angular_damp = float(RAG_ANGULAR_DAMP.get(part, 1.5))
	# Extra meshes ride on their parent bodies.
	_attach_mesh("neck", "head") # as on the animated rig: it bends at its base, the head never slides off it
	_attach_mesh("lead_glove", "lead_fore")
	_attach_mesh("rear_glove", "rear_fore")
	_attach_mesh("lead_foot", "lead_shin")
	_attach_mesh("rear_foot", "rear_shin")

	var P: Transform3D = _pivot.global_transform
	var B: Transform3D = _body.global_transform
	_cone("pelvis", "chest", P * Vector3(0, 0.12, 0), RAG_WAIST, Vector3.UP)
	_cone("chest", "head", _head_pivot.global_position, RAG_NECK, Vector3.UP)
	for side: String in ["lead", "rear"]:
		var shoulder: Vector3 = P * (SHOULDER_LEAD if side == "lead" else SHOULDER_REAR)
		var elbow: Vector3 = _joint_world[side + "_elbow"]
		var knee: Vector3 = _joint_world[side + "_knee"]
		# (From the thigh itself: his hips are turned over in a kick, and the joint used to sit where they are when he stands.)
		var hip: Vector3 = (_rag_bodies[side + "_thigh"] as Node3D).global_position * 2.0 - knee
		_cone("chest", side + "_upper", shoulder, RAG_SHOULDER, Vector3.DOWN)
		_bend_hinge(side + "_upper", side + "_fore", shoulder, elbow,
			(_rag_bodies[side + "_fore"] as Node3D).global_position * 2.0 - elbow,
			_joint_world[side + "_elbow_pole"], ELBOW_MAX_BEND)
		var ankle: Vector3 = (_rag_bodies[side + "_shin"] as Node3D).global_position * 2.0 - knee
		var bends: Vector3 = _knee_axis(side, hip, knee, ankle)
		_cone("pelvis", side + "_thigh", hip, RAG_HIP, Vector3.DOWN,
			(1.0 if side == "rear" else -1.0) * ((HIP_TURN_OUT - HIP_TURN_IN) * 0.5 - float(_knee_turn[side])))
		_bend_hinge(side + "_thigh", side + "_shin", hip, knee, ankle, _joint_world[side + "_knee_pole"], KNEE_MAX_BEND, bends)
		_start_ankle(side)

	_init_self_collision()
	# The pose he had when hit: the muscles hold it while he fights for balance, and keep a little
	# of it once he's down.
	_rag_rest.clear()
	for pair: Array in JOINTED_PAIRS:
		if _stand_pose.has(pair):
			_rag_rest[pair] = _stand_pose[pair]
		else:
			var pa: RigidBody3D = _rag_bodies[pair[0]]
			var pb: RigidBody3D = _rag_bodies[pair[1]]
			_rag_rest[pair] = pa.global_transform.basis.orthonormalized().inverse() * pb.global_transform.basis.orthonormalized()
	_fit_leg_rest()
	_rag_blend = -1.0
	_body.visible = false


func _launch_ragdoll(from_world: Vector3, zone: int, damage: int, counter: bool, from_knee: bool, move_id: int = -1) -> void:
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
	# How long he fights for balance: a sweep takes the legs at once; a knockout is out on his feet
	# for a moment; a knockdown stumbles longer, less the harder the shot.
	_stumble_count += 1
	_stumble_rng.seed = hash([index, _stumble_count, damage, zone])
	var swept_down: bool = sim_state != null and sim_state.slip_timer > 0 and sim_state.kd_timer == 0
	var out_cold: bool = sim_state != null and sim_state.is_ko == 1
	_ko_long = false
	if swept_down or zone == MoveDB.ZONE_LEGS or not stumble_knockdowns or from_knee:
		_stumble_dur = 0.0 # (already on a knee: nothing left to fight for, he just goes)
	elif out_cold and sim_state.ko_stumble > 0:
		# Delayed KO: out on his feet for as long as the sim says, then he falls.
		_ko_long = true
		_stumble_dur = float(sim_state.ko_stumble) / 60.0
		_unblade_rest()
		_open_legs(KO_HIPS_OPEN, KO_KNEES_OPEN)
	elif sim_state != null and sim_state.fall_total > 0:
		# The sim says how long he takes to go down (Cfg.FALL_*): what can still be hit is what is seen.
		_stumble_dur = float(sim_state.fall_total + Cfg.HITSTOP_KNOCKDOWN) / 60.0 * (FALL_KO_HOLDS if out_cold else FALL_KD_HOLDS)
	else:
		var hard: float = clampf((power - 0.8) / 1.2, 0.0, 1.0)
		_stumble_dur = lerpf(STUMBLE_KD_MAX, STUMBLE_KD_MIN, hard) * _stumble_rng.randf_range(0.85, 1.1)
	_gives = out_cold and not _ko_long and _stumble_dur > 0.0
	if reduced_motion and not _ko_long and (sim_state == null or sim_state.fall_total == 0): # (what the sim times stays as it is)
		_stumble_dur *= 0.6
	_stumble_phase = _stumble_rng.randf_range(0.0, TAU)
	_stumble_wobble_hz = _stumble_rng.randf_range(1.6, 2.6)
	_stand_h = maxf((_rag_bodies["pelvis"] as RigidBody3D).global_position.y, _stand_pose_h)
	if _ko_long:
		_stand_h = _stand_pose_h # (up on his toes in a head kick, he'd have stood on them the whole time)
	# Which way it sends him: a straight shot back, a hook or a round kick across and round, an uppercut up
	# onto his heels; a punch or knee to the body folds him over it, a teep drives him back.
	var across: float = float(SIDE_SHOTS.get(move_id, 0.0))
	var drive: Vector3 = (away + global_transform.basis.x.normalized() * across).normalized()
	var folds: bool = zone == MoveDB.ZONE_BODY and not MoveDB.is_teep(move_id)
	_fall_dir = (-away + drive * 0.3).normalized() if folds else drive
	_stumble_from = (_rag_bodies["pelvis"] as RigidBody3D).global_position
	_step = {}
	_step_next = 0.06
	_plant.clear()
	for side_p: String in ["lead", "rear"]:
		_plant[side_p] = _foot_point(side_p)
	if _ko_long:
		_ground_feet()
		_start_ko_fight(across, move_id, zone, damage)
	for part_f: String in ["pelvis", "chest"]:
		var front: Vector3 = -(_rag_bodies[part_f] as Node3D).global_transform.basis.z
		_rag_facing[part_f] = atan2(-front.x, -front.z) - across * 0.5 * minf(power, 1.5)
	stumble_debug = {"steps": 0, "dur": _stumble_dur}
	_leg_goes = Vector3.ZERO
	_legs_out = false
	_slides_to = 0.0
	_slides_off = Vector3.ZERO
	var share: float = STUMBLE_IMPULSE_SHARE if _stumble_dur > 0.0 else 1.0
	if _ko_long:
		share = KO_IMPULSE_SHARE
	for part: String in _rag_bodies:
		var rb: RigidBody3D = _rag_bodies[part]
		var carried: Vector3 = _velocity * 0.8
		if from_knee:
			carried = rb.linear_velocity
		elif _part_vel.has(part):
			carried = (_part_vel[part] as Vector3).limit_length(RAG_CARRY_MAX)
		if _stumble_dur > 0.0:
			carried.y = maxf(carried.y, -0.2) # the flinch's dip isn't a fall: he's still on his legs
		if _ko_long:
			carried *= 0.5 # out on his feet: the shot rocks him, it doesn't launch him
		rb.linear_velocity = carried + away * (0.35 if _stumble_dur > 0.0 else 0.6) * (0.5 if _ko_long else 1.0)
	_limbs_together()
	var struck: String = ["head", "chest", "lead_shin"][clampi(zone, 0, 2)]
	var impulse: Vector3 = (drive * 9.0 + Vector3.UP * 1.5) * power * share
	if zone == MoveDB.ZONE_LEGS:
		impulse = (away * 3.0 + global_transform.basis.x * 6.0) * power # legs swept out
	if _stood_on != "" and zone == MoveDB.ZONE_LEGS:
		# The one leg he had is taken the way the kick swings (_leg_taken), his trunk goes back over where it was, and the
		# leg that was held comes last.
		struck = _stood_on + "_shin"
		var swing: Vector3 = away.cross(Vector3.UP) * (-1.0 if move_id == MoveDB.REAR_LEG_KICK else 1.0)
		_leg_goes = swing * HELD_SWEEP_ACROSS - away * HELD_SWEEP_IN + Vector3.UP * HELD_SWEEP_UP
		impulse = Vector3.ZERO
		var foot: PhysicsMaterial = (_rag_bodies[struck] as RigidBody3D).physics_material_override
		_leg_grip = foot.friction
		foot.friction = 0.05 # (kicked off the canvas: his weight on it doesn't hold it there)
		(_rag_bodies["chest"] as RigidBody3D).apply_central_impulse((away - swing * 0.4) * HELD_SWEEP_BACK * WEIGHT_MASS[weight_class])
		# (The shin that takes it goes with it, not in its way.)
		var by: String = "lead" if move_id == MoveDB.LEAD_LEG_KICK else "rear"
		for his: String in [by + "_shin", by + "_thigh"]:
			for mine: String in [_stood_on + "_shin", _stood_on + "_thigh"]:
				(_rag_bodies[mine] as RigidBody3D).add_collision_exception_with(opponent.get("_limb_colliders")[his])
				_pending_pairs.append([_rag_bodies[mine], opponent.get("_limb_colliders")[his]])
	_leg_gone = _stood_on if _leg_goes != Vector3.ZERO else ""
	_stood_on = ""
	(_rag_bodies[struck] as RigidBody3D).apply_central_impulse(impulse)
	(_rag_bodies["chest"] as RigidBody3D).apply_central_impulse(drive * 9.0 * power * share)
	if zone == MoveDB.ZONE_HEAD:
		# The head goes first and takes the shoulders with it, round the way the shot turned it.
		(_rag_bodies["head"] as RigidBody3D).angular_velocity += Vector3.UP * -across * 9.0 * power * share
		(_rag_bodies["chest"] as RigidBody3D).angular_velocity += Vector3.UP * -across * 2.5 * power * share
		if move_id == MoveDB.LEAD_UPPERCUT or move_id == MoveDB.REAR_UPPERCUT or MoveDB.is_knee(move_id):
			(_rag_bodies["head"] as RigidBody3D).angular_velocity += Vector3.UP.cross(away) * 7.0 * power * share
	elif folds:
		(_rag_bodies["chest"] as RigidBody3D).angular_velocity += Vector3.UP.cross(-away) * 2.5 * power * share
	_rag_blend = -1.0
	_body.visible = false


# Body part masses (kg, middleweight) for the ragdoll.
# Shares of a real 80 kg body (trunk about half of it; a forearm carries its glove, a shin its foot).
# The trunk used to be 27 of 66 kg, so the limbs dragged it about.
const RAG_MASSES: Dictionary = {"pelvis": 13.0, "chest": 25.0, "head": 5.8,
	"lead_upper": 2.3, "rear_upper": 2.3, "lead_fore": 2.0, "rear_fore": 2.0,
	"lead_thigh": 9.0, "rear_thigh": 9.0, "lead_shin": 4.6, "rear_shin": 4.6}
# Limp limbs still drag (joint friction, soft tissue): without this the light arms and head
# whip round like a rag instead of flopping like dead weight.
const RAG_ANGULAR_DAMP: Dictionary = {"head": 3.0, "lead_upper": 2.5, "rear_upper": 2.5,
	"lead_fore": 2.5, "rear_fore": 2.5}
# Muscles, as a share of the way to the wanted joint speed per physics step. Under 1 it can never
# overshoot. (The torque used to be a fixed number per kg: on something as easy to turn as a head that
# overshot 20 times over, so the muscles flung every joint back and forth each step and pulled the
# joints up to 12 cm apart - the head coming off the neck.)
const MUSCLE_RESPONSE: float = 0.85
# Staying upright turns more than the hips themselves: they carry the chest, and drag the legs.
# (kg m2, middleweight: what each part has to turn, with what hangs on its joints.)
const BALANCE_LOAD: Dictionary = {"pelvis": 0.9, "chest": 1.6}
const BALANCE_RESPONSE: float = 0.4
const MUSCLE_ROUNDS: int = 3
# How far the joints move, from how a body is built (not from the pose he happened to be hit in: a head
# already snapped back could go as far again). [how far the limb's rest is lifted forward, swing, twist] rad.
const RAG_NECK: Vector3 = Vector3(-0.1, 0.62, 0.7)
const RAG_WAIST: Vector3 = Vector3(-0.2, 0.5, 0.4)
const RAG_SHOULDER: Vector3 = Vector3(0.7, 1.45, 0.8)
const RAG_HIP: Vector3 = Vector3(0.95, 1.35, 0.5)
## How much of a shot goes across him (his own right = +) for every 1 that goes back.
const SIDE_SHOTS: Dictionary = {MoveDB.LEAD_HOOK: -0.7, MoveDB.REAR_HOOK: 0.7, MoveDB.LEAD_HEAD_KICK: -1.0, MoveDB.HEAD_KICK: 1.0,
	MoveDB.LEAD_BODY_KICK: -0.8, MoveDB.BODY_KICK: 0.8}
const STRIKE_PASSES: float = 0.2     # m: what is this near to him of the man who dropped him goes through, it does not shove the body...
const STRIKE_PASSES_FOR: float = 0.3 # ...for the first moments (s)
const RAG_CARRY_MAX: float = 6.0  # m/s: fastest a part's own motion carries into the knockdown
# Body-shot kneel tuning (presentation only; the length and the rules are in FightConfig KNEEL_*).
const KNEEL_SAG_W: float = 0.025     # muscles at the start: he folds and his legs give under gravity...
const KNEEL_SAG_TIME: float = 0.35   # ...for this long, then firm up to...
const KNEEL_HOLD_W: float = 0.11     # ...holding the knee, soft enough to heave and be knocked about
const KNEEL_RISE_W: float = 0.3      # pushing back up
const KNEEL_RISE_FROM: float = 0.72  # share of the kneel when he starts to rise (= _pose_take_knee's)
const KNEEL_FOLD_HIPS: float = 0.9   # m/s: hips thrown back by the body shot...
const KNEEL_FOLD_CHEST: float = 0.5  # ...chest pitched forward over it
const KNEEL_HIT_SLACK: float = 0.28 # s the muscles go loose after a shot on the knee (so it carries)
const KNEEL_HIT_PUSH: float = 3.2    # m/s on the struck part per ~90 damage while he's on the knee (chest gets half)
const KNEEL_CLUTCH: Vector3 = Vector3(0.1, 0.6, -0.2) # rear glove holding the ribs/liver (body space, on the knee)
# Animation hooks: if the rig ever gets an AnimationPlayer with these, they're played; until then
# the procedural pose + active ragdoll above is the fallback (it's what you see now).
const ANIM_HIT_BODY_KNEEL: String = "hit_body_kneel"
const ANIM_SWEEP_KNEE: String = "hit_leg_sweep_knee"
const ANIM_SWEEP_STUMBLE: String = "hit_leg_sweep_stumble"
# Leg sweeps (reaction phase 4; the rules are in FightConfig SWEEP_*): look only.
# A sweep with his other leg held: how the leg he stood on goes (m/s).
const HELD_SWEEP_ACROSS: float = 2.6
const HELD_SWEEP_IN: float = 1.0        # toward the man who holds him
const HELD_SWEEP_UP: float = 0.9
const HELD_SWEEP_FOR: float = 0.2       # s
const HELD_SWEEP_GRIP: float = 0.3      # share of the way to that speed per physics step
const HELD_SWEEP_BACK: float = 14.0     # kg m/s his trunk goes the other way (middleweight)
const SWEEP_KNEE_DROP: float = 0.7      # m/s: hips dropped as the leg is kicked out (knee outcome)
const SWEEP_STUMBLE_DEPTH: float = 1.8  # the stumble dips up to this much deeper than a tired-legs one
const SWEEP_STUMBLE_SWAY: float = 0.75  # sway / scrambling-step strength of the stumble (0..1)
const ANIM_GETUP_KNEEL: String = "getup_kneel"
# Stumble-down tuning (presentation only).
const STUMBLE_KD_MIN: float = 0.65        # s of fighting for balance on a big knockdown...
const STUMBLE_KD_MAX: float = 1.25        # ...up to this on one he nearly stayed up for
const FALL_KO_HOLDS: float = 1.05         # share of the sim's fall his legs still carry some of him: knocked out...
const FALL_KD_HOLDS: float = 1.0          # ...and knocked down
# Knocked out he doesn't stand and then drop: he sinks from the first moment on and tips over as he does.
const GIVES_SINK: float = 0.65            # m his hips are down by the time his legs are done...
const GIVES_EASE: float = 1.3            # ...slowly at first
const GIVES_LEGS: float = 0.6             # what is left in his legs, arms and neck
const GIVES_ARMS: float = 0.03
const GIVES_NECK: float = 0.12
const GIVES_TOPPLE: float = 3.2           # N m per kg of trunk, the way the shot sent him
const STUMBLE_POSTURE_P: float = 20.0     # joints pulled toward the pose he had when hit...
const STUMBLE_POSTURE_FASTEST: float = 7.0 # ...no faster than this (rad/s): a leg caught mid-kick came down so hard it threw his hips
const STUMBLE_TORQUE_PER_KG: float = 40.0 # ...never harder than this (N m per kg)
const STUMBLE_UPRIGHT_P: float = 9.0      # trunk kept upright (fades first: that's losing balance)
const STUMBLE_ARMS: float = 0.25          # the hands come down as he goes: a hurt man doesn't hold his guard
const STUMBLE_FACING: float = 5.0         # his feet are on the canvas: he doesn't spin round like a top as he goes
const STUMBLE_SUPPORT_K: float = 1600.0   # legs holding the pelvis up (N per m, whole body)...
const STUMBLE_SUPPORT_C: float = 260.0
const STUMBLE_SUPPORT_WEIGHT: float = 0.8 # share of his weight the legs carry while he fights for balance
const STUMBLE_SAG: float = 0.14           # ...at a height that sags this much as the knees go
# Delayed KO, out on his feet (reaction phase 3; how long comes from the sim's ko_stumble).
# What he does about it, and how he goes, is in DelayedKO.gd; these say how his body does it.
const KO_BRAKE: float = 1.1              # 1/s: his legs brake his hips and chest a little while they hold (he catches himself with steps now)
const KO_LEG_TONE: float = 0.3           # his legs bend to where his feet and hips are (any stiffer and a leg left behind held its foot up in the air)...
const KO_SWING_TONE: float = 0.2         # ...the one that steps most of all
const KO_ARM_LIMP: float = 0.012
const KO_GLOVE_OFF: float = 0.27         # m from the middle of him: any nearer and it is in his body
const KO_GLOVE_PUSH: float = 70.0        # N
const KO_ARM_ROOM: float = 0.35          # m from the middle of the other man his gloves stay...
const KO_ARM_LONG: float = 0.65          # ...and how far out an arm reaches
const KO_ARM_PULL: float = 42.0          # N m for each radian an arm is from where he throws it...
const KO_ARM_DAMP: float = 4.5           # ...less this for each rad/s it moves
const KO_TOPPLE_SPIN: float = 3.2        # rad/s his trunk is helped over to, once nothing holds him
const KO_PRESS_MAX: float = 5.0          # m/s2: the most his feet push him one way
const KO_IMPULSE_SHARE: float = 0.15      # the KO shot's shove while he's still on his feet (he takes it, then sways)
const KO_SUPPORT_WEIGHT: float = 0.85     # his legs carry this much of him while they hold (up to standing height)
const KO_LIFT_MAX: float = 1.5            # ...and push up to this many times his weight to get him back up to it
const KO_FOOT_UP: float = 0.12            # m: a foot higher than this when he's hit was in the air
const KO_FOOT_BACK: float = 1.5           # ...it is brought back this much harder than a catch step
const KO_FOOT_BACK_MAX: float = 0.9       # s: ...and he stops trying after this long
const KO_CROUCH: float = -0.02        # m lower than his stance he stands while out on his feet: a little taller, his legs loose under him (STUMBLE_CROUCH is the knockdown's)
const KO_HIPS_OPEN: float = 0.5       # his muscles let go of the bent-kneed stance: this far toward straight legs
const KO_KNEES_OPEN: float = 0.6
const UNBLADE_PAIRS: Array = [["pelvis", "chest"], ["pelvis", "lead_thigh"], ["pelvis", "rear_thigh"]] # see _unblade_rest
const STUMBLE_STEP_TIME: float = 0.28     # one catch step
const STUMBLE_STEP_LEN: float = 0.32      # the longest
const STUMBLE_STEP_PAST: float = 0.05     # a little past where his weight is going
const STUMBLE_STAGGER: float = 0.13
const STUMBLE_STEP_LIFT: float = 0.09
const STUMBLE_MAX_TRAVEL: float = 0.6   # no more catch steps once he has stumbled this far (stays in shot)
const STUMBLE_FOOT_KP: float = 1300.0     # foot drive toward its step target (N per m)...
const STUMBLE_FOOT_KD: float = 80.0
const STUMBLE_FOOT_FORCE_MAX: float = 420.0 # ...capped
const STUMBLE_LEG_LIFT: float = 9.0        # m/s2: a stepping leg is picked up, not dragged along the canvas
const STUMBLE_TOPPLE: float = 7.0        # as the strength goes, the trunk tips the way the hit drove him (N m per kg)
const STUMBLE_WOBBLE: float = 5.0         # side-to-side sway torque (N m per kg of trunk)
const STUMBLE_IMPULSE_SHARE: float = 0.5  # the muscles take half the hit's shove at first
const RAG_LEGS_OUT: float = 0.72          # how far the knees open as he goes over (1 = straight; it was 0.95, and he fell like a plank)...
const RAG_LEGS_UNEVEN: float = 0.22       # ...one of them this much less, the other a little more
const RAG_HIPS_OUT: float = 0.6
const RAG_LEGS_OUT_TONE: float = 2.5      # ...and how hard, x RAG_REST_TONE (it was 13: legs held out stiff in the air)
const FEET_OUT: float = 220.0             # N on each foot, as he goes over with it still under him...
const FEET_OUT_SPEED: float = 1.4         # m/s they are helped to
const FEET_OUT_FROM: float = 0.7          # ...from this share of the stumble...
const FEET_OUT_FOR: float = 0.6           # ...until this long after it (s)
const HAND_BRAKE_MAX: float = 15.0        # m/s
const HAND_BRAKE_STEPS: float = 9.0       # physics steps it is spread over (it was 6, but his trunk comes down on his arm faster now that his knees fold)
const HAND_BRAKE_ARM: float = 2.0         # (the upper arm comes down behind it)
const RAG_REST_TONE: float = 0.06         # once down, limbs keep this much tone: he lies there, he doesn't ball up

# ---------------------------------------------------------------- ragdoll self-collision

const JOINTED_PAIRS: Array = [["pelvis", "chest"], ["chest", "head"],
	["chest", "lead_upper"], ["chest", "rear_upper"], ["lead_upper", "lead_fore"],
	["rear_upper", "rear_fore"], ["pelvis", "lead_thigh"], ["pelvis", "rear_thigh"],
	["lead_thigh", "lead_shin"], ["rear_thigh", "rear_shin"]]
var _pending_pairs: Array = [] # [RigidBody3D, RigidBody3D] currently excepted because they overlapped
var _rag_anchor: Dictionary = {} # [parent, child] -> [the joint on the parent, on the child] (their own space)
var _legs_out: bool = false      # his knees have been let go for the fall
var _slides_to: float = 0.0      # which side he goes down to when he is propped up (0: not yet known)
var _slides_off: Vector3 = Vector3.ZERO # ...and off which side of the cage
var _goal_was: Dictionary = {}   # part -> where the get-up pose had it last frame
var _goal_v: Dictionary = {}     # part -> [its speed, its spin] in the get-up pose
var _rag_facing: Dictionary = {} # pelvis / chest -> the way (yaw) he is turned while he fights for balance
var _rag_spin: Dictionary = {}   # part -> its spin as the muscles of this physics step leave it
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
	# The same for the other man: the glove that dropped him is still in his face, and a solid,
	# unstoppable arm would throw him off it. They meet again once they have come apart.
	if opponent == null:
		return
	var limbs: Dictionary = opponent.get("_limb_colliders")
	for part: String in limbs:
		for na: String in names:
			# (The arm that did it is still on its way through: on him within a frame or two, wherever it is now.)
			if _capsule_gap(_rag_bodies[na], limbs[part]) < STRIKE_PASSES:
				(_rag_bodies[na] as RigidBody3D).add_collision_exception_with(limbs[part])
				_pending_pairs.append([_rag_bodies[na], limbs[part]])


var _arm_in: float = 0.0        # s the other man's punching arm still has before it is solid to him again (let_arms_through)
const AFTER_ARM_IN: float = 0.45
const AFTER_LOWEST: float = 0.62       # m: nothing is thrown down at a head or chest lower than this
const AFTER_LOOK_PER_S: float = 2.2    # how quickly he turns to where that one is falling...
const AFTER_LOOK_HIT_PER_S: float = 9.0 # ...and with a punch on its way there
const AFTER_REACH: float = 0.12        # m his arm may be short of it before he moves: he goes in and down after it
const AFTER_REACH_LAST: float = 0.04   # ...and as it gets there
const AFTER_TOUCH: float = 0.05        # m between glove and man that is still a touch
const AFTER_GIVES: float = 0.035       # m a glove goes into a limp head or chest (padding, flesh)
const AFTER_FACE: float = 0.06         # m he keeps between his face and him, bent over him
const AFTER_BEND: float = 0.75         # rad he bends over, at most
const SHOULDER_UP: float = 1.42        # m
const AFTER_STANDS: float = 0.62       # m he keeps from the man he is hitting
const AFTER_IN: float = 0.35           # m he goes in after him, at most...
const AFTER_IN_SPEED: float = 1.9      # ...and how fast (m/s)
const AFTER_HIPS: float = 0.5          # m between their hips, while the other one is still up...
const AFTER_HOLD: float = 0.14         # m short of him: a punch that would end further off than this is not thrown at all
const AFTER_CLEAR: float = 0.85        # ...and once he has stopped
const AFTER_FENCE_MM: int = 600        # he backs no nearer to the fence than this
const AFTER_OUT: float = 0.55         # m he may step back out, once he is done
const AFTER_BACK_SPEED: float = 0.9    # ...and how fast he gives way to keep it (m/s)
const AFTER_HEAD_GOES: float = 1.9     # m/s a limp head is given by a middling punch...
const AFTER_BODY_GOES: float = 0.7     # ...and a chest
const RAG_FRICTION: float = 0.9
const LIMB_DOWN: float = 0.3                  # m: a shin or forearm higher than this isn't lying down yet
const SEAT_FROM: float = 0.35                 # s after he goes over...
const SEAT_FOR: float = 2.5                   # ...for this long
const SEAT_HIGH: Vector2 = Vector2(0.24, 0.32) # m: hips lower than this are down, higher are propped up
const SEAT_PUSH: float = 55.0                 # N
# Knocked out and still propped up (his back on the fence, or sat on his own heels) once his time is up:
const PROPPED: Vector2 = Vector2(0.28, 0.37)  # m: a chest lower than this lies, higher is held up by something
const PROPPED_FOR: float = 2.5                # s after his time is up he is helped down for...
const PROPPED_AFTER: float = 0.15             # ...or, by the fence, from this long after his legs went
const PROPPED_FENCE: float = 0.9              # m from the fence his chest can lean on it
const PROPPED_LONG: float = 1.2               # m he needs to lie down along it
const PROPPED_GRIP: float = 0.05              # friction of whatever holds him up
const PROPPED_LEGS: float = 170.0             # N on each foot, out from under him...
const PROPPED_LEGS_SPEED: float = 1.3         # ...up to this fast (m/s)
const PROPPED_TIP: float = 7.0                # N m per kg of trunk, over to his side...
const PROPPED_TIP_SPIN: float = 2.6           # ...up to this fast (rad/s)

func _is_jointed(a: String, b: String) -> bool:
	for p: Array in JOINTED_PAIRS:
		if (p[0] == a and p[1] == b) or (p[0] == b and p[1] == a):
			return true
	return false


## Re-enable collision between parts as soon as they've separated.
func _update_self_collision() -> void:
	_arm_in = maxf(0.0, _arm_in - get_physics_process_delta_time())
	var passing: bool = _rag_time < STRIKE_PASSES_FOR
	var keep: Array = []
	for pair: Array in _pending_pairs:
		var ra: RigidBody3D = pair[0]
		var rb: PhysicsBody3D = pair[1]
		var down: bool = pair.size() > 2 and _step.has("down") and String(_step.get("leg", "")) == String(pair[2])
		var arm_in: bool = _arm_in > 0.0 and rb is AnimatableBody3D
		if not down and not arm_in and _capsule_gap(ra, rb) > (STRIKE_PASSES if passing and rb is AnimatableBody3D else 0.02):
			ra.remove_collision_exception_with(rb)
		else:
			keep.append(pair)
	_pending_pairs = keep


## Surface gap between two capsule bodies (negative = overlapping).
static func _capsule_gap(a: PhysicsBody3D, b: PhysicsBody3D) -> float:
	var best: float = 9.0
	for ca: Array in _body_capsules(a):
		for cb: Array in _body_capsules(b):
			best = minf(best, _segment_distance(ca[0], ca[1], cb[0], cb[1]) - float(ca[2]) - float(cb[2]))
	return best


## A ragdoll piece as capsules [a, b, radius] in world space (a forearm carries its glove).
static func _body_capsules(rb: PhysicsBody3D) -> Array:
	var out: Array = []
	var all: Array = [[rb.global_transform, rb.get_meta("capsule")]]
	for cs: CollisionShape3D in (rb.get_meta("extra", []) as Array) + ([rb.get_meta("glove")] if rb.has_meta("glove") else []):
		all.append([cs.global_transform, cs.shape])
	for at: Array in all:
		var xf: Transform3D = at[0]
		var c: CapsuleShape3D = at[1]
		var x: Vector3 = xf.basis.y.normalized() * maxf(0.0, c.height * 0.5 - c.radius)
		out.append([xf.origin - x, xf.origin + x, c.radius])
	return out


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
	_ankle.clear()
	_rag_anchor.clear()
	_rag_mesh.clear()
	_rag_blend = -1.0
	_getup_active = false
	_kneel_rag = false
	if _body != null:
		_body.visible = true


## A body part's mesh node, wherever it is now: while ragdolled, that part's ragdoll piece.
func part_node(part: String) -> Node3D:
	if _ragdoll != null and _rag_mesh.has(part):
		return _rag_mesh[part]
	return _parts.get(part)


func head_node() -> Node3D:
	return part_node("head")


## Blood is a second pass over the skin of the head and the torso (null = clean, no pass at all).
## It's on the materials, so the ragdoll's pieces wear it too.
func set_blood(head: Material, body: Material) -> void:
	if _head_mat.next_pass != head:
		_head_mat.next_pass = head
	if _skin_mat.next_pass != body:
		_skin_mat.next_pass = body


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
	# Not on the forearms: it stops a part dead where it touches while the rest of him travels on, and on
	# something that light and quick that opened the elbow by 10 cm.
	rb.continuous_cd = not part.ends_with("_fore")
	rb.collision_layer = LAYER_RAGDOLL
	# Collides with the world, the other fighter AND its own limbs (no clipping through itself).
	# Parts that start out overlapping (a forearm resting against the chest in the guard) get a
	# temporary exception that is lifted as soon as they separate; see _update_self_collision.
	rb.collision_mask = LAYER_WORLD | LAYER_RAGDOLL
	var pm: PhysicsMaterial = PhysicsMaterial.new()
	pm.friction = RAG_FRICTION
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
	rb.set_meta("extra", [])
	if RAG_WIDTH.has(part):
		# One upright capsule is only as wide as the trunk is deep: he rolled like a log and his
		# shoulders and hips sank into the canvas. A second one lies across it.
		var across: CapsuleShape3D = CapsuleShape3D.new()
		across.radius = shape.radius * 0.9
		across.height = maxf(cm.radius * scl.x * 2.0 * 1.06, across.radius * 2.0 + 0.01)
		_add_shape(rb, across, Transform3D(Basis(Vector3.BACK, PI * 0.5), Vector3(0, float(RAG_WIDTH[part]) * scl.y, 0)))
	return rb


const RAG_WIDTH: Dictionary = {"chest": 0.1, "pelvis": -0.02} # part -> how high up it the crossways shape lies


func _add_shape(rb: RigidBody3D, shape: CapsuleShape3D, at: Transform3D) -> void:
	var cs: CollisionShape3D = CollisionShape3D.new()
	cs.shape = shape
	rb.add_child(cs)
	cs.transform = at
	(rb.get_meta("extra") as Array).append(cs)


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
	if part.ends_with("_glove"):
		_attach_glove(part, src, rb, mesh)
	elif part.ends_with("_foot"):
		# The foot is solid too (it used to go through the canvas and the other fighter).
		var cm: CapsuleMesh = src.mesh
		var scl: Vector3 = src.global_transform.basis.get_scale()
		var sole: CapsuleShape3D = CapsuleShape3D.new()
		sole.radius = cm.radius * minf(scl.x, scl.z) * 0.9
		sole.height = maxf(cm.height * scl.y * 0.9, sole.radius * 2.0 + 0.01)
		_add_shape(rb, sole, mesh.transform.orthonormalized())


## Ball joint with a cone limit. `limit` is one of the RAG_* joint ranges: the cone sits round where that
## limb rests on a body (`rest_dir` in the parent's frame, lifted forward), wide enough for the pose he
## is in right now if a hit already took it further.
func _cone(a: String, b: String, at: Vector3, limit: Vector3, rest_dir: Vector3, turned: float = 0.0) -> void:
	var rb_a: RigidBody3D = _rag_bodies[a]
	var rb_b: RigidBody3D = _rag_bodies[b]
	var j: ConeTwistJoint3D = ConeTwistJoint3D.new()
	_ragdoll.add_child(j)
	_remember_anchor(a, b, at)
	var now: Transform3D = rb_b.global_transform
	var lift: float = limit.x if rest_dir == Vector3.DOWN else -limit.x
	var rest: Basis = (rb_a.global_transform.basis * Basis(Vector3.RIGHT, lift) * _rest_basis(rest_dir) * Basis(Vector3.UP, turned)).orthonormalized()
	var swing: float = maxf(limit.y, rest.y.angle_to(now.basis.y) + 0.02)
	var off: Quaternion = (rest.inverse() * now.basis.orthonormalized()).get_rotation_quaternion()
	var twist: float = maxf(limit.z, absf(wrapf(2.0 * atan2(off.y, off.w), -PI, PI)) + 0.02)
	# The joint reads where the two bodies are as it is made: show it the limb at rest, then put it back.
	rb_b.global_transform = Transform3D(rest, at - rest * (_rag_anchor[[a, b]][1] as Vector3))
	j.global_transform = Transform3D(_basis_from_x(rest.y), at) # twist axis (local X) along the limb
	j.set_param(ConeTwistJoint3D.PARAM_SWING_SPAN, swing)
	j.set_param(ConeTwistJoint3D.PARAM_TWIST_SPAN, twist)
	j.set_meta("child", b)
	j.exclude_nodes_from_collision = true
	j.node_a = j.get_path_to(rb_a)
	j.node_b = j.get_path_to(rb_b)
	rb_b.global_transform = now


## Where a joint sits on each of its two parts (their own space).
func _remember_anchor(a: String, b: String, at: Vector3) -> void:
	_rag_anchor[[a, b]] = [(_rag_bodies[a] as Node3D).global_transform.affine_inverse() * at,
		(_rag_bodies[b] as Node3D).global_transform.affine_inverse() * at]


## A forearm that was moving faster than its upper arm (knocked aside by the shot) takes the fall with it: what
## would pull the elbow apart becomes the forearm turning about it.
func _limbs_together() -> void:
	for side: String in ["lead", "rear"]:
		var up: RigidBody3D = _rag_bodies[side + "_upper"]
		var fore: RigidBody3D = _rag_bodies[side + "_fore"]
		var at: Array = _rag_anchor.get([side + "_upper", side + "_fore"], [])
		if at.is_empty():
			continue
		var arm: Vector3 = fore.global_transform.basis * (at[1] as Vector3) # from its middle to the elbow
		var elbow_v: Vector3 = up.linear_velocity + up.angular_velocity.cross(up.global_transform.basis * (at[0] as Vector3))
		var free: Vector3 = fore.linear_velocity - elbow_v
		var line: Vector3 = arm.normalized()
		free -= line * free.dot(line)
		fore.angular_velocity = free.cross(arm) / maxf(arm.length_squared(), 0.0001)
		fore.linear_velocity = elbow_v - fore.angular_velocity.cross(arm)


## How far apart (m) a joint's two parts are right now: 0 = properly connected.
func joint_gap(a: String, b: String) -> float:
	var at: Array = _rag_anchor[[a, b]]
	return ((_rag_bodies[a] as Node3D).global_transform * (at[0] as Vector3)).distance_to(
		(_rag_bodies[b] as Node3D).global_transform * (at[1] as Vector3))

## Topple + self-preservation while ragdolled (handoff sections 4.5 / 4.6):
##  - legs keep some tone at first, more for weak knockdowns, so he tips over like a falling
##    pole instead of folding instantly; the tone fades out (strength ramp)
##  - just before he lands, the arms reach for the floor (catch-fall)
func _ragdoll_muscles(delta: float) -> void:
	_rag_time += delta
	if _rag_time < _stumble_dur:
		if _ko_long:
			_drive_ko(delta)
		else:
			_drive_stumble(delta)
		return
	# Down (or going down): the old topple + catch-fall, timed from when the balance was lost.
	var t_down: float = _rag_time - _stumble_dur
	if stumble_knockdowns:
		# The legs keep a little tone (no knees-to-chest ball); trunk and arms let go, so he doesn't
		# sit there stiff or lift a guard while lying on the canvas.
		var let_go: float = 1.0 - smoothstep(0.0, 0.5, t_down)
		if _stumble_dur > 0.0:
			_let_legs_out()
		_drive_posture(RAG_REST_TONE * (1.0 - smoothstep(0.4, 1.0, t_down)),
			lerpf(RAG_LEGS_OUT_TONE, 1.0, smoothstep(0.35, 0.85, t_down)), let_go, 0.7 * let_go)
	var weak: float = clampf(1.4 - _rag_power, 0.0, 1.0) # 1 = weak knockdown, 0 = huge shot
	if _stumble_dur > 0.0:
		weak = 0.0 # the topple already happened while he stumbled
	var fade: float = smoothstep(0.0, 0.5 + 0.5 * weak, t_down)
	var leg_damp: float = lerpf(4.0 + 8.0 * weak, 1.5, fade)
	if t_down > 0.6 and (_rag_bodies["chest"] as RigidBody3D).global_position.y < 0.35:
		# Flat on the canvas: come to rest (the limbs used to go on twitching now and then).
		leg_damp = RAG_LYING_DAMP
		for part: String in _rag_bodies:
			(_rag_bodies[part] as RigidBody3D).linear_damp = RAG_LYING_DAMP * 0.4
			(_rag_bodies[part] as RigidBody3D).angular_damp = RAG_LYING_DAMP
	for part: String in ["lead_thigh", "rear_thigh", "lead_shin", "rear_shin", "pelvis"]:
		(_rag_bodies[part] as RigidBody3D).angular_damp = leg_damp
	if leg_damp == RAG_LYING_DAMP:
		# (A leg or an arm still up in the air drops first: slowed like the rest it stood there and sank for a second.)
		for limb: Array in [["lead_thigh", "lead_shin"], ["rear_thigh", "rear_shin"], ["lead_upper", "lead_fore"], ["rear_upper", "rear_fore"]]:
			if (_rag_bodies[limb[1]] as Node3D).global_position.y > LIMB_DOWN:
				for part: String in limb:
					(_rag_bodies[part] as RigidBody3D).linear_damp = 0.1
					(_rag_bodies[part] as RigidBody3D).angular_damp = 1.0
	if _caught or t_down > 1.4:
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


## Caught and swept: the shin that hit it carries the leg he stood on away with it (one push only slid it a hand's
## breadth: the canvas and what is left of his balance held it).
func _leg_taken() -> void:
	if _leg_gone == "":
		return
	if _rag_time > HELD_SWEEP_FOR:
		(_rag_bodies[_leg_gone + "_shin"] as RigidBody3D).physics_material_override.friction = _leg_grip
		_leg_gone = ""
		return
	for part: String in ["_shin", "_thigh"]:
		var rb: RigidBody3D = _rag_bodies[_leg_gone + part]
		var goes: Vector3 = _leg_goes * (1.0 if part == "_shin" else 0.5)
		rb.apply_central_impulse((goes - rb.linear_velocity) * rb.mass * HELD_SWEEP_GRIP)


## Going over, his hips can slide out over feet that stay where they are, and he came down sat on his own shins. The
## feet go out from under him instead, away from where his trunk is falling: legs against hips, so it moves the two of
## them apart and nothing else.
func _feet_from_under() -> void:
	if _stumble_dur <= 0.0 or _rag_time < (_ko_fight.gives_at if _ko_long else _stumble_dur * FEET_OUT_FROM) or _rag_time > _stumble_dur + FEET_OUT_FOR:
		return
	var pelvis: RigidBody3D = _rag_bodies["pelvis"]
	var falls: Vector3 = (_rag_bodies["chest"] as RigidBody3D).global_position - pelvis.global_position
	falls.y = 0.0
	if falls.length() < 0.08:
		return # still over his feet
	var out: Vector3 = -falls.normalized()
	for side: String in ["lead", "rear"]:
		var shin: RigidBody3D = _rag_bodies[side + "_shin"]
		var knee: float = (_rag_bodies[side + "_thigh"] as Node3D).global_transform.basis.y.angle_to(shin.global_transform.basis.y)
		var foot: Vector3 = _foot_point(side)
		var w: float = smoothstep(1.4, 2.0, knee) * (1.0 - smoothstep(0.1, 0.4, (foot - pelvis.global_position).dot(out)))
		if w <= 0.0:
			continue
		w *= 1.0 - smoothstep(FEET_OUT_SPEED * 0.4, FEET_OUT_SPEED, (shin.linear_velocity - pelvis.linear_velocity).dot(out)) # (they slide out, they are not kicked out)
		var push: Vector3 = out * (FEET_OUT * WEIGHT_MASS[weight_class] * w)
		shin.apply_force(push, foot - shin.global_position)
		pelvis.apply_central_force(-push)


## A hand whipping down as he falls goes further than a glove is thick in one physics step, so it was in the canvas
## before the canvas pushed back. This is that push a little early: only as much as brings the glove down onto it.
func _hands_meet_canvas(delta: float) -> void:
	for side: String in ["lead", "rear"]:
		var rb: RigidBody3D = _rag_bodies[side + "_fore"]
		if not rb.has_meta("glove"):
			continue
		var cs: CollisionShape3D = rb.get_meta("glove")
		var cap: CapsuleShape3D = cs.shape
		var half: Vector3 = cs.global_transform.basis.y.normalized() * (cap.height * 0.5 - cap.radius)
		var low: Vector3 = cs.global_position - half * signf(half.y)
		var arm: Vector3 = low - rb.global_position
		var vy: float = (rb.linear_velocity + rb.angular_velocity.cross(arm)).y
		var too_fast: float = -vy - maxf(0.0, low.y - cap.radius - global_position.y) / (delta * HAND_BRAKE_STEPS)
		if too_fast <= 0.0:
			continue
		var tq: Vector3 = arm.cross(Vector3.UP)
		var ease: float = 1.0 / rb.mass + _turned_by(side + "_fore", tq).dot(tq)
		rb.apply_impulse(Vector3.UP * (minf(too_fast, HAND_BRAKE_MAX) / ease * HAND_BRAKE_ARM), arm)


## Fighting for balance after a hard hit (the first _stumble_dur seconds of a knockdown). The
## strength fades with a wobble: first he can't keep the trunk upright, then the knees go, then
## the catch steps stop landing and he goes down where the stumble took him.
func _drive_stumble(delta: float) -> void:
	var u: float = clampf(_rag_time / maxf(_stumble_dur, 0.001), 0.0, 1.0)
	var wob: float = sin(_rag_time * TAU * _stumble_wobble_hz + _stumble_phase)
	var s: float = (1.0 - smoothstep(0.15, 1.0, u)) * (1.0 - 0.25 * u * (0.5 + 0.5 * wob))
	var legs: float = 1.0 - 0.6 * smoothstep(0.6, 1.0, u)   # the knees give way late
	var arms: float = STUMBLE_ARMS * (1.0 - u)
	if _gives:
		legs = GIVES_LEGS
		arms = GIVES_ARMS
	if u > 0.85:
		_let_legs_out()
	var up_s: float = s * s                                   # upright goes first
	stumble_debug["strength"] = s
	_drive_posture(s, legs, 1.0, arms, {"head": GIVES_NECK} if _gives else {})

	var pelvis: RigidBody3D = _rag_bodies["pelvis"]
	var chest: RigidBody3D = _rag_bodies["chest"]
	# Keep the trunk upright (and sway it side to side: the wobble).
	for part: String in ["pelvis", "chest"]:
		var rb: RigidBody3D = _rag_bodies[part]
		var up_b: Vector3 = rb.global_transform.basis.y.normalized()
		var tilt: Vector3 = up_b.cross(Vector3.UP)   # axis that rights it, length = sin(angle)
		var w: Vector3 = _rag_spin[part]
		var dw: Vector3 = tilt * STUMBLE_UPRIGHT_P - (w - Vector3.UP * w.dot(Vector3.UP))
		_hold_facing(part, maxf(s, 0.4), delta)
		var tq: Vector3 = Vector3.ZERO
		if dw.length() > 0.0001:
			tq = dw * (BALANCE_RESPONSE * up_s / delta * float(BALANCE_LOAD[part]) * WEIGHT_MASS[weight_class])
		tq += _fall_dir * (STUMBLE_WOBBLE * wob * s * rb.mass * (0.4 if _gives else 1.0)) # roll about the fall line: sways
		# Losing it: tips toward the fall instead of sinking straight down onto his backside.
		tq += Vector3.UP.cross(_fall_dir) * (rb.mass * (GIVES_TOPPLE * smoothstep(0.2, 0.9, u) if _gives else STUMBLE_TOPPLE * smoothstep(0.45, 0.85, u)))
		_twist_part(part, tq.limit_length(STUMBLE_TORQUE_PER_KG * rb.mass))
	# Legs holding the hips up, only while he's still roughly upright and a foot is under him.
	var total: float = 0.0
	for part: String in _rag_bodies:
		total += (_rag_bodies[part] as RigidBody3D).mass
	var upright: float = smoothstep(0.35, 0.8, chest.global_transform.basis.y.normalized().dot(Vector3.UP))
	var under: float = 0.0
	for leg: String in ["lead", "rear"]:
		var fp: Vector3 = _foot_point(leg)
		var flat: float = Vector2(fp.x - pelvis.global_position.x, fp.z - pelvis.global_position.z).length()
		if fp.y < 0.2:
			under = maxf(under, 1.0 - smoothstep(0.25, 0.6, flat))
	var h_t: float = _stand_h - STUMBLE_CROUCH - STUMBLE_SAG * smoothstep(0.35, 1.0, u)
	# Most of his weight is carried (the legs are still under him), plus a spring to his standing
	# height; never more than 1.15x his weight (he can't float), and only with a foot under him.
	var lift: float = total * 9.8 * STUMBLE_SUPPORT_WEIGHT \
		+ STUMBLE_SUPPORT_K * (h_t - pelvis.global_position.y) - STUMBLE_SUPPORT_C * pelvis.linear_velocity.y
	lift = clampf(lift, 0.0, total * 9.8 * 1.15) * s * upright * under
	if _gives:
		# His hips come down evenly, held back by legs that have less and less in them: never let go of, never held up either.
		h_t = _stand_h - STUMBLE_CROUCH - GIVES_SINK * pow(u, GIVES_EASE)
		var sinks: float = -GIVES_SINK * GIVES_EASE * pow(maxf(u, 0.01), GIVES_EASE - 1.0) / _stumble_dur
		lift = total * 9.8 * STUMBLE_SUPPORT_WEIGHT + STUMBLE_SUPPORT_K * (h_t - pelvis.global_position.y) - STUMBLE_SUPPORT_C * (pelvis.linear_velocity.y - sinks)
		lift = clampf(lift, 0.0, total * 9.8) * (1.0 - smoothstep(0.75, 1.0, u)) * lerpf(upright, 1.0, 0.4) * lerpf(under, 1.0, 0.3)
	pelvis.apply_central_force(Vector3.UP * lift)

	# Catch steps: the foot that's furthest behind where he's falling steps under him.
	var com: Vector3 = (pelvis.global_position * pelvis.mass + chest.global_position * chest.mass) / (pelvis.mass + chest.mass)
	var fall: Vector3 = Vector3(chest.linear_velocity.x, 0, chest.linear_velocity.z)
	var lean: Vector3 = Vector3(com.x - pelvis.global_position.x, 0, com.z - pelvis.global_position.z)
	var dir: Vector3 = fall * 0.6 + lean * 4.0 + _fall_dir * 0.3
	dir = dir.normalized() if dir.length() > 0.05 else _fall_dir
	var travelled: float = Vector2(pelvis.global_position.x - _stumble_from.x, pelvis.global_position.z - _stumble_from.z).length()
	if _step.is_empty() and _rag_time >= _step_next and s > (0.6 if _gives else 0.25) and travelled < STUMBLE_MAX_TRAVEL * (0.5 if _gives else 1.0):
		var best: String = "lead"
		var best_d: float = INF
		for leg: String in ["lead", "rear"]:
			var d_ahead: float = (_foot_point(leg) - com).dot(dir)
			if d_ahead < best_d:
				best_d = d_ahead
				best = leg
		var hip_side: float = -0.11 if best == "lead" else 0.11
		# (feet apart and one in front of the other, as he stands, not side by side under him)
		var hip_off: Vector3 = global_transform.basis.x * hip_side - global_transform.basis.z * (STUMBLE_STAGGER if best == "lead" else -STUMBLE_STAGGER)
		# He steps to where his weight will be, as anyone catching himself does. (A fixed step length put
		# the feet behind hips that weren't going that fast, and he hung there on his knees.)
		var going: Vector3 = (Vector3(pelvis.linear_velocity.x, 0, pelvis.linear_velocity.z) * pelvis.mass
			+ Vector3(chest.linear_velocity.x, 0, chest.linear_velocity.z) * chest.mass) / (pelvis.mass + chest.mass)
		var to: Vector3 = Vector3(com.x, 0.05, com.z) + (going * STUMBLE_STEP_TIME).limit_length(STUMBLE_STEP_LEN) \
			+ dir * STUMBLE_STEP_PAST * _stumble_rng.randf_range(0.6, 1.4) + hip_off
		_step = {"leg": best, "from": _foot_point(best), "to": to, "t": 0.0}
		stumble_debug["steps"] = int(stumble_debug.get("steps", 0)) + 1
	for leg: String in ["lead", "rear"]:
		var shin: RigidBody3D = _rag_bodies[leg + "_shin"]
		var fp: Vector3 = _foot_point(leg)
		var want: Vector3
		var k: float = STUMBLE_FOOT_KP
		if not _step.is_empty() and String(_step["leg"]) == leg:
			_step["t"] = float(_step["t"]) + delta / STUMBLE_STEP_TIME
			var ph: float = clampf(float(_step["t"]), 0.0, 1.0)
			want = (_step["from"] as Vector3).lerp(_step["to"], ph) + Vector3.UP * STUMBLE_STEP_LIFT * sin(PI * ph)
			if ph >= 1.0:
				_plant[leg] = _step["to"]
				_step = {}
				_step_next = _rag_time + 0.02
		else:
			want = _plant.get(leg, fp)   # stance foot holds its spot (it's the one taking the weight)
			k *= 0.5
		var vel: Vector3 = shin.linear_velocity
		var f: Vector3 = (want - fp) * k - vel * STUMBLE_FOOT_KD
		f = f.limit_length(STUMBLE_FOOT_FORCE_MAX) * s
		if not _step.is_empty() and String(_step["leg"]) == leg:
			f += Vector3.UP * (STUMBLE_LEG_LIFT * s * (shin.mass + (_rag_bodies[leg + "_thigh"] as RigidBody3D).mass))
		shin.apply_force(f, fp - shin.global_position)


## Out on his feet: gets what he does about it going (DelayedKO.gd). Picked from the knockout itself, never from a clock: the
## same knockout struggles the same way.
func _start_ko_fight(across: float, move_id: int, zone: int, damage: int) -> void:
	_ko_fight = DelayedKO.new()
	var from_below: bool = move_id == MoveDB.LEAD_UPPERCUT or move_id == MoveDB.REAR_UPPERCUT or MoveDB.is_knee(move_id)
	_ko_fight.begin(hash([index, sim_state.ko_stumble, damage, zone, move_id]), _stumble_dur, _fall_dir, across, from_below,
		float(_rag_facing["chest"]) if _rag_facing.has("chest") else 0.0, _room_to_fence(_stumble_from, _fall_dir))
	_ko_side.clear()
	for side: String in ["lead", "rear"]:
		var fore: Vector3 = (_rag_rest[[side + "_upper", side + "_fore"]] as Basis).y.normalized()
		var bends: Vector3 = Vector3.UP.cross(fore)
		_ko_side[side] = [bends.normalized() if bends.length() > 0.05 else Vector3.RIGHT, _rag_rest[["chest", side + "_upper"]]]


## Metres from `from` to the fence going `way` (flat).
static func _room_to_fence(from: Vector3, way: Vector3) -> float:
	var room: float = 9.0
	for wall: int in 8:
		var ang: float = TAU * (float(wall) + 0.5) / 8.0
		var out: Vector3 = Vector3(sin(ang), 0, cos(ang))
		var nears: float = way.dot(out)
		if nears > 0.1:
			room = minf(room, maxf(0.0, Cfg.RING_RADIUS_MM * 0.001 * cos(PI / 8.0) - from.dot(out)) / nears)
	return room


## Out on his feet, one physics step: DelayedKO says what he tries, this makes the ragdoll do it.
func _drive_ko(delta: float) -> void:
	var pelvis: RigidBody3D = _rag_bodies["pelvis"]
	var chest: RigidBody3D = _rag_bodies["chest"]
	var trunk: float = pelvis.mass + chest.mass
	var com: Vector3 = (pelvis.global_position * pelvis.mass + chest.global_position * chest.mass) / trunk
	var speed: Vector3 = (pelvis.linear_velocity * pelvis.mass + chest.linear_velocity * chest.mass) / trunk
	var stepping: String = String(_step.get("leg", ""))
	var feet: Dictionary = {"lead": _foot_point("lead"), "rear": _foot_point("rear")}
	var ko: DelayedKO = _ko_fight
	var was_turned: float = ko.turned
	ko.low = 1.0 - pelvis.global_position.y / maxf(_stand_h, 0.1)
	ko.sits = smoothstep(0.3, 0.45, ko.low) * smoothstep(0.5, 0.8, chest.global_transform.basis.y.normalized().y)
	var to: Dictionary = ko.think(delta, _rag_time, com, speed, feet, stepping, _room_to_fence(com, _fall_dir))
	if not to.is_empty():
		var spot: Vector3 = to["to"]
		for wall: int in 8: # (not through the fence)
			var ang: float = TAU * (float(wall) + 0.5) / 8.0
			var out: Vector3 = Vector3(sin(ang), 0, cos(ang))
			spot -= out * maxf(0.0, spot.dot(out) - (Cfg.RING_RADIUS_MM * 0.001 * cos(PI / 8.0) - GU_FENCE_ROOM))
		stepping = to["leg"]
		_step = {"leg": stepping, "from": feet[stepping], "to": Vector3(spot.x, 0.05, spot.z), "t": 0.0, "time": to["time"], "lift": to["lift"]}
		stumble_debug["steps"] = int(stumble_debug.get("steps", 0)) + 1
	stumble_debug["strength"] = ko.upright

	# Muscles: the legs his stance, as far as each still holds; the trunk and neck; the arms where he throws them.
	for side: String in ["lead", "rear"]:
		var arm: Array = _ko_side[side]
		var stance: Basis = arm[1]
		var dir: Vector3 = chest.global_transform.basis.orthonormalized().inverse() \
			* (Basis(Vector3.UP, float(_rag_facing["chest"])) * (ko.arms[side] as Vector3))
		_rag_rest[["chest", side + "_upper"]] = Basis(Quaternion(stance.y.normalized(), dir.normalized())) * stance
		_rag_rest[[side + "_upper", side + "_fore"]] = Basis(arm[0] as Vector3, float(ko.elbows[side]))
	var give: Dictionary = {"head": ko.neck}
	var facing: Basis = Basis(Vector3.UP, float(_rag_facing["chest"]))
	for side: String in ["lead", "rear"]:
		give[side + "_upper"] = KO_ARM_LIMP
		give[side + "_fore"] = maxf(float(ko.arm_tone[side]) * 0.5, KO_ARM_LIMP)
		give[side + "_thigh"] = float(ko.legs[side]) * (KO_SWING_TONE if stepping == side else KO_LEG_TONE)
		give[side + "_shin"] = give[side + "_thigh"]
	_drive_posture(1.0, 1.0, 0.35 + 0.65 * ko.upright, 1.0, give)
	for side: String in ["lead", "rear"]:
		_throw_arm(side, _clear_of_him(side, facing * (ko.arms[side] as Vector3)), ko.arm_tone[side])
		_glove_out_of_him(side)

	for part: String in ["pelvis", "chest"]:
		_rag_facing[part] = float(_rag_facing[part]) + (ko.turned - was_turned)
		var rb: RigidBody3D = _rag_bodies[part]
		var up_b: Vector3 = rb.global_transform.basis.y.normalized()
		var goal: Vector3 = (Vector3.UP + (ko.lean if part == "chest" else ko.lean_hips)).normalized()
		var w: Vector3 = _rag_spin[part]
		var dw: Vector3 = up_b.cross(goal) * STUMBLE_UPRIGHT_P - (w - Vector3.UP * w.dot(Vector3.UP))
		_hold_facing(part, maxf(ko.upright, 0.15), delta)
		var tq: Vector3 = Vector3.ZERO
		if dw.length() > 0.0001:
			tq = dw * (BALANCE_RESPONSE * ko.upright / delta * float(BALANCE_LOAD[part]) * WEIGHT_MASS[weight_class])
		# (Only until he is on his way over: pushed on after that he was thrown head first off his own knees.)
		var over: Vector3 = Vector3.UP.cross(ko.topple)
		var turning: float = rb.angular_velocity.dot(over.normalized())
		tq += over * (rb.mass * (1.0 - smoothstep(KO_TOPPLE_SPIN * 0.4, KO_TOPPLE_SPIN, turning)))
		_twist_part(part, tq.limit_length(STUMBLE_TORQUE_PER_KG * rb.mass))

	# His legs carry him, up to his standing height, as long as a foot is under him: each knee that gives takes its share away.
	var total: float = 0.0
	for part: String in _rag_bodies:
		total += (_rag_bodies[part] as RigidBody3D).mass
	var standing: float = smoothstep(0.3, 0.7, chest.global_transform.basis.y.normalized().dot(Vector3.UP))
	var under: float = 0.0
	for leg: String in ["lead", "rear"]:
		var fp: Vector3 = feet[leg]
		var flat: float = Vector2(fp.x - pelvis.global_position.x, fp.z - pelvis.global_position.z).length()
		under = maxf(under, (1.0 - smoothstep(0.25, 0.4, fp.y)) * (1.0 - smoothstep(0.45, 0.85, flat)))
	var h_t: float = _stand_h - KO_CROUCH
	var lift: float = total * 9.8 * KO_SUPPORT_WEIGHT * clampf(1.0 - (pelvis.global_position.y - h_t) / 0.04, 0.0, 1.0) \
		+ STUMBLE_SUPPORT_K * (h_t - pelvis.global_position.y) - STUMBLE_SUPPORT_C * pelvis.linear_velocity.y
	lift = clampf(lift, 0.0, total * 9.8 * KO_LIFT_MAX) * ko.carries * standing * under * (1.0 - ko.sunk)
	pelvis.apply_central_force(Vector3.UP * lift)
	# ...and they push along the line from his feet to his weight: off to one side of them, they push him further that way.
	var push: Vector3 = Vector3(com.x - ko.press.x, 0.0, com.z - ko.press.z) * (DelayedKO.TIP_RATE * DelayedKO.TIP_RATE)
	push = push.limit_length(KO_PRESS_MAX) * minf(1.0, lift / (total * 9.8 * KO_SUPPORT_WEIGHT))
	push -= Vector3(speed.x, 0.0, speed.z) * (KO_BRAKE * ko.brakes * ko.carries * under)
	for part: String in ["pelvis", "chest"]:
		var rb: RigidBody3D = _rag_bodies[part]
		rb.apply_central_force(push * rb.mass)

	for leg: String in ["lead", "rear"]:
		_drive_ko_foot(leg, feet[leg], minf(1.0, ko.upright * 1.4))


## The way an arm goes when the man who dropped him stands in it: only as far toward him as there is room. (The glove went
## out through his body: what overlapped when the shot landed passes through until it has come apart.)
func _clear_of_him(side: String, to: Vector3) -> Vector3:
	if opponent == null:
		return to
	var upper: RigidBody3D = _rag_bodies[side + "_upper"]
	var there: Vector3 = (opponent as Node3D).global_position - upper.to_global(_rag_anchor[["chest", side + "_upper"]][1])
	there.y = 0.0
	var far: float = there.length()
	if far < 0.05:
		return to
	there /= far
	var over: float = to.dot(there) - clampf((far - KO_ARM_ROOM) / KO_ARM_LONG, -0.3, 1.0)
	return (to - there * over).normalized() if over > 0.0 else to


## A glove that is inside the other man slides off him, to the side his shoulder is on.
func _glove_out_of_him(side: String) -> void:
	var fore: RigidBody3D = _rag_bodies[side + "_fore"]
	if opponent == null or not fore.has_meta("glove"):
		return
	var him: Vector3 = (opponent as Node3D).global_position
	var glove: Vector3 = (fore.get_meta("glove") as Node3D).global_position
	var off: Vector3 = (glove - him) * Vector3(1, 0, 1)
	var deep: float = KO_GLOVE_OFF - off.length()
	if deep <= 0.0 or glove.y > 1.75:
		return
	var back: Vector3 = ((_rag_bodies["chest"] as Node3D).global_position - him) * Vector3(1, 0, 1)
	var way: Vector3 = (off.normalized() * 0.3 + back.normalized()).normalized()
	var f: Vector3 = way * (minf(deep / 0.1, 1.0) * KO_GLOVE_PUSH) - (fore.linear_velocity * Vector3(1, 0, 1)) * 8.0
	fore.apply_force(f, glove - fore.global_position)


## Throws an arm the way `to` (world), `tone` 0..1: holds up what it weighs, and swings it. (The joint muscles only know the
## upper arm, which is easy to turn; with a forearm and a glove on the end of it they couldn't lift it.)
func _throw_arm(side: String, to: Vector3, tone: float) -> void:
	if tone <= 0.02:
		return
	var upper: RigidBody3D = _rag_bodies[side + "_upper"]
	var fore: RigidBody3D = _rag_bodies[side + "_fore"]
	var shoulder: Vector3 = upper.to_global(_rag_anchor[["chest", side + "_upper"]][1])
	var elbow: Vector3 = fore.to_global(_rag_anchor[[side + "_upper", side + "_fore"]][1])
	var fore_weight: Vector3 = Vector3.UP * (9.8 * fore.mass)
	var hangs: Vector3 = (fore.global_position - elbow).cross(fore_weight)
	var all: Vector3 = (upper.global_position - shoulder).cross(Vector3.UP * (9.8 * upper.mass)) + (fore.global_position - shoulder).cross(fore_weight)
	var is_at: Vector3 = upper.global_transform.basis.y.normalized()
	var off: Vector3 = is_at.cross(to)
	off = off.normalized() * is_at.angle_to(to) if off.length() > 0.001 else Vector3.ZERO
	var spin: Vector3 = (_rag_spin[side + "_upper"] as Vector3) - (_rag_spin["chest"] as Vector3)
	spin -= is_at * spin.dot(is_at)
	var swing: Vector3 = (off.limit_length(1.0) * KO_ARM_PULL - spin * KO_ARM_DAMP) * WEIGHT_MASS[weight_class]
	_twist_part(side + "_fore", hangs * tone)
	_twist_part(side + "_upper", (all - hangs + swing) * tone)
	_twist_part("chest", -(all + swing) * tone)


## One foot of a man out on his feet: on its way to where he steps, or holding its spot.
func _drive_ko_foot(leg: String, fp: Vector3, hold: float) -> void:
	var shin: RigidBody3D = _rag_bodies[leg + "_shin"]
	var stepping: bool = String(_step.get("leg", "")) == leg
	var want: Vector3 = _plant.get(leg, fp)
	var k: float = STUMBLE_FOOT_KP * 1.4
	if stepping:
		var time: float = float(_step.get("time", STUMBLE_STEP_TIME))
		_step["t"] = float(_step["t"]) + get_physics_process_delta_time() / time
		var ph: float = clampf(float(_step["t"]), 0.0, 1.0)
		var from: Vector3 = _step["from"]
		k = STUMBLE_FOOT_KP
		want = from.lerp(_step["to"], ph) + Vector3.UP * float(_step.get("lift", STUMBLE_STEP_LIFT)) * sin(PI * ph)
		if _step.has("down"):
			# Caught mid-kick: the leg is drawn back off the other man first, then set down (straight down it
			# came to rest across his thigh and stayed there). Not done until it is on the canvas.
			k *= KO_FOOT_BACK
			want = from.lerp(_step["to"], smoothstep(0.0, 0.6, ph))
			want.y = lerpf(from.y, 0.05, smoothstep(0.4, 1.0, ph))
			if fp.y > KO_FOOT_UP and float(_step["t"]) < KO_FOOT_BACK_MAX / time:
				ph = minf(ph, 0.99)
		if ph >= 1.0:
			# (Where it really came down: a foot that was late or caught on something isn't dragged the rest of the way.)
			_plant[leg] = Vector3(fp.x, 0.05, fp.z) if fp.y < KO_FOOT_UP else _step["to"]
			_step = {}
			_ko_fight.landed(leg, _rag_time)
	var f: Vector3 = ((want - fp) * k - shin.linear_velocity * STUMBLE_FOOT_KD).limit_length(STUMBLE_FOOT_FORCE_MAX) * hold
	if stepping and not _step.has("down"):
		f += Vector3.UP * (STUMBLE_LEG_LIFT * hold * (shin.mass + (_rag_bodies[leg + "_thigh"] as RigidBody3D).mass))
	shin.apply_force(f, fp - shin.global_position)


## Out on his feet he was nearly always caught throwing something (it takes a counter): a foot still in the
## air was "planted" up there, and he hung on one leg for seconds. It comes down under him instead.
func _ground_feet() -> void:
	var hips: Vector3 = (_rag_bodies["pelvis"] as RigidBody3D).global_position
	for side: String in ["lead", "rear"]:
		var at: Vector3 = _plant[side]
		if at.y < KO_FOOT_UP:
			continue
		var k: float = -1.0 if side == "lead" else 1.0
		var to: Vector3 = Vector3(hips.x, 0.05, hips.z) + global_transform.basis.x * 0.11 * k + global_transform.basis.z * STUMBLE_STAGGER * k
		_plant[side] = to
		if _step.is_empty():
			_step = {"leg": side, "from": at, "to": to, "t": 0.0, "down": true}
			# (Past the other man's legs, not onto them: it came to rest over his thigh and never got down.)
			if opponent != null:
				var limbs: Dictionary = opponent.get("_limb_colliders")
				for part: String in limbs:
					for mine: String in [side + "_thigh", side + "_shin"]:
						if part.ends_with("thigh") or part.ends_with("shin"):
							(_rag_bodies[mine] as RigidBody3D).add_collision_exception_with(limbs[part])
							_pending_pairs.append([_rag_bodies[mine], limbs[part], side])


## Going over, his feet leave the canvas and his hips and knees open: he lands along it, not sat on his heels.
func _let_legs_out() -> void:
	if _legs_out:
		return
	_legs_out = true
	_open_legs(RAG_HIPS_OUT, RAG_LEGS_OUT, RAG_LEGS_UNEVEN * (1.0 if hash([_stumble_count, index]) % 2 == 0 else -1.0))


## The legs his muscles hold, opened from the stance toward straight (0 = as they were, 1 = straight).
func _open_legs(hips: float, knees: float, uneven: float = 0.0) -> void:
	for side: String in ["lead", "rear"]:
		var turn: float = (HIP_TURN_REST - float(_knee_turn.get(side, HIP_TURN_REST))) * (-1.0 if side == "lead" else 1.0)
		for joint: Array in [[["pelvis", side + "_thigh"], _rest_basis(Vector3.DOWN) * Basis(Vector3.UP, turn), hips],
				[[side + "_thigh", side + "_shin"], Basis.IDENTITY, knees + (minf(-uneven, 0.3 * absf(uneven)) if side == "lead" else minf(uneven, 0.3 * absf(uneven)))]]:
			var bent: Quaternion = (_rag_rest[joint[0]] as Basis).get_rotation_quaternion()
			_rag_rest[joint[0]] = Basis(bent.slerp((joint[1] as Basis).get_rotation_quaternion(), joint[2]))


## Turns a trunk part back toward the way he faced when he was hit (plus what a hook turned him).
func _hold_facing(part: String, share: float, delta: float) -> void:
	var front: Vector3 = -(_rag_bodies[part] as RigidBody3D).global_transform.basis.z
	front.y = 0.0
	if front.length() < 0.4:
		return # tipped over: nothing left to turn on
	var off: float = wrapf(float(_rag_facing.get(part, 0.0)) - atan2(-front.x, -front.z), -PI, PI)
	var spin: float = off * STUMBLE_FACING - (_rag_spin[part] as Vector3).y
	_twist_part(part, Vector3.UP * (spin * share * 0.5 / delta / _turned_by(part, Vector3.UP).y))


## Out on his feet: the muscles stop holding the bladed stance (hips turned off the shoulders,
## HIP_BLADE). Held for seconds, that twist rocked his hips and folded his trunk over long before
## his legs went; squared up, he stands the way the delayed KO was tuned. Removes the twist about
## the pelvis's up axis from the spine's and hips' rest pose (keeps every bend).
func _unblade_rest() -> void:
	for pair: Array in UNBLADE_PAIRS:
		if not _rag_rest.has(pair):
			continue
		var q: Quaternion = (_rag_rest[pair] as Basis).get_rotation_quaternion()
		var twist: Quaternion = Quaternion(0.0, q.y, 0.0, q.w)
		if twist.length() < 0.0001:
			continue
		_rag_rest[pair] = Basis(q * twist.normalized().inverse())


func _remember_stand_pose() -> void:
	for pair: Array in JOINTED_PAIRS:
		var a: Node3D = _parts[pair[0]]
		var b: Node3D = _parts[pair[1]]
		_stand_pose[pair] = a.global_transform.basis.orthonormalized().inverse() * b.global_transform.basis.orthonormalized()
	_stand_pose_h = (_parts["pelvis"] as Node3D).global_position.y - global_position.y


## Joint muscles: every jointed pair pulled toward the pose he had when hit (relative to its
## parent), with damping, a torque cap per kg, and `strength` 0..1. `legs` scales the hips/knees,
## `trunk` the spine and neck, `arms` the shoulders and elbows.
func _drive_posture(strength: float, legs: float, trunk: float = 1.0, arms: float = 0.7, give: Dictionary = {}) -> void:
	for part: String in _rag_bodies:
		_rag_spin[part] = (_rag_bodies[part] as RigidBody3D).angular_velocity
	if strength <= 0.0:
		return
	for _round: int in MUSCLE_ROUNDS:
		for pair: Array in _rag_rest:
			var pa: RigidBody3D = _rag_bodies.get(pair[0])
			var pb: RigidBody3D = _rag_bodies.get(pair[1])
			if pa == null or pb == null:
				continue
			var auth: float = strength
			var child: String = pair[1]
			if child.ends_with("_thigh") or child.ends_with("_shin"):
				auth *= legs
			elif child.ends_with("_upper") or child.ends_with("_fore"):
				auth *= arms # arms relax first (like the toolkit's AUTH_ARM)
			else:
				auth *= trunk
			auth *= float(give.get(child, 1.0)) # (one by one: a knee that gives on its own)
			if auth <= 0.0:
				continue
			var want: Basis = pa.global_transform.basis.orthonormalized() * (_rag_rest[pair] as Basis)
			var q: Quaternion = (want * pb.global_transform.basis.orthonormalized().inverse()).get_rotation_quaternion()
			if q.w < 0.0:
				q = -q
			var err: Vector3 = Vector3(q.x, q.y, q.z) * 2.0
			var rel_w: Vector3 = (_rag_spin[pair[1]] as Vector3) - (_rag_spin[pair[0]] as Vector3)
			_muscle(pair[0], pair[1], (err * STUMBLE_POSTURE_P).limit_length(STUMBLE_POSTURE_FASTEST) - rel_w, MUSCLE_RESPONSE * auth,
				STUMBLE_TORQUE_PER_KG * pb.mass * auth / MUSCLE_ROUNDS)

## A joint's muscle for one physics step: takes `share` of the change `dw` (rad/s, child against parent)
## out of it, up to `most` N m, from how hard the two parts are to turn. The joints are done one after
## another and each sees what the ones before it did (`_rag_spin`): the hips and chest sit in several
## joints at once, and when every joint corrected them on its own they overshot and shook him apart.
func _muscle(a: String, b: String, dw: Vector3, share: float, most: float) -> void:
	if not dw.is_finite() or dw.length() < 0.0001:
		return
	var axis: Vector3 = dw.normalized()
	var ease: float = _turned_by(a, axis).dot(axis) + _turned_by(b, axis).dot(axis)
	var tq: Vector3 = (dw * (share / ease / get_physics_process_delta_time())).limit_length(most)
	_twist_part(b, tq)
	_twist_part(a, -tq)


func _twist_part(part: String, tq: Vector3) -> void:
	(_rag_bodies[part] as RigidBody3D).apply_torque(tq)
	_rag_spin[part] = (_rag_spin[part] as Vector3) + _turned_by(part, tq) * get_physics_process_delta_time()


## How a part's spin changes per second under a torque (its capsule's moment of inertia).
func _turned_by(part: String, tq: Vector3) -> Vector3:
	var rb: RigidBody3D = _rag_bodies[part]
	var cap: CapsuleShape3D = rb.get_meta("capsule")
	var axis: Vector3 = rb.global_transform.basis.y.normalized()
	var along: Vector3 = axis * tq.dot(axis)
	var r2: float = cap.radius * cap.radius
	return along / (0.5 * rb.mass * r2) + (tq - along) / (rb.mass * (0.25 * r2 + cap.height * cap.height / 12.0))

## The bottom of a leg's shin (world): where the foot meets the canvas.
func _foot_point(leg: String) -> Vector3:
	var shin: RigidBody3D = _rag_bodies.get(leg + "_shin")
	if shin == null:
		return global_position
	var cap: CapsuleShape3D = shin.get_meta("capsule")
	var half: float = cap.height * 0.5
	var y: Vector3 = shin.global_transform.basis.y.normalized()
	var a: Vector3 = shin.global_position + y * half
	var b: Vector3 = shin.global_position - y * half
	var thigh: RigidBody3D = _rag_bodies.get(leg + "_thigh")
	if thigh == null:
		return a if a.y < b.y else b
	# The end away from the knee.
	return a if a.distance_to(thigh.global_position) > b.distance_to(thigh.global_position) else b


# Elbows and knees are one-way hinges: they bend, they never bend backwards.
const ELBOW_MAX_BEND: float = deg_to_rad(140.0)
const KNEE_MAX_BEND: float = deg_to_rad(138.0)
const MIN_BEND: float = deg_to_rad(2.0)


## Hinge between an upper and lower limb, limited from almost straight to max_bend.
## (Godot's hinge limit is measured as -rotation of body B about the joint's Z axis; verified
## with a physics test, so the limits below are mirrored accordingly.)
func _bend_hinge(upper: String, lower: String, root_pt: Vector3, joint_pt: Vector3, end_pt: Vector3,
		pole: Vector3, max_bend: float, axis: Vector3 = Vector3.ZERO) -> void:
	var u: Vector3 = (joint_pt - root_pt).normalized()
	var l: Vector3 = (end_pt - joint_pt).normalized()
	var n: Vector3 = axis if axis != Vector3.ZERO else u.cross(l)
	if n.length() < 0.001:
		n = pole.cross(u) # straight limb: the bend plane comes from the IK pole
	n = n.normalized()
	var bend0: float = atan2(u.cross(l).dot(n), u.dot(l))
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
	_remember_anchor(upper, lower, joint_pt)
	j.set_meta("axis_local", (_rag_bodies[upper] as Node3D).global_transform.basis.inverse() * n)
	_hinges.append([upper, lower, j])


# ------------------------------------------------------------------ legs of the ragdoll
#
# What a leg can do, measured the way a doctor would: the thigh against the pelvis (forward / back, out / in) and
# which way the KNEECAP points. The drawn thigh carries no twist (see _seg_framed), so a turned-out leg shows only
# in the plane its knee bends in. The hip's twist limit used to be counted from the drawn thigh: with the knee
# already turned out 35 degrees in his stance (68 in a kick) it let the leg roll on out to 90 and more, and the knee
# then folded sideways or up under him.
const HIP_FLEX: float = deg_to_rad(120.0)     # thigh up in front
const HIP_BACK: float = deg_to_rad(18.0)      # thigh behind him
const HIP_OUT: float = deg_to_rad(45.0)
const HIP_IN: float = deg_to_rad(20.0)        # across the other leg
const HIP_TURN_OUT: float = deg_to_rad(45.0)  # kneecap turned out...
const HIP_TURN_IN: float = deg_to_rad(24.0)   # ...and in
const HIP_TURN_REST: float = deg_to_rad(15.0) # ...and at rest
const HIP_SOFT: float = 14.0                  # 1/s: near a limit the leg slows to this times what is left; past it, it is brought back so
const HIP_BACK_IN: float = 6.0                # rad/s, no faster than this
const HIP_SWING_LOAD: float = 3.0                   # the leg swung from its hip is this much harder to turn than its thigh alone (more, never less: no overshoot)...
const HIP_TURN_LOAD: float = 5.0              # ...and rolled in it, with the shin out to one side
const KNEE_STRAIGHT: float = deg_to_rad(8.0)  # straighter than this there is no plane to see: the knee gets the one legs have
# Ankles: the foot is drawn on the shin and was stuck at the angle it had when he was hit.
const ANKLE_LOOSE: float = deg_to_rad(28.0)   # toes point down this much when nothing holds the foot
const ANKLE_DOWN: float = deg_to_rad(50.0)
const ANKLE_UP: float = deg_to_rad(18.0)      # toes up, hanging loose...
const ANKLE_UP_STANDING: float = deg_to_rad(32.0) # ...and with his weight over them
const ANKLE_TIME: float = 0.09                # s
const ANKLE_STANDS: float = 0.28              # m: an ankle lower than this with the shin over it is standing on its foot, or about to (pointed toes held the leg up off the canvas)
var _knee_turn: Dictionary = {}  # side -> how far out the kneecap points on the drawn thigh (rad)
var _ankle: Dictionary = {}      # side -> {"mesh", "sole", "at": ankle on the shin, "off": sole's place on the mesh, "pitch", "yaw", "set"}


## The axis (world) this knee bends about, and `_knee_turn` with it.
func _knee_axis(side: String, hip: Vector3, knee: Vector3, ankle: Vector3) -> Vector3:
	var thigh: Basis = (_rag_bodies[side + "_thigh"] as Node3D).global_transform.basis.orthonormalized()
	var k: float = -1.0 if side == "lead" else 1.0
	var u: Vector3 = (knee - hip).normalized()
	var l: Vector3 = (ankle - knee).normalized()
	var n: Vector3 = u.cross(l)
	if u.angle_to(l) < KNEE_STRAIGHT:
		n = (_joint_world[side + "_knee_pole"] as Vector3).cross(u)
	n = thigh.inverse() * n
	var out: float = atan2(n.z * k, -n.x)
	if u.angle_to(l) < KNEE_STRAIGHT:
		out = clampf(out, -HIP_TURN_IN * 0.5, HIP_TURN_OUT * 0.8)
	_knee_turn[side] = out
	return thigh * Vector3(-cos(out), 0.0, sin(out) * k)


## The stance his leg muscles hold, in the plane his knees really bend in now. A man hit in the middle of a kick has his
## knee turned another way than in his stance, and muscles pulling it toward the stance's bend pulled it sideways
## against its own hinge (14 degrees off it). The hip turns the leg back to the stance instead.
func _fit_leg_rest() -> void:
	for side: String in ["lead", "rear"]:
		var k: float = -1.0 if side == "lead" else 1.0
		var knee: Array = [side + "_thigh", side + "_shin"]
		var hip: Array = ["pelvis", side + "_thigh"]
		var shin: Vector3 = (_rag_rest[knee] as Basis).y.normalized()
		var bend: float = shin.angle_to(Vector3.UP)
		var now: float = _knee_turn[side]
		var stance: float = atan2(-shin.x * k, -shin.z) if bend > KNEE_STRAIGHT else HIP_TURN_REST # (the shin goes back, the kneecap is the other side)
		_rag_rest[hip] = (_rag_rest[hip] as Basis) * Basis(Vector3.UP, (stance - now) * k)
		_rag_rest[knee] = Basis(Vector3(-cos(now), 0.0, sin(now) * k), bend)


## A ragdoll leg's angles in its hip (rad): x forward (+) / back, y out (+) / in, z kneecap out (+) / in.
func hip_angles(side: String) -> Vector3:
	var k: float = -1.0 if side == "lead" else 1.0
	var local: Basis = (_rag_bodies["pelvis"] as Node3D).global_transform.basis.orthonormalized().inverse() \
		* (_rag_bodies[side + "_thigh"] as Node3D).global_transform.basis.orthonormalized()
	var d: Vector3 = local.y
	var rest: Basis = Basis(Vector3.RIGHT, RAG_HIP.x) * _rest_basis(Vector3.DOWN)
	var swung: Basis = Basis(Quaternion(rest.y, d)) * rest if rest.y.dot(d) > -0.999 else rest
	var turn: Basis = swung.inverse() * local
	return Vector3(atan2(-d.z, -d.y), asin(clampf(d.x * k, -1.0, 1.0)), wrapf(atan2(turn.z.x, turn.z.z) * k + float(_knee_turn[side]), -PI, PI))


## Face down with his knees still under him and his seat in the air: nobody who is out stays like that, his knees slide
## out from under his weight. (On a dry canvas, with limbs that come to rest, they stuck.) Legs against hips, as in
## _feet_from_under: it opens him out and moves him nowhere.
func _seat_comes_down() -> void:
	var t: float = _rag_time - _stumble_dur - SEAT_FROM
	if not stumble_knockdowns or t < 0.0 or t > SEAT_FOR + 0.2:
		return
	var pelvis: RigidBody3D = _rag_bodies["pelvis"]
	var chest: Vector3 = (_rag_bodies["chest"] as Node3D).global_position
	var high: float = smoothstep(SEAT_HIGH.x, SEAT_HIGH.y, pelvis.global_position.y) * (1.0 - smoothstep(0.35, 0.45, chest.y)) \
		* smoothstep(0.0, 0.3, t) * (1.0 - smoothstep(SEAT_FOR - 0.4, SEAT_FOR, t))
	var out: Vector3 = (pelvis.global_position - chest) * Vector3(1, 0, 1)
	for side: String in ["lead", "rear"]:
		var shin: RigidBody3D = _rag_bodies[side + "_shin"]
		shin.physics_material_override.friction = lerpf(RAG_FRICTION, 0.1, minf(1.0, high * 3.0))
		if high <= 0.0 or out.length() < 0.05:
			continue
		for part: String in [side + "_thigh", side + "_shin"]: # (come to rest too soon, he stays propped up)
			(_rag_bodies[part] as RigidBody3D).angular_damp = lerpf((_rag_bodies[part] as RigidBody3D).angular_damp, 1.5, high)
			(_rag_bodies[part] as RigidBody3D).linear_damp = lerpf((_rag_bodies[part] as RigidBody3D).linear_damp, 0.2, high)
		var push: Vector3 = out.normalized() * (SEAT_PUSH * WEIGHT_MASS[weight_class] * high)
		shin.apply_central_force(push)
		pelvis.apply_central_force(-push)


## Nobody who is out stays sat up. With his head and back on the fence and his heels under him he was wedged there: his feet
## slide out from under him and he goes down along the chain link onto his side, the way he is already leaning.
func _slides_down() -> void:
	if _stumble_dur <= 0.0 or sim_state == null or sim_state.is_ko == 0:
		return
	var pelvis: RigidBody3D = _rag_bodies["pelvis"]
	var chest: RigidBody3D = _rag_bodies["chest"]
	# (Going down the fence it starts as his legs go: by the time he is due on the canvas he would be stuck on it.)
	var from: float = _stumble_dur
	if _ko_long and Footprint.room(chest.global_position) < PROPPED_FENCE * 0.6:
		from = minf(from, _ko_fight.gives_at + PROPPED_AFTER)
	var t: float = _rag_time - from
	if t < 0.0 or t > PROPPED_FOR + 0.2:
		return
	var up: Vector3 = chest.global_transform.basis.y.normalized()
	var w: float = smoothstep(PROPPED.x, PROPPED.y, chest.global_position.y) * smoothstep(0.0, 0.2, t) * (1.0 - smoothstep(PROPPED_FOR - 0.3, PROPPED_FOR, t))
	# Nothing of him grips the canvas any more: knees, hands and heels that held him up slide away under his weight.
	for part: String in _rag_bodies:
		var grip: PhysicsMaterial = (_rag_bodies[part] as RigidBody3D).physics_material_override
		grip.friction = minf(lerpf(RAG_FRICTION, PROPPED_GRIP, w), grip.friction if part.ends_with("_shin") else RAG_FRICTION) # (shins: _seat_comes_down has them too)
	# (The rest only sat up: face down over his knees it stood him on his head. _seat_comes_down does those.)
	w *= smoothstep(0.05, 0.3, up.y)
	if w <= 0.0:
		return
	# Out: away from the side he leans on, or from the way his trunk hangs.
	var out: Vector3 = (pelvis.global_position - chest.global_position) * Vector3(1, 0, 1)
	if _slides_off == Vector3.ZERO:
		_slides_off = Footprint.nearest(chest.global_position) * -(1.0 - smoothstep(PROPPED_FENCE * 0.4, PROPPED_FENCE, Footprint.room(chest.global_position)))
	out = out.limit_length(1.0 - _slides_off.length()) + _slides_off
	if out.length() < 0.05:
		return
	out = out.normalized()
	var forward: float = smoothstep(0.0, 0.15, (chest.global_position - pelvis.global_position).dot(out)) # (over his feet already: they stay behind him)
	for side: String in ["lead", "rear"]:
		var shin: RigidBody3D = _rag_bodies[side + "_shin"]
		var goes: float = (shin.linear_velocity - pelvis.linear_velocity).dot(out)
		var under: float = (1.0 - smoothstep(0.3, 0.6, (_foot_point(side) - pelvis.global_position).dot(out))) * (1.0 - forward)
		var push: Vector3 = out * (PROPPED_LEGS * WEIGHT_MASS[weight_class] * w * under * (1.0 - smoothstep(PROPPED_LEGS_SPEED * 0.4, PROPPED_LEGS_SPEED, goes)))
		shin.apply_force(push, _foot_point(side) - shin.global_position)
		pelvis.apply_central_force(-push)
	var along: Vector3 = Vector3.UP.cross(out)
	if _slides_to == 0.0:
		var leans: float = up.dot(along) + (chest.linear_velocity - pelvis.linear_velocity).dot(along) * 0.3
		# (Not into the corner: there is no room to lie down in there.)
		leans += smoothstep(0.0, PROPPED_LONG, _room_to_fence(chest.global_position, along)) - smoothstep(0.0, PROPPED_LONG, _room_to_fence(chest.global_position, -along))
		_slides_to = 1.0 if leans >= 0.0 else -1.0
	var over: Vector3 = Vector3.UP.cross(along * _slides_to)
	# (By his chest: turned by his hips he was levered up over his own knees.)
	chest.apply_torque(over * (PROPPED_TIP * chest.mass * w * (1.0 - smoothstep(PROPPED_TIP_SPIN * 0.4, PROPPED_TIP_SPIN, chest.angular_velocity.dot(over)))))


## Hips stop where hips stop: softly, slowing as they get there. (The physics joint is one round cone, which has to
## be wide enough for a knee to the chest and so let the legs spread to 78 degrees and cross to 64.)
func _legs_give_like_legs() -> void:
	if not stumble_knockdowns or _rag_spin.is_empty():
		return
	var pelvis: Basis = (_rag_bodies["pelvis"] as Node3D).global_transform.basis.orthonormalized()
	for side: String in ["lead", "rear"]:
		var k: float = -1.0 if side == "lead" else 1.0
		var thigh: String = side + "_thigh"
		var along: Vector3 = (_rag_bodies[thigh] as Node3D).global_transform.basis.y.normalized()
		var at: Vector3 = hip_angles(side)
		var outward: Vector3 = along.cross(pelvis.x * k)
		# (Lying with the leg straight out to the side there is no forward or back to speak of.)
		if outward.length() > 0.45:
			_hip_stop(thigh, pelvis.x, at.x, -HIP_BACK, HIP_FLEX, HIP_SWING_LOAD)
		if outward.length() > 0.05:
			_hip_stop(thigh, outward.normalized(), at.y, -HIP_IN, HIP_OUT, HIP_SWING_LOAD)
		var bent: float = along.cross((_rag_bodies[side + "_shin"] as Node3D).global_transform.basis.y.normalized()).length_squared()
		_hip_stop(thigh, along * k, at.z, -HIP_TURN_IN, HIP_TURN_OUT, 1.0 + HIP_TURN_LOAD * bent)


## One of the hip's three limits. `axis`: turning the thigh about it makes the angle `at` grow.
func _hip_stop(thigh: String, axis: Vector3, at: float, low: float, high: float, heavy: float) -> void:
	var rate: float = ((_rag_spin[thigh] as Vector3) - (_rag_spin["pelvis"] as Vector3)).dot(axis)
	var most: float = maxf((high - at) * HIP_SOFT, -HIP_BACK_IN)
	var least: float = minf((low - at) * HIP_SOFT, HIP_BACK_IN)
	var want: float = clampf(rate, least, most) if least < most else 0.0
	if absf(want - rate) > 0.001:
		_muscle("pelvis", thigh, axis * (want - rate), MUSCLE_RESPONSE * heavy, STUMBLE_TORQUE_PER_KG * (_rag_bodies[thigh] as RigidBody3D).mass)


func _start_ankle(side: String) -> void:
	var mesh: Node3D = _rag_mesh[side + "_foot"]
	var shin: Node3D = _rag_bodies[side + "_shin"]
	var sole: CollisionShape3D = ((shin as RigidBody3D).get_meta("extra") as Array).back()
	var at: Vector3 = shin.to_local(_foot_point(side))
	var toes: Vector3 = mesh.transform.basis.y.normalized() # down the shin = +Y; the kneecap's side of it from _knee_turn
	var k: float = -1.0 if side == "lead" else 1.0
	var out: float = _knee_turn[side]
	var ahead: Vector3 = Vector3(sin(out) * k, 0.0, cos(out))
	var flat: Vector3 = Vector3(toes.x, 0.0, toes.z)
	_ankle[side] = {"mesh": mesh, "sole": sole, "from": mesh.transform, "off": mesh.transform.orthonormalized().affine_inverse() * sole.transform,
		"at": Vector3(0.0, at.y, 0.0), "pitch0": asin(clampf(toes.y, -1.0, 1.0)), "pitch": asin(clampf(toes.y, -1.0, 1.0)),
		"yaw0": ahead.signed_angle_to(flat, Vector3.UP) if flat.length() > 0.2 else 0.0, "ahead": ahead, "set": asin(clampf(toes.y, -1.0, 1.0))}
	(_ankle[side] as Dictionary)["yaw"] = (_ankle[side] as Dictionary)["yaw0"]


## Loose ankles: a foot he stands on lies flat on the canvas, any other hangs from its shin, and both point where the
## knee does. Drawn every step; the solid sole follows in coarser ones (changing a shape is not free).
func _ankles(delta: float) -> void:
	# (Out on his feet he stands on his ankles, not on toes that can't bend: those held a foot up off the canvas for good.)
	var standing: bool = _ko_long and _ko_fight != null and _rag_time < _ko_fight.gives_at and not _getup_active
	for side: String in _ankle:
		var a: Dictionary = _ankle[side]
		if standing != (a["sole"] as CollisionShape3D).disabled and not _getup_active:
			(a["sole"] as CollisionShape3D).disabled = standing
		var shin: Transform3D = (_rag_bodies[side + "_shin"] as Node3D).global_transform.orthonormalized()
		var want: float = ANKLE_LOOSE
		if (shin * (a["at"] as Vector3)).y < ANKLE_STANDS + global_position.y:
			# Flat on the canvas, if the shin stands over it; lying down, the leg's own weight points the toes a little.
			var ahead: Vector3 = shin.basis * (a["ahead"] as Vector3)
			var flat: float = atan2(ahead.y, maxf(0.01, -shin.basis.y.y))
			want = lerpf(ANKLE_LOOSE, flat, smoothstep(0.35, 0.7, -shin.basis.y.y))
		want = clampf(want, -ANKLE_UP_STANDING if standing else -ANKLE_UP, ANKLE_DOWN)
		var ease: float = 1.0 - exp(-delta / ANKLE_TIME)
		a["pitch"] = lerpf(a["pitch"], want, ease)
		a["yaw"] = lerpf(a["yaw"], clampf(a["yaw0"], -0.3, 0.3), ease)
		# Toes from where they were drawn at the hit to where they belong now, about the ankle.
		var yaw: Basis = Basis(Vector3.UP, float(a["yaw"]) - float(a["yaw0"]))
		var out: Vector3 = Basis(Vector3.UP, float(a["yaw"])) * (a["ahead"] as Vector3)
		var tip: Basis = Basis(Vector3.UP.cross(out).normalized(), float(a["pitch0"]) - float(a["pitch"]))
		var turn: Basis = tip * yaw
		var from: Transform3D = a["from"]
		var at: Vector3 = a["at"]
		(a["mesh"] as Node3D).transform = Transform3D(turn * from.basis, at + turn * (from.origin - at))
		if absf(float(a["pitch"]) - float(a["set"])) > 0.14 and not _getup_active:
			a["set"] = a["pitch"]
			(a["sole"] as CollisionShape3D).transform = (a["mesh"] as Node3D).transform.orthonormalized() * (a["off"] as Transform3D)


func _begin_getup() -> void:
	_plan_getup()
	_getup_active = true
	# The canvas, the fence and the other man stay solid; his own limbs don't catch on each other any more
	# (the poses keep them clear, but a knee brushing his ribs used to stop the foot halfway there).
	_pending_pairs.clear()
	for one: String in _rag_bodies:
		for other: String in _rag_bodies:
			if one != other:
				(_rag_bodies[one] as RigidBody3D).add_collision_exception_with(_rag_bodies[other])
	# His ankles bend now: the stiff foot of the fall would dig its toes in as the shin leans over it.
	for shin: String in ["lead_shin", "rear_shin"]:
		for foot: CollisionShape3D in (_rag_bodies[shin] as Node).get_meta("extra", []):
			foot.disabled = true
	# The hips give a little more than in the fall, so that a leg can be brought right up under him.
	for joint: Node in _ragdoll.get_children():
		if joint is ConeTwistJoint3D and String(joint.get_meta("child", "")).ends_with("_thigh"):
			(joint as ConeTwistJoint3D).swing_span = RAG_HIP.y * 1.3
			(joint as ConeTwistJoint3D).twist_span = RAG_HIP.z * 2.2
	for part: String in _rag_bodies:
		var rb: RigidBody3D = _rag_bodies[part]
		rb.angular_damp = 2.0
		rb.linear_damp = 0.15


## Physics get-up: every part keeps its mass, gravity and collisions, and its muscles pull it along with
## the get-up pose. That pose starts from how he lies, so nothing yanks him about: weak and heavy at
## first, then the arm and the legs push him up off the canvas.
func _drive_getup() -> void:
	_track_animated(lerpf(0.1, 0.42, smoothstep(0.0, 0.3, _getup_g)), GETUP_TRACK_GAIN)

## Muscles that follow the animated pose: each body's velocity is pulled toward the one that
## would carry it onto its animated part, `w` (0..1) of the way per physics step. Low `w` = weak,
## sagging under gravity and easily knocked about; high = holds the pose.
func _track_animated(w: float, gain: float = KNEEL_TRACK_GAIN) -> void:
	for part: String in _rag_bodies:
		var rb: RigidBody3D = _rag_bodies[part]
		var src: MeshInstance3D = _parts[part]
		var tgt: Transform3D = src.global_transform
		var want_v: Vector3 = (tgt.origin - rb.global_position) * gain
		var moving: Array = _goal_v.get(part, [Vector3.ZERO, Vector3.ZERO]) # (get-ups: how fast the pose itself moves, so he doesn't trail behind it)
		want_v += moving[0]
		rb.linear_velocity = rb.linear_velocity.lerp(want_v, w)
		var q_t: Quaternion = tgt.basis.orthonormalized().get_rotation_quaternion()
		var q_c: Quaternion = rb.global_transform.basis.orthonormalized().get_rotation_quaternion()
		var q: Quaternion = (q_t * q_c.inverse()).normalized()
		if q.w < 0.0:
			q = -q
		var ang: float = 2.0 * acos(clampf(q.w, -1.0, 1.0))
		var s: float = sqrt(maxf(0.0, 1.0 - q.w * q.w))
		var axis: Vector3 = Vector3(q.x, q.y, q.z) / s if s > 0.0001 else Vector3.ZERO
		rb.angular_velocity = rb.angular_velocity.lerp(axis * ang * gain + (moving[1] as Vector3), w)


## Plays `anim_name` if the rig has an AnimationPlayer child that knows it. There is none yet, so this
## returns false and the procedural pose + active ragdoll carry it (the fallback).
func _play_anim(anim_name: String) -> bool:
	var ap: AnimationPlayer = get_node_or_null("AnimationPlayer") as AnimationPlayer
	if ap == null or not ap.has_animation(anim_name):
		return false
	ap.play(anim_name)
	return true


## Body-shot kneel (reaction phase 2), played by the active ragdoll: the ragdoll is built from his
## standing pose and its muscles follow the animated clutch-and-kneel pose (_pose_take_knee).
## Weak at first, so he folds over the shot and his legs give under real gravity; firmer on the
## knee, soft enough to heave and to be knocked about by shots; strongest as he pushes back up.
## A hard shot hands the same ragdoll to the knockdown (start_ragdoll), going limp from the knee.
func _start_kneel_ragdoll(total_frames: int, swept: bool = false) -> void:
	_build_ragdoll()
	_kneel_rag = true
	_kneel_total = maxi(1, total_frames)
	_kneel_t = 0.0
	_kneel_slack = 0.0
	_rag_time = 0.0
	_stumble_dur = 0.0
	_ko_long = false # (left over from a delayed KO: his feet stayed out of the canvas's way)
	_caught = true # no catch-fall reach: he's going to a knee, not the canvas
	var away: Vector3 = global_transform.basis.z
	if opponent != null:
		away = global_position - opponent.global_position
		away.y = 0.0
		away = away.normalized() if away.length() > 0.01 else global_transform.basis.z
	var fold: float = 0.6 if reduced_motion else 1.0
	for part: String in _rag_bodies:
		var rb: RigidBody3D = _rag_bodies[part]
		var carried: Vector3 = _velocity * 0.8
		if _part_vel.has(part):
			carried = (_part_vel[part] as Vector3).limit_length(RAG_CARRY_MAX)
		carried.y = maxf(carried.y, -0.2)
		rb.linear_velocity = carried
	if swept:
		# Leg kicked out from under him: the hips drop and twist off the kicked leg, the chest
		# pitches forward over the knee as the lead hand reaches down.
		var side: Vector3 = global_transform.basis.x
		(_rag_bodies["pelvis"] as RigidBody3D).linear_velocity += (Vector3.DOWN * SWEEP_KNEE_DROP + side * 0.3) * fold
		(_rag_bodies["chest"] as RigidBody3D).linear_velocity += (-away * 0.25 + Vector3.DOWN * 0.3) * fold
	else:
		# Folds round the shot: hips go back, chest and head come forward and down.
		(_rag_bodies["pelvis"] as RigidBody3D).linear_velocity += away * KNEEL_FOLD_HIPS * fold
		(_rag_bodies["chest"] as RigidBody3D).linear_velocity += (-away * KNEEL_FOLD_CHEST + Vector3.DOWN * 0.4) * fold
	kneel_debug = {"started": true}


func _drive_kneel(delta: float) -> void:
	_kneel_t += delta
	var u: float = clampf(_kneel_t * 60.0 / float(_kneel_total), 0.0, 1.0)
	var w: float = lerpf(KNEEL_SAG_W, KNEEL_HOLD_W, smoothstep(0.0, KNEEL_SAG_TIME, _kneel_t))
	w = lerpf(w, KNEEL_RISE_W, smoothstep(KNEEL_RISE_FROM, KNEEL_RISE_FROM + 0.12, u))
	if _kneel_slack > 0.0:
		_kneel_slack = maxf(0.0, _kneel_slack - delta)
		w *= lerpf(1.0, 0.12, _kneel_slack / KNEEL_HIT_SLACK)
	_track_animated(w)


## A clean shot while he's on the knee moves the ragdoll for real (muscles pull him back after).
func _kneel_hit(zone: int, damage: int, counter: bool) -> void:
	var away: Vector3 = global_transform.basis.z
	if opponent != null:
		away = global_position - opponent.global_position
		away.y = 0.0
		away = away.normalized() if away.length() > 0.01 else away
	var s: float = clampf(float(damage) / 90.0, 0.3, 1.5) * (1.4 if counter else 1.0)
	if reduced_motion:
		s *= 0.5
	var part: String = ["head", "chest", "lead_thigh"][clampi(zone, 0, 2)]
	var rb: RigidBody3D = _rag_bodies.get(part)
	if rb == null:
		return
	_kneel_slack = KNEEL_HIT_SLACK * clampf(s, 0.5, 1.0)
	rb.linear_velocity += (away + Vector3.UP * 0.15) * KNEEL_HIT_PUSH * s
	if part != "chest":
		(_rag_bodies["chest"] as RigidBody3D).linear_velocity += away * KNEEL_HIT_PUSH * 0.5 * s # the torso rocks with it
	kneel_debug["hits"] = int(kneel_debug.get("hits", 0)) + 1


func _begin_ragdoll_blend() -> void:
	for part: String in _rag_bodies:
		var rb: RigidBody3D = _rag_bodies[part]
		rb.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
		rb.freeze = true
		_rag_from[part] = rb.global_transform
	_rag_blend = 0.0
	_blend_time = RAGDOLL_BLEND_TIME


## Blend from the ragdoll to the animated pose, joint by joint from the hips out: each part turns from
## how it was to how it should be and hangs on its parent's joint, so nothing comes apart on the way.
## (Every part used to slide there on its own straight line.)
func _drive_ragdoll_blend(t: float) -> void:
	var e: float = t * t * (3.0 - 2.0 * t)
	var root: String = "pelvis"
	(_rag_bodies[root] as Node3D).global_transform = (_rag_from[root] as Transform3D).interpolate_with(_part_goal(root), e)
	for pair: Array in JOINTED_PAIRS:
		var pa: RigidBody3D = _rag_bodies[pair[0]]
		var pb: RigidBody3D = _rag_bodies[pair[1]]
		var from: Transform3D = (_rag_from[pair[0]] as Transform3D).affine_inverse() * (_rag_from[pair[1]] as Transform3D)
		var to: Transform3D = _part_goal(pair[0]).affine_inverse() * _part_goal(pair[1])
		var pin: Vector3 = _rag_anchor[pair][1]
		var turn: Basis = Basis(from.basis.get_rotation_quaternion().slerp(to.basis.get_rotation_quaternion(), e))
		pb.global_transform = pa.global_transform * Transform3D(turn, (from * pin).lerp(to * pin, e) - turn * pin)
	_blend_gloves(e)


## Where the animated pose has a part (no scale).
func _part_goal(part: String) -> Transform3D:
	var xf: Transform3D = (_parts[part] as Node3D).global_transform
	return Transform3D(xf.basis.orthonormalized(), xf.origin)

# =========================================================================== limbs

var _joint_world: Dictionary = {}


var ik_debug: Dictionary = {} # last solved joints per limb (for tests): [root, joint, end]


# Joint limits for the animated rig (the ragdoll has its own physics joints). Without them a
# pole that points the wrong way, a spring overshoot or the torso turning over a kick can bend
# a knee backwards or swing a leg behind the hips.
const KNEE_MIN_FWD: float = -0.1    # knee bend vs the pelvis' forward: forward or sideways only
const WAIST_TWIST_MAX: float = 0.64 # rad the shoulders may turn past the hips (~37 degrees)
const THIGH_BACK_MAX: float = 0.39  # thigh may point at most ~23 degrees behind straight down (0.4 left no margin for the check's 0.41)
const ELBOW_HOME: Vector2 = Vector2(2.0, 2.4) # strike clock: when the elbows turn back to the guard
const ELBOW_MIN_DOT: float = -0.05  # elbow bend vs outward / down / back
const HAND_BEHIND_MAX: float = 0.12 # hand at most this far behind its shoulder (m)
const HAND_CROSS_MAX: float = 0.12  # hand at most this far past the body's centre line (m)
const HAND_NEAR_MIN: float = 0.17   # ...and never folded in closer to it than this (limp arms after a big shot: the elbow would flip round)
const HAND_ABOVE_MAX: float = 0.45
const HAND_BELOW_MAX: float = 0.8


func _place_arm(side: String, shoulder: Vector3, hand: Vector3, pole: Vector3, limited: bool = false) -> void:
	# `hand` is where the middle of the fist goes; the arm is solved to the wrist behind it, and again if the
	# wrist can't bend as far as that asked for.
	hand = shoulder + (hand - shoulder).limit_length(UPPER_ARM + FOREARM + GloveMesh.HAND - 0.002)
	var k: Vector3 = _knuckle_dir(side, shoulder, hand, pole)
	var give: float = maxf(WRIST_BEND_MAX, float((_palm.get(side, {}) as Dictionary).get("bend", 0.0)))
	var was: Array = _elbow_at.get(side, [])
	var pts: Array[Vector3] = _solve_arm(side, shoulder, hand - k * GloveMesh.HAND, pole, limited, was)
	for _i: int in 3:
		var k2: Vector3 = _limit_angle((pts[1] - pts[0]).normalized(), k, give)
		if k2.is_equal_approx(k):
			break
		k = k2
		pts = _solve_arm(side, shoulder, hand - k * GloveMesh.HAND, pole, limited, was)
	var fore: Vector3 = (pts[1] - pts[0]).normalized()
	k = _limit_angle(fore, k, give)
	ik_debug[side + "_arm"] = [shoulder, pts[0], pts[1] + k * GloveMesh.HAND, pts[1]]
	# Twist-free frames: the upper arm takes its twist from the chest, the forearm from the
	# upper arm, so the skin between them only ever bends (never wrings - see _seg_framed).
	var up_b: Basis = _seg_framed(_parts[side + "_upper"], shoulder, pts[0], (_parts["chest"] as Node3D).basis.orthonormalized(), Vector3.DOWN)
	_seg_framed(_parts[side + "_fore"], pts[0], pts[1], up_b, Vector3.UP)
	_place_glove(side, pts[1], fore, k, _elbow_hinge(shoulder, pts[0], pts[1], pole))
	_joint_world[side + "_elbow"] = _pivot.to_global(pts[0])
	_joint_world[side + "_elbow_pole"] = _pivot.global_transform.basis * pole


func _place_leg(side: String, hip: Vector3, foot: Vector3, pole: Vector3, limited: bool = false,
		heel: float = 0.0, pivot: float = 0.0, sole: float = 0.0, toes: float = 0.0) -> void:
	var pts: Array[Vector3] = _ik(hip, foot, THIGH, SHIN, pole)
	if limited:
		# Work in the pelvis frame: it turns over on kicks, so "forward" for the knee turns with it.
		var fwd: Vector3 = (_pivot.transform.basis * Vector3(0, 0, -1)).normalized()
		pts[0] = _limit_bend(hip, pts[0], pts[1], THIGH, fwd, KNEE_MIN_FWD, _limit_side, side + "_knee")
		pts[0] = _swing_knee(side, hip, pts[0], pts[1], fwd)
		# Hip: the thigh can't swing far behind the pelvis. Rotate the whole leg forward about
		# the hip's side axis if it does (lengths stay the same; the foot gives way).
		var thigh: Vector3 = (pts[0] - hip).normalized()
		var back_amt: float = thigh.dot(-fwd)
		if back_amt > THIGH_BACK_MAX:
			var axis: Vector3 = (_pivot.transform.basis * Vector3(1, 0, 0)).normalized()
			# (Only the part of the thigh square to that axis turns: a leg out to the side needs a bit more.)
			var swings: float = maxf(sqrt(maxf(0.0, 1.0 - pow(thigh.dot(axis), 2.0))), THIGH_BACK_MAX)
			var excess: float = asin(clampf(back_amt / swings, -1.0, 1.0)) - asin(THIGH_BACK_MAX / swings)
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
	# Heel up: the ankle is raised by `heel` and the toe stays on the canvas (the foot tilts);
	# pivot: the foot turns on the ball about the vertical.
	var turn: Basis = Basis(Vector3.UP, pivot)
	var heel_at: Vector3 = turn * Vector3(0, -0.03, 0.04)
	var toe_at: Vector3 = turn * Vector3(0, -0.05 - heel, -0.14)
	if sole > 0.0:
		var up_foot: Array[Vector3] = _sole_ends(pts[0], pts[1])
		var flat: Vector3 = toe_at - heel_at
		heel_at = heel_at.lerp(up_foot[0], sole)
		toe_at = heel_at + flat.slerp(up_foot[1] - up_foot[0], sole)
	if toes > 0.0:
		var shin_d: Vector3 = (pts[1] - pts[0]).normalized()
		var t_dir: Vector3 = (shin_d + sh_b.z.normalized() * TOES_BENT).normalized() # (its own front: it turns with the leg)
		var down: Vector3 = (shin_d - t_dir * shin_d.dot(t_dir)).normalized()
		var flat_t: Vector3 = toe_at - heel_at
		heel_at = heel_at.lerp(down * 0.03 - t_dir * 0.04, toes)
		toe_at = heel_at + flat_t.slerp(down * 0.02 + t_dir * 0.18, toes)
	_seg_framed(_parts[side + "_foot"], pts[1] + heel_at, pts[1] + toe_at, sh_b, Vector3(0, 0, 1))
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
	var out: Vector3 = h - shoulder
	var near: float = out.length()
	if near < HAND_NEAR_MIN:
		# Out along the way it already is, more and more to the front the closer it got.
		out += Vector3(0, 0, -(HAND_NEAR_MIN - near))
		h = shoulder + (out.normalized() if out.length() > 0.001 else Vector3.FORWARD) * HAND_NEAR_MIN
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


# =========================================================================== gloves and wrists
#
# The hand is a third arm segment: shoulder - elbow - wrist - fist. The glove hangs off the wrist, so it
# can only ever do what a hand can:
#   turn - the forearm's own roll (palm up .. thumb up .. palm down), measured from the bend of the
#          elbow, never past PRONATE_MAX either way. Every punch says which way the back of the hand
#          faces at impact (StrikePoses.FISTS); the guard and the blocks have their own.
#   bend - the wrist gives a little, to put the knuckles on the target; never past WRIST_BEND_MAX.
# The cuff is strapped to the forearm: it rolls with the hand but doesn't bend with it.

const WRIST_BEND_MAX: float = 0.3      # rad (17 deg): the most the hand may ever be off the forearm's line
const WRIST_AIM_MAX: float = 0.26      # ...and what a punch uses of it to put the knuckles on the target
const PRONATE_MAX: float = 1.48        # rad (85 deg) either way from thumb-up
const FIST_OMEGA: float = 22.0         # how fast the forearm rolls (guard, blocks, coming home) ...
const FIST_OMEGA_STRIKE: float = 80.0  # ... and on a punch: it turns over in the last part of the way out
const FIST_FLIP: float = 2.5           # rad: past this both ways round are as near; keep the way he was turning
const HAND_PUSH_MAX: float = 0.16      # m a hand is moved to keep it out of a body
const SHOVE_RETURN: float = 9.0        # 1/s: how quickly a hand knocked aside by a punch comes back
const HAND_PUSH_RATE: float = 7.0       # m/s it is moved at most
const SOFT_FADE: float = 6.0            # 1/s: a fist that has landed isn't popped off him the moment the punch ends
const PRESS_MAX: float = 0.024         # m the padding gives at most
const GLOVES_IN: float = 0.045         # m two men's gloves are drawn into each other at most ...
const OWN_GLOVES_IN: float = 0.021     # ... his own two ...
const HEAD_IN: float = 0.038           # ... and a glove that isn't punching into the other man's head
const SINK_MAX: float = 0.018          # m a punching glove may be carried into him
const ELBOW_SWING_MAX: float = 45.0    # rad/s an elbow swings round the line shoulder - fist on a punch ...
const KNEE_FRONT_UP: float = 0.7
const FOOT_TURN_SETTLE: float = 16.0   # 1/s: how fast a foot that leaves or meets the canvas turns into its new line
const TOES_RATE: float = 7.0           # 1/s: how fast the toes point along the shin of a round kick, and come back
const LOW_PEEL: float = 0.1             # m the heel of a low kick is up before the toes leave the canvas, and as they come back
const LOW_TOES_RATE: float = 12.0       # 1/s: ... and how fast they point once it trails behind the shin
const LOW_STAND_HEEL: float = 0.035     # m more heel on the standing foot while it turns under a low kick
const TOES_BENT: float = 0.55          # how much of an angle the instep keeps to the shin
const KNEE_SWING_MAX: float = 20.0     # rad/s the knee of a kicking leg swings round the line hip - ankle, and never through behind it
const ELBOW_SWING_IDLE: float = 16.0   # ... and otherwise (a folded arm in a hard recoil has two ways round)
const PRESS_RELEASE: float = 0.16      # m/s it springs back
## Which way the back of the hand faces (the way he faces: -z = the opponent, -x = lead side).
const GUARD_BACK: Dictionary = {"lead": Vector3(-0.75, 0.0, -0.65), "rear": Vector3(0.75, 0.0, -0.65)}    # palms in


var _fist: Dictionary = {}       # side -> x: forearm roll (rad from thumb-up, + = palm down)
var _fist_v: Dictionary = {}
var _thumb_at: Dictionary = {}   # side -> [which way the thumb was as drawn last, the forearm's line then] (pivot space, unit)
var _fist_goal: Dictionary = {}  # side + kind -> last roll asked for (see FIST_FLIP)
var _fist_want: Dictionary = {}  # this frame's punch: {"id", "side", "w", "dir", "dir_w"}
var _wrist: Dictionary = {}      # side -> how far the knuckles are off the forearm's line (vector)
var _knuckles: Dictionary = {}   # side -> knuckle direction last frame (pivot space)
var _press: Dictionary = {}      # side -> {"n": direction in glove space, "amt": m, "sent": Vector4}
var _shove: Dictionary = {}      # side -> how far a punch that beat the guard has knocked the hand aside
var _soft: Dictionary = {}       # side -> how much of the padding's give the fist may still use (fades after a punch)
var _cleared: Dictionary = {}    # side -> what _clear_hands moved it by last frame

var _frame_delta: float = 0.0
var _posed_at: int = -1          # process frame this fighter was last posed on
var _knee_at: Dictionary = {}    # side -> the same for a knee
var _ankle_was: Dictionary = {}  # side -> where the ankle was drawn last frame (world)
var _foot_flew: Dictionary = {}  # side -> was it in the air as a kick last frame
var _foot_turn: Dictionary = {}  # side -> its heel lift and turn as drawn
var _foot_rest_of: Dictionary = {}  # side -> what is left of the turn it had before it left or met the canvas
var _toes: Dictionary = {}       # side -> how far the toes point along the shin (0..1)
var _elbow_at: Dictionary = {}   # side -> [which way the elbow was off the shoulder - wrist line, that line] (unit)
var glove_debug: Dictionary = {} # tests: per side {"turn", "bend", "goal"}


func _reset_fists() -> void:
	_over_feet = 0.0
	_fist.clear()
	_fist_v.clear()
	_thumb_at.clear()
	_fist_goal.clear()
	_fist_want = {}
	_palm = {}
	_hold_w = 0.0
	_held_w = 0.0
	_held_hands = 0.0
	_elbow_at.clear()
	_knee_at.clear()
	_ankle_was.clear()
	_low_kick.clear()
	_low_off.clear()
	_foot_flew.clear()
	_foot_turn.clear()
	_foot_rest_of.clear()
	_toes.clear()
	_cleared.clear()
	_soft.clear()
	_wrist = {"lead": Vector3.ZERO, "rear": Vector3.ZERO}
	_knuckles = {"lead": Vector3.UP, "rear": Vector3.UP}
	_shove = {"lead": Vector3.ZERO, "rear": Vector3.ZERO}
	for side: String in ["lead", "rear"]:
		_press[side] = {"n": Vector3.UP, "amt": 0.0, "sent": Vector4.ZERO}
		(_parts[side + "_glove"] as MeshInstance3D).set_instance_shader_parameter("press", Vector4.ZERO)


static func _make_glove(side: String, mat: Material, parent: Node3D) -> MeshInstance3D:
	var made: Array = GloveMesh.meshes(side)
	var g: MeshInstance3D = MeshInstance3D.new()
	g.mesh = made[0]
	g.material_override = mat
	parent.add_child(g)
	var cuff: MeshInstance3D = MeshInstance3D.new()
	cuff.name = "Cuff"
	cuff.mesh = made[1]
	cuff.material_override = mat
	cuff.position = Vector3(0, -GloveMesh.HAND, 0)
	g.add_child(cuff)
	return g


## The glove as physics sees it: one capsule the size of the padding.
static func _glove_shape() -> CapsuleShape3D:
	var c: CapsuleShape3D = CapsuleShape3D.new()
	c.radius = GloveMesh.RADIUS
	c.height = GloveMesh.HALF_LEN * 2.0
	return c


static func _scale_of(rig: Node3D) -> float:
	return (rig.get("_body") as Node3D).scale.x


## How far a glove's surface is from its middle toward a world direction (m, before the body's scale).
func glove_support(side: String, world_dir: Vector3) -> float:
	return GloveMesh.support((_parts[side + "_glove"] as Node3D).global_transform.basis.y.normalized(), world_dir)


static func _limit_angle(from: Vector3, to: Vector3, most: float) -> Vector3:
	var a: float = from.angle_to(to)
	if a <= most:
		return to
	if a > 3.1:
		return from
	return from.slerp(to, most / a).normalized()


## Where the knuckles point for a fist at `hand` (pivot space): along the forearm, and on a punch a
## little further round onto what it is about to hit.
func _knuckle_dir(side: String, shoulder: Vector3, hand: Vector3, pole: Vector3) -> Vector3:
	var pts: Array[Vector3] = _ik(shoulder, hand, UPPER_ARM, FOREARM + GloveMesh.HAND, pole)
	var fore: Vector3 = (pts[1] - pts[0]).normalized()
	var open: Dictionary = _palm.get(side, {})
	if not open.is_empty() and (open["dir"] as Vector3) != Vector3.ZERO:
		var laid: Vector3 = _pivot.transform.basis.orthonormalized().inverse() * (open["dir"] as Vector3)
		_wrist[side] = (_limit_angle(fore, laid, float(open["bend"])) - fore) * float(open["w"])
	elif _fist_want.get("side", "") == side and _fist_want.has("dir"):
		var on: Vector3 = _limit_angle(fore, _fist_want["dir"], WRIST_AIM_MAX)
		_wrist[side] = (on - fore) * float(_fist_want["dir_w"])
	else:
		_wrist[side] = (_wrist[side] as Vector3) * exp(-18.0 * _frame_delta)
	return (fore + (_wrist[side] as Vector3)).normalized()


## The same for _punch_aim, before the arm is placed: how far a glove punching along `dir` reaches (that
## way, or along `toward`).
func _reach_along(side: String, shoulder: Vector3, hand: Vector3, dir: Vector3, w: float, toward: Vector3 = Vector3.ZERO) -> float:
	var pts: Array[Vector3] = _ik(shoulder, hand, UPPER_ARM, FOREARM + GloveMesh.HAND, _poles.get(side + "_elbow", Vector3.DOWN))
	var fore: Vector3 = (pts[1] - pts[0]).normalized()
	return GloveMesh.support(fore.lerp(_limit_angle(fore, dir, WRIST_AIM_MAX), w).normalized(), dir if toward == Vector3.ZERO else toward)


## The axis the elbow hinges on (unit). It never turns over while the arm folds, however tight; a straight
## arm has none, so then it comes from the way the elbow is asked to point.
static func _elbow_hinge(shoulder: Vector3, elbow: Vector3, wrist: Vector3, pole: Vector3) -> Vector3:
	var n: Vector3 = (wrist - elbow).normalized().cross((elbow - shoulder).normalized())
	if n.length() < 0.02:
		n = (wrist - shoulder).cross(pole)
	return n.normalized()


## Shoulder to wrist: [elbow, wrist]. `was` = where the elbow was last frame (_elbow_at; empty: unknown).
func _solve_arm(side: String, shoulder: Vector3, wrist: Vector3, pole: Vector3, limited: bool, was: Array) -> Array[Vector3]:
	var pts: Array[Vector3] = _ik(shoulder, wrist, UPPER_ARM, FOREARM, pole)
	if limited:
		var outward: Vector3 = Vector3(-1, 0, 0) if side == "lead" else Vector3(1, 0, 0)
		var allowed: Vector3 = (outward + Vector3(0, -0.6, 0.4)).normalized()
		pts[0] = _limit_bend(shoulder, pts[0], pts[1], UPPER_ARM, allowed, ELBOW_MIN_DOT, _limit_side, side + "_elbow")
		pts[0] = _swing_elbow(side, shoulder, pts[0], pts[1], allowed, was)
		if not _fence_arm.is_empty():
			pts[0] = _elbow_off_the_fence(side, shoulder, pts[0], pts[1], allowed)
	return pts


## The knee of a kicking leg turns over with the hip, at the speed a hip turns, the short way through in front of him (or
## above a leg that is up). Without this it was on the other side of the leg in one frame whenever the leg folded.
func _swing_knee(side: String, hip: Vector3, knee: Vector3, ankle: Vector3, fwd: Vector3) -> Vector3:
	var line: Vector3 = (ankle - hip).normalized()
	var mid: Vector3 = line * (knee - hip).dot(line)
	var out: Vector3 = knee - hip - mid
	var front: Vector3 = fwd + Vector3(0, KNEE_FRONT_UP, 0)
	var ok: Vector3 = (front - line * front.dot(line)).normalized()
	if out.length() < 0.005 or ok == Vector3.ZERO:
		return knee # (as good as straight: it keeps the way it was bent)
	var a: float = ok.signed_angle_to(out, line)
	var was: Array = _knee_at.get(side, [])
	if not was.is_empty() and _kick.has(side):
		var carried: Vector3 = Quaternion(was[1] as Vector3, line) * (was[0] as Vector3)
		a = move_toward(ok.signed_angle_to(carried, line), a, KNEE_SWING_MAX * _frame_delta)
	var at: Vector3 = ok.rotated(line, a)
	_knee_at[side] = [at, line]
	return hip + mid + at * out.length()


## An elbow at the edge of what its joint allows can be as near to one edge as to the other; it then swings
## round (through where it is allowed to be) over a few frames instead of being on the other side in the next.
## Where it was is carried along with the arm, not kept as an angle from `allowed`: with the glove knocked in tight
## across him the arm lines up with `allowed`, which then spins round the arm in a frame and took the elbow with it.
func _swing_elbow(side: String, shoulder: Vector3, elbow: Vector3, wrist: Vector3, allowed: Vector3, was: Array) -> Vector3:
	var line: Vector3 = (wrist - shoulder).normalized()
	var mid: Vector3 = line * (elbow - shoulder).dot(line)
	var out: Vector3 = elbow - shoulder - mid
	var ok: Vector3 = (allowed - line * allowed.dot(line)).normalized()
	if out.length() < 0.02 or ok == Vector3.ZERO:
		_elbow_at.erase(side)
		return elbow
	var a: float = ok.signed_angle_to(out, line)
	if not was.is_empty():
		var carried: Vector3 = Quaternion(was[1] as Vector3, line) * (was[0] as Vector3)
		a = move_toward(ok.signed_angle_to(carried, line), a, (ELBOW_SWING_MAX if _fist_want.get("side", "") == side else ELBOW_SWING_IDLE) * _frame_delta)
	var at: Vector3 = ok.rotated(line, a)
	_elbow_at[side] = [at, line]
	return shoulder + mid + at * out.length()


func _place_glove(side: String, wrist: Vector3, fore: Vector3, k: Vector3, hinge: Vector3) -> void:
	var s: float = 1.0 if side == "lead" else -1.0
	# Roll 0: thumb on top, i.e. away from the way the elbow bends.
	var up0: Vector3 = fore.cross(hinge).normalized()
	if up0 == Vector3.ZERO:
		up0 = fore.cross(Vector3.RIGHT).normalized()
	var goal: float = _fist_roll(side, fore, up0)
	if not _fist.has(side):
		_fist[side] = Vector3(goal, 0, 0)
		_fist_v[side] = Vector3.ZERO
	var striking: bool = _fist_want.get("side", "") == side and float(_fist_want["w"]) > 0.0
	if striking and _thumb_at.has(side):
		# The roll is measured from the bend of the elbow. Chest to chest the arm folds and opens round his in a frame or two, and a
		# roll kept as an angle turned the fist along with it, just as it landed: it goes on from how the fist was.
		var carried: Vector3 = Quaternion(_thumb_at[side][1] as Vector3, fore) * (_thumb_at[side][0] as Vector3)
		var at: float = up0.signed_angle_to(carried, fore) * s
		if absf(at) > FIST_FLIP:
			at = absf(at) * (1.0 if (_fist[side] as Vector3).x >= 0.0 else -1.0)
		_fist[side] = Vector3(clampf(at, -PRONATE_MAX, PRONATE_MAX), 0, 0)
	_follow(_fist, _fist_v, side, Vector3(goal, 0, 0), FIST_OMEGA_STRIKE if striking else FIST_OMEGA, _frame_delta)
	var roll: float = clampf((_fist[side] as Vector3).x, -PRONATE_MAX, PRONATE_MAX)
	var thumb: Vector3 = up0.rotated(fore, s * roll)
	_thumb_at[side] = [thumb, fore]
	var x: Vector3 = thumb * s
	var cuff_b: Basis = Basis(x, fore, x.cross(fore))
	var glove_b: Basis = Basis(Quaternion(fore, k)) * cuff_b
	var node: Node3D = _parts[side + "_glove"]
	node.transform = Transform3D(glove_b, wrist + k * GloveMesh.HAND)
	(node.get_child(0) as Node3D).transform = Transform3D(glove_b.inverse() * cuff_b, Vector3(0, -GloveMesh.HAND, 0))
	_knuckles[side] = k
	glove_debug[side] = {"turn": roll, "bend": fore.angle_to(k), "goal": goal}


## The forearm roll wanted this frame: the guard's, turning over into the punch's as it goes out.
func _fist_roll(side: String, fore: Vector3, up0: Vector3) -> float:
	var rest: float = _roll_to(side, "rest", fore, up0, _guard_backs.get(side, GUARD_BACK[side]))
	if _palm.has(side):
		return lerpf(rest, _roll_to(side, "palm", fore, up0, _palm[side]["back"]), float(_palm[side]["w"]))
	if _fist_want.get("side", "") != side:
		return rest
	return lerpf(rest, _roll_to(side, "punch", fore, up0, StrikePoses.fist_back(int(_fist_want["id"]))), float(_fist_want["w"]))


## The roll that turns the back of the hand toward `back` (the way he faces), as far as a forearm goes.
func _roll_to(side: String, kind: String, fore: Vector3, up0: Vector3, back: Vector3) -> float:
	var key: String = side + kind
	var b: Vector3 = _pivot.transform.basis.orthonormalized().inverse() * back
	b -= fore * b.dot(fore)
	if b.length() < 0.12 and _fist_goal.has(key):
		return _fist_goal[key] # the arm points the same way as the back of the hand should: no answer, keep the last
	var thumb: Vector3 = fore.cross(b) if side == "lead" else b.cross(fore)
	var a: float = up0.signed_angle_to(thumb, fore) * (1.0 if side == "lead" else -1.0)
	if absf(a) > FIST_FLIP and _fist_goal.has(key):
		a = absf(a) * (1.0 if float(_fist_goal[key]) >= 0.0 else -1.0)
	_fist_goal[key] = clampf(a, -PRONATE_MAX, PRONATE_MAX)
	return _fist_goal[key]


## Moves hands out of what they can't be inside of: his own head and trunk, his other glove, and the
## opponent. The hand that is punching may sink in as far as its padding gives, so it lands and carries on
## round instead of through. Pivot space; returns side -> how far to move it.
func _clear_hands(hands: Dictionary, delta: float) -> Dictionary:
	var out: Dictionary = {"lead": Vector3.ZERO, "rear": Vector3.ZERO}
	var hb: Basis = _head_pivot.transform.basis
	var head: Vector3 = _head_pivot.position + hb * Vector3(0, 0.16, -0.01)
	var turn: Basis = Basis(Vector3.UP, _shoulder_yaw)
	var opp: Dictionary = _opponent_shape()
	var blocked: bool = int(strike_debug.get("mode", -1)) == OUT_BLOCK
	var punch: Array = _incoming_punch()
	for side: String in ["lead", "rear"]:
		_shove[side] = (_shove[side] as Vector3) * exp(-SHOVE_RETURN * delta)
		out[side] = _shove[side]
		_soft[side] = maxf(float(_aim_w.get(side, 0.0)), float(_soft.get(side, 0.0)) - SOFT_FADE * delta)
	for _pass: int in 2:
		for side: String in ["lead", "rear"]:
			var p: Vector3 = (hands[side] as Vector3) + (out[side] as Vector3)
			var k: Vector3 = _knuckles[side]
			var push: Vector3 = _push_out(p, k, head - hb.y * 0.03, head + hb.y * 0.03, HEAD_RADIUS + 0.004)
			push += _push_off_trunk(p + push, k, Transform3D(turn, Vector3(0, 0.25, 0)), 1.0, 0.0)
			var aim: float = _soft[side]
			var free: float = 1.0 - aim
			if not opp.is_empty():
				var sink: float = SINK_MAX * aim
				var c_h: Array = opp["head"]
				push += _push_out(p + push, k, c_h[0], c_h[1], float(c_h[2]) - sink)
				push += _push_off_trunk(p + push, k, opp["trunk"], opp["k"], sink)
				# A punch gives way to his gloves when they block it, and once it has landed (his hands
				# come up into it) past what the two gloves' padding takes up.
				var landed: bool = aim > 0.0 and not blocked and _outcome == OUT_HIT
				var g_w: float = 1.0 if blocked or landed else maxf(0.0, free - 0.05) / 0.95 # (all but there: _solid_glove has it)
				var g_sink: float = PRESS_MAX * 2.0 * aim if landed else sink
				if g_w > 0.0:
					for c: Array in opp["gloves"]:
						push += _push_out(p + push, k, c[0], c[1], float(c[2]) - g_sink) * maxf(float(c[3]), aim) * g_w
				for c: Array in punch:
					var aside: Vector3 = _push_aside(p + push, k, c[0], c[1], c[2], Vector3(-1 if side == "lead" else 1, 0, 0)) * free
					_shove[side] = ((_shove[side] as Vector3) + aside).limit_length(HAND_PUSH_MAX)
					push += aside
			out[side] = (out[side] as Vector3) + push
		# His own two gloves share the room between them.
		var pl: Vector3 = (hands["lead"] as Vector3) + (out["lead"] as Vector3)
		var pr: Vector3 = (hands["rear"] as Vector3) + (out["rear"] as Vector3)
		var kr: Vector3 = (_knuckles["rear"] as Vector3) * (GloveMesh.HALF_LEN - GloveMesh.RADIUS)
		var apart: Vector3 = _push_out(pl, _knuckles["lead"], pr - kr, pr + kr, GloveMesh.RADIUS)
		var wl: float = float(_aim_w.get("lead", 0.0))
		var wr: float = float(_aim_w.get("rear", 0.0))
		var share: float = clampf(0.5 + 0.5 * (wr - wl), 0.0, 1.0) # the hand that isn't punching gives way
		out["lead"] = (out["lead"] as Vector3) + apart * share
		out["rear"] = (out["rear"] as Vector3) - apart * (1.0 - share)
	for side: String in ["lead", "rear"]:
		out[side] = (out[side] as Vector3).limit_length(HAND_PUSH_MAX)
		out[side] = (out[side] as Vector3) + _push_out((hands[side] as Vector3) + (out[side] as Vector3), _knuckles[side], head - hb.y * 0.03, head + hb.y * 0.03, HEAD_RADIUS)
		# Not further behind him than an arm goes, and never as a jerk.
		var back: float = (Basis(Vector3.UP, _shoulder_yaw) * (SHOULDER_LEAD if side == "lead" else SHOULDER_REAR)).z + HAND_BEHIND_MAX
		out[side] = Vector3((out[side] as Vector3).x, (out[side] as Vector3).y, minf((out[side] as Vector3).z, back - (hands[side] as Vector3).z))
		if _cleared.has(side):
			out[side] = (_cleared[side] as Vector3).move_toward(out[side], HAND_PUSH_RATE * delta)
	# However fast it all goes: never deeper into his own head or his other glove than the padding gives.
	for side: String in ["lead", "rear"]:
		out[side] = (out[side] as Vector3) + _push_out((hands[side] as Vector3) + (out[side] as Vector3), _knuckles[side], head - hb.y * 0.03, head + hb.y * 0.03, HEAD_RADIUS - PRESS_MAX * 0.8)
	var l_at: Vector3 = (hands["lead"] as Vector3) + (out["lead"] as Vector3)
	var r_at: Vector3 = (hands["rear"] as Vector3) + (out["rear"] as Vector3)
	var r_k: Vector3 = (_knuckles["rear"] as Vector3) * (GloveMesh.HALF_LEN - GloveMesh.RADIUS)
	var stop: Vector3 = _push_out(l_at, _knuckles["lead"], r_at - r_k, r_at + r_k, GloveMesh.RADIUS - PRESS_MAX * 0.8)
	var give: float = clampf(0.5 + 0.5 * (float(_aim_w.get("rear", 0.0)) - float(_aim_w.get("lead", 0.0))), 0.0, 1.0)
	out["lead"] = (out["lead"] as Vector3) + stop * give
	out["rear"] = (out["rear"] as Vector3) - stop * (1.0 - give)
	_cleared["lead"] = out["lead"]
	_cleared["rear"] = out["rear"]
	return out


## The last word on the gloves, as they are drawn: _clear_hands works with where the knuckles pointed and the other man was a frame
## ago, so a wrist that turned over fast, or a hand coming home past his, was still up to 10 cm into the other glove for a frame.
## Whoever is hitting stays where he is, the other hand gives way. Returns whether anything was moved.
func _gloves_apart(with_him: bool) -> bool:
	if _ragdoll != null or _placed.size() < 2:
		return false
	var his: Dictionary = {}
	var head: Array = []
	if with_him and opponent != null and not opponent.call("is_ragdolled"):
		for s: String in ["lead", "rear"]:
			his[s] = opponent.call("glove_capsule", s)
		var h: Transform3D = (opponent.get("_parts")["head"] as Node3D).global_transform
		head = [h.origin - h.basis.y.normalized() * 0.03, h.origin + h.basis.y.normalized() * 0.03, HEAD_RADIUS * _scale_of(opponent)]
	var was: float = _frame_delta
	_frame_delta = 0.0 # (nothing else moves on)
	var moved: bool = false
	for _i: int in 4:
		var push: Dictionary = {"lead": Vector3.ZERO, "rear": Vector3.ZERO}
		var lead: Array = glove_capsule("lead")
		var rear: Array = glove_capsule("rear")
		var wl: float = float(_aim_w.get("lead", 0.0))
		var wr: float = float(_aim_w.get("rear", 0.0))
		var own: Vector3 = _too_deep(lead, rear, OWN_GLOVES_IN)
		var share: float = clampf(0.5 + 0.5 * (wr - wl), 0.0, 1.0)
		push["lead"] = own * share
		push["rear"] = own * (share - 1.0)
		for side: String in ["lead", "rear"]:
			for s: String in his:
				if float(_aim_w.get(side, 0.0)) <= float((opponent.get("_aim_w") as Dictionary).get(s, 0.0)):
					push[side] = (push[side] as Vector3) + _too_deep(lead if side == "lead" else rear, his[s], GLOVES_IN)
			if not head.is_empty() and float(_aim_w.get(side, 0.0)) <= 0.0: # (nor out of his glove into his face)
				push[side] = (push[side] as Vector3) + _too_deep(lead if side == "lead" else rear, head, HEAD_IN)
		var any: bool = false
		for side: String in ["lead", "rear"]:
			if (push[side] as Vector3).length() < 0.001:
				continue
			any = true
			var at: Vector3 = (_parts[side + "_glove"] as Node3D).position + _pivot.global_transform.basis.inverse() * (push[side] as Vector3)
			_place_arm(side, _placed[side][0], at, _placed[side][1], true)
		if not any:
			break
		moved = true
	_frame_delta = was
	return moved


## The same once the other man has been drawn too (he was posed after this one).
func make_room() -> void:
	if _gloves_apart(true) and _human != null:
		_human.sync({})


## A glove as it is drawn, in the world: [end, end, radius].
func glove_capsule(side: String) -> Array:
	var g: Transform3D = (_parts[side + "_glove"] as Node3D).global_transform
	var k: float = _scale_of(self)
	var h: Vector3 = g.basis.y.normalized() * (GloveMesh.HALF_LEN - GloveMesh.RADIUS) * k
	return [g.origin - h, g.origin + h, GloveMesh.RADIUS * k]


## How far capsule `a` must move to be no more than `give` into `b`.
static func _too_deep(a: Array, b: Array, give: float) -> Vector3:
	if ((a[0] as Vector3) + (a[1] as Vector3)).distance_squared_to((b[0] as Vector3) + (b[1] as Vector3)) > 0.16:
		return Vector3.ZERO # (their middles 20 cm apart: nearly always)
	var near: PackedVector3Array = SolidContact.nearest(a[0], a[1], b[0], b[1])
	var d: Vector3 = near[0] - near[1]
	var into: float = float(a[2]) + float(b[2]) - give - d.length()
	return d.normalized() * into if into > 0.0 and d.length() > 0.001 else Vector3.ZERO


## How far a glove at `p` (knuckles along `k`) must move to be clear of a capsule a - b of radius r.
static func _push_out(p: Vector3, k: Vector3, a: Vector3, b: Vector3, r: float) -> Vector3:
	var h: Vector3 = k * (GloveMesh.HALF_LEN - GloveMesh.RADIUS)
	var near: PackedVector3Array = SolidContact.nearest(p - h, p + h, a, b)
	var d: Vector3 = near[0] - near[1]
	var gap: float = d.length() - r - GloveMesh.RADIUS
	if gap >= 0.0:
		return Vector3.ZERO
	return (d.normalized() if d.length() > 0.001 else Vector3(0, 0, -1)) * -gap


## The trunk: an upright oval that turns with the shoulders. `xf` = its middle, `k` = its size, `sink` =
## how far in the glove is allowed.
static func _push_off_trunk(p: Vector3, knuckles: Vector3, xf: Transform3D, k: float, sink: float) -> Vector3:
	var q: Vector3 = xf.affine_inverse() * p
	var r: float = GloveMesh.support(knuckles, (xf.basis * Vector3(q.x, 0, q.z * 2.56)).normalized()) - sink
	var e: float = Vector2(q.x / (0.2 * k + r), q.z / (0.125 * k + r)).length()
	if e >= 1.0 or e < 0.05:
		return Vector3.ZERO
	var level: float = smoothstep(-0.3, -0.17, q.y) * (1.0 - smoothstep(0.19, 0.31, q.y))
	return xf.basis * (Vector3(q.x, 0, q.z) * (1.0 / e - 1.0) * level)


## The same against a punch on its way through: out of its line, not back along it.
static func _push_aside(p: Vector3, k: Vector3, a: Vector3, b: Vector3, r: float, outward: Vector3) -> Vector3:
	var h: Vector3 = k * (GloveMesh.HALF_LEN - GloveMesh.RADIUS)
	var near: PackedVector3Array = SolidContact.nearest(p - h, p + h, a, b)
	var d: Vector3 = near[0] - near[1]
	var need: float = r + GloveMesh.RADIUS
	if d.length() >= need:
		return Vector3.ZERO
	var line: Vector3 = (b - a).normalized()
	var along: float = d.dot(line)
	var off: Vector3 = d - line * along
	var way: Vector3 = off + (outward - line * outward.dot(line)) * 0.02
	if way.length() < 0.001:
		return Vector3.ZERO
	return way.normalized() * maxf(sqrt(need * need - along * along) - off.length(), 0.0)


## A punch that isn't being blocked goes through a resting guard by knocking the gloves out of its way:
## the glove and forearm throwing it, in this fighter's pivot space. Empty when it is blocked.
func _incoming_punch() -> Array:
	if opponent == null or _ragdoll != null or opponent.call("is_ragdolled"):
		return []
	if int((opponent.get("strike_debug") as Dictionary).get("mode", -1)) == OUT_BLOCK:
		return []
	var inv: Transform3D = _pivot.global_transform.affine_inverse()
	var parts: Dictionary = opponent.get("_parts")
	var aim: Dictionary = opponent.get("_aim_w")
	var k: float = _scale_of(opponent) / _scale_of(self)
	var out: Array = []
	for side: String in ["lead", "rear"]:
		if float(aim.get(side, 0.0)) < 0.05:
			continue
		var g: Transform3D = inv * (parts[side + "_glove"] as Node3D).global_transform
		var gu: Vector3 = g.basis.y.normalized() * (GloveMesh.HALF_LEN - GloveMesh.RADIUS)
		out.append([g.origin - gu, g.origin + gu, GloveMesh.RADIUS * k])
		var f: Transform3D = inv * (parts[side + "_fore"] as Node3D).global_transform
		var fu: Vector3 = f.basis.y.normalized() * FOREARM * 0.5
		out.append([f.origin - fu, f.origin + fu, 0.04 * k])
	# (And a leg on its way to his head.)
	var o: FighterState = _opp_state()
	if o != null and o.move_id != MoveDB.NONE and MoveDB.is_kick(o.move_id) and int(MoveDB.get_move(o.move_id)["zone"]) == MoveDB.ZONE_HEAD:
		var legs: Dictionary = opponent.get("ik_debug")
		var key: String = ("lead" if int(MoveDB.get_move(o.move_id)["limb"]) == MoveDB.LIMB_LEAD_LEG else "rear") + "_leg"
		if (opponent.get("_kick") as Dictionary).has(key.get_slice("_", 0)) and legs.has(key):
			var his: Transform3D = inv * (opponent.get("_body") as Node3D).global_transform
			out.append([his * (legs[key][1] as Vector3), his * (legs[key][2] as Vector3), 0.05 * k])
	return out


## The opponent's head, trunk and gloves in this fighter's pivot space (capsules: [a, b, radius, share]).
## A glove he is punching with is left out: that one lands on this fighter, it doesn't part his guard.
func _opponent_shape() -> Dictionary:
	if opponent == null or _ragdoll != null or opponent.call("is_ragdolled"):
		return {}
	var inv: Transform3D = _pivot.global_transform.affine_inverse()
	var parts: Dictionary = opponent.get("_parts")
	var aim: Dictionary = opponent.get("_aim_w")
	var k: float = _scale_of(opponent) / _scale_of(self)
	var head: Transform3D = inv * (parts["head"] as Node3D).global_transform
	var hu: Vector3 = head.basis.y.normalized() * 0.03
	var chest: Transform3D = inv * (parts["chest"] as Node3D).global_transform
	var cb: Basis = chest.basis.orthonormalized()
	var gloves: Array = []
	# Both give half way; whoever is posed second this frame sees where the other ended up and does the rest.
	var share: float = 1.0 if int(opponent.get("_posed_at")) == Engine.get_process_frames() else 0.5
	for side: String in ["lead", "rear"]:
		var free: float = 1.0 - float(aim.get(side, 0.0))
		if free <= 0.0:
			continue
		var g: Transform3D = inv * (parts[side + "_glove"] as Node3D).global_transform
		var gu: Vector3 = g.basis.y.normalized() * (GloveMesh.HALF_LEN - GloveMesh.RADIUS)
		gloves.append([g.origin - gu, g.origin + gu, GloveMesh.RADIUS * k, share * free])
	return {"head": [head.origin - hu, head.origin + hu, HEAD_RADIUS * k],
		"trunk": Transform3D(cb, chest.origin - cb.y * 0.07 * k), "k": k, "gloves": gloves}


## The padding gives where it meets the opponent: worked out from where the two really are, so it shows
## exactly as much as they overlap, on the glove that lands and on the glove that catches it.
func _update_press(delta: float) -> void:
	for side: String in ["lead", "rear"]:
		var st: Dictionary = _press[side]
		var node: MeshInstance3D = _parts[side + "_glove"]
		var amt: float = maxf(0.0, float(st["amt"]) - PRESS_RELEASE * delta)
		if opponent != null and _ragdoll == null and not opponent.call("is_ragdolled"):
			var parts: Dictionary = opponent.get("_parts")
			var g: Vector3 = node.global_position
			var ky: Vector3 = node.global_transform.basis.y.normalized()
			var mine: float = _scale_of(self)
			var his: float = _scale_of(opponent)
			var ribs: Array = _target_point(MoveDB.ZONE_BODY)
			for t: Array in [[(parts["head"] as Node3D).global_position, HEAD_RADIUS * his, 1.0], [ribs[0], RIBS_RADIUS * his, 1.0],
					["lead", 0.0, 0.5], ["rear", 0.0, 0.5]]:
				var glove: bool = t[0] is String
				var at: Vector3 = (parts[String(t[0]) + "_glove"] as Node3D).global_position if glove else t[0]
				var d: Vector3 = at - g
				if d.length() > 0.35 or d.length() < 0.01:
					continue
				var n: Vector3 = d.normalized()
				var r: float = float(opponent.call("glove_support", t[0], n)) * his if glove else float(t[1])
				var give: float = minf((GloveMesh.support(ky, n) * mine + r - d.length()) * float(t[2]), PRESS_MAX)
				if give > amt:
					amt = give
					st["n"] = (node.global_transform.basis.orthonormalized().inverse() * n).normalized()
		st["amt"] = amt
		var n_g: Vector3 = st["n"]
		var send: Vector4 = Vector4.ZERO
		if amt > 0.0008:
			send = Vector4(n_g.x, n_g.y, n_g.z, GloveMesh.support(Vector3.UP, n_g) - amt)
		if send != st["sent"]:
			st["sent"] = send
			node.set_instance_shader_parameter("press", send)


## Ragdoll: the glove rides on the forearm with its own collision shape, so it lands on the canvas and on
## bodies instead of sinking into them.
func _attach_glove(part: String, src: MeshInstance3D, rb: RigidBody3D, mesh: MeshInstance3D) -> void:
	var cuff_src: MeshInstance3D = src.get_child(0)
	var cuff: MeshInstance3D = MeshInstance3D.new()
	cuff.mesh = cuff_src.mesh
	cuff.material_override = cuff_src.material_override
	cuff.transform = cuff_src.transform
	mesh.add_child(cuff)
	var cs: CollisionShape3D = CollisionShape3D.new()
	cs.shape = _glove_shape()
	rb.add_child(cs)
	cs.transform = mesh.transform.orthonormalized()
	rb.set_meta("glove", cs)
	_rag_from[part] = [mesh.transform, cuff.transform]


## Handing back from the ragdoll: the gloves turn from how they were when he fell to how the arm holds
## them now, along with everything else (they used to be fixed to the forearm until the last frame).
func _blend_gloves(e: float) -> void:
	for side: String in ["lead", "rear"]:
		var part: String = side + "_glove"
		if not _rag_mesh.has(part) or not _rag_from.has(part):
			continue
		var fore: Transform3D = (_parts[side + "_fore"] as Node3D).global_transform
		fore = Transform3D(fore.basis.orthonormalized(), fore.origin)
		var src: Node3D = _parts[part]
		var mesh: Node3D = _rag_mesh[part]
		mesh.transform = (_rag_from[part][0] as Transform3D).interpolate_with(fore.affine_inverse() * src.global_transform, e)
		(mesh.get_child(0) as Node3D).transform = (_rag_from[part][1] as Transform3D).interpolate_with((src.get_child(0) as Node3D).transform, e)


# =========================================================================== colours / helpers

func _colour(f: FighterState, flash: bool) -> void:
	var head_dmg: float = 1.0 - float(f.hp_head) / float(Cfg.MAX_HP_HEAD)
	# Flushed, not painted red: the cuts, bruises and blood (Blood.gd) show the damage and must stand out.
	_head_mat.albedo_color = Color.WHITE if flash else SKIN.lerp(Color(0.74, 0.4, 0.35), head_dmg)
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


## The body's part in a head position `h` (x = his right, y = forward, -1..1): [rot, off] of the trunk.
## In a dip the knees go first, so the head is under the punch before it is further forward.
## Continuous, so every direction is its own pose and none of them snaps into the next.
static func _slip_pose(h: Vector3) -> Array[Vector3]:
	var side: float = absf(h.x)
	var dip: float = maxf(0.0, h.y)
	var back: float = maxf(0.0, -h.y)
	return [Vector3(-SLIP_HUNCH * side - DIP_LEAN * dip + BACK_LEAN * back, -SLIP_TURN * h.x + BACK_TURN * back, -SLIP_TILT * h.x),
		Vector3(SLIP_SHIFT * h.x, -SLIP_SINK * side - DIP_SINK * lerpf(dip, dip * (2.0 - dip), 0.7) - BACK_SINK * back, DIP_HIPS * dip + BACK_HIPS * back)]


## How far (m, body space) that takes the middle of the head from the stance.
static func _slip_reach(h: Vector3) -> Vector3:
	var p: Array[Vector3] = _slip_pose(h)
	return Basis.from_euler(p[0]) * HEAD_IN_PIVOT - HEAD_IN_PIVOT + p[1]

## Sends the reaction signals when the sim's reaction state changes (see the signals at the top).
func _track_reaction(f: FighterState) -> void:
	var now: int = Reaction.of(f)
	var was: int = _reaction
	_reaction = now
	if was == -1 or was == now:
		return
	if LOG_REACTIONS:
		print("[reaction] P%d %s -> %s" % [index + 1, Reaction.name_of(was), Reaction.name_of(now)])
	reaction_changed.emit(index, was, now)
	match now:
		Reaction.State.KNEELING:
			kneeled.emit(index)
		Reaction.State.KNEE_DOWN:
			knocked_down.emit(index, true)
		Reaction.State.RAGDOLLED:
			if f.slip_timer > 0:
				swept.emit(index)
			else:
				knocked_down.emit(index, false)
		Reaction.State.KO_STUMBLING, Reaction.State.KO_DOWN:
			if was != Reaction.State.KO_STUMBLING:
				ko_started.emit(index)
		Reaction.State.RECOVERING, Reaction.State.NORMAL, Reaction.State.HURT, Reaction.State.OFF_BALANCE:
			if was >= Reaction.State.KNEELING and was <= Reaction.State.RAGDOLLED:
				recovered.emit(index)

