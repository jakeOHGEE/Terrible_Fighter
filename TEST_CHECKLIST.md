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
