# Test checklist: hit reactions and CPU stamina

Things to try by hand, and what you should see. The automatic tests cover the rules; this is for how
it looks and feels. Press **O** in a fight for the debug overlay (states, sweep meter, KO rolls, CPU mode).

Handy keys: **Tab** dummy mode (idle / block / spar), **V** CPU vs CPU, **1-5** CPU level, **R** restart.

## 1. Reaction states
- [ ] With the overlay on, hit an idle dummy: State goes to STAGGERED, then HURT, then back to NORMAL.
- [ ] After any knockdown or sweep it says RECOVERING for about a second once he's up.

## 2. Body-shot knee
- [ ] Dummy on idle, land only body jabs and crosses without stopping (about 6 in a row). He clutches
      his body and drops to a knee for 1.5-2.5 s. The clock keeps running and it isn't a knockdown.
- [ ] A jab while he's on the knee moves him but leaves him there. A cross drops him for a count.

## 3. Delayed KO
- [ ] Watch CPU vs CPU until there's a KO (not a TKO). The overlay log says whether the delayed roll came up
      (about 1 in 8). If it did, he fights to stay up for 1.5-3 s: arms out, catch steps that get later and shorter, a knee
      that gives, arms dropping. Then he goes down. Several of them should not all look the same.
- [ ] The drift looks like a man who's out, not like sliding.
- [ ] Caught in the middle of a kick, his leg comes down first: he stands on both feet before he falls. He doesn't hang
      there on one leg.
- [ ] In any knockdown his legs fold like legs: no knee bending backwards or sideways, no leg flying up in the air.

## 3b. Losing his balance
- [ ] Push him off from close (L3 / F): a short check step, then he is set again.
- [ ] Rattle him with hooks, then land another big one: he stumbles the way it drove him, arms out, "FIGHTS TO STAY UP",
      and finds his stance. Hit him clean while he stumbles and he goes down much more easily.
- [ ] When the CPU does it to you, holding guard doesn't feel stuck.

## 3c. Kicks, the fence and the corner walk
- [ ] Leg kicks (A and B) from close, from range, missing, several in a row, and into the low guard (Tab until the dummy
      blocks): the knee leads, nothing snaps or twitches, and the foot stays low when he checks it.
- [ ] Round kicks: the standing foot turns before the leg opens, and he stands up on that leg. Teeps push, they don't swing.
- [ ] Walk straight back into the middle of a fence side, then into a corner, and circle along it: no foot through the fence.
- [ ] At the bell both walk briskly to their corners, no sliding; on the wrong sides they go round each other in a curve.

## 3d. Punching flow and punches after a knockout
- [ ] On an idle dummy, press jab, cross, hook, cross quickly: they run into each other with no stop in between, the body keeps turning, and each one still thuds.
- [ ] The same with a beat between the presses: slower and heavier, not the same punches further apart.
- [ ] Dummy on block (Tab): a combination into the guard doesn't feel stuck, and he can come straight back out of it.
- [ ] Stand and trade with the CPU on 3 or higher: it answers while you punch and adds to what lands. Back off and it calms down. Tired or hurt, it does less.
- [ ] Punch at the same moment as the CPU: a light shot in the face doesn't stop your punch any more, a solid one early on still does.
- [ ] Get hit by a combination and hold guard: it comes up after two to four clean ones.
- [ ] Knock him out in the middle of a combination and keep pressing: up to a few more land while he goes down, then the man standing stops, holds his guard, and the summary comes up.
      Nothing of it shows on the summary. No punch goes through him or hits the air from far away.
