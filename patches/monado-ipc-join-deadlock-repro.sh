#!/bin/bash
# Reproduces Monado's IPC join deadlock (monado-ipc-join-deadlock.patch) without the headset: a private
# monado-service (own XDG_RUNTIME_DIR, simulated HMD, null compositor, no hardware drivers), app A connected, A
# SIGKILLed and app B started at once. Exit 0 if B renders, 1 if Monado wedged.
# Usage: [MONADO_BUILD=dir] patches/monado-ipc-join-deadlock-repro.sh [rounds]   (dir defaults to env.sh's)
# Never touches the live Monado: it only signals the pids it started.
cd "$(dirname "$0")/.."
build=${MONADO_BUILD:-$HOME/aur/monado-src/build}
rounds=${1:-3}
dir=$(mktemp -d); chmod 700 "$dir"
export XDG_RUNTIME_DIR=$dir XDG_CONFIG_HOME=$dir/cfg XDG_DATA_HOME=$dir/data VR_ROOM=$dir/room.json
export SIMULATED_ENABLE=true STEAMVR_LH_ENABLE=false XRT_COMPOSITOR_NULL=true IPC_IGNORE_VERSION=1
export XR_RUNTIME_JSON=${XR_RUNTIME_JSON:-$HOME/aur/monado-src/build/openxr_monado-dev.json}
export DISPLAY=${DISPLAY:-:1}; unset WAYLAND_DISPLAY
export XAUTHORITY=${XAUTHORITY:-$(ls -t /run/user/$(id -u)/xauth_* 2>/dev/null | head -1)}
mkfifo "$dir/stdin"
"$build/src/xrt/targets/service/monado-service" <> "$dir/stdin" > "$dir/monado.log" 2>&1 &
monado=$!
sleep 3

client() {  # client <port>: an XR app on the private runtime; echoes its pid
  VR_HTTP_PORT=$1 godot --path apps res://moor/moor.tscn --xr-mode on --resolution 320x180 > "$dir/app-$1.log" 2>&1 &
  echo $!
}
renders() {  # renders <port>: true once the app reports frames, within 30 s
  for _ in $(seq 120); do
    curl -s -m 2 "localhost:$1/state" | grep -q '"fps":[1-9]' && return 0
    sleep 0.25
  done
  return 1
}

result=0
a=$(client 8146)
renders 8146 || { echo "first client never rendered; see $dir"; result=2; }
for i in $(seq "$rounds"); do
  [ $result = 0 ] || break
  port=$((8146 + i % 2))
  kill -9 "$a"; b=$(client $port)
  if renders $port; then echo "round $i: new client renders"; a=$b; else echo "round $i: WEDGED"; result=1; a=$b; fi
done
kill -9 "$a" 2>/dev/null
kill -9 "$monado" 2>/dev/null  # a wedged Monado ignores SIGTERM
wait 2>/dev/null
grep -a "Client .*connected" "$dir/monado.log"
exit $result
