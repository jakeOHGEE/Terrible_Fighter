# AGENT_NOTES — Stand-Up Fighter

Shared notes for anyone (human or AI agent) working in this repo. Read before changing `res://sim/`.

## Current phase: 1 — playable stand-up prototype (capsules, no art)

Decisions locked:
- **3D ring, Fight Night style.** Fighters always auto-face each other. Left stick = in/out + circle.
- **Controller first.** Keyboard is a fallback for P1.
- **Base mechanics before perks/progression.** No SkillTree, Catalog, career or online yet.
- **No real names.** Venues, fighters and promotions are invented.
- Engine: **Godot 4.8 stable**, GDScript, strictly typed. Don't upgrade mid-project.

## Determinism rules (res://sim/ only)

The sim must produce the exact same fight on any machine from the same inputs (needed for rollback netcode, replays and bug repro).

1. **Integers only.** No floats, Vector2/3, sin/cos/sqrt. Use `CombatMath.isqrt`.
2. Units: **millimetres**, **frames** (60/s), **per-mille** ratios (1350 = 1.35x).
3. The sim is a **flat 2D floor seen from above**: sim x = world x, sim y = world z. No height, no physics engine.
4. Randomness only via `FightState.roll_permille()` (seeded xorshift stored in the state).
5. No Nodes or engine singletons (`Input`, `Time`, `OS`, `randf`) inside `sim/`. Input arrives as one packed int per fighter per frame (`FightInput` bits).
6. Every frame runs controls → movement → hits → timers. **Both fighters are evaluated from the same snapshot**, so being P1 is never an advantage, and trades land both ways.
7. New state fields must be added to `FighterState.copy_from()` and `to_ints()`, or rollback/checksums silently break. The determinism tests catch most of this.
8. Scripts use `preload` constants rather than `class_name`, so they also load in headless test runs.

## Layout

| Path | What |
|---|---|
| `sim/FightConfig.gd` | All tuning constants |
| `sim/MoveDB.gd` | Frame data for the 11 strikes, cancel routes, punish table |
| `sim/FightInput.gd` | Input bit layout, button → move mapping |
| `sim/FighterState.gd`, `sim/FightState.gd` | Plain int state, copy/restore, checksum |
| `sim/FightSim.gd` | `step(p1_input, p2_input) -> events` |
| `sim/CombatMath.gd`, `sim/SimRng.gd` | Integer sqrt, multipliers, RNG, hashing |
| `sim/DummyAI.gd` | Sparring AI (Idle / Block / Spar). Reads the player (strike and evade habits, blocking, pressure/retreat, whiffs) and adapts; movement follows the fight (presses when winning, backs off and pivots off the cage when losing, in-and-out rhythm when even); seeded and deterministic |
| `world/PadInput.gd` | Controller/keyboard → input int (the only place analog values exist) |
| `world/FighterRig.gd` | Mannequin fighter: IK limbs, shuffle footwork, spring hit reactions, Jolt ragdoll (presentation only) |
| `world/DebugArena.tscn` | Playable arena: render interpolation, camera, HUD + controls panel, damage popups, chain-link cage |
| `world/CageFence.gdshader` | Chain-link fence that turns see-through near the camera and in front of the fighters |
| `test/SimScenarios.gd` | All sim tests (shared) |
| `test/run_sim_tests.gd` | Standalone runner, no GUT needed |
| `test/unit/test_fight_sim.gd` | GUT wrapper |

## Running

- Play: open `world/DebugArena.tscn`, press **F6**.
- Tests (before every commit), from the project folder:
  `godot --headless --path . -s res://test/run_sim_tests.gd` → `72 / 72 sim tests passed`
- Or GUT panel → directory `res://test/unit` → Run All.

## Controls (Xbox naming)

| Input | Action |
|---|---|
| Left stick | Move in/out, circle left/right |
| X / Y | Jab / Cross |
| LB + X / Y | Left hook / Right hook |
| RB + X / Y | Left uppercut / Right uppercut |
| LT + X / Y | Body jab / Body cross |
| A / B | Teep / Rear leg kick |
| RB + A or B | Rear knee |
| RT (hold) | Guard (covers head, body and legs) |
| Right stick flick L/R / down | Slip left/right / Duck |
| Start / Back / RS click | Restart / Dummy mode / Camera |

Keyboard: WASD move, J jab, I cross, Q+J/I hooks, Shift+J/I uppercuts, E+J/I body, K teep, L leg kick, Shift+K/L knee, Space block, arrows slip/duck, R restart, Tab dummy, C camera, P pause, H hide the controls panel. The in-game panel switches between controller and keyboard layouts.

## Phase 1 mechanics in place