- [ ] Knock him out and press nothing: he just stands there, watches him go down and lowers his hands.
- [ ] A knockout is a fall you can follow: his legs fold and he tips over. Not a drop, and he never hangs in the air.
- [ ] Knock him down (not out) and keep pressing: up to three more punches land while he falls and cost him a little. Once he is on the canvas nothing more comes out.
- [ ] Knock him down and press nothing: he finishes his punch, looks at him, then turns round and walks. No spin on the spot, no sliding, and not to the second the same every time.
## 4. Leg sweeps
- [ ] Kick the legs and watch "Sweep meter". It fills with clean leg kicks and drains when you stop.
- [ ] About one leg kick a second on an idle dummy: he often gets swept after 5 or so. Much faster or
      slower than that never fills the meter.
- [ ] Spamming leg kicks raises "Leg-kick heat", and each kick then adds less.
- [ ] After a sweep the meter says "immune" for 5 s on his feet.
- [ ] A swept fighter drops to a knee, loses his footing or goes down. None of them is a knockdown.

## 5. CPU stamina
- [ ] On Ranked or Champion, block and move until the CPU tires. Overlay: "saving energy". It backs off and
      throws cheap shots, then comes back at about 60%.
- [ ] Tire yourself out. Overlay: "pressing (opponent tired)", and it comes forward.

## 6. Edge cases
- [ ] Hit him while he's getting up: nothing lands until he's on his feet.
- [ ] End a fight with a kick: the winner puts his leg down and stands normally (he used to freeze).
- [ ] If the last bell goes while someone is down, he gets back up behind the scorecards (he used to stay down).
- [ ] If the bell goes while someone is down between rounds, the next round starts with both standing.
- [ ] Knock him down against the cage: he gets up without snapping or sinking into the fence.

## 7. Overlay
- [ ] O shows and hides it. U (hide all), pausing and the main menu hide it too.
- [ ] It doesn't cover anything you need while fighting.

## 8. Cuts and blood
- [ ] CPU vs CPU on Ranked: now and then a hard head shot shows "P1 CUT - LEFT EYEBROW". The face map under the
      bars marks the same spot, and the blood starts there on the model.
- [ ] Left hooks and left head kicks only ever cut his right side; right hands and kicks his left.
- [ ] A small cut dries up on the face. A bad one runs down the jaw and neck onto the chest.
- [ ] Switch cameras (C) with a cut fighter: the blood is on the skin from both.
- [ ] Knock a bleeding fighter down: the blood goes with him and runs toward the canvas.
- [ ] Between rounds the towel cleans him from the top down and strips go on the cut being closed. The buttons by
      the face map switch to another cut. A deep cut still bleeds next round.
- [ ] Next round, hit a closed cut hard: sometimes "CUT REOPENED" and the strips are gone.

## 9. Gloves
- [ ] Throw every punch at an idle dummy: the front of the glove (the knuckles) arrives first and the wrist is straight.
- [ ] The glove stops on his face or body, squashes a little and comes back. It doesn't sink in or stop short.
- [ ] Put him on block (**Tab**) and punch the guard: glove meets glove, neither goes through the other.
- [ ] Hold high guard, low guard, and walk around: your own gloves never cut into your face or chest.
- [ ] Knock someone down: the gloves stay on his hands and lie on the canvas.

