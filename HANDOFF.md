# Terrible Fighter - handoff for a new assistant

## What it is
A 3D stand-up striking game (Fight Night / UFC style: punches, kicks, knees, no grappling) made in
**Godot 4.8 stable** (GDScript, Jolt physics, Forward+). One-on-one in a small octagon cage inside a
gym. Player vs CPU (5 difficulty levels), CPU vs CPU, or two players. Windows exe.

- Repo: https://github.com/jakeOHGEE/Terrible_Fighter (public). The owner commits with GitHub Desktop.
- Current version: see `updater/BuildInfo.gd` (`VERSION`).
- Detailed per-version change log and design notes: `AGENT_NOTES.md` (read this first).
- Release / update steps: `README.md`.

## The goal
A genuinely good fighting game: combat quality, responsiveness, believable movement and strategic
depth first; features second. The controls "feel really good right now" - don't break them.

## How it's built (the rules that matter)
1. **Deterministic integer sim** in `sim/` (60 Hz, units: mm, frames, per mille). No floats, no
   engine physics, no `randf()` - the only randomness is `state.roll_permille()` (seeded xorshift).
   Every field in `FighterState` / `FightState` must be in `copy_from()` and `to_ints()` (checksum).
   - `FightSim.gd` - the fight: controls, movement, strikes, hit checks, damage, knockdowns, rounds.
   - `FightConfig.gd` - every tuning number, commented.
   - `MoveDB.gd` - the 18 strikes (ranges, wind-up/active/recovery, damage, combo flow table).
   - `FightInput.gd` - button bit layout and how buttons map to strikes.
   - `Balance.gd` - off balance: who saves himself and who drops. `Cage.gd` - where the fence is (eight sides, not a circle).
   - `DummyAI.gd` - the CPU (5 levels in `LEVELS`; every number must only get better with level).
   - `Scoring.gd` - stats and judges.
2. **Presentation** in `world/` only reads the sim and its events, never feeds back.
   - `DebugArena.gd` - the main game scene: input, camera, events -> effects.
   - `UiKit.gd` - the look of every screen (colours, type, buttons); `MainMenu.gd`, `FightHud.gd`, `FightSummary.gd`, `ControlsView.gd` are the screens.
   - `FighterRig.gd` - procedural animation: IK limbs, springs, joint limits, strike key poses
     (`StrikePoses.gd`), Jolt ragdoll for knockdowns.
   - `HumanBody.gd` (skinned humanoid mesh driven by the rig), `MotionClips.gd` (walk, small guard gestures),
     `GuardPoses.gd` (which block answers which strike, and its pose), `GuardMotion.gd` (the guard between exchanges).
   - `GymArena.gd` (room + posters), `Blood.gd` (cuts / drips, visual only), `FightAudio.gd` (sound,
     currently switched off: `DebugArena.ENABLE_SOUND = false`).
3. **Auto-updater** in `updater/` (main scene is `updater/Boot.tscn`): updates replace only the
   ~250 KB game data pack, never the exe; every update must carry an RSA seal made with the owner's
   private key (kept outside the repo, never ask for it). See AGENT_NOTES v0.2.24 and README.
   Releases: double-click `tools/release.bat`, upload `build/release/*` to a GitHub release.
   Or `tools/publish_update.bat` (contributor): checks, tests, builds, seals, asks, then publishes; `-Check` changes nothing.
   A second person can release with their own key (`EXTRA_PUBLIC_KEYS`, README). Old exes only trust the main key:
   players need the new full game once.
   **The main scene must stay `updater/Boot.tscn`**: 0.0.6.2 to 0.0.9 had it on the arena, so full games built from those
   download updates but never use them. `test/check_update_keys.gd` and the release tool check it.
   The updater reads GitHub's *latest* release - keep the newest release marked Latest.

