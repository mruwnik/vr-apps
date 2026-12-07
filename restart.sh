#!/bin/bash
# Usage: ./restart.sh [--full] [app]
# Switches the headset to app (default moor) with tools/switch.py: the live app quits, then the next one starts; the
# runtime keeps running. Monado (re)starts only with --full or when it isn't running (it has no hotplug, so that is
# also how a device switched on late gets picked up). With VR_RUNTIME=system (env.sh) the runtime is never ours to start.
cd "$(dirname "$0")"
source ./env.sh
full=0; [ "$1" = --full ] && { full=1; shift; }
app=${1:-moor}
if [ "$VR_RUNTIME" = monado ]; then
  # Only the Monado this repo runs (its pidfile): test instances under other XDG_RUNTIME_DIRs keep running.
  pid=$(cat "$XDG_RUNTIME_DIR/monado.pid" 2>/dev/null)
  [ -n "$pid" ] && [ "$(cat /proc/$pid/comm 2>/dev/null)" = monado-service ] || pid=
  if [ $full = 1 ] || [ -z "$pid" ]; then
    python3 tools/switch.py --stop
    if [ -n "$pid" ]; then
      kill $pid
      for i in $(seq 1 20); do kill -0 $pid 2>/dev/null || break; sleep 0.5; done
      kill -0 $pid 2>/dev/null && { kill -9 $pid; sleep 1; }
    fi
    : > monado.log
    (setsid nohup ./monado.sh >/dev/null 2>&1 &)
    # Printed once the IPC socket listens; a client connecting during the device search that follows just waits.
    for i in $(seq 1 60); do grep -aq "The Monado service has started" monado.log 2>/dev/null && break; sleep 0.5; done
  fi
fi
python3 tools/switch.py "$app"
[ -n "$VR_RUNTIME_SERVICE" ] && { pgrep -x "$VR_RUNTIME_SERVICE" >/dev/null && echo RUNTIME_RUNNING || echo RUNTIME_EXITED; }
[ "$VR_RUNTIME" = monado ] && grep -a -E "^\s+(head|left|right):" monado.log | cut -c1-120
exit 0
