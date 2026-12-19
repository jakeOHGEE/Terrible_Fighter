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
| `sim/Scoring.gd` | Fight stats layout, the three judges, 10-point must, decisions |
| `sim/DummyAI.gd` | Sparring AI (Idle / Block / Spar). Reads the player (strike and evade habits, blocking, pressure/retreat, whiffs) and adapts; movement follows the fight (presses when winning, backs off and pivots off the cage when losing, in-and-out rhythm when even); seeded and deterministic |
| `world/PadInput.gd` | Controller/keyboard → input int (the only place analog values exist) |
| `world/FighterRig.gd` | Mannequin fighter: IK limbs, shuffle footwork, spring hit reactions, Jolt ragdoll (presentation only) |
| `world/DebugArena.tscn` | Playable arena: render interpolation, camera, HUD + controls panel, damage popups, chain-link cage |
| `world/FightSummary.gd` | Post-fight screen: result, stats, scorecards |
| `world/CageFence.gdshader` | Chain-link fence that turns see-through near the camera and in front of the fighters |
| `test/SimScenarios.gd` | All sim tests (shared) |
| `test/run_sim_tests.gd` | Standalone runner, no GUT needed |
| `test/unit/test_fight_sim.gd` | GUT wrapper |

## Running

- Version: `GAME_VERSION` in `world/DebugArena.gd` shows in the bottom-right corner. Bump it with every update (current: v0.2.14).

- Play: open `world/DebugArena.tscn`, press **F6**.
- Tests (before every commit), from the project folder:
  `godot --headless --path . -s res://test/run_sim_tests.gd` → `100 / 100 sim tests passed`
- Or GUT panel → directory `res://test/unit` → Run All.
- Joint limits: `godot --headless --fixed-fps 60 --path . -s res://test/check_joints.gd` → `5 / 5 joint checks passed`

## Controls (Xbox naming)

| Input | Action |
|---|---|
| Left stick | Move in/out, circle left/right |
| X / Y | Jab / Cross |
| LB + X / Y | Left hook / Right hook |
| RB + X / Y | Left uppercut / Right uppercut |
| LT + X / Y | Body jab / Body cross |
| A / LT + A / LB + A | Lead leg / body / head kick |
| B / LT + B / LB + B | Rear leg / body / head kick |
| LB + RB + A | Teep (`FightInput.TEEP_CHORD`) |
| RB + A or B | Rear knee |
| RT (hold) | High guard (head) |
| RT + LT (hold) | Low guard (body and legs) |
| Right stick flick L/R / down | Slip left/right / Duck |
| Start / Back / RS click | Restart / Dummy mode / Camera |
| Start on a 2nd controller | Player 2 joins (Back on that pad hands P2 back to the AI) |

Controller ownership: P1 is the first pad to press a button (plus any pad pressed in the same tick, i.e. Windows/Steam duplicates). P2 stays the AI until a different pad presses Start. Extra or virtual devices can no longer switch the AI off (that was the "AI doesn't fight in the exe" bug: P2 used to go to any pad in slot 1).

Keyboard: WASD move, J jab, I cross, Q+J/I hooks, Shift+J/I uppercuts, E+J/I body, K / E+K / Q+K lead leg / body / head kick, L / E+L / Q+L rear leg / body / head kick, Q+Shift+K teep, Shift+K/L knee, Space high guard, Space+E low guard, arrows slip/duck, R restart, Tab dummy, C camera, P pause, H hide the controls panel. The in-game panel switches between controller and keyboard layouts.

## Phase 1 mechanics in place