## Controls (pad / keyboard)
Move: left stick / WASD, screen-relative (moves where you push on screen). Jab X / J, cross Y / I, lead kick A / K, rear kick B / L.
Modifiers: LB / Q = hook (with kicks: head kick), LT / E = body (with kicks: body kick),
RB / Shift = close (uppercut); RB + A / B (Shift + K / L) = left / right high teep. Left stick click (L3) / F = push-off (Space + Q + J too; RT + LB + X is a left hook again). F3 = FPS counter. Knees: hold RT + A = left, hold RT + B = right (Space + K / L). Body teeps LT+RB+A / E+Shift+K left, LT+RB+B / E+Shift+L right (any teep thrown walking forward is a momentum teep: he glides on through it, bigger shove, and it reaches 0.13 to 0.3 m further). A strike only takes him forward while he is walking forward; standing still he stays on the spot. Guard RT / Space (with LT/E = low
guard; tap low guard as a leg kick lands = check; guard as a body kick lands = catch; guard early in a
strike = feint / cancel queue). Head movement: right stick (any direction ON SCREEN, held) / arrows; flick or tap = quick slip. Start / P pause, Share-View / R restart,
D-pad up / U hide all UI, D-pad right / V CPU vs CPU. Full list in the in-game controls panel (`ControlsView.CONTROLS`).

## What's done (handoff 3, all 12 priorities)
Kick contact + CPU spacing, CPU defense + stamina, leg checks / kick catches / inside range, visible
fatigue, knockdown flow (clock stops, corners, slips), combo cancel + feints, walking rework,
humanoid body + motion clips, sound/camera (sound now off), auto-updater, controls + hide-all,
blood + leg damage (stumbles, weaker combos on bad legs, blocked leg kicks hurt the kicker).
Latest tuning: a punch that lands clean makes a follow-up kick wind up 15% faster (not guaranteed);
CPU punishes missed strikes more so button-mashing no longer beats every level.

