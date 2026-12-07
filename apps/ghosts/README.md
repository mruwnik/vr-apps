# Ghosts

Club in one hand, lantern in the other. Parry a ghost's raised arm during its swing (club within 20 cm of the
path, over 2 m/s): it reels and its core is exposed for 1.5 s. A club head over 4 m/s through the core banishes
it. Wisps hit by the club (over 3 m/s) fly back and banish whatever they meet. Health 0 in settings is practice.

A game eases in: waves start at one ghost and grow by one. Over the first 45 s, and in proportion to the health
already lost, strikes telegraph up to twice as long, wisps fly up to 40% slower and come up to twice as far apart.
A point of health comes back every 10 s without a hit.

Rounds (setting): 2, 3 (default) or 5 minutes, or endless. A timed round goes on when health runs out: it fills
again for 300 points (never below 0), and the round ends on time with score, best (per round length), wave,
banished, knockdowns, kcal and time. Endless is the old game: it ends when health runs out. Measured over a 3-minute
round (headless puppet, default settings): the ideal puppet reaches wave 11 with 6 knockdowns, MET 2.4-3.6; a weak
puppet (reaction 0.45, speed 4, aim 4) stays on wave 3 parrying, average 2.7 MET (62 s moderate, 119 s light).

Both triggers held start a game (common README "Start and restart"); the ghosts wait until then. Settings (club hand,
wisp speed, telegraph, health, haptics) and game start/stop are the page's schema controls (user://ghosts.json,
`/settings?key=value`, `/act?key=game&v=start`); `/state` carries score and health under "app".
Headless: `/world` (ghosts and wisps), `/swing?from=x,y,z&to=x,y,z&ms=[&across=1]` (club sweep), `/head?x=&y=&z=` (blank clears).
Pure rules are in `GhostSim` and `GhostWorld`; swept collision is `common/sweep.gd`.