- **Rounds:** 3 x 1:30 with a 5 s break (testing value). Bell stops action, saves a downed fighter, resets positions.
- **Judging (`sim/Scoring.gd`):** per-round stats for both fighters (thrown, landed, significant thrown/landed, head/body/legs, damage, knockdowns, effective aggression frames, ring-control frames, blocked, slipped). Three invented judges score every round on the 10-point must system with different weightings (damage-first, volume, aggression/control): within 2.5% = 10-10, otherwise 10-9; 10-8 for two knockdowns more or 2.5x the points; 10-7 for three. After the last round: unanimous, split, majority decision or draw. Stoppage rounds are scored too, for the summary. Round cards show at the bell; `world/FightSummary.gd` shows result, stats and scorecards after the fight.
- **Knockdowns:** empty head/body or a balance fall = full knockdown (ragdoll, 4 s count, back up at 35%). A burst of recent damage (head 300 / body 340, fading at 120 per second) or a lucky low-health counter = flash knockdown: he takes a knee (scripted pose, 2.5 s count, health as it was). During any count the standing fighter walks to the neutral spot on the far side. 3 knockdowns **in one round** = TKO; the count resets each round. A counter that empties the head = clean KO.
- **Between rounds:** 5 s break; the corner restores 40% of the permanently lost health, 50% of the lost max stamina and 60% of the missing stamina; health keeps healing up to the cap.
- **Strikes:** 16 strikes (head kick: 22-frame wind-up, 150 damage (was 175), the fight-ender; body kick: drains stamina; lead-leg leg/body/head kicks (ids 13-15) are quicker and lighter than the rear-leg ones, and a lead head kick from too close also becomes the lead body kick), wind-ups of 8+ frames so blocks are reactable. Hooks, uppercuts and knees step in (`lunge_mm`).
- **Combinations (flow):** every strike has a `limb` (lead/rear hand/leg). `MoveDB.flow(prev, next)` rates a pair natural (opposite hands; hand into the opposite-side leg), ok (lead hand again; hand into same-side leg; anything after a kick) or awkward (rear hand twice; kick into kick). A chained strike (cut in, or started within 10 frames of the last one ending) winds up at 70% / 90% / 115%. It can cut into the previous strike's recovery after 2 / 6 / never frames if that one connected, after 8 / never / never if it whiffed, +6 frames when leaving a kick. Presses made during your own strike wait in a 2-deep queue (they don't expire until you're free), so fast jab-cross-hook keeps all three. Getting hit or slipping resets the chain. Third strike of jab-cross-teep is active on frame 45 vs 66 for teep-cross-teep. HUD shows N-HIT COMBO from 3 clean hits.
- **Rock-paper-scissors counters:** slip left is punished by the left hook, slip right by the right hook, duck by uppercuts and the knee (2x damage, extra stun, knee goes to the head). Any other head strike is evaded by an active slip/duck and opens a 40-frame counter window.
- **Other counter multipliers:** caught mid-strike 1.35x, counter window 1.5x, both 1.75x.
- **Guard:** two guards. High guard (RT / Space) covers the head; low guard (RT+LT / Space+E) covers body and legs. The wrong guard is a clean hit (HUD: AROUND THE GUARD). Only blocked shots drain the guard meter. Recovers 0.75 s after the last blocked shot, empty to full in ~4 s. Empty meter = guard break: at least 1 s with no guard, then it STAYS broken while the opponent is within 1.6 m (up to 4 s total) - you have to get out of range to start rebuilding; strikes thrown while broken do 60% power.
- **Head movement:** flick to slip/duck; hold the flick to stay at the deepest point (still evading) for up to 0.75 s at 18 stamina per frame.
- **Health recovery:** after 2.5 s without a clean hit, zones heal at 30/s up to a cap; 35% of every clean hit is permanent. HUD dims the recoverable part.
- **Stamina:** strikes and slips are expensive but recovery is fast (empty to full in under 4 s); it pauses 0.1 s after each strike/slip finishes and 1 s after the tank empties. Emptying the tank makes you **gassed** for 1.5 s (and while the tank is at 0): strikes still come out but wind up 50% slower and do half damage. The strike that empties the tank is still full speed. Body shots drain stamina and max stamina; damage falls off below half a tank.
- **Momentum:** movement accelerates and brakes (relative to the opponent); feet plant when striking. Walking into a strike (attacker's momentum when it was thrown + defender's momentum into it) adds up to +25% damage; moving away takes off up to 15%. Gassed fighters move at 75%.
- **Injuries:** LEGS damage slows walking and acceleration (down to 25% with no leg health left). A worn-down GUARD meter (below half) weakens your own strikes (down to 75%). BODY damage slows stamina recovery (down to 35%). Shown on the HUD.