## Handoff 4: where we are
Phases 1-5 done (1 rigging / hips / shoulders, 2 footwork / ragdoll weight, 3 dynamic striking,
4 stamina, 5 teeps - see AGENT_NOTES "Handoff 4, phase 3" / "phase 4" / "phase 5"). Work is on
branch `phase3-fixes` (the owner's commit `0.0.7.1` holds phase 3 plus part of phase 4; the rest of
phase 4, the camera rework and phase 5 are uncommitted). Each phase: run every test in `test\` before and after; report changes, files,
tests, bugs, unfinished work, a recommendation and how to test it in the game.
- Phase 4 (done): lasting stamina loss ~2.4x, strikes pay in full when they start (no feint
  refund), punches on the move cost up to +40% and hit up to 25% softer, staggers cost 200-1200
  stamina by severity with a visible stumble, heavy breathing until 50% of the tank at a pace that
  never speeds up while recovering. Not yet felt in a real game by the owner.
- Camera rework + camera-relative controls (done, pulled forward by the owner ahead of phase 5;
  uncommitted on `phase3-fixes`): UFC-style side camera is the default (C / RS click switches to
  the old behind-P1 view); the left stick / WASD move a fighter where they point ON SCREEN (owner
  chose "pure screen" when asked). Presentation only - the sim still gets the same MOVE bits. See
  AGENT_NOTES "camera rework". Not yet played by the owner.
- Phase 5 (done, v0.2.31): rear teep on LB + RB + B / Q + Shift + L (slower, pushes harder; the
  knee stays on RB + B). Any teep thrown walking forward (not planted) is a momentum teep: steps
  in (since #54: glides on at punch-walking speed), pushes up to 2x a standing teep (~1 m; owner first picked 2.5x, then asked for less), +20% stamina, stumbles if it
  misses. The CPU uses both. A shoved fighter now shuffles / skids back with feet under him
  (knockback slides at most 3 m/s). CPU vs CPU switch: V / D-pad right / HUD button.
- Punching rework (done, v0.2.32, owner's brief): punches no longer stop the feet. With the stick
  held a punch keeps walking at ~60% speed (backing away half that again), with less hip / shoulder
  turn; standing still is a planted punch with a little more hip. Walking off a planted punch loses
  its bonus. Kicks still plant. No new buttons. Not yet played by the owner. See AGENT_NOTES.
- Footwork pass (done, v0.2.33, rig only, from the owner's reference fight video): walking no longer
  stretches into lunges (the back foot drags up sooner, steps land under where the hips are going,
  hips ride over the feet), knees stay bent, rear foot turned out and up on its ball, hips turn into
  sideways steps with the shoulders a beat behind. Sim speeds / balance untouched. Not yet seen by
  the owner. See AGENT_NOTES "Footwork pass".
- Weight-transfer pass (done, branch `feature/footwork-weight`, rig only, from the owner's reference GIF): one foot
  always on the canvas, first step comes at once, hips stand turned (never square) and square up into strikes,
  heel push-off, support knee bends on kicks. Sim speeds / balance untouched. Not yet seen by the owner. See
  AGENT_NOTES "Weight-transfer pass".
- Strike animation rework (done, uncommitted on `main`, rig only, from the owner's two fight videos): every punch and kick
  is driven from the feet and hips, hooks turn the right way, combos carry on from the last strike's turn, moving strikes
  lean with the travel. Fight results untouched. Not yet seen by the owner. See AGENT_NOTES "Strike animation rework".
- Contributor's reaction rework, phase 5 (done, merged): the CPU manages its stamina -
  saves energy under ~30% until ~60%, never throws what it can't pay for, presses a tired player. Contender and up are
  harder to outlast. See AGENT_NOTES.
- Contributor's reaction rework, phase 6, the last one (done, branch `feature/tuning-pass`, not merged): debug overlay
  on O, fix for fighters frozen after the fight ends, `TEST_CHECKLIST.md`, and two balance changes
  (sweep meter fills at 700, body-shot knee after ~6 body punches). Not yet played by a person. See AGENT_NOTES.
- Boxing glove rework (done, uncommitted on `main`, rig only, owner's brief): new modelled glove, wrist and fist angle set per punch, gloves
  stop on what they touch instead of sinking in, padding squashes on impact. See AGENT_NOTES "Boxing gloves".
- Close range (done, uncommitted on `main`, owner's brief): guard again 0.3 s after your kick is caught, the leg really held, knees to a lowered face, high teeps, push-off, FPS counter. See AGENT_NOTES.md.
- Knee strikes (done, uncommitted on `main`, owner's brief and video): right knee re-animated, new left knee, hold RT + A / B. New strike
  `LEAD_KNEE` in the sim, so seeded fights differ from before. Not yet felt on a real pad by the owner. See AGENT_NOTES "Knee strikes".
- Physics pass (done, uncommitted on `main`, look only, owner's brief): the head no longer comes off the neck in a knockdown, punches go
  through the body by weight and direction, heavier falls, get-ups off a planted hand from however he lies, solid fence. Fight results
  untouched. Not yet seen by the owner. See AGENT_NOTES "Physics pass".
- Brawling, phase 2 (done, uncommitted on `main`, owner's brief "Dynamic Brawling & Combat Momentum"): hits come in four grades, a hurt man can
  punch, cover up or slip again sooner but badly, light shots don't stop a punch that is nearly there, long combinations loosen. Seeded fights differ
  from before. Not yet played by the owner. Phase 4 (CPU) is done too, see below. Next: phase 3 momentum (only if play shows a gap), phase 5 animation and full testing.
  See AGENT_NOTES "Brawling, phase 2".
- Temporary fighter model (done, on `main`, look only, owner's brief): human-shaped body, face, hair and loose shorts instead of tubes, in
  `world/FighterMesh.gd`; rig and fight untouched. Not yet seen by the owner. See AGENT_NOTES "Temporary fighter model".
- Strikes as one movement (done, uncommitted on `main`, look only, owner's brief "Fundamental Kickboxing & Striking Animation Overhaul"): punches and
  kicks go through the target at speed, carry on into the next strike, and misses no longer hang. Not yet seen by the owner. References:
  `STRIKE_REFERENCES.md`. See AGENT_NOTES "Strikes as one movement".
- Guard wear, checks, light punches, hip gap (done, uncommitted on `main`, 23 Dec 2026, owner's brief): about four solid blocked punches (two or
  three hard kicks) break a guard, checks cost the kicker by power and timing, light punches no longer throw him about, no gap between shorts and
  thigh. Not yet played by the owner. See AGENT_NOTES "Guard wear, checks, light punches, the hip fold".
- Delayed KO on both feet (done, uncommitted on `main`, 23 Dec 2026): caught mid-kick he no longer hangs on one leg; he stands loose, rocks, then falls.
  Not yet played by the owner. See AGENT_NOTES "Delayed KO, standing on both feet".
Remaining phases, in order:
- **Phase 6, feints, knees:** done on branch `feature/phase6-feints-knees` (23 Dec 2026), from "feints slower" alone: feints are shown, slower, and fool
  the CPU. Not yet played by the owner. If he has more text for Phase 6, it is still open. See AGENT_NOTES "Feints".

## Kicks, balance and movement (23 Dec 2026): done, waiting for the owner to play it
Kicks that pivot and push, off balance as a struggle instead of a coin flip between a stagger and a knockdown, a quicker walk to the corner, feet that
stay inside the cage, a delayed KO he fights against, and ragdoll legs that bend like legs. See AGENT_NOTES "Kicks, balance, the corner walk".
The owner should judge above all: how long he can't throw or guard after a bad shot, and whether bouncing off the fence happens too often.

## Review of the whole game (22 Dec 2026, at c186a9a / v0.2.37)
Everything up to "Brawling, phase 2" and the second fighter model is on `main` and pushed; older "uncommitted" / "not merged" /
"not pushed" remarks in this file and AGENT_NOTES are history.
- **Main light (fixed, in v0.2.37):** the spot in `GymArena._build_lighting` hung above the middle lamp shade, which blocked it: no key light
  in the cage, no shadows. It now hangs below the shades (`ROOM_HEIGHT - 0.9`, energy 2.4 instead of 7.0). Frame time measured the same.
- **CPU levels, before phase 4 (CPU v CPU):** Prospect beat Amateur 40 of 69, Contender beat Prospect 38 of 61, Ranked beat Contender 79 of 146 (too close),
  Champion beat Ranked 20 of 23 (a jump). 2 of 320 fights reached the judges. Random mashing won 10 of 68 v Amateur, 1 of 82 v Champion.
- **Brawling, phase 4: the CPU, and even levels (done, uncommitted on `main`, 22 Dec 2026, not yet played by the owner):** hit clean, the better
  levels answer as the lock ends (fire back, cover up, slip, or throw through him if that holds), and take a head kick when his hands are low or he is
  rattled. Each level beats the one below about 7 times in 10: 72 / 70 / 72 / 67% (240-300 fights each; before 69 / 60 / 58 / 75%, 160 each); with the L3 /
  teep work included 64 / 65 / 68 / 75% (200 each). Amateur is no harder. Mashing won 15 of 240 v Amateur, 0 of 240 v Champion. No health or damage
  changed. See AGENT_NOTES "Brawling, phase 4".
- **Open, needs the owner's decision:** almost no fight reaches the judges (13 of 600 between the top three levels, none lower down). Nothing was
  changed to affect that. Ask first.
- **The CPU guards its body more (done, uncommitted on `main`, 22 Dec 2026, asked for by the owner, not yet played):** see AGENT_NOTES "The CPU guards its body".
  Full test list on everything together (L3 / teep, guard, CPU, light, this): 64 of 66 runs clean. Left: `check_ragdoll_weight` "stretched out" (1.09 m, limit 1.10)
  and `check_gloves` fights "gloves rest on the canvas" (comes and goes by chance, 1 run in 5 or so). The glove flip when he is hit while covering up (from the guard rework) is fixed.
- **Fixlist #2 and #4 (done on branch `feature/phase6-feints-knees`, 23 Dec 2026, not yet played by a person):** the CPU reads combinations, counters off a block and uses the
  walking push kick's reach. See AGENT_NOTES "The CPU reads combinations". The next point is what it was like before.
- **Open, found in phase 4, older than it:** a script that keeps its distance, throws one-twos and guards on time beat Amateur 231 of 240 and
  Contender 207 of 240 (before phase 4: 158 and 150 of 160). A steady, patient player may find the CPU easy whatever the level steps say.
- **Momentum teep** had the same reach as a standing one (1150 mm). Fixed since, see "Push-off on L3" below.
- **Guard (reworked since, uncommitted on `main`, look only):** he rocks, floats his hands and makes small gestures between exchanges, and each strike
  gets its own block on the side it comes from (parry, ear cover, cross-arm, double forearm, low parry, elbow, forearm to the ribs, press down, shin
  check). It also changes with the way he walks and closes up under pressure; defensive styles are in place but nobody uses one yet.
  Same seeds, same fights. Not yet seen by the owner. See AGENT_NOTES "Guard and blocks".
  Tested with the L3 / teep work and the light fix together (22 Dec 2026, 12:10): 1,321 of 1,324 checks pass. The three that fail are down to the
  moment they pick: `check_ragdoll_weight` "stretched out" (1.09 m, limit 1.10), `check_gloves` fights "gloves rest on the canvas", `check_leg_reach`
  fight. Over 168 knockdowns from many moments, before / after the guard work: gloves over 3.5 cm into the canvas 10 / 12 times, head to feet
  1.16 / 1.16 m. The glove dip itself was a real, older fault in about 1 knockdown in 15 (worst seen 12 cm), fixed in 0.0.10.2.
  Then the body blocks were made much bigger at the owner's request (whole body folds over the blow). Full list again: 1,326 pass, 3 fail (the first two
  above, and one CPU fight push-off in `check_close_range` fights1 that did not come back in 4 repeats). Not yet seen by the owner.
- **Push-off on L3 and a momentum teep that reaches out (done, uncommitted on `main`, 22 Dec 2026, not yet felt on a real pad by the owner):** L3 / F
  pushes, RT + LB + X no longer does (owner's choice). A teep thrown walking in lands from 1380 mm (left) / 1450 mm (right) with a straight leg,
  standing teep still 1150. The CPU doesn't use the extra reach yet: it still throws from its old distance. See AGENT_NOTES "Push-off on L3".
- **Fixlist #19, strikes hit true to their animation (done on branch `feature/strikes-stop-on-contact`, look only, 23 Dec 2026, not yet played by a person):** limbs stop on the
  body as it is drawn, what counts really touches him, a hit stops and a miss carries him on through. See AGENT_NOTES "Strikes hit true to their animation".
- **Fixlist #20, #22, #23 (done on branch `feature/fixlist-open-tasks`, 23 Dec 2026, then put on `main`, not yet played by a person):** a leg kick while you hold his caught leg sweeps
  him every time, the walk to the corner varies from man to man and step to step, Amateur is easier. The branch also holds 0.0.11 and all the unmerged work of the two branches above.
  Two lines of `check_guard_cover` and one of `check_camera_controls` are just over their limits there. See AGENT_NOTES "0.0.11 and the unmerged local work put together" and the three sections after it.
- **0.0.10.3 and GitHub's main put together (Fixlist #35, 24 Dec 2026, on the owner's `main`, not pushed):** kicks, fence, delayed KO and ragdoll legs from the one, feints, CPU, true contact,
  leg-catch sweep, corner walk and the easier Amateur from the other. 118 of 122 test jobs clean; the four: `check_guard_cover` (Fixlist #28), one turned fist in `check_gloves` punches1, one knee gap in
  `check_knees` fights0, and the blood cost check, which is over its limit on both parents too when the computer is busy. See AGENT_NOTES "0.0.10.3 and GitHub's main put together".
- **Punching flow, trading, punches after a knockout (Fixlist #36, 24 Dec 2026, uncommitted on `main`, not yet played by a person):** punches run into each other (14-16 frames from
  contact to contact, was 17-20) and the body keeps turning between them; both men keep trading while it is hot; the winner may land up to four more on a man who is already out, for show
  only. A man who holds his guard still gets out of any combination after 2-4 clean ones. No health or damage changed. See AGENT_NOTES "Punching flow".
- **Busier exchanges, cleaner punches after a knockout (Fixlist #45, 24 Dec 2026, uncommitted on `main`, not yet played by a person):** from the owner's two new videos. Combinations 13-15 frames from contact to
  contact, a light shot no longer stops a punch on its way, the CPU throws along when it is hot. After a knockout gloves stop on him and the winner no longer shoves him over. See the end of AGENT_NOTES "Punching flow".
- **Going down, and walking away from it (Fixlist #48, 24 Dec 2026, uncommitted on `main`, not yet played by a person):** a knockout takes about 0.7 s to go down instead of 0.45 and his legs fold; up to three punches at a
  man who is falling but not out cost him a little (at most 40 health); the man left standing finishes, looks, turns and walks instead of spinning round at once. See AGENT_NOTES "Going down, and walking away from it".
- **The whole UI redone (Fixlist #63, 24 Dec 2026, uncommitted on `main`, look only, not yet played by a person):** menus, fight setup, fight HUD, pause, round card, results and controls in one design; the
  pickers moved from the fight screen to Pause > Fight options. A body figure shows head, body, legs and guard (#64; Settings has bars instead). See AGENT_NOTES "The whole UI, one design".
- **Leg kicks from the owner's video (Fixlist #76, 24 Dec 2026, uncommitted on `main`, look only, not yet played by a person):** weight first, shin trailing, one late opening, real heel and toe work; leg and body kicks reach further the
  further off he is, also just out of range. See AGENT_NOTES "Leg kicks from the owner's video".
- **Open, needs the owner's decision:** Prospect is now a big step up from Amateur (wins about 90%, was 73%). Numbers for easing it are in AGENT_NOTES "An Amateur for beginners".
- **Full game v0.2.37:** built with Godot's official 4.8 template and played (menu, setup, a fight). The Jolt settings
  live in the exe, so players on an older exe need the new full download to get them.
## Testing (always run before shipping)
`godot --headless --path . -s res://test/run_sim_tests.gd` (294 sim tests; SIM_PART=0/8 to 7/8 runs them side by side) plus
`test/check_joints.gd` and `check_body.gd` (with `--fixed-fps 60`), `check_gait.gd`
(`--fixed-fps 144`), `check_reach.gd`, `check_poses.gd`, `check_input_device.gd`,
`check_menu_buttons.gd`, plus from handoff 4 `check_joint_skin.gd`, `check_footwork.gd`, `check_leg_reach.gd`, `check_weight.gd`
(`--fixed-fps 144`), `check_ragdoll_weight.gd`, `check_strike_contact.gd`, `check_breathing.gd` and
`check_camera_controls.gd` (`--fixed-fps 60`).
Also `check_main_menu.gd` (`--fixed-fps 60`, 42 checks) and `check_strike_flow.gd` (`--fixed-fps 60`, 151 checks) and `check_kick_knee.gd` (`--fixed-fps 60`, 4 checks).
Also `check_ui.gd` (`--fixed-fps 60`, 147 checks: every screen at three window shapes).
Also `check_edge_cases.gd` (33) and `check_debug_overlay.gd` (9), both `--fixed-fps 60`.
Also `check_gloves.gd` and `check_knees.gd` (`--fixed-fps 60`; slow, so run their parts side by side: env `GLOVE_PART` = punches0 | punches1 | punches2 |
guard | fights, env `KNEE_PART` = throws0 | throws1 | flow | controls | usage | fights0 | fights1).
Also `check_strike_speed.gd` (`--fixed-fps 240`, 41 checks; parts: env `SPEED_PART` = land | air | again).
Also `check_brawling.gd` (`--fixed-fps 60`, 21 checks).
Also `check_momentum_teep.gd` (`--fixed-fps 60`; env `SURGE_PART` = 1 Middle | 2 Light and Heavy | 3 moving, guarding, leaning man) and
`check_close_range.gd` (`--fixed-fps 60`; env `CLOSE_PART` = heads | knees | holds | teeps | push | l3 | fights0 | fights1 | fights2 | fps).
Also `check_fighter_mesh.gd` (`--fixed-fps 60`, 12 checks).
Also `check_guard_break.gd` (`--fixed-fps 60`, 20 checks).
Also `check_true_contact.gd` (`--fixed-fps 60`, 52 checks; parts: env `TRUE_PART` = throws0 .. throws4 | through0 | through1 | fights0 .. fights3).
Also `check_guard.gd` (`--fixed-fps 60`, 61 checks; parts: env `GUARD_PART` = blocks | idle | shape | fight).
Also `check_balance.gd` (60 only), `check_cage_feet.gd` (60 and 144, parts: env `CAGE_PART`), `check_ragdoll_legs.gd` (60),
`check_leg_kicks.gd` (60 and 144).
Also `check_after_ko.gd` (`--fixed-fps 60` or 120, 95 checks; parts: env `AFTER_PART` = straights | hooks | body | standing | rest).
Also `check_fall.gd` (`--fixed-fps 60`, 49 checks; parts: env `FALL_PART` = ko | ko_after | ko_far | kd | kd_after | kd_fence).
Also `check_kick_back.gd` (`--fixed-fps 60`; parts: env `KICK_PART` = 0 .. 7) and `check_feet_still.gd`, `check_planted_strikes.gd` (`--fixed-fps 60`). `check_reach.gd` needs `--fixed-fps 60` too: without it it refuses to run.
Also `check_ragdoll_joints.gd` (parts: env `RAG_PART` = mid | cage | light | heavy | up | up_cage) and `check_hit_weight.gd`, any frame rate.
`check_menu_buttons` "pad 0 is player 1" fails headless (known, predates phase 3). (No longer: it passes at 60 fps.) The checks see the same fights every run; `FIGHT_SEED=1, 2, ..` gives other ones. Also parse-check every script (`--check-only`): the sim tests never load
`world/`. Test PvCPU and CPUvCPU; check the exported exe too, not only the editor.

