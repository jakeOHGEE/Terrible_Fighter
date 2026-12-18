# Stand-Up Fighter (prototype)

A 3D stand-up fighting game prototype: kickboxing, Muay Thai and MMA striking, with no grappling. Made in Godot 4.8.

**Play it:** download the latest `StandUpFighter-windows.zip` from the [Releases](../../releases) page, unzip it, and run `StandUpFighter.exe`. Nothing to install.

> Windows may show "Windows protected your PC" because the game isn't code-signed. Click **More info**, then **Run anyway**.

## Controls

A controller (Xbox-style) is recommended. Keyboard works too. Press **H** in game to show the full controls panel.

| | Controller | Keyboard |
|---|---|---|
| Move / circle | Left stick | W A S D |
| Jab / Cross | X / Y | J / I |
| Left / right hook | LB + X / Y | Q + J / I |
| Left / right uppercut | RB + X / Y | Shift + J / I |
| Body jab / body cross | LT + X / Y | E + J / I |
| Teep / Leg kick | A / B | K / L |
| Knee | RB + A / B | Shift + K / L |
| Guard (head, body, legs) | RT (hold) | Space (hold) |
| Slip left / right | Right stick flick left / right | Arrow left / right |
| Duck | Right stick flick down | Arrow down |
| Restart / Dummy mode / Camera | Start / Back / RS click | R / Tab / C |
| AI level / Reduced motion / Pause | | 1-4 / M / P |

**Counters (rock-paper-scissors):** if they slip left, a left hook punishes it. If they slip right, a right hook. If they duck, an uppercut or knee. Punishes do double damage.

## What's in it

- 3 rounds, knockdowns (3 in a round is a TKO), KOs and decisions
- Per-zone damage (head, body, legs) with injuries: hurt legs slow you, a worn guard weakens your punches, and body damage slows your stamina
- Stamina and gassing out, momentum, hitstop, stagger and stun, weight classes, cage bounces
- Physics ragdoll knockdowns with get-ups
- A sparring AI with 4 levels (Amateur, Contender, Ranked, Champion) that reads and adapts to how you fight

## For developers

- Open the folder in Godot 4.8 and press F5.
- Run the tests headless: `godot --headless --path . -s res://test/run_sim_tests.gd`
- `AGENT_NOTES.md` explains the architecture and the determinism rules for `res://sim/`.
- Make a Windows build: **Project → Export → Windows Desktop → Export Project**. The preset is in `export_presets.cfg`.
