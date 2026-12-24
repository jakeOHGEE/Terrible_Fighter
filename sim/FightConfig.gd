## Tuning constants for the fight simulation.
##
## DETERMINISM RULES for everything under res://sim/:
##   - Integers only. No floats, no Vector2/Vector3, no float math functions.
##   - Distances are millimetres, time is frames (60 per second), ratios are per-mille (1000 = 1.0x).
##   - Randomness only through FightState.roll_permille() (seeded, stored in the state).
##   - No Nodes, no engine singletons (Input, Time, OS). The sim only sees packed input ints.
extends RefCounted

const TICK_RATE: int = 60

# Space (mm). Sim is a flat 2D floor seen from above: sim x = world x, sim y = world z.
const RING_RADIUS_MM: int = 3800  # 25 ft cage (was 4600, a 30 ft one): out to its corners. Where the fence is: Cage.gd
const FIGHTER_RADIUS_MM: int = 350
const MIN_SEPARATION_MM: int = 650
const START_DISTANCE_MM: int = 2400
const UNIT: int = 1024 # fixed-point scale for direction vectors

# Footwork (mm per frame)
const WALK_FWD_MM: int = 25   # 1.5 m/s (was 38 = 2.3 m/s, too fast)
const WALK_BACK_MM: int = 20  # 1.2 m/s
const WALK_SIDE_MM: int = 22  # 1.3 m/s
const DIAGONAL_PERMILLE: int = 707
const BLOCK_MOVE_PERMILLE: int = 500
# Damage effects ("injuries"):
const LIMP_MIN_SPEED_PERMILLE: int = 250 # LEGS: walking speed and acceleration at zero leg health
const WEAK_ARMS_GUARD_PERMILLE: int = 500 # GUARD: below half a guard meter your arms are worn out...
const WEAK_ARMS_MIN_DAMAGE_PERMILLE: int = 750 # ...strikes fall off to 75% power at an empty meter
const BODY_REGEN_MIN_PERMILLE: int = 350 # BODY: stamina recovers at 35% speed at zero body health
const GASSED_MOVE_PERMILLE: int = 750   # gassed fighters move slower

# Momentum. Velocity is stored relative to the opponent (forward / sideways) in 1/16 mm per frame.
const VEL_SCALE: int = 16
const ACCEL: int = 48          # speeding up: full walking speed in ~0.2 s
const BRAKE: int = 64          # slowing down / changing direction: ~0.15 s to stop
const STRIKE_BRAKE: int = 80   # feet plant quickly when throwing
const KICK_WALK_BRAKE: int = 50 # ...a round kick thrown walking forward: the step he is in is finished into the kick
const HIT_BRAKE: int = 36      # getting hit: you slide a little
# Stepping into a strike hits harder; moving away as it lands softens it (per-mille per mm/frame).
const MOMENTUM_DAMAGE_PER_MM: int = 7
const MOMENTUM_BONUS_MAX: int = 250   # +25%
const MOMENTUM_BONUS_MIN: int = -150  # -15%
const ATTACKER_MOMENTUM_PERMILLE: int = 500 # the attacker's own step counts half; walking INTO a shot counts fully
# Planted feet: standing still for a moment before throwing adds power.
const PLANT_SPEED: int = 6 * 16         # slower than this (1/16 mm per frame) counts as standing still
const PLANTED_FRAMES: int = 10          # ...for this long before the strike starts
const PLANTED_BONUS: int = 120          # +12% damage (stacks with combos; not with backing away)
# Phase 4: punches thrown on the move (any direction) cost more and hit softer, scaled by speed
# from PLANT_SPEED (nothing) to full walking speed (all of it). Kicks and the knee are unaffected.
const MOVING_PUNCH_COST_PERMILLE: int = 400        # up to +40% stamina
const MOVING_PUNCH_DAMAGE_LOSS_PERMILLE: int = 250 # up to 25% less damage
# Punching rework: the feet keep moving under a punch (kicks and the knee still plant). Owner's
# picks: about 60% of walking speed while a punch is out, half that again backing away.
const PUNCH_WALK_PERMILLE: int = 600
const PUNCH_RETREAT_PERMILLE: int = 500
# Phase 4: a stagger takes stamina, more the worse it is (flinch line -> just short of a fall);
# a hit that knocks him off his feet takes the most, a leg stumble a little.
const STAGGER_STAMINA_MIN: int = 200
const STAGGER_STAMINA_MAX: int = 900
const STAGGER_FALL_STAMINA: int = 1200
const STUMBLE_STAMINA: int = 250
# Teep pushback grows with the kicker's forward momentum (stepping teep) and shrinks backing away.
const TEEP_PUSH_PER_MM: int = 30        # +2% push per mm/frame of forward speed
const TEEP_PUSH_MIN: int = 500
const TEEP_PUSH_MAX: int = 1800
# Momentum teep (handoff 4 phase 5): any teep thrown walking forward (>= PRESSURE_VEL, feet not
# planted) steps through: pushback grows faster with speed (owner first chose up to 2.5x a standing
# teep, then "a little less": now 2x), it steps in a little, costs more and overruns if it misses.
const MOMENTUM_TEEP_PUSH_PER_MM: int = 45      # +4.5% push per mm/frame of forward speed
const MOMENTUM_TEEP_PUSH_MAX: int = 2000
const MOMENTUM_TEEP_PUSH_CAP_MM: int = 900     # 2x the lead teep's push: the rear teep tops out here too
# Knockback slides out at most this fast (mm per frame, 50 = 3 m/s): a big shove is a quick
# backward shuffle the feet can keep up with, not a 7 m/s glide. Small pushes are unaffected.
const PUSH_SLIDE_MAX_MM: int = 50
# He keeps walking through it (PUNCH_WALK_PERMILLE, as a punch does) until it lands: no step-in of its own any more.
# ...and the leg goes out straight with the hips behind it: lands from this much further than a standing teep
# [left leg, right leg] for [Light, Middle, Heavy]: the right hip turns through, so that foot gets further, and a light
# man's legs are shorter. As far as the DRAWN foot really gets (test/check_momentum_teep.gd holds it to that).
const MOMENTUM_TEEP_REACH_MM: Array[Array] = [[130, 230, 230], [220, 300, 300]]
const MOMENTUM_TEEP_COST_PERMILLE: int = 200   # +20% stamina
const MOMENTUM_TEEP_WHIFF_STUMBLE: int = 14    # frames of stumble (no moving / striking) after a miss
# Missing costs more than landing or being blocked.
const WHIFF_EXTRA_STAMINA: int = 400    # +40% of the strike's cost on a miss or an evaded shot

