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
- **Rear body kick:** the same turn, but the trunk stays much more upright: "do not lean back" ([Samart][samart]). Lead hand measures, rear arm swings down.
- **Lead body kick:** the back foot steps up under the hips and gives the drive; both gloves home.
- **Low kicks:** step out to the side, long leg, shin across the side of the thigh ([Tiger Muay Thai][tiger]). Hips sit lower and there is hardly any lean.
  Up close the shin lands higher up its length; just out of range the leg folds a little and passes in front.
- **Standing foot on every round kick:** turns out on the ball of the foot as the hips come over ([Evolve][evolve], [Breaking Muscle][bm]; study: [PLoS ONE][plos], abstract only).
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
[nate]: https://www.youtube.com/watch?v=PluXoB4QI_E
[samart]: https://www.youtube.com/watch?v=Y6KQl6WQKQw
[tiger]: https://www.youtube.com/watch?v=D-6nyJRor28
