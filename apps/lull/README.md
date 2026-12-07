# Lull

Time moves only as fast as you do. Standing still, the world all but stops; move your head or swing your arms and
it runs up to real time. Ink figures with glowing eyes and ember cracks walk in, aim and shoot or swing; you take weapons off the
table, cut, club, stab, shoot, throw, lean out of the way of shots or knock them aside.
`./run.sh lull`; panel on :8080.

Controls: trigger grabs what is within 12 cm of the palm (an enemy's weapon too: it comes out of its hand, and the
enemy staggers and has nothing left to attack with), or fires a held gun (any time, `fire_cooldown_s` apart in
real time; an empty magazine refills after `reload_s`, 1 s real time). Aim assist: a shot whose ray passes within
`aim_assist_deg` (2.5°) of a body goes to where that body will be when the round arrives. A pistol (`"hold": "pistol"`) sits where common's PistolPose puts it: the wand's handle is
its grip and the barrel stands at `pistol_grip_deg` (controls tab, shared) to it; other weapons hang off the aim pose. Grip (squeeze) lets go: the weapon leaves at the fastest velocity
its centre of mass had in the last 0.1 s of real time (the hand's turn included, so a wrist flick throws a club's
head), times `throw_gain` (1.5). It then flies on the game clock: at full time as fast as it was thrown, slowing
with the clock when you stand still, but while it is in the air the clock runs at least `throw_floor` (0.3; 0 = off). A thrown weapon is itself a hit. Spears are held like javelins (shaft along the
hand, the grip a third of the way back from the centre of mass to the butt), fly point first and stick in walls and
bodies when they arrive point-on hard enough. Score: a kill is worth 100 × style (shot 1, melee 1.5, thrown 2,
severed ×1.5) × (1 + damage / 20, at most 3); a shot or throw that touches no enemy costs 25, but the score never
goes below 0. A miss never ends the level; only death or a clear does, and the board shows
the score, kills and misses. Death holds 0.6 s, then a wipe names the blow and its side ("shot from behind", "struck
from the left", "from above"), and the scene restarts. A safety net: from the third death in a row in one scene,
each further death makes its enemies aim and wind up 1.3x slower (at most 2.5x), until a clear or another scene; after a clear both triggers held (GameFlow) play again, and
after First Light they start the campaign. An enemy taking aim out of view (more than 60 degrees off where you face, or high above) plays the shared Sfx
"threat" ping from where it stands. A how-to card stands right of the board until the first kill (HUD toggle). No locomotion: you move in the room.

## Engine

- `clock.gd` (`LullClock`): speed = max(head m/s, hand m/s × `hand_weight`); scale = min + (max − min) ×
  clamp((speed − deadzone) / (full_speed − deadzone))^gamma, smoothed with `rise_s` up and `fall_s` down. A clock of
  its own, not `Engine.time_scale`: rig, hands, HUD and puppet keep real time.
- `world.gd` (`LullWorld`): all rules, no nodes; `step(sim_dt, real_dt)`. Enemies, shots, thrown things, ragdolls
  and shards move on `sim_dt`; the hands and held weapons on `real_dt`, so a held blade still cuts and still knocks a
  frozen shot aside.
- `body.gd` (`LullBody`): a body from data. Alive: rest pose, gait swings, the arm straightened at a target. Dead: a
  position-based ragdoll (gravity, bone and brace lengths, floor and obstacles, friction) on the same points.
  Severing gives the cut part's joint point a twin, so the part and everything beyond it come away.
- `geom.gd`: rotated boxes, capsule gaps, swept capsules (sampled at a quarter of the combined radius, bisected).
- `catalog.gd`, `level.gd`, `check.gd`: data loading and validation. `cues.gd` is the headless player.
- `view.gd` draws, `figure.gd` an enemy from its body data (ink capsules exactly on the hit capsules, a glowing outline,
  eyes on the part carrying `eyes`, ember cracks that spread as health drops, molten faces on a cut limb and its
  stump), `fx.gd` hit effects on the game clock (blocked: cool sparks and ward ring; hurt: flash, sparks, ink spray
  that splats on the floor; kill: bigger, plus chunks and rising ash; all scaled by sqrt(energy / ENERGY_FULL)).
  As time stops the world drains to cool grey (global shader uniform `lull_slow`, project.godot) and the dust in the
  air (`lull_now`, game time) stops. Setting `quality` (low/medium/high): particle counts, lights, cracks, dust, MSAA,
  shadow splits. `/lull/look?t=0.25&drain=1` stages a struck lineup for `/snap` (set `time_min` 0 to freeze it).

Time display: the world drains of colour as time slows (saturation 0.08 when still, `desaturate`), and a meter on
the left wrist (`meter`) shows the time scale as a bar and a percentage.

Hits: every contact of a weapon volume or bullet with a body part has energy ½ m v², m the weapon's `mass` (a
bullet's `round_mass`), v its velocity relative to the part (held weapons in real time, the part's game-time velocity
scaled to real; thrown weapons and bullets both in game time). Below the AI's `shield` for that class (blunt, edge,
point, bullet) it is blocked; otherwise damage = energy × the volume's (or gun's) `damage` × the part's `damage`,
taken from `health`. A hurt that does not kill staggers the enemy (0.4 s). An edge that does damage to a `sever`
part cuts it off and kills. A point counts only moving within ~45° of where it points (a thrust), unless thrown.
Shots hit whatever body they meet first, other enemies included. The player dies to any shot or swing (head sphere
0.11 m, torso capsule 0.25-0.8 m below the head). A shot touching a held weapon is reflected off it and becomes the
player's; a swinging enemy's weapon touching a held weapon is parried. Hand moves faster than 25 m/s are tracking
jumps and hit nothing. Obstacles with `hp` take a hit at `shield` J or more.

