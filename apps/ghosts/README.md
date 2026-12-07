# Ghosts

Club in one hand, lantern in the other. Parry a ghost's raised arm during its swing (club within 20 cm of the
path, over 2 m/s): it reels and its core is exposed for 1.5 s. A club head over 4 m/s through the core banishes
it. Wisps hit by the club (over 3 m/s) fly back and banish whatever they meet. Health 0 in settings is practice.

Both triggers held start a game (common README "Start and restart"); the ghosts wait until then. Settings (club hand,
wisp speed, telegraph, health, haptics) and game start/stop are the page's schema controls (user://ghosts.json,
`/settings?key=value`, `/act?key=game&v=start`); `/state` carries score and health under "app".
Headless: `/world` (ghosts and wisps), `/swing?from=x,y,z&to=x,y,z&ms=[&across=1]` (club sweep), `/head?x=&y=&z=` (blank clears).
Pure rules are in `GhostSim` and `GhostWorld`; swept collision is `common/sweep.gd`.
