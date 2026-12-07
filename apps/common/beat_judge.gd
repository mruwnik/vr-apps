class_name BeatJudge
extends RefCounted
# How the rhythm shooters judge a kill against its beat: points by how close, a streak of on-beat kills, and the
# combo multiplier the streak buys.

const ON_BEAT_S := 0.06
const NEAR_BEAT_S := 0.12


# offset: shot time minus the beat it is judged against.
static func timing(offset: float) -> String:
	if absf(offset) <= ON_BEAT_S:
		return "on"
	return "early" if offset < 0.0 else "late"


# "on", or "early 80 ms" / "late 140 ms", for boards.
static func label(offset: float) -> String:
	var t := timing(offset)
	return t if t == "on" else "%s %d ms" % [t, roundi(absf(offset) * 1000.0)]


static func shot_points(offset: float) -> int:
	if absf(offset) <= ON_BEAT_S:
		return 50
	return 25 if absf(offset) <= NEAR_BEAT_S else 10


static func streak_after(streak: int, points: int) -> int:
	return streak + 1 if points == 50 else 0


static func combo_mult(streak: int) -> int:
	return mini(4, 1 + streak / 2)
