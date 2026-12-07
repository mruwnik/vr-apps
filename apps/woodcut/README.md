# woodcut

Fell a marked tree with an axe, then split the rounds. Standing, 2 x 1.5 m; the tree is 1 m ahead, the flag marks where it should fall.

- One trigger: hatchet (0.6 kg, handle 0.5 m along the wand's -Z). Both triggers: felling axe (1.5 kg), handle through both rings, head 0.9 m past the rear ring.
- Cut a flat notch and a 45 degree roof on the flag side, then a flat back cut opposite and 5 cm above the notch floor. Depth per swing grows with energy and with how well the blade plane matches the existing kerf; hits more than 25 degrees off glance.
- The whole axe collides, not just the edge: a strike bites only as far as every point of the drawn head and haft stays out of the wood. Each strike removes a wedge as steep as the head's cheeks behind the edge, along the edge's span; a kerf is the union of its wedges. Whatever a strike has left once the edge stops (all of it on a jam, half on a misaligned hit) knocks off the wood the head and haft meet just deeper, so any persistent chopping deepens the cut, and the notch comes out as wide as the wood removed. Chopping across the trunk is quicker than hammering one spot. After a bite the drawn axe stays in the cut until the hands pull back.
- The tree falls when notch plus back cut reach 0.8 of the diameter and the hinge is under 3 cm. Score: swings, bearing error, time. Then ten rounds: vertical hit along the grain line, within 3 cm of the centre, at 60 J or more.
- Page: settings (tree size: small/medium/large trunk radius 0.12/0.15/0.25 m; medium fells in about 30-70 swings, large in 80-180), new tree, axe grip calibration (records the lead wand's roll at the next impact; user://axe.json). Headless routes: `/newtree?bearing=&radius=` (radius for that tree only), `/swing?from=&to=&ms=&edge=` (impact); `/state` has the score under "app".
- Board (beyond the tree, left, clear of both fall sides): how to fell until the first hit, then progress; after the
  fall the error from the flag in plain words ("felled 8° off the flag: on the mark", within 10° / close within 25°);
  when done swings, time and this size's fewest swings (Best.least, user://woodcut_swings.json), also on the results
  board above the prompt with kcal and time. White text on the shared dark plate, the how-to broken into short lines.
- Puppet: `/puppet?on=1` plays a competent woodcutter (`cues.gd`).

## Look

- Every kerf is cut (CSG) out of the trunk as exactly the wood the game removed: a wedge section at every 1 cm sample of its floor (test_look: drawn notches are the kerfs). When the tree falls the trunk parts at the notch floor, where the fall pivots, into log and stump.
- `wood.gdshader` draws all wood from its distance to the log's axis: scanned bark (bark_brown_02) outside, a dark bark cross-section, then pale sapwood and heartwood with growth rings, so cut faces show end grain without UVs. Around each kerf mouth the bark is torn off (wider as it deepens), the cut darkens toward its floor and flashes on a fresh bite.
- Chips and bark flakes fly from the cut by hit energy (a fresh kerf throws mostly bark), land on the litter or the block and lie 45 s. Splits and slabs tip off the block split face up.
- Orange forester's paint at 1.4 m: a band from the side facing the wearer round to the flag's side, arrowheads along
  it, so the fall direction is in view though the flag is off to the side.
- The axe: dark forged head lofted from poll to bit, a polished bevel and a bright line on the edge, which is exactly the gameplay edge (`WoodcutAxe.bit_local` +- `EDGE_HALF_M`, test_look).
- Guide (`guide` setting): a faint line where the blade's plane meets the bark near the bit, green when a swing in that plane would continue a kerf.
- `quality` low/medium/high: MSAA, shadow splits, chip count, glow. Effects and the axe are warmed at load. `background` defaults to the forest clearing photo; the litter patch (leaves_forest_ground) fades into it.