- **Strike pose tables (animation step 1):** how every strike looks lives in `world/StrikePoses.gd` as key poses per move (tracks lead_hand / rear_hand / lead_foot / rear_foot / rot / off, plus elbow/knee poles). Keys are on a strike clock: 0 press, 1 impact (end of wind-up), 2 end of active, 3 back in guard, stretched to the move's sim frames, so they can't change hit timing. Ease `snap` is the punch feel (moves within 3 frames, lands on the sim's frame). `FighterRig._pose` just samples the table; the arm/leg solving, joint limits, springs, foot stepping, hit reactions and ragdoll stay on top. Kicks now retract through the chamber instead of reversing the arc. Check after editing: `godot --headless --path . -s res://test/check_poses.gd`, then `check_joints.gd`. Planned next (not started, needs the user's go): step 2 rigged humanoid mesh driven by the same targets; step 3 optional clips for idle/walk only.
- **v0.2.14 - three distances: checks, catches, inside range (handoff 3, priority 3):**
  - Leg check (sim, `_check_hit` kind "checked"): a leg kick that lands while the defender's low guard was tapped within `CHECK_WINDOW_FRAMES` (10) and `check_cd` is 0. The kicker eats 55% of the kick in leg damage plus 16 frames of stun and a miss charge, the defender takes 10% chip, spends 250 stamina and gets a counter window; 30-frame cooldown so mashing the guard doesn't check everything. `guard_age` counts frames since the last fresh guard press (BLOCK edge, or MOD_BODY edge while guarding). A fresh low-guard tap lifts the lead shin in the rig (`CHECK_LIFT_FRAMES`), look only.
  - Kick catch (kind "caught"): a body kick or teep that lands within 7 frames of a fresh guard press, defender idle, 60% roll (`CATCH_CHANCE_PERMILLE`). The kicker is held 45 frames (`caught_leg`): move frozen, can't block, drains stamina, pulled to 820 mm; the catcher gets a 45-frame counter window, and a clean hit lets go. Failed rolls fall through to the normal guard rules.
  - Inside range (`_range_power`, event `range_pm`): straight punches lose power closer than 780 mm (down to 65% at 680), round kicks and teeps closer than 920 (down to 55% at 720); hooks, uppercuts and knees gain up to 15% there (`MoveDB.is_inside_strike`). Message "SMOTHERED" under 80%.
  - CPU: per-level `check` / `catch` chances (Amateur 4/2 ... Champion 40/20), timed to tap inside the window; after a catch it punches (cross, hook, cross-hook or uppercut); chest to chest it weights inside strikes x3, kicks /4, straights /2.
  - Measured (16 fights per level vs Contender): ~10-20 checks and 2-10 catches per 16 fights per side, 17-20% of hits land smothered, 11-17% get the inside bonus; wins vs Contender 3/6/8/8/14 of 16.
  - Tests: leg check hurts the kicker, kick catch (punch on a caught kicker lands as a counter), inside range power. 110/110.
- **v0.2.13 - CPU defense and stamina (handoff 3, priority 2):**
  - Stamina rules (sim: same for player and CPU): recovery 30/frame standing still (was 45: empty to full ~5.5 s), 22 while moving, 12 while holding a guard. Absorbing a blocked shot costs the blocker 30% of the strike's stamina cost (`BLOCK_STAMINA_PERMILLE`). Fatigue below 30% of the tank (`_fatigue_pm`, 0 at the line -> 1000 at empty): wind-ups up to 20% slower, blocks let up to 15% more chip through and the guard meter takes up to 50% more. On top of the existing damage loss below 50% stamina and the gassed state at empty.
  - CPU levels (`LEVELS`): smoother react / defense steps (Amateur 10+0..7 / 400, Prospect 9+0..6 / 600, Contender 6+0..5 / 1000, Ranked 5+0..4 / 1150, Champion 3+0..3 / 1400), small guard habits from Prospect down to Amateur (150), Ranked toned down (punish 750, reads 800, pace 1200). Base block/slip chances 28/32% (38% when tired/hurt), x the level's defense. Steps back from a kick only if it sees it early enough (`KICK_STEP_OUT_LEAD`), otherwise blocks it. A "hands up at punching range" habit was tried and dropped: it just invited body shots.
  - Measured (each level vs a Contender, 40 fights): defended (blocked + slipped) of incoming strikes Amateur 5%, Prospect 12%, Contender 18%, Ranked 19%, Champion 26% (were 0 / 7 / 15 / 19 / 28 at 16 fights); wins vs Contender 8 / 16 / 17 / 24 / 32 of 40. Fighters now drop under 25% stamina in fights (Champion vs Champion: 20% of the time, ~2.5 gassed moments a fight; Contender a little; Amateurs rarely, they throw less). A player spamming jab-cross-hook tires as before (42% of the time under 25%). Kicks land Amateur 75%, Contender 65%, Champion 62%.
  - Tests: blocking costs stamina, fatigue slows strikes and weakens blocks, footwork slows recovery; `test_ai_is_varied` back to 9 blocks over 3 fights.
