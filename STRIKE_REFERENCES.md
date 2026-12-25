# Strike references

What each strike is modelled on, and where that shows in `world/StrikePoses.gd`. Read this before changing a pose.
The **owner's kick sheet** (right head kick, left head kick, front kick, frame by frame) is the main reference for kicks:
it is a picture he sent in chat, so its content is written out below.

## Rules for every strike

| What real fighters do | Source | In the game |
|---|---|---|
| Most of a cross comes from the trunk and rear leg, not the arm (about 37% trunk, 38% leg, 24% arm) | [Lincoln sports science blog][lincoln] | Hips turn first, then chest, shoulder, fist (`HIP_LEAD_FRAMES`, `SHOULDER_LAG_FRAMES`, `BODY_LEAD_FRAMES`) |
| The rear leg finishes its push before the fist lands | [Bioengineering 2025][mdpi] | Weight shift (`off`) and heel lift (`PIVOTS`) peak before s = 1 |
| Punch types differ in how the joints share the work | [Frontiers 2020][frontiers] | No shared rotation: every strike has its own `rot`, `off` and hand path |
| The end of one punch loads the next | [Expert Boxing][eb], [FightCamp][fc] | A strike starts from the position and speed the last one left (`from`, `from_v`) |
| A strike goes through the target | [Muay Thai Guy][mtg], [Evolve][evolve] | `"drive"` on the impact key; the aim moves the whole path instead of braking the limb |

## Punches

- **Jab:** lead shoulder out ahead of the chin, small turn, other hand at the chin, straight back.
- **Cross:** rear heel up and turned, hips and chest come round, weight onto the front leg. Don't over-turn ([Nate Bower][nate]).
- **Lead hook:** small load to the lead side, then hips and lead foot turn; elbow level with the fist, arm bent throughout, weight ends on the rear leg.
- **Rear hook:** the turn of the cross with a bent arm coming round the side of the guard.
- **Lead / rear uppercut:** knees dip first, legs push up, fist rises close to the body with the elbow bent, and carries on up after it lands.
- **Body jab / body cross:** the knees bend and the chest folds over the front thigh; the punch still goes straight from the shoulder.

## Kicks

- **Rear head kick (owner's sheet, first row):** step onto the front leg, lead arm long toward the opponent, other glove stays at the chin,
  knee up in front, hips turn over, trunk leans well away in line with a nearly straight leg, standing leg tall on the ball of the foot.
- **Lead head kick (owner's sheet, second row):** knee up in front first, already leaning back, then the leg opens. Both hands stay high.
- **Front kick / teep (owner's sheet, third row):** knee first, then the leg straightens flat behind the sole. Slight lean back, both hands up.
  It is a push, not a snap: the knee comes high in front, the sole touches with the knee still a little bent, the leg opens against him, and the
  hips travel through before the knee folds back ([Evolve teep guide][teep], photos). Those photos lean back more than the owner's sheet and
  swing the arm behind: the sheet wins, so the game stays close to it.
- **Rear body kick:** the same turn, but the trunk stays much more upright: "do not lean back" ([Samart][samart]). Lead hand measures, rear arm swings down.
- **Lead body kick:** the back foot steps up under the hips and gives the drive; both gloves home.
- **Low kicks:** step out to the side, long leg, shin across the side of the thigh ([Tiger Muay Thai][tiger]). Hips sit lower than in the other kicks, the trunk tips a little to the front side.
  From the owner's video of a UFC fight (24 Dec 2026, item 76), at 20 pictures a second: the lead hand and the weight go about 0.1 s before the foot leaves; lift-off to contact 0.23 s; the knee passes close to the standing leg with
  the shin level behind it; the leg opens in the last 0.1 s; it stays long for about 0.15 s, folds under the knee and swings back to where it stood in 0.3 s more. The chest leans well away.
  A small step out and across, hips and shoulders turning over together on the ball of the standing foot, the rear arm thrown back for balance, the leg recoiled at once ([Rajadamnern][raja]). Chopped down like an
  axe, with head, shoulder and body going down behind it and the other hand kept up ([Muay Thai Guy, low kicks][lowk]), or with the shin cutting slightly upward (Rajadamnern): the two ends `low_kick_style` moves between.
  The lead arm swung against a lead-leg kick gives it more but opens the guard, so the rear glove comes across the chin ([Evolve, switch kick][switch]). How far the trunk tips is in none of them: judged by eye.
  Up close the shin lands higher up its length; just out of range the leg folds a little and passes in front.
- **Standing foot on every round kick:** turns out on the ball of the foot as the hips come over ([Evolve][evolve], [Breaking Muscle][bm]; study: [PLoS ONE][plos]).
  The turn is made BEFORE the leg opens (`stand_envelope`), about 75 degrees for a low kick, 85 for the body and 95 for the head; the heel goes round
  while the toes stay put (`FighterRig._on_ball`). In the drawings on Wikimedia Commons (Circulaire9, Circulaire10, Semi1) that foot is fully sideways.
- **Standing knee:** bends to load as the kicking leg leaves the floor, then nearly straightens under the hips at impact (the study: the body's centre
  rises and moves toward the target), and gives a little again as the foot comes home. In `off`: the dip at 0.35, up at 1.0, the settle at 2.6.
- **Knees:** from the owner's earlier reference clip, see AGENT_NOTES "Knee strikes".

[lincoln]: https://sas.blogs.lincoln.ac.uk/?p=1295
[mdpi]: https://www.mdpi.com/2306-5354/12/12/1355
[frontiers]: https://www.frontiersin.org/articles/10.3389/fspor.2020.598861/full
[eb]: https://expertboxing.com/how-to-throw-killer-punch-combinations
[fc]: https://blog.joinfightcamp.com/training/boxing-101-3-punch-combos/
[mtg]: https://www.muay-thai-guy.com/blog/muay-thai-roundhouse-kick
[evolve]: https://evolve-mma.com/blog/muay-thai-101-the-roundhouse-kick/
[bm]: https://breakingmuscle.com/swinging-the-bat-how-to-do-the-muay-thai-roundhouse-kick/
[plos]: https://www.ncbi.nlm.nih.gov/pmc/articles/PMC5571909/
[teep]: https://evolve-mma.com/blog/the-complete-guide-to-the-muay-thai-push-kick/
[nate]: https://www.youtube.com/watch?v=PluXoB4QI_E
[samart]: https://www.youtube.com/watch?v=Y6KQl6WQKQw
[tiger]: https://www.youtube.com/watch?v=D-6nyJRor28
[raja]: https://rajadamnern.com/blog/low-kick-boxing-techniques/
[lowk]: https://www.muay-thai-guy.com/blog/elite-low-kicks
[switch]: https://evolve-mma.com/blog/how-to-throw-a-powerful-lead-switch-kick/
