#!/bin/bash
# Usage: rotate-log.sh <file> [keep=5]: <file> -> <file>.1 -> ... -> <file>.<keep>, so a launch doesn't erase the last session's log.
f=$1 keep=${2:-5}
for ((i = keep - 1; i >= 1; i--)); do [ -e "$f.$i" ] && mv -f "$f.$i" "$f.$((i + 1))"; done
[ -e "$f" ] && mv -f "$f" "$f.1"
exit 0
