# Terrible Fighter - handoff for a new assistant

## What it is
A 3D stand-up striking game (Fight Night / UFC style: punches, kicks, knees, no grappling) made in
**Godot 4.8 stable** (GDScript, Jolt physics, Forward+). One-on-one in a small octagon cage inside a
gym. Player vs CPU (5 difficulty levels), CPU vs CPU, or two players. Windows exe.

- Repo: https://github.com/jakeOHGEE/Terrible_Fighter (public). The owner commits with GitHub Desktop.
- Current version: see `updater/BuildInfo.gd` (`VERSION`, ~v0.2.26).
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
   - `MoveDB.gd` - the 16 strikes (ranges, wind-up/active/recovery, damage, combo flow table).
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
   The updater reads GitHub's *latest* release - keep the newest release marked Latest.

## Controls (pad / keyboard)
Move: left stick / WASD. Jab X / J, cross Y / I, lead kick A / K, rear kick B / L.
Modifiers: LB / Q = hook (with kicks: head kick), LT / E = body (with kicks: body kick),
RB / Shift = close (uppercut, knee). Teep LB+RB+A / Q+Shift+K. Guard RT / Space (with LT/E = low
guard; tap low guard as a leg kick lands = check; guard as a body kick lands = catch; guard early in a
strike = feint / cancel queue). Slips: right stick / arrows. Start / P pause, Share-View / R restart,
D-pad up / U hide all UI. Full list in the in-game controls panel (DebugArena `_build_controls_panel`).

## What's done (handoff 3, all 12 priorities)
Kick contact + CPU spacing, CPU defense + stamina, leg checks / kick catches / inside range, visible
fatigue, knockdown flow (clock stops, corners, slips), combo cancel + feints, walking rework,
humanoid body + motion clips, sound/camera (sound now off), auto-updater, controls + hide-all,
blood + leg damage (stumbles, weaker combos on bad legs, blocked leg kicks hurt the kicker).
Latest tuning: a punch that lands clean makes a follow-up kick wind up 15% faster (not guaranteed);
CPU punishes missed strikes more so button-mashing no longer beats every level.

## Handoff 4: where we are
Phases 1-3 done (1 rigging / hips / shoulders, 2 footwork / ragdoll weight, 3 dynamic striking -
see AGENT_NOTES "Handoff 4, phase 3"). Phase 3 follow-ups are on branch `phase3-fixes`. Each phase:
run every test in `test\` before and after; report changes, files, tests, bugs, unfinished work,
a recommendation and how to test it in the game. Remaining phases, in order:
- **Phase 4, stamina:** permanent stamina loss about 2-3x what it is now. Take stamina when a
  strike actually starts (not when it's queued) and give nothing back if it's cancelled. Punches
  thrown while moving cost more and do less damage. Staggers drain stamina by how bad they are,
  with visible stumbling. Heavy breathing lasts until stamina is back to about 50%, and the
  breathing doesn't speed up while recovering.
- **Phase 5, teeps:** add a rear (right-leg) teep. A momentum teep when moving forward and not
  planted, with pushback scaling with momentum.
- **Phase 6, feints, knees, camera-relative movement:** only "feints slower" is known - ask the
  owner for the rest of the Phase 6 text before starting it.

## Testing (always run before shipping)
`godot --headless --path . -s res://test/run_sim_tests.gd` (119 sim tests) plus
`test/check_joints.gd` and `check_body.gd` (with `--fixed-fps 60`), `check_gait.gd`
(`--fixed-fps 144`), `check_reach.gd`, `check_poses.gd`, `check_input_device.gd`,
`check_menu_buttons.gd`, plus from handoff 4 `check_joint_skin.gd`, `check_footwork.gd`, `check_leg_reach.gd`
(`--fixed-fps 144`), `check_ragdoll_weight.gd` and `check_strike_contact.gd` (`--fixed-fps 60`). Also parse-check every script (`--check-only`): the sim tests never load
`world/`. Test PvCPU and CPUvCPU; check the exported exe too, not only the editor.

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
Bring sound back (recorded CC0 sounds need his OK), even out CPU levels further, main menu,
career/tournament mode, more moves (clinch, spinning attacks), fighter customisation.
