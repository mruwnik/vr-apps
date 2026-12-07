class_name SoarTerrain
extends RefCounted

# The landscape as a height function, shared by the physics (ground, ridge lift) and the mesh. A long ridge runs
# along X with its steep windward face toward -Z, mountains rise behind and around a valley, and a ledge is cut into
# the windward face at x = 0 for the launch.

const RIDGE_H := 380.0
const RIDGE_W := 170.0
const RIDGE_WAVE := 0.18
const MOUNTAIN_H := 900.0
const DETAIL_H := 14.0
const LEDGE_R := 7.0
const LEDGE_BLEND := 4.0
const LEDGE_SHARE := 0.8

var big := FastNoiseLite.new()
var detail := FastNoiseLite.new()
var ledge := Vector3.ZERO


func _init(seed_value := 7) -> void:
	big.seed = seed_value
	big.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	big.frequency = 1.0 / 2200.0
	big.fractal_octaves = 3
	detail.seed = seed_value + 1
	detail.frequency = 1.0 / 90.0
	detail.fractal_octaves = 2
	var z := -RIDGE_W * sqrt(-log(LEDGE_SHARE))
	ledge = Vector3(0.0, smooth(0.0, z), z)


# The ridge's crest line wanders a little with x.
func crest_z(x: float) -> float:
	return 120.0 * sin(x / 700.0)


# Large-scale relief without the ledge or the detail: what ridge lift sees.
func smooth(x: float, z: float) -> float:
	var dz := z - crest_z(x)
	var ridge := RIDGE_H * (1.0 + RIDGE_WAVE * sin(x / 260.0)) * exp(-pow(dz / (RIDGE_W if dz < 0.0 else 2.2 * RIDGE_W), 2.0))
	# Mountains grow with distance from the launch so the valley in front stays open.
	var far := smoothstep(1200.0, 3500.0, Vector2(x, z + 1500.0).length())
	var mountains := MOUNTAIN_H * far * (0.55 + 0.45 * big.get_noise_2d(x, z))
	return maxf(ridge, mountains) + 40.0 * big.get_noise_2d(x * 3.0, z * 3.0)


func height(x: float, z: float) -> float:
	var h := smooth(x, z) + DETAIL_H * detail.get_noise_2d(x, z)
	var r := Vector2(x - ledge.x, z - ledge.z).length()
	var cut := 1.0 - smoothstep(LEDGE_R, LEDGE_R + LEDGE_BLEND, r)
	return lerpf(h, ledge.y, cut)


func gradient(x: float, z: float) -> Vector2:
	var e := 15.0
	return Vector2(smooth(x + e, z) - smooth(x - e, z), smooth(x, z + e) - smooth(x, z - e)) / (2.0 * e)