# Health / stamina / guard
const MAX_HP_HEAD: int = 1000
const MAX_HP_BODY: int = 1000
const MAX_HP_LEGS: int = 1000
const MAX_STAMINA: int = 10000
const MIN_MAX_STAMINA: int = 4000 # body work can't drain the tank below this
const MAX_GUARD: int = 1000
const STAMINA_REGEN: int = 30         # per frame standing still: empty to full in ~5.5 s
const STAMINA_REGEN_MOVING: int = 22  # footwork costs a little: ~7.5 s while moving
const STAMINA_REGEN_BLOCKING: int = 12
# Absorbing a blocked shot costs the blocker this share of the strike's stamina cost.
const BLOCK_STAMINA_PERMILLE: int = 300
# Fatigue (below FATIGUE_LINE of the tank, growing to the full amount at empty):
const FATIGUE_LINE_PERMILLE: int = 300
const FATIGUE_WINDUP_PERMILLE: int = 200     # strikes wind up up to 20% slower
const FATIGUE_BLOCK_CHIP_PERMILLE: int = 150 # blocks let up to 15% more damage through
const FATIGUE_GUARD_DAMAGE_PERMILLE: int = 500 # and the guard meter takes up to 50% more
const FATIGUE_MOVE_PERMILLE: int = 120   # an empty tank walks up to 12% slower (before the gassed cut)
const STAMINA_DELAY_AFTER_ACTION: int = 6     # 0.1 s pause in recovery after any strike or slip
const STAMINA_DELAY_EXHAUSTED: int = 60       # 1 s pause in recovery when the tank hits empty
const EXHAUSTED_FRAMES: int = 90              # 1.5 s "gassed" after the tank empties
                                              # (counts once the emptying strike has finished)
const GASSED_WINDUP_PERMILLE: int = 1500      # gassed strikes wind up 50% slower...
const GASSED_DAMAGE_PERMILLE: int = 500       # ...and do half damage
const GUARD_REGEN: int = 4                    # per frame: empty to full in ~4 s, like stamina
const GUARD_REGEN_DELAY_FRAMES: int = 45      # 0.75 s after blocking a shot (health waits 2.5 s)
# What a blocked strike takes off the guard: its guard_damage (MoveDB) x what is behind it (FightSim._strike_force)
# x the state of the guard it lands on. About four solid punches in a row go through a guard held up all along.
const GUARD_FORCE_MIN: int = 350              # the weakest there is still wears it a little (per mille of guard_damage)
const GUARD_FORCE_MAX: int = 1400
const GUARD_OPEN_DAMAGE_PERMILLE: int = 200   # on an arm the last shot has knocked off its spot: up to 20% more
const GUARD_AFTER_BREAK: int = 250            # what he has when the hands come back up: one solid punch, two jabs
const GUARD_SHAKY: int = 450                  # below this it shows: hands sag and shake (look only)
const GUARD_BREAK_FRAMES: int = 60           # broken guard: 1 s with no guard and no recovery,
                                              # then it rebuilds from GUARD_AFTER_BREAK (like stamina)
const GUARD_BROKEN_POWER_PERMILLE: int = 600  # strikes thrown with a broken guard: 60% power
const GUARD_BREAK_EXTRA_STUN: int = 20
const GUARD_RECOVER_DIST_MM: int = 1600       # after the 1 s, a broken guard stays broken while the
const GUARD_BREAK_MAX_FRAMES: int = 120       # opponent is this close, up to 2 s in total (was 4: guards break more often now)
const BLOCK_CHIP_PERMILLE: int = 150
const LOW_STAMINA_DAMAGE_FLOOR_PERMILLE: int = 600 # damage at 0 stamina
const WHIFF_KICK_MAX_STAMINA_DRAIN: int = 150 # phase 4: was 60

# Health recovery (Fight Night style): part of every clean hit heals back if you avoid
# getting tagged for a while; the rest is permanent for the fight and lowers the cap.
const HP_REGEN_DELAY_FRAMES: int = 150      # 2.5 s without taking a clean hit
const HP_REGEN_EVERY_FRAMES: int = 2        # +1 health per zone every 2 frames (30/s)
const HEAD_REGEN_DELAY_FRAMES: int = 90     # the head starts recovering after 1.5 s (body/legs 2.5 s)
const HEAD_REGEN_PER_STEP: int = 2          # ...and twice as fast: 60/s
const PERMANENT_DAMAGE_PERMILLE: int = 350  # 35% of each clean hit can't be healed

# Head movement (see sim/HeadMove.gd). Positions are per mille of a full slip.
const HEAD_CLEAR: int = 450           # this far from where the strike was aimed and it misses
const HEAD_CLEAR_DIP: int = 650       # ...going under it takes more: the head has to get below the glove
const HEAD_SPEED: int = 125           # per frame with the stick: 8 frames (0.13 s) to a full slip
const HEAD_RETURN_SPEED: int = 110    # stick let go: back to the stance
const HEAD_RECOVER_SPEED: int = 90    # hit, kicking...: comes back upright by itself
const HEAD_SETTLE_SPEED: int = 25     # stick let go with a punch on its way: he throws it from the slip
const HEAD_PUNCH_PERMILLE: int = 600  # the stick still moves the head during a punch, slower
const HEAD_GUARD_PERMILLE: int = 400  # behind the guard the head only rolls a little (never clear of a punch)
const HEAD_FATIGUE_PERMILLE: int = 350 # an empty tank moves it up to 35% slower
const HEAD_SEEN_SPEED: int = 30       # how fast the opponent's aim catches up: ~0.3 s to find a held slip
const HEAD_FREE: int = 300            # small movement (up to here) costs nothing; past it:
const HEAD_MOVE_COST: int = 150       # stamina for a full slip out (coming back is free)
const HEAD_HOLD_COST: int = 9         # ...and per frame at full depth
const HEAD_WALK_LOSS_PERMILLE: int = 300 # walks up to 30% slower with the head all the way out
const LEAN_BACK_MM: int = 200         # a full lean back takes the chin this much further away...
const LEAN_BACK_REACH_MM: int = 110   # ...and his own fists this much
# How far his own kick takes his head back (mm, the middle build), every 3 frames of the move: [with the other man 750 mm away,
# with him 950 mm away]. Close in, the hips go back to make room for the leg. Measured off the drawn fighter: a kick that is
# drawn another way needs these again (test/check_kick_back.gd).
const KICK_BACK_MM: Dictionary = {
	5: [[0, 110, 210, 420, 610, 650, 620, 380, 160, 60, 40], [0, 100, 170, 280, 440, 470, 390, 190, 90, 50, 40]],
	16: [[0, 50, 80, 240, 460, 640, 670, 610, 390, 200, 70, 40], [0, 40, 60, 150, 320, 470, 460, 330, 210, 120, 60, 40]],
	18: [[0, 80, 160, 230, 390, 570, 610, 510, 340, 230, 150, 100, 70], [0, 80, 120, 170, 250, 350, 390, 290, 260, 210, 150, 100, 70]],
	19: [[0, 0, 0, 40, 180, 390, 550, 590, 480, 360, 230, 120, 90, 60], [0, 0, 0, 0, 60, 230, 350, 390, 260, 200, 150, 120, 90, 60]],
	11: [[0, 0, 0, 0, 40, 180, 360, 430, 470, 460, 450, 310, 170, 90], [0, 0, 0, 0, 0, 140, 320, 390, 430, 400, 370, 250, 130, 50]],
	15: [[0, 110, 160, 190, 260, 380, 440, 480, 440, 380, 250, 140, 90, 60], [0, 90, 140, 150, 200, 320, 380, 420, 360, 320, 210, 120, 70, 40]],
	12: [[0, 0, 0, 20, 90, 230, 270, 300, 250, 180, 110, 70], [0, 0, 0, 10, 70, 170, 170, 170, 80, 0]],
	14: [[0, 80, 130, 160, 220, 220, 310, 260, 230, 180, 130, 70], [0, 70, 110, 130, 180, 170, 170, 100, 50, 30]],
}
const KICK_BACK_BUILD: Array[int] = [900, 1000, 1180] # per mille of it: longer legs need more room
const KICK_BACK_BODY_PERMILLE: int = 800 # the ribs, on a high push kick
const KICK_BACK_KNEE_MM: int = 50     # a knee in the last bit of its range falls short of a man this far back...
const KICK_BACK_KNEE_END_MM: int = 70 # ...this is how long that last bit is
const KICK_BACK_SPARE_MM: int = 100   # a punch still gets this much past its range by leaning in after him
# Quick slip: a flick of the stick (or a tap on the keyboard).
const EVADE_COST: int = 380
const QUICK_SPEED: int = 260          # clear of a punch after 2 frames, all the way out after 4
const QUICK_FRAMES: int = 9           # thrown out and held there, then he comes back (another ~5 frames clear)
const QUICK_PUNCH_FRAME: int = 2      # from here he can punch out of it (kicks wait until it is over)
const QUICK_CHAIN_FRAME: int = 4      # from here he can go straight into one the other way
const QUICK_BUFFER_FRAMES: int = 8    # one pressed a moment too early (a punch still landing, stun) waits this long
const QUICK_SHARP_FRAMES: int = 16    # a punch slipped this soon after the flick was timed: see below
const QUICK_REFUND_PERMILLE: int = 500 # half its cost back
const SHARP_WINDUP_PERMILLE: int = 800 # and the punch that answers it is 20% quicker to start
const COUNTER_WINDOW_FRAMES: int = 40 # long enough for any counter strike to land
const COUNTER_WINDOW_STICK_FRAMES: int = 28 # slipped with the stick, not a timed quick slip
# Habits: the same direction over and over gets read (each decays on its own).
const HABIT_PER_SLIP: int = 1000      # a quick slip
const HABIT_PER_LEAN: int = 700       # the stick going out that way
const HABIT_DECAY: int = 3            # per frame: one quick slip is forgotten after 5.5 s
const HABIT_FREE: int = 1500          # up to here nothing happens (once, or twice with a pause)
const HABIT_LEAD_PERMILLE: int = 380  # over it, strikes lead the head by this share: the 4th in a row is caught
const HABIT_LEAD_MAX: int = 600
const HABIT_MAX: int = 4000
const HABIT_COST_PERMILLE: int = 150  # and each 1000 of habit makes the next quick slip that way 15% dearer
# Punching from a slip
const SLIP_WRONG_SIDE_LOSS: int = 150 # up to -15% from the hand the slip took the weight off
const LEAN_BACK_POWER_LOSS: int = 250 # up to -25% leaning back
const SLIP_KICK_WINDUP_PERMILLE: int = 250 # a kick from a slip has to gather his feet first

