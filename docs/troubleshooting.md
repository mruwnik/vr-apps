# Troubleshooting

## Rules of thumb

- Root steps (installing packages, udev rules) are the only ones that need sudo; nothing in the repo runs it.
- Monado has no hotplug: headset, base stations and controllers must be on before monado.sh starts.
- Keep VP2_DEFAULT_BRIGHTNESS well below 1.0; the headset overheats at full brightness. 0.25 is comfortable.
- VP2_RESOLUTION unset = 3680x1836@90. Levels 0..5; raise only once the default works.
- "Authorization required" / "Could not open X display" in monado.log or app.log: KDE writes a new $XDG_RUNTIME_DIR/xauth_* per login; env.sh now resolves the newest one, so just ./restart.sh --full.
- If Monado complains about vkAcquireXlibDisplayEXT, set XRT_COMPOSITOR_FORCE_WAYLAND_DIRECT=1 in monado.sh.

## Local patches

See `patches/README.md`.

## Failure map

The tracking chain, six joints. A fault at joint N shows up as a symptom at every later joint, so start at the
lowest joint whose instrument is wrong.

1. **Base stations -> libsurvive.** Solves station poses from the headset's and wands' light samples.
   State: `~/.config/libsurvive/config.json` (almost-JSON; `lighthouseN` blocks with `pose` [x,y,z,qw,qx,qy,qz], `floor-offset`, `globalscenesolver`).
   Calibration is frozen (`"globalscenesolver":"0"`), set after a clean `survive-cli --force-calibrate` with the wands OFF
   (a wand's junk scenes dragged lighthouse1 metres off). If a station moves, recalibrate wands-off, then re-freeze.
   Instrument: `survive-cli --v 10` (per-object solve quality; depth variance in the hundreds = garbage), `--v 100` (packet drops).
   Patched bug: wands send metadata marker 0x40, stock libsurvive drops it ("Unknown metadata marker in v2 (d1 40)") and wand
   tracking dies. See `patches/README.md`.
2. **libsurvive -> Monado survive driver.** Remaps to OpenXR: (x,y,z) -> (x, z - floor-offset, -y), orientation rotated -90 deg about X.
   Only tracked objects get floor-offset subtracted, raw station poses in config.json do not. No hotplug: headset, stations and
   wands on before `monado.sh`. State: `monado.log` (libsurvive hex flood filtered by monado.sh).
   Instrument: `grep -a -E "^\s+(head|left|right):" monado.log`; `restart.sh` prints it.
3. **Monado -> OpenXR interaction profiles.** Wands are `/interaction_profiles/htc/vive_controller`. A client that does not bind
   a profile the runtime offers gets no pose (active=false). State: runtime side, nothing on disk.
4. **OpenXR -> Godot action map.** `apps/openxr_action_map.tres` binds vive, index, touch, microsoft motion, hp mixed reality
   and khr simple controllers to the semantic actions of `apps/common/controls.gd`; `test_controls.gd` pins the Vive bindings.
   Instrument: `http://localhost:8080/trackers` reports per hand {tracking, active, pos, profile}. `active:false` while the
   runtime sees the controller means the action map lacks its profile (or the runtime rejected a binding path in it).
5. **Godot rig.** Tracking space is the runtime's stage; the room file (`~/.config/vr/room.json`, written by the room app,
   `/room` shows it) puts the room in it, and XROrigin3D places the room in the world
   (`rig.spawn`, recenter/home), not persisted. User data in `~/.local/share/godot/app_userdata/vive-hello/` (project.godot pins it; the project is named "vr").
   Instrument: `/snap?x=&y=&z=&yaw=&pitch=` renders a JPEG from any pose without moving the play space; `./run.sh <app> --xr-mode off` runs headset-free.
6. **HTTP panel** (:8080). Pure client of the rig. If it shows the right numbers but the headset disagrees, the fault is upstream.