## 10. Knees
- [ ] Hold RT, press A: left knee. Hold RT, press B: right knee. (Space + K / L on the keyboard.)
- [ ] Let go of RT: A and B are leg kicks again. RT + LT + A / B is still a body kick.
- [ ] Kick first, then press RT early: the kick is still a feint.
- [ ] The knee lands under his ribs, he folds over it, and your leg comes back down into your stance.
- [ ] Knee him while he ducks: big damage. Knee him in low guard (dummy on block doesn't do this; use CPU): blocked.
- [ ] Cross into left knee, jab into right knee: no snap between the two.
- [ ] CPU vs CPU (**V**): both fighters throw both knees now and then, up close.

## 11. Head movement
- [ ] Controller: roll the right stick slowly all the way round. The upper body follows smoothly, no jumps, no "eight positions".
- [ ] Push it a little, then all the way: a small movement, then a full one. Let go: he comes back by himself.
- [ ] It goes the way you push on screen, in both cameras (**C**) and after you and he have swapped sides.
- [ ] Push toward him: he dips with his knees. Push away from him: he leans back over the rear leg, hands a little lower.
- [ ] Flick it left, right, up, down: quick slips that come back by themselves. (Keyboard: tap the arrows; hold = stay.)
- [ ] Slip a jab or cross at the last moment and punch at once: the counter comes out from where your head is.
- [ ] Slip left into his left hook, or dip into an uppercut: a much harder hit.
- [ ] Hold your head on one side all fight against Contender or up: he starts finding it.
- [ ] Always slip the same way against Ranked: he starts catching you. Mix it up: it works again.
- [ ] Do all of this while walking and circling.

## 12. Close range

- [ ] CPU on "You vs CPU", Tab until the dummy fights. Throw body kicks (LT + B) until he catches one: his hand is under your shin, your arms fly out, then hold RT: your guard is up again after about a third of a second.
- [ ] Catch one of his (press the guard just as the kick lands): your hand holds the leg, the other one stays up. Punch with either hand.
- [ ] Knee (hold RT, press A or B) when he ducks low in front of you: it takes him in the face. When he stands or slips aside: it goes to the body or misses.
- [ ] RB + A and RB + B: left and right foot to the face. Up close it turns into a normal teep. Guard high, slip or duck: it doesn't get you.
- [ ] LT + RB + A: left push kick to the body, LT + RB + B: right one. Walk in while you do it: a much bigger shove.
- [ ] Walk in and throw the push kick from a step further out than usual: the leg goes out straight, the foot really is on him when it counts. Standing still from there it falls short. Try both legs.
- [ ] Click the left stick (L3; keyboard F) up close: both hands on his chest, he goes back. From further away: nothing but air, and you can be hit.
- [ ] Click it while walking, guarding and moving your head: one push per click, never by accident in a normal fight.
- [ ] RT + LB + X: a left hook now, not a push.
- [ ] Push him with his back to the fence: he stays inside the cage.
- [ ] FPS counter bottom right; F3 and Settings switch it off and on, and it remembers.

## 13. Brawling
Stand close and trade with a fighting dummy (**Tab** to spar) or a second player.
- [ ] Throw a hook or cross just as he jabs you: sometimes "PUNCHES THROUGH IT" and yours still lands. Start it late and his jab stops it.
- [ ] A big shot or a proper counter always stops your punch.
- [ ] Get hit and press a punch straight away: it comes out as soon as you can move, a bit slower and softer than normal.
- [ ] Get hit and hold guard: the hands come up late, not at once. After a hard shot, later still.
- [ ] Jab-cross still lands together. A long string on someone who covers up or slips doesn't go on for ever.
- [ ] Your own punches still feel quick and heavy when you aren't hurt.
- [ ] CPU on Champion: hit him clean once and stop. He often punches straight back, covers up or slips. On Amateur he mostly just takes it.
- [ ] CPU on Ranked or Champion: hold the low guard (LT + RT) at kicking distance. Now and then he kicks at your head. Hold the high guard: hardly ever.
- [ ] CPU on Contender or better: keep going to the body. After a few he has the low guard there about half the time, and then his head is open. Mix them up: he guards both.
- [ ] A few fights on each level: every level feels a step harder than the last, and Amateur no harder than before.

## 14. Guard coverage, nosebleeds, the walk to the corner
- [ ] Hold the low guard (LT + RT) well before a body kick: the forearm catches it. Press it as the kick lands: it goes in under the arm, or the arm gets only a piece of it. Just before that (a twentieth of a second or so) you catch the leg, every time.
- [ ] Block a few kicks on the same side in a row: the arm gets knocked off the ribs, and the next one can come in around it. Wait a moment and it is back.
- [ ] Lean away from the side the kick comes from with the low guard up: your ribs on that side are open.
- [ ] When a kick gets past the guard, it looks like it: leg under or behind the arm, not through it.
- [ ] Both guards: elbows close to the body, moving and standing.
- [ ] Keep landing hard straights: the nose starts to bleed. Hooks and uppercuts: the mouth. Light jabs on their own do nothing for a long while.
- [ ] End of a round, and after a knockdown: they turn round and walk to the right corner like people, stand easy there, and have their hands up before the fight goes on.

## 15. Strikes as one movement
- [ ] CPU on "You vs CPU", idle dummy. Throw each kick (A / B, with LT for the body, with LB for the head): knee first, the hips turn over, the shin whips through him. No stop on contact.
- [ ] Head kicks against the picture you sent: right leg with the left arm long and the right glove at the chin; left leg already leaning back as the knee comes up.
- [ ] Jab, cross, hook, uppercut without a pause: each turn loads the next one, nothing snaps back to the guard in between.
- [ ] Leg kick then cross, hook then body kick: the leg comes down into the punch, the punch turns into the kick.
- [ ] Step out of reach and throw everything: a miss goes out and comes home, it doesn't hang.
- [ ] Knock him down, press Restart (Share or R), and throw a body punch at once: it goes to him, no jerk.
- [ ] CPU vs CPU for a round: standing feet don't slide, nobody twists the wrong way.

## 16. Guard wear, checks, light punches, hips
- [ ] CPU vs you, hold RT and let him hit it: after three or four hard punches your hands sag and shake, then the guard is knocked open. You are open for a moment, still on your feet, and can move away. The hands come back up within two seconds.
- [ ] The same with jabs: takes about twice as many. With head or body kicks: two or three.
- [ ] Tap RT + LT just before his leg kick lands: "CHECKED", and he favours the leg. Tap a little earlier and it is worse for him ("THAT HURT HIS SHIN"). Do it four times in a fight: his legs suffer.
- [ ] Jab him while he stands or walks in: the head snaps back a little, the hands stay up. A cross and a hook still move all of him.
- [ ] Look at the hips in kicks, knees, blocks and ducks: no notch between the shorts and the belly, no skin through the shorts.

## Feints (Fixlist #5)
- [ ] CPU on "You vs CPU", idle dummy. Press Y, then RT straight away: the punch starts, you can see it, and it comes back. "FEINT" shows. The same with X, A, B and LT + B (the knee comes up, then the leg goes down again).
- [ ] It comes back calmly, no jerk, and your next strike comes out as soon as you are back.
- [ ] Knee: hold RT, press B, let go of RT and press it again quickly: the knee is pulled back.
- [ ] CPU on Ranked, fighting. Feint a jab, then throw a cross: he covers up or slips for the jab, and the cross gets in much more often.
- [ ] Do the same thing five times in a row: he stops falling for it. Now a plain jab gets in more easily.
- [ ] Feint right in front of him while he is punching: you get hit. A feint is a risk up close.
- [ ] CPU on Champion: now and then he feints one strike and throws another one.

## CPU against a patient player (Fixlist #2, #4)
- [ ] CPU on Ranked. Keep your distance, throw jab-cross, step back, guard, repeat. After a few he covers up for the cross as well, and hits back when he has blocked it.
- [ ] Now throw only the jab a few times, then a jab and a cross: the cross gets in again.
- [ ] Champion: throw while he stands in front of you. He lets it go by and comes back at you, instead of punching into it all the time.
- [ ] Contender: harder than before, but beatable. Amateur: see "Amateur for beginners" below.
- [ ] Stand at the edge of kicking range and let him walk in: now and then the push kick comes a step earlier, and really touches you.
- [ ] Let him punch and duck at the last moment: the fist goes over your head, not through it.

## Strikes hit true to their animation (Fixlist #19)
- [ ] CPU on "You vs CPU", idle dummy. Throw every punch and kick from close and from the end of its range: it stops on him, nothing goes through his body, and it never counts with daylight in between.
- [ ] Head kicks (LB + A / B) from close in: the leg comes over his shoulder and arms, not through them.
- [ ] Push kicks (LT + RB + A / B): the whole sole is on his stomach.
- [ ] Land a body kick, then step back and miss with the same one: the hit stops dead on his ribs, the miss swings past and turns you a good bit further round. The same with hooks and head kicks.
- [ ] Miss with a cross, an uppercut and a knee: the weight goes on after it, then you come back. It doesn't feel slower than before (it isn't: same frames).
- [ ] CPU vs CPU for a round (V), up close: arms and legs in a scramble don't jerk or flip.
- [ ] Heavy against light, both ways round: the same.