# Counter multipliers (per-mille)
const MULT_CAUGHT_MID_STRIKE: int = 1350
const MULT_COUNTER_WINDOW: int = 1500
const MULT_BOTH: int = 1750
const MULT_PUNISH: int = 2000                 # slipped/ducked INTO the strike (rock-paper-scissors)...
const MULT_PUNISH_DEEP: int = 400             # ...plus up to this much the deeper he went into it
const MULT_CAUGHT_SLIPPING: int = 1400        # held a slip too long or got read: hit out of position
const MULT_CAUGHT_LEANING: int = 1600         # leaned back and it reached him: on his heels, chin up
# More rock-paper-scissors (situational counters):
const MULT_ONE_LEG: int = 1600         # caught on one leg: any strike landing while they kick
const ONE_LEG_BALANCE_LOSS: int = 350  # ...and 35% less balance, so it staggers/drops easier
const MULT_CAUGHT_MOVING: int = 1500   # body/leg shot landing during a slip or duck (head moves, body doesn't)
const MULT_STOP_PRESSURE: int = 1500   # teep landing on someone walking forward into it
const PRESSURE_VEL: int = 12 * 16      # forward speed (1/16 mm per frame) that counts as walking in
const STOP_PRESSURE_STUN: int = 8      # extra hit-stun when the teep stops them
const PUNISH_EXTRA_STUN: int = 12
const CAUGHT_EXTRA_STUN: int = 4

