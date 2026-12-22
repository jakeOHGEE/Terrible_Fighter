# Terrible Fighter (prototype)

A 3D stand-up fighting game prototype: kickboxing and Muay Thai striking, no grappling. Made in Godot 4.8.

**Play it:** download the latest `StandUpFighter-windows.zip` from the [Releases](../../releases) page, unzip it, and run `StandUpFighter.exe`. Nothing to install.

> Windows may show "Windows protected your PC" because the game isn't code-signed. Click **More info**, then **Run anyway**.

## Controls

A controller is recommended (Xbox or PlayStation, names shown for Xbox). Keyboard works too. Press **H** in game to show the full controls panel; it can show Xbox, PlayStation or keyboard names.

| | Controller | Keyboard |
|---|---|---|
| Move / circle | Left stick | W A S D |
| Jab / Cross | X / Y | J / I |
| Left / right hook | LB + X / Y | Q + J / I |
| Left / right uppercut | RB + X / Y | Shift + J / I |
| Body jab / body cross | LT + X / Y | E + J / I |
| Lead (left) leg / body / head kick | A / LT + A / LB + A | K / E + K / Q + K |
| Rear (right) leg / body / head kick | B / LT + B / LB + B | L / E + L / Q + L |
| Left / right body teep (push kick) | LT + RB + A / B | E + Shift + K / L |
| Left / right knee | RT (hold) + A / B | Space (hold) + K / L |
| Left / right high teep (to the face) | RB + A / B | Shift + K / L |
| Push-off (both hands, up close) | Left stick click (LS / L3) | F (or Space + Q + J) |
| FPS counter on / off | Settings | F3 |
| High guard (head) | RT (hold) | Space (hold) |
| Low guard (body, legs) | RT + LT (hold) | Space + E (hold) |
| Head movement, the way you push on screen (hold: the head stays there) | Right stick, any direction and any depth | Hold an arrow key (two for a diagonal) |
| Quick slip that way on screen: toward him = dip, away = lean back, across = slip | Flick the right stick | Tap an arrow key |
| Restart / Dummy mode / Camera | Start / Back / RS click | R / Tab / C |
| AI level / Reduced motion / Pause | | 1-5 / M / P |
| Player 2 joins | Start on a second controller (Back leaves) | |

**Counters (rock-paper-scissors):** slip into a hook (left slip into the left hook, right slip into the right hook) or dip into an uppercut or knee and it does double damage or more. Leaning back only works out of reach. Leave your head in one place and he finds it (x1.4 to x1.6). A quick slip timed to his punch gives you a faster, stronger counter. Hit someone while they kick (x1.6), go to the body or legs while they move their head (x1.5), or teep someone walking in (x1.5). The wrong guard is a clean hit.

**Punches count only when they land:** a punch has to actually touch the other fighter's head or body; throw from too far and it's a miss.

**Cuts:** hard clean head shots sometimes open a cut. Between rounds your corner closes them one at a time, worst first. Pick a different one with X / Y (left / right eyebrow) or A / B (left / right cheek), on keyboard J / I and K / L. Small cuts close completely, deep ones only partly, and a closed cut can be opened again.

**Combos:** alternating sides flows fastest (jab-cross-hook, hook into leg kick, cross into lead kick); punches roll into kicks quickly. After a kick the leg has to land first; the same rear hand twice is slow.

## What's in it

- 3 rounds judged by three judges on the 10-point must system (unanimous, split and majority decisions, draws), with fight stats and scorecards after the fight
- Knockdowns (3 in a round is a TKO), flash knockdowns where the fighter takes a knee, neutral corners, KOs
- Per-zone damage (head, body, legs) with injuries, stamina and gassing out, momentum and planted-feet power, hitstop, stagger and stun, weight classes, cage bounces
- Physics ragdoll knockdowns with physics-driven get-ups
- Facial cuts in four places (both eyebrows, both cheeks), each with its own severity. They bleed down the face, neck and chest, and open cuts slow your head's recovery
- A sparring AI with 5 levels (Amateur, Prospect, Contender, Ranked, Champion) that reads and adapts to how you fight

## For developers

- Open the folder in Godot 4.8 and press F5.
- Run the tests headless: `godot --headless --path . -s res://test/run_sim_tests.gd`
- `AGENT_NOTES.md` explains the architecture and the determinism rules for `res://sim/`.
- Make a Windows build: **Project → Export → Windows Desktop → Export Project**. The preset is in `export_presets.cfg`.

## Releasing an update (auto-updater)

Players' games check GitHub for a newer version every time they start. An update is only
accepted if it carries your **seal** (a signature made with your private key), so nobody else
can push code to players.

**One-time setup**
1. In the repo folder run: `"C:\path\to\Godot_v4.8-stable_win64.exe" --headless --path . -s res://tools/make_keys.gd`
2. It makes `%USERPROFILE%\OneDrive\Documents\key\private.key` (your seal - **never commit or
   share it, back it up**) and writes the public key into `updater/BuildInfo.gd`.
3. Commit and push `updater/BuildInfo.gd`, then build and share a new exe once. Builds made
   before this step never update.

**One more person who can release**
1. On their PC: set `TF_KEY_DIR` to a folder outside the repo (`%USERPROFILE%\TerribleFighter-key` is found by
   itself later) and run `make_keys.gd` as above with `-- extra` at the end. It adds their public key to
   `EXTRA_PUBLIC_KEYS` in `updater/BuildInfo.gd`; their private key never leaves their PC.
2. Commit that file, then publish a release **with the full game**. The exe decides which keys it trusts, so
   players must download the new full game once before that person's updates work for them.
3. To take access away: delete their key from `EXTRA_PUBLIC_KEYS` and release that.

**Every release, the quick way:** double-click `tools\publish_update.bat` on an up-to-date `main`. It checks
everything first, runs the fight tests, raises the version, builds and seals the update, then asks you to type
PUBLISH before it pushes the version and creates the GitHub release. If anything fails before that, it puts the
version back and publishes nothing. `tools\publish_update.bat -Check` only checks. It needs the GitHub CLI
(`gh auth login`), Godot's export templates and a private key this game trusts.

**Every release, by hand**
1. Double-click `tools\release.bat`. It raises the version by one (e.g. v0.2.26 -> v0.2.27),
   builds and seals the update, and opens `build\release\`. (To rebuild without raising the
   version: `tools\release.bat "" same`.)
2. GitHub Desktop: commit `updater/BuildInfo.gd` and push.
3. On GitHub: Releases -> Draft a new release -> tag = the new version -> drag in every file
   from `build\release\` (plus the full-game zip for new players) -> keep "Set as the latest
   release" ticked -> Publish. Players get it the next time they start the game (pause, then
   Y / F to download; it's used on the next launch).

Download link for players (always the newest): https://github.com/jakeOHGEE/Terrible_Fighter/releases/latest

If a release is broken, publish a newer one. If a new version crashes on start-up, players'
games go back to the previous one automatically.