Haptics: a hit pulses the hand that dealt it, amplitude energy / 20 J (at least 0.15).

### Events (for the view and feedback)

`world.events` lists one physics frame's events (dictionaries with `kind`); `lull.gd` hands them to `view.sync` and
clears them. `hit`: `id` (enemy), `part`, `class` (blunt/edge/point/bullet), `energy` (J), `damage`, `blocked`,
`killed`, `severed`, `at` (contact point), `normal` (unit, out of the part toward the weapon), `by` ("player" or the
shooter's id), `side` (the hand, for held weapons), `weapon`, `thrown`. Others: `kill`, `sever`, `shatter`, `crack`,
`spark`, `deflect`, `parry`, `shot`, `swing`, `grab`, `throw` (`speed`), `land`, `stick` (`at`, `id` or −1), `reload`, `score` (`points`, `why`: kill/shot/throw, `score`), `spawn`, `wave`, `dead`, `clear`.
Enemies carry `health`, `max_health` and `state` (walk, aim, swing, cool, stagger, dead).

## Data

`data/` holds what levels name, `levels/` the levels. All JSON: Godot parses it natively (no importer, no addon),
it diffs and hand-edits well, Python tools can read it, and it carries no engine types, so a level file outlives
refactors. The cost is no comments and no schema in the file itself; `LullLevel.validate` and
`LullCatalog.validate` cover that, naming every bad field by path (`waves[1].trigger.wave: nope is not one of ...`).
A level that fails validation is not loaded (the error is in app.log). Check files by hand with
`godot --headless --xr-mode off --path apps -s lull/validate.gd` (all levels) or `... -- levels/x.json`.

Coordinates: metres, y up, the player faces −Z at yaw 0; yaw in degrees, counter-clockwise seen from above.

### `data/kinds.json`: obstacle kinds

`{"<kind>": {"blocks": [...], "hp": n, "pierce": bool, "look": {"style", "color"}}}`

- `blocks`, any of: `move` (enemies walk round it, ragdolls and dropped weapons rest on it), `shots` (bullets and
  thrown weapons stop at it), `sight` (enemies cannot see through it). The player is never blocked: you move
  physically.
- `hp`: hits to break (a shot, a thrown weapon or a held one with at least `shield` J, default 1, each 1). Absent =
  unbreakable.
- `pierce`: a shot that breaks it flies on.
- `look.style`: `block`, `slats`, `foliage`, `field`, `crate`, `glass` (view.gd).

Shipped: `solid` (all three), `fence` (move only: see and shoot through the slats), `hedge` (move and sight: shots
go through leaves), `ward` (shots only: a field people walk through), `crate` (all, 3 hp), `glass` (move and
shots, 1 hp, pierce: see through, a shot shatters it and flies on). A new kind is a new entry; only a new `blocks`
flag or look style needs code.

### `data/weapons.json`

`{"<weapon>": {"mass": kg, "hold": "pistol", "grip": [x,y,z], "flight": {"weathervane": 1/s}, "volumes": [{"a": [x,y,z], "b": [x,y,z], "r": m, "hit": "blunt"|"edge"|"point",
"damage": factor, "look": name}], "gun": {"muzzle": [x,y,z], "rounds": n, "speed": m/s, "r": m, "round_mass": kg,
"damage": factor}}}`

The weapon's frame is the hand's aim pose: origin at the wand's ring, −Z where the wand points, the handle back along
+Z (the palm is at (0, −0.03, 0.1)). Each volume is a capsule hit box with its own hit class and damage factor, so a
spear is a weak blunt shaft with a strong point. `grip`, if given, is the weapon's own point that sits in the palm
(the shaft along −Z): a javelin hold. `flight` turns the weapon's −Z into its velocity on release and keeps it there
in flight at `weathervane` per second; a thrown point volume stabs only when it arrives within ~45° of its axis, and
then sticks (in a body it moves with the part). `gun` makes it fire (trigger) from `muzzle` along −Z; the muzzle
must sit on the bore, x = y = 0 (tested). `"hold": "pistol"`: the frame is PistolPose's (origin the rear of the
bore, −Z the barrel, +Y the top); the pistol's handle volume is placed for the default 108°. `look`: `wood`, `steel`, `grip`, `metal`, `clay`.

