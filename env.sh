# shared env for talking to the running KDE Wayland session from ssh
export VR_ROOT=${VR_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)}
export MONADO_BUILD=${MONADO_BUILD:-$HOME/aur/monado-src/build}
export XDG_RUNTIME_DIR=/run/user/$(id -u)
export WAYLAND_DISPLAY=wayland-1
export DISPLAY=:1
export DBUS_SESSION_BUS_ADDRESS=unix:path=$XDG_RUNTIME_DIR/bus
# The OpenXR runtime, set in $VR_ROOT/local.env (not in git): VR_RUNTIME=monado (default: monado.sh runs Monado from
# $MONADO_BUILD, restart.sh restarts it with the app) or VR_RUNTIME=system (the loader's active_runtime.json picks it,
# e.g. WiVRn or SteamVR; restart.sh restarts only the app). VR_RUNTIME_SERVICE names the runtime's process, which the
# hub and the room panel check for.
[ -f "$VR_ROOT/local.env" ] && source "$VR_ROOT/local.env"
export VR_RUNTIME=${VR_RUNTIME:-monado}
if [ "$VR_RUNTIME" = monado ]; then
  export XR_RUNTIME_JSON=$MONADO_BUILD/openxr_monado-dev.json
  export VR_RUNTIME_SERVICE=monado-service
fi
export VR_RUNTIME_SERVICE=${VR_RUNTIME_SERVICE:-}
export XAUTHORITY=$(ls -t $XDG_RUNTIME_DIR/xauth_* 2>/dev/null | head -1)  # KDE makes a new one per login
