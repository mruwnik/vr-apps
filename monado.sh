#!/bin/bash
source "$(dirname "$0")/env.sh"
export LH_OVERRIDE_IPD_MM=64
export VP2_DEFAULT_BRIGHTNESS=0.25  # wiki: full brightness overheats the Pro 2
# SteamVR's own lighthouse driver tracks far better than libsurvive. Needs SteamVR installed (never run) and a Monado
# newer than 25.1, whose steamvr_lh segfaults on current SteamVR; built from git into $MONADO_BUILD until packaged.
export STEAMVR_LH_ENABLE=true
# VP2_RESOLUTION=0..5; unset = default 3680x1836@90. Raise once first light works.
# export XRT_COMPOSITOR_FORCE_WAYLAND_DIRECT=1   # if nvidia vkAcquireXlibDisplayEXT errors
# monado polls stdin with epoll; /dev/null is not pollable, a read-write FIFO is
fifo=$VR_ROOT/.monado-stdin; [ -p "$fifo" ] || mkfifo "$fifo"
# libsurvive floods the log with "Not entirely sure what this data is" plus hex dumps (~850 MB/day)
"$MONADO_BUILD/src/xrt/targets/service/monado-service" "$@" <> "$fifo" 2>&1 \
  | grep -a --line-buffered -vE "Not entirely sure what this data is|^[0-9a-f]{2} [0-9a-f]{2} " \
  | tee "$VR_ROOT/monado.log"
