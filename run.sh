#!/bin/bash
# Usage: ./run.sh <app> [godot args]; runs apps/<app>/<app>.tscn
source "$(dirname "$0")/env.sh"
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
  [ -d "$XDG_DATA_HOME/godot/app_userdata/vive-hello" ] || cp -a "$live" "$XDG_DATA_HOME/godot/app_userdata/"
  export VR_ROOM=$XDG_DATA_HOME/room.json
  [ -f "$VR_ROOM" ] || cp "${XDG_CONFIG_HOME:-$HOME/.config}/vr/room.json" "$VR_ROOM" 2>/dev/null
  log=$VR_ROOT/app-$port.log
fi
"$VR_ROOT/tools/rotate-log.sh" "$log"
godot --path "$VR_ROOT/apps" res://$1/$1.tscn "${@:2}" 2>&1 | tee "$log"
