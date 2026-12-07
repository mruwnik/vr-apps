# van

A high-roof long-wheelbase panel van (Sprinter L2H2) and its camper conversion at 1:1, for trying out layouts
before building them. Everything can be toggled and sized; overlaps and wall clashes are reported in the status,
never prevented. Reference app of the framework.

- Body: `assets/sprinter-l2h2.json` (frame: +x rearward from the B-pillar line, y up from the floor rib crest,
  +z toward the sliding door); `walls.gd`, `body_doors.gd`, `chassis.gd`, `seats.gd`. Left- or right-hand drive
  (`layout` mirrors the interior).
- Furniture: `assets/van_furniture.glb` pieces (`fitout.gd`) plus the bed, kitchen, board and pull-outs drawn in
  code (`bed.gd`, `kitchen.gd`, `board.gd`, `pulls.gd`); `handles.gd` and `grabbers.gd` resize and open them by hand.
- Look: `materials.gd`, `themes.gd`, shaders; photo textures from `textures.json` (`tools/fetch_textures.py`),
  generated ones in `assets/textures/` (`tools/van_textures.py`); `scenery.gd` and the shared photo backgrounds outside.
- Dogs (`dog.gd`, `dogs.gd`): two that wander, curl up, and react to the wearer; `/dogs` for their state.
- Moving: either pad steps `slide_step` m the way it is pressed relative to the head (0 = glide); stations
  (kitchen, aisle, bed edge, rear doors) on the page and the HUD.