## Main menu showcase + pad select / back (branch `feature/menu-showcase`, not merged, no version bump)
Menu on the left; P1's fighter close up on the right (outside the fence, own lights); a CPU-vs-CPU demo fight in the cage behind,
thrown away when Fight is pressed. Cross / A selects, Circle / B goes back in every menu. See AGENT_NOTES "Main menu".
Not yet seen by the owner on a real pad; not checked in an exported exe.

## Owner's standing rules
- Follow the priority order he gives; report changes, mistakes made, and how to test after each.
- Don't fix balance by raising health or damage numbers.
- Reuse existing systems; keep the sim deterministic.
- Ask before adding sound/asset files or anything that grows the exe a lot.
- Ask before publishing, sending anything, or changing the update/signing setup.
- Plain language: he isn't a programmer, give click-by-click steps for anything he must do.
- Every session that changes the game also updates the owner's board, "Terrible Fighter fixlist", when it starts and before its
  final report. How: `CLAUDE.md`.
- Saving tokens (agreed Dec 2026):
  - Keep `AGENT_NOTES.md` and this file current at the end of every phase, so a new session can
    pick up from them alone.
  - One fresh session per phase: finish a phase, update the notes, report, then the next phase
    starts in a new session.
  - Read only the functions and files a task needs (search first, then read that part). Filter
    long test and fight output (only the pass/fail lines); never print whole logs.

## Open ideas (not started)
Bring sound back (recorded CC0 sounds need his OK), 
career/tournament mode, more moves (clinch, spinning attacks), fighter customisation.
