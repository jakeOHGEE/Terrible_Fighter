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
const RING_RADIUS_MM: int = 4600
const FIGHTER_RADIUS_MM: int = 350
const MIN_SEPARATION_MM: int = 650
const START_DISTANCE_MM: int = 2400
const UNIT: int = 1024 # fixed-point scale for direction vectors

# Footwork (mm per frame)
const WALK_FWD_MM: int = 38
const WALK_BACK_MM: int = 30
const WALK_SIDE_MM: int = 32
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
const HIT_BRAKE: int = 36      # getting hit: you slide a little
# Stepping into a strike hits harder; moving away as it lands softens it (per-mille per mm/frame).
const MOMENTUM_DAMAGE_PER_MM: int = 5
const MOMENTUM_BONUS_MAX: int = 250   # +25%
const MOMENTUM_BONUS_MIN: int = -150  # -15%

# Health / stamina / guard
const MAX_HP_HEAD: int = 1000
const MAX_HP_BODY: int = 1000
const MAX_HP_LEGS: int = 1000
const MAX_STAMINA: int = 10000
const MIN_MAX_STAMINA: int = 4000 # body work can't drain the tank below this
const MAX_GUARD: int = 1000
const STAMINA_REGEN: int = 45         # per frame: empty to full in under 4 s of resting
const STAMINA_REGEN_BLOCKING: int = 15
const STAMINA_DELAY_AFTER_ACTION: int = 6     # 0.1 s pause in recovery after any strike or slip
const STAMINA_DELAY_EXHAUSTED: int = 60       # 1 s pause in recovery when the tank hits empty
const EXHAUSTED_FRAMES: int = 90              # 1.5 s "gassed" after the tank empties
                                              # (counts once the emptying strike has finished)
const GASSED_WINDUP_PERMILLE: int = 1500      # gassed strikes wind up 50% slower...
const GASSED_DAMAGE_PERMILLE: int = 500       # ...and do half damage
const GUARD_REGEN: int = 4                    # per frame: empty to full in ~4 s, like stamina
const GUARD_REGEN_DELAY_FRAMES: int = 45      # 0.75 s after blocking a shot (health waits 2.5 s)
const GUARD_BREAK_FRAMES: int = 60           # broken guard: 1 s with no guard and no recovery,
                                              # then it rebuilds from empty (like stamina)
const GUARD_BROKEN_POWER_PERMILLE: int = 600  # strikes thrown with a broken guard: 60% power
const GUARD_BREAK_EXTRA_STUN: int = 20
const BLOCK_CHIP_PERMILLE: int = 150
const LOW_STAMINA_DAMAGE_FLOOR_PERMILLE: int = 600 # damage at 0 stamina
const WHIFF_KICK_MAX_STAMINA_DRAIN: int = 60

# Health recovery (Fight Night style): part of every clean hit heals back if you avoid
# getting tagged for a while; the rest is permanent for the fight and lowers the cap.
const HP_REGEN_DELAY_FRAMES: int = 150      # 2.5 s without taking a clean hit
const HP_REGEN_EVERY_FRAMES: int = 2        # +1 health per zone every 2 frames (30/s)
const PERMANENT_DAMAGE_PERMILLE: int = 350  # 35% of each clean hit can't be healed

# Head movement
const EVADE_COST: int = 500
const EVADE_TOTAL_FRAMES: int = 16
const EVADE_ACTIVE_START: int = 2
const EVADE_ACTIVE_END: int = 11
const COUNTER_WINDOW_FRAMES: int = 40 # long enough for any counter strike to land

# Counter multipliers (per-mille)
const MULT_CAUGHT_MID_STRIKE: int = 1350
const MULT_COUNTER_WINDOW: int = 1500
const MULT_BOTH: int = 1750
const MULT_PUNISH: int = 2000                 # slipped/ducked INTO the strike (rock-paper-scissors)
const PUNISH_EXTRA_STUN: int = 8

# Input
const INPUT_BUFFER_FRAMES: int = 8

# Hitstop: both fighters freeze for a few frames when a strike connects (impact weight).
# Part of the sim, so it is deterministic and identical online. Inputs during it are buffered.
const HITSTOP_BLOCK: int = 3          # 50 ms
const HITSTOP_MIN: int = 3            # light hit
const HITSTOP_MAX: int = 7            # heavy hit (~115 ms)
const HITSTOP_DAMAGE_PER_FRAME: int = 35
const HITSTOP_COUNTER_EXTRA: int = 2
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
const BALANCE_FLINCH: int = 250            # eff below this: just a flinch
const BALANCE_SAVE: int = 820              # eff above this: a hand goes down to save it
const BALANCE_FALL: int = 1050             # eff above this: knockdown
const STUN_PER_POWER: int = 500            # stun added per 1000 power
const STUN_DRAIN: int = 3                  # per frame (empties in ~5.5 s without getting hit)
const STUN_BALANCE_LOSS: int = 450         # full stun meter takes 45% off balance
const STAGGER_MAX_EXTRA_STUN: int = 12     # frames
const STAGGER_PUSH_PER_EFF: int = 300      # extra push (mm) per 1000 eff
const CAGE_RESTITUTION: int = 400          # bounce off the fence (per-mille of the push kept)
const CAGE_STUN: int = 120                 # slamming into the fence rattles you

# Rounds
const ROUNDS: int = 3
const ROUND_FRAMES: int = 90 * 60               # 1:30 rounds for now (change freely)
const ROUND_BREAK_FRAMES: int = 5 * 60           # short for testing; broadcast rules use 60 s
const BREAK_STAMINA_RECOVER_PERMILLE: int = 600  # share of missing stamina recovered in the corner

# Knockdowns / finishes
const KNOCKDOWN_FRAMES: int = 240
const KNOCKDOWN_RECOVER_HP_PERMILLE: int = 350
const TKO_KNOCKDOWNS_PER_ROUND: int = 3 # third knockdown in the same round ends the fight
const FLASH_KD_HEAD_PERMILLE: int = 300 # counters can flash-drop below 30% head health
const FLASH_KD_CHANCE_PERMILLE: int = 250