## Caught, and the other leg swept (Fixlist #22)
- [ ] Catch a body kick or a push kick (tap the guard just as it lands), let go of the guard, press A or B: he goes down on his back, every time. Try both buttons.
- [ ] The same, but take your time: as long as you still hold his leg when you press, it should work. Does the time feel fair?
- [ ] The same while walking backwards: he should hop after you and still go down.
- [ ] Keep the guard held and press A or B: you get a body kick or a knee instead, no sweep. Is that confusing in a real fight?
- [ ] Look at the fall: your shin hits the leg he stands on, your hand lets the other one go, he falls back and gets up again. The message says CAUGHT AND SWEPT OFF HIS FEET, no count.
- [ ] Let the CPU catch your kicks: on Champion it should sweep you about every other time it catches one. Amateur does not catch kicks any more (#23).

## The walk to the corner (Fixlist #20)
- [ ] End of a round: the two men don't walk alike. One carries his hands higher, swings his arms more or takes longer steps than the other.
- [ ] Watch one man over several rounds: he is recognisably the same walker, but no two walks are quite the same.
- [ ] Kick one man's legs until the bar is mostly gone, then let the round end: he limps on his left leg. With a ruined body bar he holds his ribs.
- [ ] After a knockdown: the man who scored it walks a bit taller and looks over at the other one; the one who got up is a little more slumped, with less swing in his arms.
- [ ] In the corners: now and then one of them (never both at once) wipes his nose, rolls his shoulders or shakes out an arm. Hands are up again before the round starts.
- [ ] Feet never slide, nothing twitches, and the walk doesn't look like a comedy walk. Does it feel too hurried?

## Amateur for beginners (Fixlist #23)
- [ ] Give the pad to someone new, Amateur, no tips. They should win some fights, without it feeling like it lets them.
- [ ] Throw 20 body kicks and push kicks at it. "CAUGHT THE KICK" should never come up, and it should not check your leg kicks.
- [ ] Throw single jabs and crosses, also a few that miss. It should hit back now and then, not every time.
- [ ] Let it hit you a few times in a row. It should keep the same pace, not suddenly swarm you.
- [ ] Stand still. It should still walk up to you and hit you. Tell us if it looks asleep.
- [ ] Then play Prospect. Tell us if the jump is too big.

## Standing still means standing still, and new low kicks (Fixlist #54)
- [ ] Stand still and throw each punch, kick and push kick, one at a time. Your feet stay on the spot. The body still goes into it and comes back.
- [ ] Stand still and throw a jab, cross, hook, cross. The first ones land, then he is knocked out of reach. Does that feel right, or too short?
- [ ] The same holding forward: you go in after him.
- [ ] Walk forward and throw a push kick (LT + RB + A or B). You glide on through it and the foot goes along. Let the stick go as you press: it should still glide.
- [ ] Low kicks (A and B) from standing, walking in, circling both ways, and behind a jab and cross. The hip turns over, the arm swings down past the hip, the leg folds before it comes down.
- [ ] Six low kicks in a row: no two quite the same, none of them odd.
- [ ] Let him check one (tap low guard): the kick stops at the shin, nothing snaps.
- [ ] Watch two CPUs fight for a round. They no longer creep into each other while they punch. Do they stand too far apart now?