# Input
const INPUT_BUFFER_FRAMES: int = 8          # a press is kept this long once you're free to act
# Combinations (see MoveDB.flow). Index = FLOW_NATURAL, FLOW_OK, FLOW_AWKWARD.
# A strike pressed during another one waits in the buffer (it doesn't expire while you're
# busy) and comes out at the cancel point, or when the first strike finishes.
const CHAIN_WINDUP_PERMILLE: Array[int] = [700, 900, 1150] # next strike's wind-up length
const CHAIN_CANCEL_ON_CONNECT: Array[int] = [2, 6, -1]  # recovery frames before it can cut in (-1 = never)
const CHAIN_CANCEL_ON_WHIFF: Array[int] = [8, -1, -1]   # whiffs: only natural follow-ups, and later
const CHAIN_KICK_EXTRA_FRAMES: int = 3      # after a kick the leg has to land before cutting in
const CHAIN_GAP_FRAMES: int = 10            # a strike started this soon after one ends still flows
# Punch into punch (AGENT_NOTES "Punching flow"): the numbers above are for chains with a kick in them. A punch that lands
# lets the next one go at once, one that is stopped by a guard gives the other man a beat, a miss a longer one.
const PUNCH_CHAIN_ON_HIT: Array[int] = [0, 3, -1]    # recovery frames before the next punch can cut in
# ...and between two that belong together (FLOW_NATURAL) a clean one doesn't sit out the rest of its active frames either: it has
# done its work, the arm is already on its way back as the other one goes.
const PUNCH_CHAIN_LANDED_EARLY: int = 2
const PUNCH_CHAIN_ON_BLOCK: Array[int] = [3, 5, -1]
const PUNCH_CHAIN_ON_WHIFF: Array[int] = [6, -1, -1]
# Rushed (pressed ahead, thrown the moment it can be) it comes off the last punch's turn: quick, with a little less behind it.
# Given a beat (up to PUNCH_CHAIN_SET_FRAMES later) he sits down on it: longer on its way, all of his weight in it.
const PUNCH_CHAIN_WINDUP_PERMILLE: Array[int] = [620, 780, 1150]
const PUNCH_CHAIN_SET_WINDUP_PERMILLE: Array[int] = [760, 900, 1150]
const PUNCH_CHAIN_SET_FRAMES: int = 6
const PUNCH_CHAIN_RUSH_POWER_PERMILLE: int = 900
const PUNCH_CHAIN_MIN_TICKS: int = 6         # no wind-up is shorter than this...
const PUNCH_CHAIN_MIN_TICKS_BENT: int = 7    # ...a hook's or an uppercut's not shorter than this: the arm has further to come round
# Off the guard: a punch thrown this soon after his arms soaked one up is already loaded there, so he can fire back into a
# combination instead of only waiting for the end of it.
const GUARD_ANSWER_FRAMES: int = 6
const GUARD_ANSWER_WINDUP_PERMILLE: int = 720
# His feet go with a combination: a follow-up behind a punch that got there steps in by what the last one moved the man back.
const PUNCH_CHAIN_STEP_MM: int = 90          # at most
const PUNCH_CHAIN_STEP_SPARE_MM: int = 40    # ...to this far inside the reach of the next one
# Feints: pressing the guard early in a strike's wind-up pulls it back (and the guard always
# clears the strike queue). Not a free escape: the hands/leg need time to come back.
# However early the guard is pressed, the strike is shown this far before it comes back: a feint nobody
# can see fools nobody (a cross pulled at once moved the fist 3 cm). He can be hit all the while.
const FEINT_WINDOW_PERMILLE: int = 650      # only in the first 65% of the wind-up
const FEINT_SHOW_PERMILLE: int = 600        # ...and it goes at least this far (keep it under the window)
const FEINT_GUARD_FRAMES: int = 9           # no guard for this long after it is pulled back
const FEINT_LOCK_HAND_FRAMES: int = 14      # no new strike for this long after a punch feint
const FEINT_LOCK_KICK_FRAMES: int = 22      # ...or a kick feint (the leg has to come down)
# (Phase 4: no stamina back on a feint any more - a strike pays in full the moment it starts.)
# Punch -> kick: [natural, ok, awkward(unused)]. Rolls in sooner and winds up quicker than other
# chains, because the punch has already started the hips turning.
const PUNCH_KICK_CANCEL_ON_CONNECT: Array[int] = [0, 3, -1]
const PUNCH_KICK_CANCEL_ON_WHIFF: Array[int] = [4, 8, -1]
const PUNCH_KICK_WINDUP_PERMILLE: Array[int] = [650, 800, 1150]
# ...and a little faster again when that punch landed clean (not guaranteed: it can still be
# blocked, checked, caught or evaded, the window is just shorter).
const LANDED_PUNCH_KICK_WINDUP_PERMILLE: int = 850
# ---- The three distances (handoff 3, priority 3)
# Leg check: tap the low guard just before a leg kick lands - the shin comes up and the kicker
# eats it. Standing on one leg for those frames: a punch then lands as a one-leg counter.
const CHECK_WINDOW_FRAMES: int = 10      # a low guard tapped this recently checks a leg kick
const CHECK_COOLDOWN_FRAMES: int = 30
const CHECK_STAMINA: int = 250
# What it costs the kicker's own leg: the kick's damage x what was behind it x how squarely the shin met it.
const CHECK_KICKER_DAMAGE_PERMILLE: int = 1000 # a solid kick square on the shin: all of it comes back
const CHECK_SQUARE_FROM: int = 3         # frames after the tap: the shin is all the way up...
const CHECK_SQUARE_TO: int = 8           # ...and from here it is sinking again
const CHECK_LATE_PERMILLE: int = 550     # met on its way up: a touch
const CHECK_SINKING_PERMILLE: int = 800
const CHECK_BAD_LEG_PERMILLE: int = 350  # chopped-up legs check up to this much softer
const CHECK_SORE_PERMILLE: int = 500     # a kicking leg that is hurt already takes up to this much more
const CHECK_SOLID_FROM: int = 70         # damage to the kicker: below this a touch, from here solid...
const CHECK_HARD_FROM: int = 130         # ...and from here a bad one
const CHECK_KICKER_STUN: Array[int] = [12, 18, 26] # touch, solid, bad
const CHECK_HARD_STUMBLE: int = 14       # after a bad one he can't put weight on it for this long either
const CHECK_CHIP_PERMILLE: int = 100     # the checker's shin takes a little too
# Kick catch: a guard raised just before a body kick or teep lands may trap the leg.
const CATCH_WINDOW_FRAMES: int = 6       # tapped at most this long before it lands...
const CATCH_FROM_FRAMES: int = 3         # ...and at least this long: any later and his hand isn't there yet
const CATCH_HOLD_FRAMES: int = 45        # the kicker hops on one leg this long (or until hit)
const CATCH_DROP_FRAMES: int = 18        # 0.3 s: his hands fly out for balance, then he can guard again
const CATCH_HOP_STAMINA: int = 12        # per frame the kicker is held
const CATCH_PULL_TO_MM: int = 820        # the caught kicker is dragged in to this distance
const CATCH_DRAG_MM: int = 1100          # and walked back with, he hops after him: never further off than this (his hand
const CATCH_DRAG_STEP_MM: int = 25       # comes off the leg at about 1.2 m, a leg kick reaches 1.3). mm a frame, over walking pace
# A leg kick from the man who holds the leg takes the other one: a full fall, every time (FightSim._sweep_held). One thrown
# before the hold runs out still gets there with the leg in his hand.
# Where his arms are when a round kick comes at his ribs (sim/GuardCover.gd).
const ARMS_DOWN_PER_FRAME: int = 160     # low guard: per mille of the way a frame (all the way in 7)
const ARMS_UP_PER_FRAME: int = 125
const ARMS_SLOW_PERMILLE: int = 450      # up to this much slower tired out or hurt
const ARM_OFF_PER_GUARD: int = 4         # a blocked shot knocks the arm aside: this per point of its guard damage...
const ARM_OFF_MAX: int = 800
const ARM_BACK_PER_FRAME: int = 6       # ...and it comes back at this rate
const LEAN_OPENS_PERMILLE: int = 900     # leaning off the side the kick lands on opens it (behind a guard he can only lean half way)
const TIRED_OPENS_PERMILLE: int = 250    # tired arms don't sit as tight
const COVER_BLOCKS: int = 650            # the forearm is there: a block
const COVER_TOUCHES: int = 320           # it gets a piece of it
const PARTIAL_DAMAGE_PERMILLE: int = 600 # what gets through to the ribs then
const PARTIAL_GUARD_PERMILLE: int = 500  # ...and what the guard pays for its share
# Push-off (L3 / F): MoveDB.PUSH_OFF has its range, frames and distance; this is what changes it.
const PUSH_OFF_BRACED_PERMILLE: int = 500   # against a low guard: he is sat down into his stance
const PUSH_OFF_ONE_LEG_PERMILLE: int = 1250 # mid-kick, or with a leg held
const PUSH_OFF_STUMBLE: int = 24            # ...and he has to find his feet
const PUSH_OFF_TIRED_LOSS: int = 350        # an empty tank pushes up to 35% less
const PUSH_OFF_SLAM_MM: int = 150           # with less room than this he is already on the fence: no slam
const PUSH_OFF_FENCE_BACK: int = 500        # half of what the fence stops comes back at the one pushing
# Where a fighter's head really is (mm), for strikes that come up at it (HeadMove.head_place). Measured on
# the body you see; test/check_close_range.gd keeps the two together.
const HEAD_HEIGHT_MM: int = 1603
const HEAD_RADIUS_MM: int = 105
const HEAD_SIDE_MM: int = 390          # sideways at a full slip
const HEAD_LEAN_BACK_MM: int = 290
const HEAD_DIP_FWD_MM: int = 250       # forward at a full dip
const HEAD_GUARD_LOW: Array[int] = [70, 100]              # a low guard sits down: lower, further forward
const HEAD_BODY_JAB: Array[int] = [200, 250, 80]          # level changes: lower, forward, to his right
const HEAD_BODY_CROSS: Array[int] = [225, 230, -290]
const WEIGHT_HEIGHT: Array[int] = [970, 1000, 1030]
# A knee comes up along one line: how high the kneecap gets, how far out in front of him, how wide it is.
const KNEE_TOP_MM: int = 1290
const KNEE_OUT_MM: int = 520
const KNEE_TRUNK_MM: int = 270         # it stops this far in front of the middle of the other man
const KNEE_LINE_MM: Array[int] = [-50, 30] # lead, rear: beside his own middle line (+ = his right)
const KNEE_WIDE_MM: int = 135          # kneecap + head, side to side
const KNEE_DEEP_MM: int = 110          # ...front to back
# Inside: when fighters are chest to chest, straight shots and kicks have no room (smothered)
# and short shots (hooks, uppercuts, knees) dig in harder. Fades in between the two distances.
const INSIDE_START_MM: int = 780         # punches start to get crowded closer than this
const INSIDE_FULL_MM: int = 680
const KICK_CROWD_START_MM: int = 920     # kicks start to get crowded closer than this
const KICK_CROWD_FULL_MM: int = 720
const SMOTHER_PUNCH_PERMILLE: int = 650  # straight punch power when fully smothered
const SMOTHER_KICK_PERMILLE: int = 550   # kick power when fully crowded
const INSIDE_BONUS_PERMILLE: int = 150   # +15% for short shots fully inside
const INPUT_QUEUE_MAX_FRAMES: int = 20      # a queued press is dropped 1/3 s into the recovery if it can't come out

