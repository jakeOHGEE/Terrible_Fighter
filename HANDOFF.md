# Terrible Fighter - handoff for a new assistant

## What it is
A 3D stand-up striking game (Fight Night / UFC style: punches, kicks, knees, no grappling) made in
**Godot 4.8 stable** (GDScript, Jolt physics, Forward+). One-on-one in a small octagon cage inside a
gym. Player vs CPU (5 difficulty levels), CPU vs CPU, or two players. Windows exe.

- Repo: https://github.com/jakeOHGEE/Terrible_Fighter (public). The owner commits with GitHub Desktop.
- Current version: see `updater/BuildInfo.gd` (`VERSION`, v0.2.33 after phase 5, the punching rework and the footwork pass).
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
   - `DummyAI.gd` - the CPU (5 levels in `LEVELS`; every number must only get better with level).
   - `Scoring.gd` - stats and judges.
2. **Presentation** in `world/` only reads the sim and its events, never feeds back.
   - `DebugArena.gd` - the main game scene: HUD, input, camera, events -> effects.
   - `FighterRig.gd` - procedural animation: IK limbs, springs, joint limits, strike key poses
     (`StrikePoses.gd`), Jolt ragdoll for knockdowns.
   - `HumanBody.gd` (skinned humanoid mesh driven by the rig), `MotionClips.gd` (guard bounce, walk).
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
RB / Shift = close (uppercut); RB + A / B (Shift + K / L) = left / right high teep. RT + LB + X (Space + Q + J) = push-off. F3 = FPS counter. Knees: hold RT + A = left, hold RT + B = right (Space + K / L). Body teeps LT+RB+A / E+Shift+K left, LT+RB+B / E+Shift+L right (any teep thrown walking forward is a momentum teep: bigger shove). Guard RT / Space (with LT/E = low
guard; tap low guard as a leg kick lands = check; guard as a body kick lands = catch; guard early in a
strike = feint / cancel queue). Head movement: right stick (any direction ON SCREEN, held) / arrows; flick or tap = quick slip. Start / P pause, Share-View / R restart,
D-pad up / U hide all UI, D-pad right / V CPU vs CPU. Full list in the in-game controls panel (DebugArena `_build_controls_panel`).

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
  in 12 cm, pushes up to 2x a standing teep (~1 m; owner first picked 2.5x, then asked for less), +20% stamina, stumbles if it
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
  from before. Not yet played by the owner. Next: phase 3 momentum (only if play shows a gap), phase 4 CPU, phase 5 animation and full testing.
  See AGENT_NOTES "Brawling, phase 2".
- Temporary fighter model (done, on local `main` as 324cf44 and 8e34455, not pushed, look only, owner's brief): human-shaped body, face, hair and loose shorts instead of tubes, in
  `world/FighterMesh.gd`; rig and fight untouched. Not yet seen by the owner. See AGENT_NOTES "Temporary fighter model".
Remaining phases, in order:
- **Phase 6, feints, knees (camera-relative movement already done):** only "feints slower" is known - ask the
  owner for the rest of the Phase 6 text before starting it.

## Testing (always run before shipping)
`godot --headless --path . -s res://test/run_sim_tests.gd` (222 sim tests) plus
`test/check_joints.gd` and `check_body.gd` (with `--fixed-fps 60`), `check_gait.gd`
(`--fixed-fps 144`), `check_reach.gd`, `check_poses.gd`, `check_input_device.gd`,
`check_menu_buttons.gd`, plus from handoff 4 `check_joint_skin.gd`, `check_footwork.gd`, `check_leg_reach.gd`, `check_weight.gd`
(`--fixed-fps 144`), `check_ragdoll_weight.gd`, `check_strike_contact.gd`, `check_breathing.gd` and
`check_camera_controls.gd` (`--fixed-fps 60`).
Also `check_main_menu.gd` (`--fixed-fps 60`, 40 checks) and `check_strike_flow.gd` (`--fixed-fps 60`, 151 checks) and `check_kick_knee.gd` (`--fixed-fps 60`, 4 checks).
Also `check_edge_cases.gd` (33) and `check_debug_overlay.gd` (9), both `--fixed-fps 60`.
Also `check_gloves.gd` and `check_knees.gd` (`--fixed-fps 60`; slow, so run their parts side by side: env `GLOVE_PART` = punches0 | punches1 | punches2 |
guard | fights, env `KNEE_PART` = throws0 | throws1 | flow | controls | usage | fights0 | fights1).
Also `check_brawling.gd` (`--fixed-fps 60`, 21 checks).
Also `check_fighter_mesh.gd` (`--fixed-fps 60`, 12 checks).
Also `check_ragdoll_joints.gd` (parts: env `RAG_PART` = mid | cage | light | heavy | up | up_cage) and `check_hit_weight.gd`, any frame rate.
`check_menu_buttons` "pad 0 is player 1" fails headless (known, predates phase 3). Also parse-check every script (`--check-only`): the sim tests never load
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
- Saving tokens (agreed Dec 2026):
  - Keep `AGENT_NOTES.md` and this file current at the end of every phase, so a new session can
    pick up from them alone.
  - One fresh session per phase: finish a phase, update the notes, report, then the next phase
    starts in a new session.
  - Read only the functions and files a task needs (search first, then read that part). Filter
    long test and fight output (only the pass/fail lines); never print whole logs.

## Open ideas (not started)
Bring sound back (recorded CC0 sounds need his OK), even out CPU levels further, 
career/tournament mode, more moves (clinch, spinning attacks), fighter customisation.