### `data/ai.json`

`{"<ai>": {"attack": "shoot"|"swing", "walk": m/s, "keep": m, "aim_s": s, "swing_s": s, "cooldown_s": s,
"health": h, "shield": {"blunt": J, "edge": J, "point": J, "bullet": J}}}`

Walk toward the player (round the first `move` blocker, by its corners) until within `keep` with a clear line
(`sight` and, for shooters, `shots`); raise the arm over `aim_s`; then fire one shot at the head, or swing the
weapon through 150° over `swing_s`; rest `cooldown_s`. Any number can be overridden per spawn (not `shield`).

### `data/bodies/<body>.json`

- `points`: `{"name": [x,y,z]}`, the rest pose standing at the origin facing −Z.
- `parts`: `[{"name", "a", "b", "r", "sever", "damage"}]`, capsule hit boxes from point `a` (the joint toward the
  trunk) to `b`. `sever`: an edge cuts it off at `a`, with every part hanging from it. `damage`: multiplier
  (human: head 2.5, chest 1.2, belly 1, thighs 0.8, upper arms 0.7, forearms and shins 0.6).
- `braces`: point pairs held at their rest distance (keeps the trunk rigid in the ragdoll). Trunk points only: a
  brace may not touch a point a severable part carries away.
- `gait`: `{"stride": m per cycle, "swings": [{"pivot", "points", "deg", "phase"}]}`: walking turns `points` about
  `pivot` by ±`deg`, `phase` degrees into the cycle.
- `arm`: `{"pivot", "points"}`: the chain aimed at the target; the weapon sits on its last point.
- `eyes`: the point enemies see from. `radius`: walking clearance. `look`: `{"body", "joint"}` colours.

A quadruped is another file: tests drive a four-legged body through the same code.

### `levels/<level>.json`

```
{
  "format": "lull-level/1",
  "name": "First Light",
  "floor": {"size": [w, d]},
  "player": {"at": [x, z], "yaw": deg},
  "obstacles": [{"kind": "glass", "at": [x, y, z], "size": [w, h, d], "yaw": deg, "id": "optional"}],
  "items": [{"weapon": "pistol", "at": [x, y, z], "yaw": deg}],
  "waves": [{"id": "first", "trigger": {...}, "delay": s, "spawns": [
    {"body": "human", "ai": "gunner", "weapon": "pistol", "at": [x, z], "yaw": deg, "keep": 6.0}
  ], "items": [{"weapon": "pistol", "at": [x, y, z]}]}]
}
```

- Obstacles are boxes; `at` is the centre of the bottom face. Items rest where placed (on a table, say).
- `player.at` is where the room's floor point under the wearer goes (recenter). `board` (optional, [x, y, z]): where
  the score board stands, for scenes whose walls would hide the default spot; `card` the same for the how-to card.
  `lights` (optional, an obstacle id): lit on the campaign's last clear. `gunless` (optional, true): this scene
  deliberately has enemies that hold back (`keep` over 1.2 m, or standing on a ledge) with no gun in reach; without
  it, test_level fails such a level (`LullLevel.gun_in_reach`) unless a gun lies within 1.3 m of the start or a gunner
  on the floor comes within 1.2 m (close enough to take its gun). the wearer's rule: early scenes always leave a gun to hand.