# Hitstop: both fighters freeze for a few frames when a strike connects (impact weight).
# Part of the sim, so it is deterministic and identical online. Inputs during it are buffered.
const HITSTOP_BLOCK: int = 3          # 50 ms
const HITSTOP_MIN: int = 3            # light hit
const HITSTOP_MAX: int = 7            # heavy hit (~115 ms)
const HITSTOP_DAMAGE_PER_FRAME: int = 35
const HITSTOP_COUNTER_EXTRA: int = 2
# In the middle of an exchange (the next punch is already behind this one, or he is punching through it) the freeze is no longer than
# this: it goes on. The last one of a combination, a heavy one, a counter and a knockdown keep all of theirs.
const HITSTOP_RUN_ON: int = 3
const HITSTOP_KNOCKDOWN: int = 9      # 150 ms

# Weight classes (per-mille). Weight changes how far you get pushed, how hard you are to
# stagger or drop, how fast you walk and how hard you hit.
const WEIGHT_LIGHT: int = 850
const WEIGHT_MIDDLE: int = 1000
const WEIGHT_HEAVY: int = 1200
const WEIGHT_NAMES: Array[String] = ["Light", "Middle", "Heavy"]
const WEIGHT_VALUES: Array[int] = [WEIGHT_LIGHT, WEIGHT_MIDDLE, WEIGHT_HEAVY]
const WEIGHT_SPEED: Array[int] = [1060, 1000, 930]      # walk speed per class
const WEIGHT_POWER: Array[int] = [930, 1000, 1080]      # strike power per class

# Balance and stun (from the weighty-hit handoff). Each clean hit's power is compared with the
# victim's balance: small = flinch (normal hit), medium = stagger (extra stun, pushed further),
# big = knockdown even with health left. Recent hits build a stun meter that lowers balance.
const BALANCE_POWER_DAMAGE: int = 220      # this much damage = power 1000
const BALANCE_FLINCH: int = 320            # eff below this: just a flinch. A jab is 204, one that catches him punching or
                                           # walking in 255-276 (was 250: one landed jab in four staggered him), a cross 386.
const BALANCE_SAVE: int = 820              # eff above this: a hand goes down to save it
const BALANCE_FALL: int = 1050             # eff above this: knockdown
const STUN_PER_POWER: int = 500            # stun added per 1000 power
const STUN_DRAIN: int = 3                  # per frame (empties in ~5.5 s without getting hit)
const STUN_BALANCE_LOSS: int = 450         # full stun meter takes 45% off balance
const STAGGER_MAX_EXTRA_STUN: int = 12     # frames...
const STAGGER_EXTRA_STUN_HITS: int = 2     # ...for the first this many clean hits in a row (a severe one: always)
const STAGGER_PUSH_PER_EFF: int = 200      # extra push (mm) per 1000 eff
# Brawling (graded hit reactions, sim/Reaction.gd). The same power-against-balance number ("eff")
# decides how bad a clean hit is. A strike's stun (MoveDB hit_stun) is split: first LOCKED (hitstun,
# no controls), then HURT: he can fight back, cover up or slip again, but impaired (hurt_pm).
const GRADE_HEAVY: int = 640               # eff from here: heavy (BALANCE_FLINCH up to here: moderate)
const GRADE_LOCK_PERMILLE: Array[int] = [540, 600, 1000, 1250] # share of the stun that locks him: minor, moderate, heavy, severe
const LOCK_KICK_PERMILLE: int = 900        # kicks at least this share: the kicker needs the time to get his leg back
# Every further clean hit while he is still locked locks him this much less: the first follow-up of
# a combination can be relied on, a long one leaves him gaps: he gets his hands up, slips one or fires back into it.
# (Severe ones and counters always lock him in full.) The punches of a combination come 14-16 frames apart.
const COMBO_LOOSEN_FRAMES: int = 6
const COMBO_GUARD_SOONER: int = 3          # ...and his hands come up this much sooner after it, per hit
const LOCK_MIN_FRAMES: int = 8
const HURT_FROM_EFF: int = 100             # eff at which being hurt starts to show...
const HURT_FULL_EFF: int = 900             # ...and where it is as bad as it gets
const HURT_FRAMES_MIN: int = 8             # how long he fights impaired after the lock...
const HURT_FRAMES_MAX: int = 66            # ...at its worst
const HURT_FADE_FRAMES: int = 24           # it wears off over the last this many frames
# What being hurt does at its worst (scaled by hurt_pm):
const HURT_WINDUP_PERMILLE: int = 300      # strikes wind up slower
const HURT_POWER_PERMILLE: int = 300       # ...and have less behind them
const HURT_AIM_LOSS: int = 230             # ...and are easier to slip (off HEAD_CLEAR / HEAD_CLEAR_DIP)
const HURT_REACH_MM: int = 45              # ...and fall short sooner
const HURT_HEAD_PERMILLE: int = 350        # head movement is slower
const HURT_MOVE_PERMILLE: int = 300        # so are the feet
const HURT_GUARD_LAG: int = 10             # frames after the lock before his hands are back up...
const HURT_GUARD_LAG_MIN: int = 2          # ...even after a light one
const HURT_BLOCK_LEAK_PERMILLE: int = 500  # and his guard leaks like that of a man this tired
# Punching through a shot: a strike on its way is only stopped by a hit that beats its "hold". That
# grows with how far along it is and how much is behind it; once it is let go (the last frames of the
# wind-up and the active ones) it takes a heavy shot to stop it. Counters stop everything.
const HOLD_FROM_PERMILLE: int = 400        # nothing holds in the first 40% of the wind-up
const HOLD_BASE: int = 200
# A punch is on its way sooner than a kick, and a light one in the face doesn't call it off: that is what lets two men trade.
# (A solid shot still stops it unless it is all but there; a heavy one or a counter always does.)
const HOLD_PUNCH_FROM_PERMILLE: int = 300
const HOLD_PUNCH_BASE: int = 300
const HOLD_PER_DAMAGE: int = 2             # a hook is harder to stop than a jab
const HOLD_RELEASED_FRAMES: int = 2
const HOLD_RELEASED: int = 250
const HOLD_TIRED_LOSS: int = 300           # up to 30% less on an empty tank...
const HOLD_HURT_LOSS: int = 400            # ...and up to 40% less while hurt
const HOLD_LEGS_PERMILLE: int = 600        # a shot to the legs stops hands this much less than its power says
const ABSORB_POWER_LOSS: int = 300         # what he walked through comes off his own shot, up to this much
# Off balance (sim/Balance.gd): what a shot, a shove or the fence does to him, on the same scale as a hit's eff, puts him off
# balance from OFF_FROM up (jab ~200, cross ~390, hooks 480-520 on a fresh man: those only stagger him, as before).
const OFF_FROM: int = 600
const OFF_FULL: int = 1250                 # as bad as it gets
const OFF_MIN_SEV: int = 40                # less than this isn't worth a step
const OFF_STRUGGLE_SEV: int = 550          # from here he was nearly down: the message says he fights to stay up
const OFF_FRAMES_MIN: int = 28             # how long until he has it back: a check step...
const OFF_FRAMES_MAX: int = 84             # ...a real struggle...
const OFF_SLOWER: int = 400                # ...and up to 40% longer with nothing left in him
const OFF_CARRY_MM: int = 13               # how fast it carries him at its worst (mm per frame), easing to nothing
const OFF_SHOVE_CARRY: int = 300           # ...a teep or push-off already slides him: only this much (per mille) on top
const OFF_STEER_LOSS: int = 750            # walking against it: up to 75% slower
const OFF_NO_PUNCH: int = 600              # he can't punch for this share of it at its worst (a light one: hardly at all)...
const OFF_NO_KICK: int = 250               # ...nor kick for this much more
# What adds to it, and what takes away from it
const OFF_PER_PUSH: int = 600              # the strike's own push counts: this per 1000 mm (a momentum teep: ~500)
const OFF_PER_SHOVE: int = 1200            # ...a push-off is all push
const OFF_PER_FENCE: int = 1200            # ...and so is what is left of one when his back meets the fence
const OFF_LOAD_TIRED: int = 200            # +20% on an empty tank
const OFF_LOAD_PER_MM: int = 6             # already going that way: this per mm a frame (walking pace ~ +130)
const OFF_LOAD_PLANTED_PERMILLE: int = 920 # feet set under him
const OFF_LOAD_GUARD_PERMILLE: int = 800   # sat down behind his guard (a push-off)
const OFF_WAY_PER_MM: int = 14             # how much his own movement turns the way he goes
# Knocked down, or does he save it? Fresh, he stays up from shots this much over BALANCE_FALL, and fights for it.
const OFF_SAVE_BAND: int = 260
# What eats that up (per mille of it, each at its worst)
const OFF_HOLD_TIRED: int = 500
const OFF_HOLD_LEGS: int = 500
const OFF_HOLD_HEAD: int = 500
const OFF_HOLD_AGAIN: int = 700            # already off balance
const OFF_HOLD_ONE_LEG: int = 400
const OFF_FALL_DROP: int = 500             # and hit clean while he is off balance, he falls to this much less than BALANCE_FALL
const CAGE_RESTITUTION: int = 400          # bounce off the fence (per-mille of the push kept)
const CAGE_STUN: int = 120                 # slamming into the fence rattles you

