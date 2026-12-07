# van

A panel van (Sprinter L2H2 by default, or another base vehicle) and its camper conversion at 1:1, for trying out layouts
before building them. Everything can be toggled and sized; overlaps and wall clashes are reported, never
prevented: on the board by the cab (live, biggest first), as red edges round the pieces, and in the status. Pieces are
checked against the shell by their CAD outline, with 1.5 cm slack for the body figures' precision. Reference app of the framework.

- Body: one file per base vehicle in `assets/vehicles/` (schema and frame in `vehicles.md`, checked by
  `vehicles.gd`), picked by the `vehicle` setting (vehicle tab); switching rebuilds the shell and keeps the layout,
  so what no longer fits shows up in the clashes. `walls.gd`, `body_doors.gd`, `chassis.gd`, `seats.gd`. Left- or
  right-hand drive (`layout` mirrors the interior).
- Furniture: `assets/van_furniture.glb` pieces (`fitout.gd`) plus the bed, kitchen, board and pull-outs drawn in
  code (`bed.gd`, `kitchen.gd`, `board.gd`, `pulls.gd`); `handles.gd` and `grabbers.gd` resize and open them by hand
  (a held knob shows the size it sets).
- Look: `materials.gd`, `themes.gd`, shaders; photo textures from `textures.json` (`tools/fetch_textures.py`),
  generated ones in `assets/textures/` (`tools/van_textures.py`); `scenery.gd` and the shared photo backgrounds outside.
- Dogs (`dog.gd`, `dogs.gd`): two that wander, curl up, and react to the wearer; `/dogs` for their state.
- Moving: either pad steps `slide_step` m the way it is pressed relative to the head (0 = glide); stations
  (kitchen, aisle, bed edge, rear doors) on the page and the HUD.
