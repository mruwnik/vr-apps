#!/bin/bash
# Usage: ./run.sh <app> [godot args]; runs apps/<app>/<app>.tscn
source "$(dirname "$0")/env.sh"
# Godot's shader and pipeline caches are ~100 MB per user:// and piled up per test port until /home filled, so test
# instances start without them and drop those no running godot uses; recompiling costs a few seconds per start.
prune_caches() {
  local used d
  used=$(for p in $(pgrep -x godot); do tr '\0' '\n' < /proc/$p/environ 2>/dev/null | grep '^XDG_DATA_HOME='; done)
  for d in "$VR_ROOT"/.testdata/*/; do
    grep -qxF "XDG_DATA_HOME=${d%/}" <<< "$used" || rm -rf "$d"godot/app_userdata/vive-hello/{shader_cache,vulkan}
  done
}
# a headless app must not see the XR runtime
[[ " ${*:2} " == *" --xr-mode off "* ]] && unset XR_RUNTIME_JSON
port=${VR_HTTP_PORT:-8081}
log=$VR_ROOT/app.log
if [ "$port" != 8081 ]; then
  # test instances get their own copy of user:// so they can't clobber the live app's saved data
  export XDG_DATA_HOME=$VR_ROOT/.testdata/$port
  # and no hub (the live one would drive the headset) unless a test hub passes its own
  export VR_HUB_URL=${VR_HUB_URL-}
  live=~/.local/share/godot/app_userdata/vive-hello
  mkdir -p "$XDG_DATA_HOME/godot/app_userdata"
  [ -d "$XDG_DATA_HOME/godot/app_userdata/vive-hello" ] ||
    rsync -a --exclude shader_cache --exclude vulkan "$live" "$XDG_DATA_HOME/godot/app_userdata/"
  prune_caches
  export VR_ROOM=$XDG_DATA_HOME/room.json
  [ -f "$VR_ROOM" ] || cp "${XDG_CONFIG_HOME:-$HOME/.config}/vr/room.json" "$VR_ROOM" 2>/dev/null
  log=$VR_ROOT/app-$port.log
fi
"$VR_ROOT/tools/rotate-log.sh" "$log"
scene=(res://$1/$1.tscn "${@:2}")
# in the headset the loading screen comes up first and loads the app (apps/common/boot.gd)
[[ " ${*:2} " == *" --xr-mode off "* ]] || scene=(res://common/boot.tscn "${@:2}" ++ res://$1/$1.tscn)
godot --path "$VR_ROOT/apps" "${scene[@]}" 2>&1 | tee "$log"
if [ "$port" != 8081 ]; then prune_caches; fi