# Rounds
const ROUNDS: int = 3
const ROUND_FRAMES: int = 90 * 60               # 1:30 rounds for now (change freely)
# Judging (see Scoring.gd)
const AGGRESSION_RANGE_MM: int = 1800   # pressing forward this close counts as effective aggression
const AGGRESSION_VEL: int = 8 * 16      # forward speed (1/16 mm/frame) that counts as pressing
const CONTROL_RANGE_MM: int = 2500
const CONTROL_MARGIN_MM: int = 250       # this much nearer the centre than the opponent = control
# Accumulated damage: a burst of clean damage in a short time can drop a fighter even with
# health left (flash knockdown: he takes a knee instead of collapsing).
const BURST_DECAY: int = 2             # head, per frame (~120 damage per second fades)
const BURST_DECAY_BODY: int = 1        # body: fades half as fast (body shots add up; phase 6)
const BURST_FLASH_HEAD: int = 300      # this much recent head damage = flash knockdown
const BURST_FLASH_BODY: int = 260      # this much recent body damage = folds to a knee (liver)
const KNOCKDOWN_KNEE_FRAMES: int = 150 # a knee knockdown is a shorter count than a full one
# Neutral corner: during the count the standing fighter walks away to the far side.
const NEUTRAL_CORNER_PERMILLE: int = 650 # of the ring radius
const CORNER_WALK_MM: int = 30           # per frame at most (1.8 m/s: a brisk walk, he has somewhere to be)
const CORNER_WALK_TURN_FRAMES: int = 18  # he turns round first (this long for a full about-turn)...
const CORNER_WALK_STEER_VEL: int = 48    # (his way and pace change by this much a frame at most, 1/16 mm: no kink, no dead stop)
const CORNER_WALK_BRAKE_MM: int = 560    # ...and slows down over the last bit
const CORNER_WALK_SLOW_MM: int = 7       # to this
const CORNER_PASS_MM: int = 1500         # two men walking at each other go round each other from here
const CORNER_PASS_EASE_MM: int = 600     # ...and straighten out again over the last bit before they are level
const REST_MM: int = 2500                # between rounds: his corner, this far from the centre
const REST_WALK_MAX_FRAMES: int = 320    # safety: the break's clock starts by then
const REST_WALK_OUT_FRAMES: int = 110    # he sets off for the next round this long before it starts
# After a knockdown the clock stops; once the downed fighter is up both walk back to their own
# corners (no strikes), stand there a moment, and the round goes on from there.
# Leg-kick sweeps (reaction phase 4). A leg kick can take a fighter's legs, but only once it has
# worn them down: every clean leg kick fills a SWEEP METER on the man it lands on, which drains
# again over time. Only when it is full can a leg kick sweep him, and even then it's a roll
# (SLIP_* chances). A sweep empties the meter and makes him immune for a while.
const SWEEP_THRESHOLD: int = 700            # meter full = a leg kick can sweep him (was 1000: never filled)
const SWEEP_BUILD_PER_KICK: int = 400       # a clean leg kick fills this much (~5 at one a second to sweep a standing man)...
const SWEEP_BUILD_LEG_DAMAGE_PERMILLE: int = 500 # ...up to 50% more as his legs are chopped down
const SWEEP_BUILD_DECAY: int = 3            # per frame: a full meter drains in ~4 s
const SWEEP_IMMUNE_FRAMES: int = 300        # after a sweep: 5 s on his feet with no sweep at all
# Anti-spam, on the kicker: every leg kick thrown adds LEG_HEAT_PER_KICK to his "leg heat", which
# fades again. The hotter he is, the less each leg kick builds and the more stamina it costs.
const LEG_HEAT_PER_KICK: int = 1000
const LEG_HEAT_DECAY: int = 6               # per frame: one kick's heat is gone in ~2.8 s
const LEG_HEAT_BUILD_LOSS_PERMILLE: int = 600 # build / (1 + 0.6 per earlier kick still hot)
const LEG_HEAT_COST_PERMILLE: int = 250     # +25% stamina per earlier kick still hot
# Once the meter is full: the chance a clean leg kick sweeps him (it used to need him on one leg
# or moving, with no meter; now lower, and possible standing too).
const SLIP_BASE_PERMILLE: int = 120         # standing his ground
const SLIP_ONE_LEG_PERMILLE: int = 150      # plus this when caught on one leg (kicking, checking, held)
const SLIP_MOMENTUM_PERMILLE: int = 150     # plus up to this much at full walking speed
const SLIP_LEG_DAMAGE_PERMILLE: int = 200   # plus up to this much as the legs are chopped down
const SLIP_MAX_PERMILLE: int = 450
# What a sweep does (weights, any scale): drops him to one knee (short KNEELING), takes a leg but
# he keeps his feet (a STUMBLING moment), or the full fall (RAGDOLLED, "caught off guard").
const SWEEP_KNEE_WEIGHT: int = 450
const SWEEP_STUMBLE_WEIGHT: int = 400
const SWEEP_RAGDOLL_WEIGHT: int = 150
# Context: each "caught out" sign (mid-strike or on one leg, moving fast, tired, knocked off
# balance) moves SWEEP_SHIFT from the stumble to the knee and the fall (half each); each "set"
# sign (blocking, standing still) moves it back to the stumble (2/3 from the knee, 1/3 from the fall).
const SWEEP_SHIFT: int = 150
const SWEEP_FAST_PERMILLE: int = 600        # moving faster than 60% of walking speed = fast
const SWEEP_TIRED_PERMILLE: int = 300       # under 30% of his max stamina = tired
const SWEEP_KNEE_MIN_FRAMES: int = 60       # knee outcome: down 1 s ...
const SWEEP_KNEE_MAX_FRAMES: int = 90       # ... to 1.5 s (much shorter than a body-shot kneel)
const SWEEP_STUMBLE_FRAMES: int = 40        # stumble outcome: can't move or strike (can block)
# Full fall (ragdoll outcome): down briefly, then straight back up. No count, no clock stop.
const SLIP_FRAMES: int = 150                # on the canvas + getting up (2.5 s)
# Damaged legs (priority 12). "Leg damage" below = share of the legs' health gone, 0..1000.
const BLOCKED_LEG_KICK_KICKER_PERMILLE: int = 350 # a leg kick into a held low guard: the kicker's shin takes this share
const LEG_PLANT_EXTRA_FRAMES: int = 14      # planting takes up to this many frames longer...
const LEG_PLANT_BONUS_LOSS_PERMILLE: int = 600 # ...and the planted bonus shrinks by up to 60%
const LEG_COMBO_POWER_LOSS_PERMILLE: int = 150 # combo strikes (2nd onward) up to 15% weaker
const LEG_COMBO_WINDUP_PERMILLE: int = 150  # and wind up to 15% slower
const STUMBLE_FROM_PERMILLE: int = 400      # stumbles start once 40% of the legs are gone
const STUMBLE_CHANCE_PERMILLE: int = 90     # chance per half-second of moving at full damage, full speed
const STUMBLE_FRAMES: int = 18              # can't move or strike (can still block) for this long
const CORNER_RESET_MM: int = 2000        # each corner mark is this far from the centre
const CORNER_WAIT_FRAMES: int = 24       # up again after a count: he stands a moment before anyone walks
const CORNER_ARRIVE_MM: int = 10         # close enough to the mark
const CORNER_READY_FRAMES: int = 45      # both standing at their marks this long -> fight on
const CORNER_RESET_MAX_FRAMES: int = 600 # safety: never stall the fight more than 10 s
# Between rounds the corner patches up some of the lasting damage.
const BREAK_CAP_RECOVER_PERMILLE: int = 400       # of the permanently lost health
const BREAK_MAX_STAMINA_RECOVER_PERMILLE: int = 500 # of the lost max stamina
# Bloody nose and mouth (sim/FaceBlood.gd): looks only.
const FACE_MIN_DAMAGE: int = 48          # softer shots than this do nothing to them (a plain jab is 40)
const FACE_MIN_SHARE: int = 12           # a shot that gives one of them less than this doesn't make it bleed
const FACE_BLEEDS_AT: int = 85           # what it takes before it starts
const FACE_BLEED_BASE: int = 130
const FACE_BLEED_PER_POINT: int = 3
const FACE_TREAT_PER_FRAME: int = 2
const FACE_LASTING_FROM: int = 260       # battered past this, it never stops completely
const FACE_LASTING_PERMILLE: int = 700

