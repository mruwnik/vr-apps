# moor

The default scene: a night moor under stars and a faint moon. The base stations are drawn as lighthouse towers
at their tracked poses (`lighthouses.gd`, read from Monado's lighthouse database and re-read when it changes),
their fans sweep, and a hand's lantern flares when a fan crosses its wand. The ground glows only where the headset
has been (`user://visited.png`; the page's "glowing ground: forget" wipes it).

Useful as a tracking check: if the towers do not sit on the real base stations, the room frame is wrong
(`docs/troubleshooting.md`, "Failure map").