- **v0.2.12 - smaller cage in a small gym:** the octagon cage is back (the boxing ring of v0.2.11 was dropped: too big). The fight area shrank to a 25 ft cage: `RING_RADIUS_MM` 3800 (was 4600) - gameplay change; CPU fights got a little shorter and a downed fighter gets dropped again within 10 s of rising a bit more often (21-29% vs 8-22%: less room to escape). `world/GymArena.gd` now builds only the room around the cage (12.8 x 11.6 m, 4.4 m ceiling): worn generated brick, wood floor, high windows, steel beams, heavy bags in the corners, benches, and 12 fight posters whose fighter silhouettes (guard, jab, hook, uppercut, high kick, teep) are drawn in code from 2D joint poses (`POSES`). Lighting: one shadowed spot over the cage under three lamp shades, a soft fill, four dim warm room lights. Cameras are kept inside the room (`GymArena.clamp_camera`). DebugArena: `_build_cage_floor` (canvas, apron, fence) is shared; `USE_GYM` false gives the old dark empty arena.
- **v0.2.10 - kicks only count on contact, CPU re-spaced (handoff 3, priority 1):**
  - Rig: kicks home in on the real target like punches (`_kick_aim`, `_target_point`): round kicks put the lower shin/instep on the thigh, ribs or head (the foot carries on 14 cm across), the teep puts the sole on the stomach. Kicks start homing earlier than punches (`KICK_AIM_START` 0.45, full at 0.9) and the kicking foot follows tighter (`KICK_OMEGA` 48, was 34) so the foot is there on the first active frame. The kicking hip now rides on the pelvis as it turns over and lifts (`_kick_hip_w`), which is where a kick's reach comes from; head kicks rise onto the toes (`off` y 0.2). The knee isn't aimed.
  - Kick ranges = measured leg reach: teep 1150 (was 1450), rear leg/body/head 1300/1250/1200 (1350/1400/1400), lead leg/body/head 1325/1225/1150 (1300/1350/1350), knee 700 (900, it has a 260 mm step-in).
  - `test/check_reach.gd` covers all 16 strikes (glove, shin+instep, sole, knee): 16/16 pass, worst counted-hit gap 2.7 cm. `REACH_FROM=<n>` env var runs from strike n.
  - CPU (`DummyAI.gd`): combo table lost its hand-set distance column - a combo is favoured when its first strike is within one step (200 mm) of its real reach (`_reach`). Neutral spacing alternates punch range (900-1000), kick range (1150-1250) and just outside (1300-1450) via PUNCH_RANGE_MM / KICK_RANGE_MM / OUTSIDE_MM; all the old hard-coded reaction distances use those or `_reach()`. It steps in before every strike of a combo that's out of reach (no more punching air after a shot knocks them back). The teep-vs-pressure counter is decided once as the opponent steps into teep range (it was re-rolled every frame: the cause of the teep spam), at half the old chance; teep combo weight 2. New reaction: steps back out of a kick (`KICK_STEP_OUT_CHANCE` 40 x level defense) - works only if it reacts early, so mostly Contender and up.
  - Measured (16 fights each; the review's earlier kick numbers were inflated by a bug in my script, corrected baseline in brackets): kicks land Amateur 74% (84%), Contender 74% (81%), Champion 66% (68%); punch whiffs 15/8/8% (29/28/28%); teep fell from 2nd to 5th-8th most used. ~30% of CPU kicks are thrown while the target is still in hit/block stun after a punch (punch->kick chains are true combos since v0.2.8) - that, and the CPU barely blocking kicks, is what keeps kick accuracy above 65%; it's priority 2 (defense) territory.
- **v0.2.9 - punches only count on contact:** the rig aims the punching glove at the opponent's real head / ribs for the end of the wind-up and the active frames (`FighterRig._punch_aim`, rig.opponent set by the arena; hooks may cross the centre line while aimed, AIM_CROSS_MAX 0.5), and straight punches and hooks step the hips in a little (StrikePoses `off`). Punch `range_mm` were cut to what the arm can really reach so a counted hit is a visible touch: jab 950 (was 1150), cross 1000 (1250), lead hook 750 (1000), rear hook 725 (1000), uppercuts 800 (900), body jab 1000 (1100), body cross 1050 (1200). Kick ranges unchanged. `test/check_reach.gd` throws every punch from 0.70 to 1.45 m and fails if any counted hit leaves a gap over 3 cm (worst now 2.2 cm). Tests that set up at 1000/1100 mm now use 850/900. CPU vs CPU (Ranked): fights average 180 s (was 83) with 5/40 going to the judges; knockdowns 1.7 per minute (was 2.6). Teep is LB + RB + A (Q + Shift + K); LB + RB alone does nothing. Lead-leg kicks bring the lead glove up to the chin (`CHIN_GUARD_LEAD`, look only: the sim doesn't count it as a block).
- **v0.2.8:** hooks land with the elbow level with the shoulders (impact y 0.54, elbow pole flat). Head health has its own delay (`head_regen_delay`, 1.5 s after a clean hit vs 2.5 s for body/legs) and heals 2 per tick (60/s); CPU fights got longer (62 s -> 83 s average Ranked vs Ranked) at the same knockdowns per minute. Punch -> kick chains use their own cancel points (`PUNCH_KICK_CANCEL_ON_CONNECT/WHIFF` 0/3 and 4/8) and wind-up (65% / 80%): jab-cross-rear kick lands frame 50 (was 55), 54 when whiffing (was 64). AI throws the lead kicks and teeps with the chord. `test_ai_is_varied` now pools head movement over 3 seeds (it's chance-based).
- **Hook / head kick fixes (v0.2.7):** hooks used a reach-stretched impact point, so the arm went dead straight (171 deg) and swung like a stick; they now land at a fixed point with the elbow at ~95 deg. Elbow/knee pole directions now turn through a spring (`_poles`, POLE_OMEGA 28) instead of snapping when a move starts or ends (the elbow used to jump 40 cm in one frame). `_limit_bend` remembers which edge of the limit a joint was held at (`_limit_side`), so a knee near straight-backwards can't flip from one side to the other in one frame (the head kick's knee jumped 71 cm: the 'broken leg'). The head kick chambers with the knee up in front of the hip (pole 0.6, 0.6, -1) before whipping around.
- **Input device prompts:** `world/InputDevice.gd` (one node, child of the arena) decides whether prompts show Keyboard, Xbox or PlayStation. Only key presses, pad button presses and sticks/triggers past a dead zone (0.5 / 0.4) count; mouse and stick drift never do; P2's pad is in `ignore_devices`. Hysteresis: after a switch nothing changes for 0.5 s, and a held-back switch only happens if the current device went quiet. PlayStation is detected by the pad's name or Sony vendor id. The arena listens to `changed` and redraws the controls panel and the rematch hint; `_prompt(text)` turns "LB + X / Y" or "Shift + J" into icons drawn by `world/ButtonGlyph.gd` (coloured A/B/X/Y, PlayStation shapes, pills, keycaps; drawn with shapes so no image files). The Xbox/PlayStation/Keyboard buttons still let you view another layout by hand. Check: `godot --headless --path . -s res://test/check_input_device.gd` (9 checks).
- **Frame-time clamp:** `FighterRig.update_visual` clamps delta to 1/20 s: the stiff springs (hand omega 70) blew up into NaN on very long frames (seen as Jolt 'capsule radius 0' errors).
- **Walking:** speeds are 25/20/22 mm per frame forward/back/side (1.5/1.2/1.3 m/s, were 38/30/32); PRESSURE_VEL, AGGRESSION_VEL, momentum damage and teep push were rescaled to match. The rig's feet use a distance-driven gait (`_update_feet`): half-stride = 0.1 m per m/s (max 0.14), a foot steps when the body has carried it half a stride behind its home and lands where home will be when the step ends plus half a stride, step time from the stride, and the next foot may lift once the other is 60% down (or at once if near the reach limit). Weight shift goes through a spring (`_act["ws"]`). Measured walking forward: 7 steps/s (was 10), planted-foot slide 4 cm per 2 s (was 20 cm, up to 3 cm in one frame), pelvis speed steady at 25 mm/frame (was wobbling 38-49).
- **Knockdown recovery:** every fighter tracks `recent_damage` (clean damage taken, fading by 1/60 every 10 frames, ~2/3 gone in 10 s). On a knockdown it's saved in `kd_damage`; on rising (count or bell) the fighter gets the old floor plus 40% of that (min 60, max 260, head and body each; cap raised by half that), halved for each earlier knockdown in the same round, and health regen starts immediately. Then 1.5 s of `kd_protect` (HUD: REGAINING FOOTING): clean hits do 75%, no flash/burst knockdowns, 30% more balance - he can still be dropped by real damage. Same for player and AI. Ranked-vs-Ranked over 40 fights: knockdowns 98 vs 101 before, average recovered +183.
- **Responsiveness:** the sim starts a strike on the frame the button is pressed. The rig used to pull the hand back for the first half of the wind-up, so nothing visibly moved toward the target for 5-7 frames (felt like input lag). Now `_extension` moves off the guard from the first frame (a short 'set' that eases out, then the snap), the hand spring is faster while striking (omega 70) and the body-action spring is 50: the glove visibly moves within 3 frames, and the hit frame is unchanged (blocks stay reactable). Kick/hip loading uses `_chamber` instead.
- **Queue limits:** a press made during your own strike waits until the strike is past its hit, then expires after 20 more frames if it still can't come out (`INPUT_QUEUE_MAX_FRAMES`). Jab -> lead hook/uppercut is a natural pair; the extra wait after a kick is 3 frames. Mash timings (third strike active): jab-cross-hook 45, jab-cross-teep 45, jab-hook-body cross 47 (was 54), leg kick-cross-hook 66 (was 69).
- **Missing costs more:** a whiffed or slipped strike costs +40% of its stamina cost on top (landed and blocked don't). Whiffed kicks still also lose a little max stamina.
- **Overwork:** stamina can be lost for good like health, but only by running on fumes: 3% of any stamina spent below a quarter tank comes off max stamina, and emptying the tank costs 150 (1.5%). Normal fights barely notice (AI vs AI: ~5% lost per round, about the same as before, mostly from body shots); spamming nonstop for a whole round ends around 75-80% max stamina. The corner gives half of it back. The HUD's stamina bar shows the lost part as an empty end.
- **Head kick needs room:** thrown closer than 0.85 m (knee range, bodies nearly touching) it comes out as a body kick; most exchanges happen at 0.9-1.2 m, where it works (HUD: TOO CLOSE FOR A HEAD KICK).
- **Planted feet:** standing (nearly) still for 10 frames before a strike = +12% damage (`still_frames`, `move_planted`). The attacker's own forward step now counts half in the momentum bonus; the defender walking into the shot still counts fully. Jab: planted 50, walking in 49, drifting sideways 45.
- **Teep pushback** scales with the kicker's forward momentum: +2% per mm/frame, 50%-180%. Standing teep moves them ~530 mm, a stepping teep ~880 mm.
- **Situational counters** (on top of the slip/duck punishes, best multiplier wins): any strike landing while they kick = caught on one leg x1.6 and 35% less balance; a body or leg shot landing during a slip or duck = caught moving x1.5 (head movement doesn't move the body); a teep landing on someone walking forward = stops the pressure x1.5, kills their forward momentum (even when blocked) and adds 8 frames of stun. The AI uses all three (level-scaled).
- **Hitstop (in the sim):** both fighters freeze 3-7 frames on a clean hit (by damage, +2 for counters/punishes), 3 on a block, 9 on a knockdown/KO. The clock holds; presses during the freeze are buffered.
- **Balance / stagger / stun (from the weighty-hit handoff):** each clean hit's power vs the victim's balance (weight x leg health x stun). Light = flinch, medium = stagger (extra stun, pushed further; a big one makes a hand reach out), past the fall line = knockdown even with health left. Hits build a stun meter that drains over ~5 s.
- **Weight classes:** Light / Middle / Heavy per fighter (picker under each fighter's bars). Weight sets push share, balance, walk speed (+6% / -7%) and power (-7% / +8%); visual size and ragdoll mass follow.
- **Cage bounces:** knockback into the fence bounces off it (40% kept) and adds stun.
- **AI levels:** Amateur (default), Prospect, Contender, Ranked, Champion: reaction time, block/slip rate, wrong-way slips, punish/whiff/counter rates, pace, how fast it reads you, combo drops, and how often it keeps a high guard (`guard`) or shells up against a busy opponent (`shell`). Pick under P2's bars or keys 1-5. Every number improves level to level (test `test_ai_level_numbers_only_get_better`). Measured vs an Amateur-AI stand-in, 48 one-minute fights each: AI's share of damage 49% / 52% / 56% / 71% / 73%, strikes defended 1% / 5% / 12% / 12% / 23% (with two guards, defending needs the right guard). The AI reads the level of the incoming shot for high/low guard, keeps a low guard against body/leg-kick punchers, goes around a held guard, punishes kicks with a jab, teeps forward pressure and answers slips with body shots.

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
- Movement: almost no sideways lean (it read as toppling); the hips ride over the planted foot while the other one steps, with a small bob, and lead slightly in the direction of travel (`_weight_shift`).
- Knee: lifts, then the hips drive it through with the thigh level and shin hanging back, leaning back a touch with the hands pulling down. Rear kicks use `_roundhouse(height)`: knee chambers out wide, shin sweeps across on a curve to the target height (leg 0.5 m), with a counterbalance arm swing and hip turnover.
- Transitions: the body pose from strikes, head movement and guard posture runs through a fast critically damped spring (omega 34), so combo cancels, interrupted strikes and guard changes blend instead of snapping; a kick that ends or is cut short brings the foot back down on a spring instead of teleporting it. Measured worst single-frame torso jump on a jab-cross-hook cancel: 0.47 rad before, 0.12 rad after; kick foot snap on a kick-to-cross cancel: 0.79 m before, 0.18 m after.
- Joint limits (animated rig): knees only bend forward or sideways relative to the pelvis (which turns over on kicks), the thigh can't swing more than ~24 degrees behind straight down, elbows can't fold inward-up, and hands stay in an envelope around the shoulder (max 12 cm behind it, 12 cm past the centre line). `test/check_joints.gd` runs every strike at three distances plus a minute of hit reactions and fails if any limit is broken (before the limits: a head kick's recovery bent the knee fully backward, -0.97).
- Physics get-up: after a knockdown the ragdoll is driven (velocity tracking, strength ramping up) toward key poses chosen from how it landed: face up sits up -> one knee -> stand; face down -> hands and knees -> one knee -> stand. Then it blends back to the animated rig.
- Jolt rigid-body ragdoll on knockdowns and KOs; knockdowns blend back to the get-up. Every limb of a standing fighter has a kinematic collider, so ragdolls land against, slide off and get shoved by the other fighter. Physics never feeds back into the fight result.

## Controllers

P1 is the first controller to press a button; P2 is the AI until another controller presses Start. Godot reads Xbox and PlayStation pads the same way (positions, not labels), so both work; the controls panel can show Xbox, PlayStation or keyboard names and picks PlayStation automatically for a Sony pad. The panel has two pages (strikes & defence / counters, combos & system).

## Next up (Phase 2 candidates)

- Real fighter models and animations (Mixamo/Blender), synced to the frame data (in-place, the sim owns position).
- Sound, hit VFX, broadcast presentation (walkouts, replays, commentary), created fighters, perks, career mode.
- Online versus with rollback (the sim is ready for it: deterministic, copyable state, checksums).