# Facial cuts (sim/Cuts.gd): four separate spots. A cut takes a hard enough clean head shot AND a
# roll, so most punches never cut anyone. "Edge" = damage x how well that strike splits skin.
const CUT_MIN_EDGE: int = 60              # softer than this never cuts (a plain jab is 40)
const CUT_CHANCE_BASE: int = 30           # chance (per mille) right at that line...
const CUT_CHANCE_PER_EDGE_PERMILLE: int = 1300 # ...+1.3 per mille per point harder
const CUT_CHANCE_WEAR: int = 120          # ...up to this much more on a spot that's already battered
const CUT_CHANCE_REOPEN: int = 130        # ...and this much more on one that's already been cut
const CUT_CHANCE_MAX: int = 450
const CUT_WEAR_PERMILLE: int = 1000       # of the shot's damage becomes bruising at the spot it hit
const CUT_GAIN_BASE: int = 160            # a cut opens (or widens) by this much...
const CUT_GAIN_PER_EDGE: int = 2          # ...plus this per point harder...
const CUT_GAIN_MAX: int = 420             # ...up to this much from one shot
# Open cuts keep him from clearing his head: up to 40% slower head recovery when all of them pour.
const CUT_REGEN_LOSS_PERMILLE: int = 400
# Corner work between rounds: one cut at a time (the worst, or the one the fighter picks).
const CUT_TREAT_PER_FRAME: int = 2        # 600 over a 5 s break: two or three bad cuts won't all get closed
const CUT_FULL_HEAL_PEAK: int = 450       # a cut that was never worse than this can be closed completely
const CUT_LASTING_PERMILLE: int = 500     # half of everything past that stays open whatever the corner does
# Overwork: running on fumes wears the tank down for good (like permanent health damage),
# but only when you keep spending below a quarter tank. Normal use costs nothing.
const OVERWORK_LINE_PERMILLE: int = 250  # below 25% of your max...
const OVERWORK_LOSS_PERMILLE: int = 75   # ...7.5% of whatever you spend comes off max stamina (was 3%)
const OVERWORK_EMPTY_LOSS: int = 375     # and emptying the tank costs 375 max stamina (3.75%; was 150)
# Phase 4: lasting stamina loss is about 2.5x what it was, so a hard fight wears the tank down
# for good (overwork and whiffed kicks 2.5x; body shots' max_stamina_drain in MoveDB is scaled by
# this when they land, instead of editing every move). Measured CPU vs CPU (12 rounds, levels 1
# and 3): ~760 max stamina lost per fighter per round before, ~1600-1900 after.
const MAX_STAMINA_DRAIN_PERMILLE: int = 2300
# A head kick needs room: thrown closer than this it comes out as a body kick.
const HIGH_TEEP_MIN_RANGE_MM: int = 780   # closer than this a high teep comes out as a plain one
const HEAD_KICK_MIN_RANGE_MM: int = 850 
const ROUND_BREAK_FRAMES: int = 5 * 60           # short for testing; broadcast rules use 60 s
const BREAK_STAMINA_RECOVER_PERMILLE: int = 600  # share of missing stamina recovered in the corner

