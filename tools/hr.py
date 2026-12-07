#!/usr/bin/env python3
"""Heart-rate bridge: reads beats per minute, one number per line on stdin, and posts each to the live app's
/workout/hr (workout.gd shows it on the wrist and logs avg/peak). Whatever reads the strap feeds it, e.g. a BLE Heart
Rate Service (0x180D, characteristic 0x2A37) notifier printing bpm: `strap-reader | tools/hr.py [port]`.
No BLE reader is built yet."""
import sys
import urllib.request


def main() -> None:
    port = sys.argv[1] if len(sys.argv) > 1 else "8081"
    for line in sys.stdin:
        if not line.strip().isdigit():
            continue
        try:
            urllib.request.urlopen(f"http://127.0.0.1:{port}/workout/hr?bpm={int(line)}", timeout=1).read()
        except OSError:
            pass


if __name__ == "__main__":
    main()
