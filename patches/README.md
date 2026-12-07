# Building the tracking stack

## Monado

Built from git (the 25.1 release's `steamvr_lh` driver segfaults against current SteamVR), last known good commit
`cdfc87345`. The installed build has no source patches; `monado-ipc-join-deadlock.patch` is written and tested but
not applied (the wearer's call):

- `monado-ipc-join-deadlock.patch`: a client connecting while Monado is still tearing down the previous one deadlocks
  the service. The dying client's thread frees its slot at the start of `common_shutdown()` but takes
  `global_state.lock` three more times before it returns; the main loop hands the freed slot to the new connection in
  `ipc_server_handle_client_connected()`, which joins the old thread *while holding that lock*. Main thread waits for
  the client thread, client thread waits for the lock: no more connections are accepted (the new app hangs in
  `xrCreateInstance`, the listen queue fills; monado.log ends at "Client N disconnected" with no "Client N+1
  connected"), and SIGTERM is never seen because only the main loop checks it; only SIGKILL ends it. Godot connects
  ~0.1 s after starting, so starting the next app as the old one dies hits it. The patch drops the lock around the
  join (only the main loop hands out slots, so the slot stays reserved). An alternative, handing the slot back only
  at the end of the teardown, also works but lets `shutdown_clients()` request exit on a session being destroyed.
  `tools/switch.py` avoids the deadlock on unpatched Monado by letting the old app quit and exit first.
  Reproduce without the headset (private Monado, simulated HMD, null compositor; exit 1 when wedged):
  `patches/monado-ipc-join-deadlock-repro.sh [rounds]`, against another build with
  `MONADO_BUILD=<dir> XR_RUNTIME_JSON=<dir>/openxr_monado-dev.json`. Unpatched wedges in round 1; patched passed 10
  of 10 (and gdb holding the teardown open wedged unpatched every time, patched never). A build without `.git` needs
  `IPC_IGNORE_VERSION=1` in the clients' environment. Not reported upstream yet.

```
git clone https://gitlab.freedesktop.org/monado/monado.git monado-src
git -C monado-src apply <repo>/patches/monado-ipc-join-deadlock.patch
cmake -S monado-src -B monado-src/build -DCMAKE_BUILD_TYPE=RelWithDebInfo
cmake --build monado-src/build
```

Check the configure output for `DRIVER_STEAMVR_LIGHTHOUSE: ON` (needs Steam and SteamVR installed; SteamVR is never
run). Point `MONADO_BUILD` at `monado-src/build` (or keep the default `~/aur/monado-src/build`). `monado.sh` runs
`monado-service` from there, and `env.sh` points `XR_RUNTIME_JSON` at its `openxr_monado-dev.json`.

## libsurvive (fallback tracking only)

Not needed with `steamvr_lh`. If you use it:

- Vive wands send metadata marker `0x40`, which stock libsurvive rejects ("Unknown metadata marker in v2 (d1 40)"),
  and wand tracking dies. It needs a patch that accepts the marker; upstream master still lacks it.
- The AUR PKGBUILD's usbmon replay driver (debug only) no longer builds against current libpcap; disable it in
  `prepare()`.
