# Vehicle files

One JSON file per base vehicle variant in `assets/vehicles/<id>.json` (id = file stem, e.g. `ducato-l3h2`). The van
app lists them in its `vehicle` setting and builds the shell from the chosen one. `vehicles.gd` checks every file
against the required fields below (`test_vehicles.gd` runs it on all of them).

## Frame and units

- Metres, kilograms, litres. Plain numbers; where a value is unknown, leave the key out (optional fields) rather
  than guess silently. A guess is fine if `sources` says so.
- x: 0 where the manufacturer's load length starts (the cab partition / B-pillar line behind the front seats),
  +x rearward. The cab is at negative x.
- y: 0 on top of the bare load floor (steel or factory floor, before any build-up), up.
- z: 0 on the centreline, +z toward the sliding-door side (the kerb side of a right-hand-traffic van).

## Required

| key | meaning |
|---|---|
| `name` | display name, e.g. "Fiat Ducato L3H2 (3450 mm wheelbase, H2 roof)" |
| `class` | `large van`, `mid van` or `car` |
| `twins` | badge-engineered equivalents with the same body, e.g. `["Citroën Jumper L3H2", "Peugeot Boxer L3H2"]` |
| `floor_length` | load length at floor level, x=0 to the inside of the rear doors |
| `cross_section` | `[{y, half_width}]` of the bare interior (inside the steel or factory trim) at mid-load-space, y ascending from 0, ending at the roof centre with `half_width` 0. Several points up the wall and around the roof shoulder: the walls taper |
| `exterior` | `body_width` (without mirrors), `roof_above_floor` (outer roof top above y=0), `end_thickness` (rear door / windscreen header depth) |
| `wheel_arches` | `x_front`, `x_rear`, `height` (top above floor), `intrusion` (how far in from the wall at floor level: (max width - width between arches) / 2) |
| `sliding_door` | the side load door opening: `x_front`, `x_rear` (clear opening), `head_height` (above floor), `kind` (`sliding` or `hinged`), `both_sides` (bool, if a second one is available/fitted) |
| `rear_doors` | `opening_width`, `opening_height`, `kind` (`barn` or `tailgate`) |
| `weights` | `gvw`, `kerb`, `payload` (kg; the variant's common GVW rating; note other ratings in `sources`) |
| `cab` | see below |
| `sources` | `{"<dotted key>": {"src": "document, page, URL", "confidence": 0..1}}`; one entry per value or group. `src` says whether it is a body-builder guide, a brochure, a third-party measurement or an estimate |
| `guessed` | list of what is estimated rather than sourced |

### cab (required, used to draw the cab and chassis)

All in the same frame (cab at negative x, y from the load floor, so below-floor parts are negative).

| key | meaning |
|---|---|
| `overall` | `length`, `wheelbase`, `front_overhang`, `rear_overhang`, `height`, `width_body` |
| `axles_x` | `front`, `rear` (x of the axle centres) |
| `track` | `front`, `rear` |
| `floor_height_above_ground` | `{"value": m}` load floor (y=0) above ground, unladen |
| `windscreen` | `base` [x, y] and `top` [x, y] in side view; `top[1]` is the cab roof height above the load floor |
| `profile_side_xy` | `front_fascia_bottom`, `front_fascia_top_grille`, `bonnet_leading_edge`: `{x, y}` each |
| `front_door` | `front_edge_x_at_belt`, `rear_edge_x` |
| `dashboard` | `rear_face_x`, `top_y` |
| `steering_wheel_hub` | `x`, `y` |
| `driver_seat` | `cushion_front_x`, `backrest_bottom_x`, `cushion_top_y`, `backrest_top` [x, y] at the rearmost position |

## Optional (record whatever a source gives)

| key | meaning |
|---|---|
| `floor_length_at_belt` | load length at belt-line height (usually shorter: the cab partition leans back or the rear doors taper) |
| `load_volume` | m³, manufacturer figure |
| `wheel_arches` extras | `x_centre`, `length`, `top_radius` |
| `sliding_door` extras | `sill_height`, `outline_x_rear` |
| `rear_doors` extras | `sill_height`, `opening_angle_deg` (e.g. `[180, 270]`), `load_sill_above_ground` |
| `ribs` | `[{x, width, kind, side}]` wall pillars and stiffeners (`kind`: B, C, D, intermediate) |
| `roof_bows` | `[{x}]` |
| `horizontal_rails` | `[{name, y}]` belt rail, roof-frame rail |
| `tie_downs` | `[{x, z, y}]` load lashing points |
| `windows` | `[{name, side, x_front, x_rear, y_bottom, y_top}]` factory window options and their cut-outs |
| `fuel` | `tank_litres`, `filler_side`, `filler_x`, `tank_x_front`, `tank_x_rear`, `tank_side` |
| `spare_wheel` | `location` (e.g. "under the rear floor"), `x` |
| `battery` | `location` (e.g. "under the driver's seat floor") |
| `floor_ribs`, `notes` | free text |
| `measured` | `{"<dotted key>": true}` when tape-measured in a real van |

Confidence: 0.9+ printed dimension in a body-builder guide or official drawing; 0.7-0.85 manufacturer brochure or
spec sheet, or scaled off an official drawing; 0.5-0.65 third-party measurement (converter, forum with photos);
below 0.5 estimate.
