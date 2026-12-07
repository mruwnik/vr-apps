# Archery physics

Pure GDScript, no scene nodes: `ArcheryPhysics` (static funcs), `Bows` and `Arrows` (catalogues returning
Dictionaries). SI inside; archer's units are kept beside SI in the dicts (`peak_lb`/`peak_n`, `mass_gr`/`mass_kg`).
1 lb = 4.448222 N, 1 in = 0.0254 m, 1 gr = 64.79891 mg, 1 fps = 0.3048 m/s.

**Bow.** `L = draw - brace` (power stroke), `u = x/L`, `W` = peak force. Force-draw curves:
longbow `W·u(1+0.15u⁴)/1.15`, recurve `W·u^0.8`, horsebow `W·u^0.7`, compound ramp to W at u=0.35,
plateau to 0.85, linear drop to `0.25·W` (75 % let-off) at u=1, with a wall at L. Draw is clamped to
`max_draw` (32" for non-compounds), so force and stored energy stop growing there. `E(x)` is a 200-step trapezoid of F.

**Virtual mass.** `KE = E·m/(m+m_v)`, `v0 = sqrt(2·KE/m)`. `m_v` is the bow's moving mass; light arrows get less of E.
The spec's m_v gave recurve 178.9 fps and longbow 158.7 fps, below the target ranges, so they are tuned:

| case (full nominal draw)     | E (J) | m_v spec -> used | v0 spec  | v0 used   | target  |
|------------------------------|-------|------------------|----------|-----------|---------|
| recurve 50 lb, 28", 450 gr   | 61.2  | 12 -> 5 g        | 178.9 fps| 196.4 fps | 190-215 |
| longbow 50 lb, 28", 500 gr   | 55.4  | 15 -> 10 g       | 158.7 fps| 167.8 fps | 160-185 |
| compound 70 lb, 30", 350 gr  | 139.8 | 5 g (unchanged)  | 329.8 fps| 329.8 fps| 310-340 |
| compound hold at full draw   |       |                  | 0.25 W   | 0.25 W    | < 0.35 W|

Horsebow keeps 10 g (no sanity case covers it).

**Drag.** `F = -½ρ|v_rel|·Cd·A·v_rel`, ρ = 1.2, `A = π(d/2)²` of the shaft, Cd includes fletching, `v_rel = v - wind`.
Check: carbon_target at 70 m/s decelerates 5.54 m/s². Gravity 9.81 on -Y. RK4 with fixed `DT = 1/900 s`;
state is `{pos, vel, t}`. `fly()` runs until `until(state)` is true or 60 s; `landing()` interpolates the y=0 crossing.
Halving dt moves a ~70 m landing by under 1 mm (tested).

**Wind.** `wind_vector(speed, from_deg)`: meteorological "from" bearing, 0 = from -Z (blows toward +Z),
90 = from +X (blows toward -X). `ArcheryPhysics.Wind` adds an Ornstein-Uhlenbeck gust on top of `mean`:
sigma = `gust_ratio·|mean|` (0.25), tau = 2 s, per component; `gust_ratio = 0` disables it. Measured gust rms 2.48 vs sigma 2.5.

**Scoring.** Ten equal rings of width `face/20`; `score = max(0, 10 - floor(r/(face/20)))`; X is `r < face/40`.
`face_for_distance`: 122 cm from 70 m, 80 cm from 30 m, else 40 cm. Target constants (centre 1.3 m, butt 1.3 m x 0.1 m) live in `ArcheryPhysics`.

Tests: `godot --headless --path . -s common/test_runner.gd` (run `godot --headless --path . --import` once first so `class_name`s resolve).

**Sessions** (`session.gd`). Ends of 6 arrows at the chosen butt (`target_m`, 18 m by default for a first session, pad left/right in VR, marked over the
butt), `ends` per session (6). Arrows at another butt or the ground count 0; the board says where a miss passed the
chosen butt ("1.2 m left, 0.4 m low of the 70 m butt", `lane.gd` `miss_words`) or how far short it fell. A finished
session shows its total, ends and arrows, with the kcal and time, on the results board above the prompt (`Results.finish_lines`); its total is the best for its distance and length (`user://archery_best.json`)
if it beats it; both triggers held (GameFlow) start another. Bow, arrow, wind and the last shot's physics are on the page, not the board.

**Grip** (`user://grip.json`). Pad down (or the page's grip action) arms a fit: hold the bow upright, aim at the 18 m
gold and loose; the sign down the lane says what to do and how far the fit turned the bow. Without grip.json the board
suggests it.
