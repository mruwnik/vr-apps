class_name Batteries

# 12 V LiFePO4 units from one catalogue (LiTime), size as L along the van x H up x W out from the wall, in metres.
# 100 Ah Group 31: 329 x 172 x 214 mm, 1280 Wh, 24.25 lb (au.litime.com/products/12v-100ah-lithium-lifepo4-battery,
# ca.litime.com/products/12v-100ah-lithium-battery). 200 Ah Xtra Mini: 13.11 x 6.93 x 9.45 in, 2560 Wh, 44.5 lb
# (litime.com/products/12v-200ah-xtra-mini-rv-lithium-battery). 300 Ah: 20.55 x 9.45 x 8.58 in, 3840 Wh
# (litime.com/products/litime-12v-300ah-lifepo4-lithium-battery); its weight wasn't on the page, 27 kg is a guess.
# All read from search-result excerpts of those pages, not the pages themselves.
const CATALOGUE := [
	{"name": "100 Ah", "wh": 1280.0, "kg": 11.0, "size": Vector3(0.329, 0.214, 0.172)},
	{"name": "200 Ah", "wh": 2560.0, "kg": 20.2, "size": Vector3(0.333, 0.240, 0.176)},
	{"name": "300 Ah", "wh": 3840.0, "kg": 27.0, "guess": true, "size": Vector3(0.522, 0.218, 0.240)},
]
# Air around and between the units in the box.
const GAP := 0.01
const MOST := 4


# The set of units holding `kwh` in the smallest box; fewer units on a tie.
static func pick(kwh: float) -> Array:
	if kwh <= 0:
		return []
	var best := []
	var best_v := INF
	for combo in combos(MOST):
		if kwh(combo) < kwh - 1e-6:
			continue
		var b := box(combo)
		var v := b.x * b.y * b.z
		if v < best_v - 1e-9 or (absf(v - best_v) < 1e-9 and combo.size() < best.size()):
			best = combo
			best_v = v
	return best


# Every multiset of up to n catalogue units, as lists in catalogue order.
static func combos(n: int, start := 0) -> Array:
	var out := []
	for k in range(start, CATALOGUE.size()):
		out.append([CATALOGUE[k]])
		if n > 1:
			out += combos(n - 1, k).map(func(rest: Array) -> Array: return [CATALOGUE[k]] + rest)
	return out


static func kwh(units: Array) -> float:
	return units.reduce(func(a: float, u: Dictionary) -> float: return a + u.wh, 0.0) / 1000


static func kg(units: Array) -> float:
	return units.reduce(func(a: float, u: Dictionary) -> float: return a + u.kg, 0.0)


# Units end to end along the van, GAP around and between them.
static func box(units: Array) -> Vector3:
	var out := Vector3(GAP, 0, 0)
	for u: Dictionary in units:
		out = Vector3(out.x + u.size.x + GAP, maxf(out.y, u.size.y), maxf(out.z, u.size.z))
	return out + Vector3(0, 2 * GAP, 2 * GAP)
