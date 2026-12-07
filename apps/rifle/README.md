# Rifle range

A straight-pull rimfire at an outdoor range. `./run.sh rifle`; page on :8080.

## Handling

- **Trigger hand** (`trigger_hand`, default right): its wand's handle is the pistol grip, at the shared grip angle
  (`pistol_grip_deg`, controls tab; `PistolPose`) like every gun; the rifle frame's origin is that fist.
- **Front hand on the fore-end:** the barrel runs from the rear fist to the front palm and rolls with the pistol's top
  (`RifleFrame.two_hand`). `support` = `near` (default): the front palm within 12 cm of the fore-end holds it; it lets go
  by sliding back past the fore-end's rear end (towards the receiver) or losing tracking. `hold`: only while grip or
  trigger is held. One-handed, the rifle keeps its last pose relative to the rear wand (no jump) and sways
  (`sway_one` deg, two hands `sway_two`; a butt within 16 cm of the trigger-side shoulder sways 0.35 as much).
- **Bolt** (`action` = `bolt`): after a shot the case stays in until the front hand grabs the knob (grip or trigger
  within 9 cm), pulls it back 10 cm and lets go (it springs shut and feeds). `semi` cycles itself.
- **Reload:** front hand grabs at the magazine (under the receiver) for 0.6 s; an empty rifle says so under the
  magazine and on the board. New games, rounds and stages start with a full magazine. The board's `ammo 4+1` is
  magazine + chamber.
- **Sights:** fibre-optic irons (two green dots on the rear blade, red dot on the front post, dots in a row with the
  red one on the target), or `sights` = `scope` (`power` 2-8x). Both are zeroed at `zero_m` (default 50 m): the bore is
  tilted up by `RifleSim.zero_angle` so the bullet crosses the sight line there; nearer it hits a little low (sight
  height), further it drops.
- **Recoil:** the drawn rifle kicks 5 deg about the butt and 3 cm back; the ray was taken before. Haptics: 0.9 on the
  trigger hand, 0.6 on the supporting hand, ticks for bolt, dry fire and a hit landing.

## Ballistics

`sim.gd`: bullets fly in closed form (`muzzle_ms` 340 m/s, gravity, no drag), clays with linear drag; a tick only
asks where things are at its two ends, so 72, 90 and 144 Hz give the same hits (tests). At 340 m/s: 100 m takes
0.29 s and drops 42 cm; a 20 m/s crosser at 30 m needs ~1.8 m of lead. Hits: clays are spheres (5.5 cm +
`clay_margin`), plates discs and the runner an oval board, met where the bullet crosses their plane. A miss is told
about the target the shot was aimed at (nearest the line of fire): a ring where it passed and "0.8 m behind" or
"0.3 m low".

## Sound

`sound.gd` synthesises every sound at load (no samples to license): filtered noise bursts for the shot crack, bolt
clack, dry click, dust and splash, decaying inharmonic modes for steel plates and the START gong, a crack and chips
for clays, a knock for the runner. Each plays from where it happens (AudioStreamPlayer3D, inverse-distance), and
sounds from downrange start when the bullet lands plus distance / 343 m/s, so a 100 m plate rings ~0.6 s after the
shot. `volume` setting (look group), 0 mutes.

## Rounds

Five stages, each a real discipline: steel plates out to ~100 m (hold over), a running target crossing a rail at 45 m
(double points in the white ring), going-away clays from the trap house, crossing clays from the high houses, and
springing teal from the reeds. Hold both triggers (GameFlow) or shoot the START gong to begin. Hit at least half and the next round is a level up:
faster targets, further plates, doubles. `test_rifle` has a perfect shooter clear levels 1, 3 and 6.

## Scope

A second camera renders down the scope axis at the field of view divided by the power, into a square viewport
(384/512/768 px by `quality`); the ocular samples it by each eye's ray (`EYE_OFFSET`), as an image at infinity
behaves, so picture and reticle hold still as the head moves and only the exit pupil vignettes. It renders only while
an eye is within 30 cm of the ocular and looking along it.

## Files

`sim.gd` (pure ballistics), `frame.gd` (rifle frame and part positions), `action.gd` (magazine, chamber, bolt),
`world.gd` (stages, targets, bullets, score; no nodes), `rifle.gd` (app: input, handling, board, routes), `gun.gd`
(drawn rifle and scope), `view.gd` (targets, tracers, feedback), `scenery.gd`, `fx.gd`, `look.gd` (materials; CC0 Poly
Haven scans in `textures.json`, `tools/fetch_textures.py`), `atmosphere.gd` (sky photo, sun, fog, `quality`),
`sound.gd`, `cues.gd` (puppet).

Routes: `/shoot?yaw=&pitch=` (from the eye at the stand), `/aim` (a perfect shot at the first live target),
`/act?key=game&v=start+round|new+game|auto+shot`, `/state`.