- Triggers: `{"on": "start"}`, `{"on": "time", "t": s}` (game time since load), `{"on": "cleared", "wave": id}`
  (spawned and all dead), `{"on": "zone", "at": [x,y,z], "size": [w,h,d]}` (the head inside that box),
  `{"on": "broken", "obstacle": id}` (that obstacle's `id` is broken: glass shatters, someone comes through),
  `{"on": "any", "of": [triggers]}`. `delay` is game time from the trigger to the spawn. A wave that waits on itself
  through `cleared` is an error. A wave's `items` (optional) appear when it spawns; they count for the gun rule.
- Spawn fields beyond body/ai/weapon/at/yaw override the AI preset. A shooting AI needs a weapon with a `gun`.
  `at` is [x, z] on the floor or [x, y, z] standing at height y (on a ledge or gallery; walking keeps that height, and
  give it a large `keep` so it stays up there). `state` (`aim`, `swing`, `cool`; default `walk`) starts it mid-action,
  with `state_s` game seconds of it left (default the AI's time for it): a gunner already aiming, a brawler winding up.
- Obstacles block walking only where they overlap a standing body (its feet to 1.8 m up): roofs, lintels and the
  ledge underfoot do not.
- The level is clear when every wave has spawned and every enemy is down; it is lost when the player is hit.

`first_light.json` uses every kind and weapon: a table with pistol, blade, club, spear and brick; a gunner behind
glass and a blade brawler round the fence; then a club brawler from behind the hedge and a gunner beyond the ward;
then (on stepping back half a metre, or when that wave is down) a last gunner and a spear brawler.

### Campaigns: `campaigns/<name>.json`

```
{"format": "lull-campaign/1", "name": "Ember Hour",
 "scenes": [{"level": "lift", "line": "Dusk has stopped. So has the lift."}, ...],
 "outro": "Night falls, at last."}
```

Each `level` is a level file in `campaigns/<name>/`. Play: the HUD/page "play" buttons (the campaign from its first
scene, any scene once unlocked, going on from there, or "free play" back to the `level` setting). A scene opens with an ink wipe (`veil.gd`, head-locked, no
camera motion) carrying its `line`, the scene loading and the player recentred on its start while the view is
covered (0.5 s in, 0.8 s held, 0.5 s out). A clear waits 0.8 s, then wipes to the next scene; the last clear wipes to
`outro` and the board shows each scene's score, deaths and best, and the total (both triggers held: the campaign again).
A death restarts the scene after its wipe (in free play too). Unlocks and bests are saved in
`user://lull_progress.json`. `campaign.gd` (`LullCampaign`) holds the run; `test_campaign.gd` checks every scene:
valid, the start clear, the items in reach, every enemy finds its way to the player standing at the start, and the
scene clears.

Ember Hour: dusk has stopped over the city, and you carry the last ember to the beacon on the sea wall. Between Floors
(a lift, unarmed, a gunner slow to aim in the doorway: take his gun; the how-to card inside the lift says how), The
Last Tram (the aisle, blade and club, then the platform gunner through the open doors, then one from behind), The
Glasshouse (gunners beyond the glass; a pane that breaks lets a brawler in; hedges), Over the Roofs (spears and bricks
across a railed gap, a pistol landing on the parapet 6 s in, a lamp ward to step behind), The Bell Tower (gunners on the gallery behind and above, brawlers through the door behind), The Press Hall
(a brawler winding up beside you at the start, paper bales that break), The Beacon (glass all round, everything,
gunners on the lamp gallery; the last clear lights the lamp, and the score table stands ahead above the restart prompt).

## Routes and headless play

`/state` (time scale, wave, held weapons under "app"), `/act?key=game&v=restart`, `/settings?key=value`,
`/lull/do?grab=right|fire=left|release=right|kill=<enemy index>`, `/act?key=play&v=<campaign or scene>`.
`/puppet?on=1` plays it (`cues.gd`, right hand): takes a gun off the table or out of an enemy's hand, else the weapon
that suits the nearest enemy; shoots, swings across a close one, throws at a far one; holds still while a gunner is
about to fire or a shot is on its way (so time crawls) and leans slowly out of the shot's line. Test instances: `VR_HTTP_PORT=<port> ./run.sh lull --xr-mode off`.