- **Rounds:** 3 x 1:30 with a 5 s break (testing value). Bell stops action, saves a downed fighter, resets positions. Decision (most damage) after the last round.
- **Knockdowns:** empty head/body → knockdown (4 s, back up at 35%). 3 knockdowns **in one round** = TKO; the count resets each round. A counter/punish that empties the head = clean KO. Low-health counters can flash-drop (seeded RNG).
- **Strikes:** 11 strikes, wind-ups of 8+ frames so blocks are reactable. Edge-triggered with an 8-frame buffer; cancels only after a move connects. Hooks, uppercuts and knees step in (`lunge_mm`).
- **Rock-paper-scissors counters:** slip left is punished by the left hook, slip right by the right hook, duck by uppercuts and the knee (2x damage, extra stun, knee goes to the head). Any other head strike is evaded by an active slip/duck and opens a 40-frame counter window.
- **Other counter multipliers:** caught mid-strike 1.35x, counter window 1.5x, both 1.75x.
- **Guard:** covers head, body and legs. Only blocked shots drain the guard meter (getting hit with the guard down leaves it alone). Recovers 0.75 s after the last blocked shot, empty to full in ~4 s (like stamina). Empty meter = guard break: 1 s with no guard and no recovery, then it rebuilds from empty; strikes thrown while broken do 60% power.
- **Health recovery:** after 2.5 s without a clean hit, zones heal at 30/s up to a cap; 35% of every clean hit is permanent. HUD dims the recoverable part.
- **Stamina:** strikes and slips are expensive but recovery is fast (empty to full in under 4 s); it pauses 0.1 s after each strike/slip finishes and 1 s after the tank empties. Emptying the tank makes you **gassed** for 1.5 s (and while the tank is at 0): strikes still come out but wind up 50% slower and do half damage. The strike that empties the tank is still full speed. Body shots drain stamina and max stamina; damage falls off below half a tank.
- **Momentum:** movement accelerates and brakes (relative to the opponent); feet plant when striking. Walking into a strike (attacker's momentum when it was thrown + defender's momentum into it) adds up to +25% damage; moving away takes off up to 15%. Gassed fighters move at 75%.
- **Injuries:** LEGS damage slows walking and acceleration (down to 25% with no leg health left). A worn-down GUARD meter (below half) weakens your own strikes (down to 75%). BODY damage slows stamina recovery (down to 35%). Shown on the HUD.

- **Hitstop (in the sim):** both fighters freeze 3-7 frames on a clean hit (by damage, +2 for counters/punishes), 3 on a block, 9 on a knockdown/KO. The clock holds; presses during the freeze are buffered.
- **Balance / stagger / stun (from the weighty-hit handoff):** each clean hit's power vs the victim's balance (weight x leg health x stun). Light = flinch, medium = stagger (extra stun, pushed further; a big one makes a hand reach out), past the fall line = knockdown even with health left. Hits build a stun meter that drains over ~5 s.
- **Weight classes:** Light / Middle / Heavy per fighter (picker under each fighter's bars). Weight sets push share, balance, walk speed (+6% / -7%) and power (-7% / +8%); visual size and ragdoll mass follow.
- **Cage bounces:** knockback into the fence bounces off it (40% kept) and adds stun.
- **AI levels:** Amateur, Contender (default), Ranked, Champion: reaction time, block/slip rate, wrong-way slips, punish/whiff/counter rates, pace, how fast it reads you, combo drops. Pick under P2's bars or keys 1-4.

## Presentation (not part of the deterministic sim)

- Render interpolation between 60 Hz sim ticks (positions and strike frames).
- Strike curves: load, snap out (arriving exactly on the first active frame), eased recovery; hips lead the hand; off hand tucks to the chin; hands and kicking feet follow critically damped springs; torso leans with momentum.
- Planted feet, one foot at a time: step with the lead foot going forward/left, rear foot going back/right, then drag the other.
- Spring physics hit reactions per zone and strike (head snaps, hooks turn the head, body shots fold, leg kicks buckle), wobble when rocked.
- Camera kick: a spring knocked along each hit's direction (no random shake). Victim trembles during hitstop.
- Muscle tone: hits drop tone (arms loosen, sag and get thrown back, seeded from the hit); returns in ~0.6 s; rocked fighters stay looser.
- Reduced motion (M): halves hit reactions and camera kick; outcomes unchanged.
- Get-ups start from how and where the ragdoll landed (face up / face down / side).
- Ragdolls collide with themselves (limbs can't pass through the body); parts that start overlapping get a temporary exception until they separate.
- Flinch: forearms snap up after a straight to the head. Stagger lean and save-hand. Cage slam reaction.
- Ragdoll elbows and knees are one-way hinges (2 to 140 degrees; Godot's hinge limit sign verified by a physics test). Legs keep tone for weak knockdowns so the fall is a slower topple; arms reach for the canvas just before landing (catch-fall).
- Jolt rigid-body ragdoll on knockdowns and KOs; knockdowns blend back to the get-up. Every limb of a standing fighter has a kinematic collider, so ragdolls land against, slide off and get shoved by the other fighter. Physics never feeds back into the fight result.

## Next up (Phase 2 candidates)

- Leg checks, lean back, rest of the arsenal (uppercuts, overhand, head kick, elbows).
- 10-point-must scoring and multi-round flow.
- Hit-stop and VFX (presentation side only).
- Real FighterAI with 4 difficulties.
- Placeholder Mixamo/Blender rig synced to frame data (in-place animations, sim owns position).