# Knockdowns / finishes
const KNOCKDOWN_FRAMES: int = 240
const KNOCKDOWN_RECOVER_HP_PERMILLE: int = 350
# Knockdown recovery: getting up gives back health based on the beating taken just before the
# knockdown (recent damage, fading over ~10 s), so a fighter who survives a big knockdown
# isn't finished by the next jab. Halved for each extra knockdown in the same round.
const RECENT_DAMAGE_FADE: int = 60      # every 10 frames recent damage loses 1/60 (about 2/3 gone in 10 s)
const KD_RECOVER_PERMILLE: int = 400    # 40% of the recent damage comes back on getting up...
const KD_RECOVER_MIN: int = 60          # ...at least this much...
const KD_RECOVER_MAX: int = 260         # ...and at most this much (head and body each)
# Going down (fall_t): from the end of the impact freeze until his head and chest are out of a punch's way. The harder the
# shot, the sooner. The picture goes by the same number (FighterRig), so what can be hit is what is seen.
const FALL_KO_FRAMES: int = 42          # knocked out: his legs give bit by bit (0.7 s)...
const FALL_KO_SPREAD: int = 12          # ...up to this much longer
const FALL_KD_FRAMES: int = 42          # a knockdown: he fights it for a moment
const FALL_KD_SPREAD: int = 20
const FALL_HARD_FROM: int = 60          # damage of the shot that did it: from here on he goes sooner...
const FALL_HARD_FULL: int = 170         # ...as soon as it gets here
# Punches at a man on his way down (not out: this is the fight, not the show of AFTER_KO_*). Each does a little, never more
# than KD_CHIP_MAX for one knockdown, and nothing else: no knockdown, no knockout, no stun. It comes off what he gets up with.
const KD_FOLLOW_PUNCHES: int = 3        # at most
const KD_FOLLOW_LAST_START: int = 12    # none is started with less of his fall left than this
const KD_FOLLOW_LAST_HIT: int = 2       # ...and none of them gets to him with less than this
const KD_FOLLOW_REACH_MM: int = 160     # started at a man up to this far out of reach: he goes in behind it...
const KD_FOLLOW_SLACK_MM: int = 60      # ...and has to be this near to it when it gets there
const KD_CHIP_PERMILLE: int = 200       # of what the punch does to a man on his feet
const KD_CHIP_MAX: int = 40             # head and body together
# The man still standing: he finishes what he is doing, sees that the other one is down, and only then turns to walk off.
const KD_SEEN_FRAMES: int = 14          # that one has this little of his fall left before it sinks in
const KD_REACT_FRAMES: int = 18         # then he takes this long over it...
const KD_REACT_SPREAD: int = 26         # ...up to this much longer, one time and another
const KD_REACT_COMBO: int = 8           # longer still when he was in the middle of a combination (3 and more)
const KD_REACT_TIRED: int = 12          # ...and up to this much when he is worn out
const KD_REACT_FAR_MM: int = 1250       # from this far off he has seen it all: sooner
const KD_REACT_SOONER: int = 8
const KD_ROOM_MM: int = 940             # standing nearer than this he takes a small step back meanwhile...
const KD_ROOM_WALK_MM: int = 8          # ...this fast (mm a frame)
const KD_WALK_TURN_FRAMES: int = 32     # he comes round in his own time: this long for a full about-turn
const KD_PROTECT_FRAMES: int = 90       # then 1.5 s of regaining footing:
const KD_PROTECT_DAMAGE_PERMILLE: int = 750 # clean hits do 75%, no flash knockdowns,
const KD_PROTECT_BALANCE_PERMILLE: int = 1300 # and 30% more balance (still knockdownable)
# Getting up from a sweep (leg-kick slip) gets the same regaining-footing protection as a
# knockdown (less damage, no flash knockdowns, steadier balance) for this long, and no sweep can
# land during it, so a fighter can't be swept again the moment he is up (no chain-locking).
const SLIP_PROTECT_FRAMES: int = 60     # 1 s
# Hit reactions (sim/Reaction.gd): damage a clean hit does per reaction state (per mille), on top
# of everything else. 1000 = normal. States that can't be hit at all have no entry here.
const REACTION_DAMAGE_NORMAL_PERMILLE: int = 1000
const REACTION_DAMAGE_STAGGERED_PERMILLE: int = 1000 # in hit-stun (raise to punish being rocked)
const REACTION_DAMAGE_STUMBLING_PERMILLE: int = 1000 # legs gave way / overran a teep
const REACTION_DAMAGE_RECOVERING_PERMILLE: int = KD_PROTECT_DAMAGE_PERMILLE # just got up
const REACTION_DAMAGE_KNEELING_PERMILLE: int = 1000 # hurt on a knee: wide open (raise to punish it)
# Body-shot kneel (reaction phase 2): enough body damage in a short burst (BURST_FLASH_BODY) and he
# clutches his body and takes a knee. Not a knockdown: no count, no clock stop, no neutral corner,
# nothing on the cards. He has no guard and no controls and can be hit; a hard shot drops him for
# a real (counted) knockdown. Light shots just add damage.
const KNEEL_MIN_FRAMES: int = 90        # 1.5 s ...
const KNEEL_MAX_FRAMES: int = 150       # ... to 2.5 s on the knee (rolled per kneel)
const KNEEL_DROP_DAMAGE: int = 80       # a clean hit doing this much (after modifiers) while he's on the knee drops him
const KNEEL_PROTECT_FRAMES: int = 45
# Delayed KO (reaction phase 3): now and then a knockout leaves him out on his feet for a moment
# before he falls. He is KO'd the moment the shot lands (the result is final at once); this is
# only how long he stays up. Rolled with the sim RNG, so replays match. Not from a knee.
# After a knockout (AGENT_NOTES "Punching flow"): the man still standing may get a few more off before he sees it is
# over. For show: the result stands, nothing of it hurts, costs or counts, and only he has any say in it.
const AFTER_KO_HOME: int = 22           # his hands are his own no more this long after the other one is down...
const AFTER_KO_FRAMES: int = FALL_KO_FRAMES + FALL_KO_SPREAD + AFTER_KO_HOME # ...so at most this long after the impact freeze
const AFTER_KO_STANDING: int = 45       # ...and up to this much longer when the other one is out on his feet (ko_stumble)
const AFTER_KO_LAST_START: int = AFTER_KO_HOME + 11 # no new punch with fewer than this left: he is too far down, and the last one is home when it ends
const AFTER_KO_PUNCHES: int = 4         # at most
const AFTER_KO_REACH_MM: int = 320      # nothing is thrown at a man further out of reach than this
const AFTER_KO_STEP_MM: int = 14        # a frame, going in after him behind a punch...
const AFTER_KO_NEAREST_MM: int = 820    # ...no nearer than this to where he was knocked out
const KO_STUMBLE_CHANCE_PERMILLE: int = 125 # 12.5% of knockouts
const KO_STUMBLE_MIN_FRAMES: int = 90       # 1.5 s ...
const KO_STUMBLE_MAX_FRAMES: int = 180      # ... to 3 s on his feet    # regaining footing after standing up (no instant second kneel)
const TKO_KNOCKDOWNS_PER_ROUND: int = 3 # third knockdown in the same round ends the fight
const FLASH_KD_HEAD_PERMILLE: int = 300 # counters can flash-drop below 30% head health
const FLASH_KD_CHANCE_PERMILLE: int = 250
