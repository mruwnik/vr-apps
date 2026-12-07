// The range: mown grass near the stand and down the lanes, rough withered grass at the sides, a wide aerial scan far
// out, mixed by a slow noise so no scan's tiling lines up. Far out it turns into the sky photo's own ground,
// projected from the eye, so the field runs into the photo's horizon without a seam.
shader_type spatial;

uniform sampler2D near_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D near_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float near_size = 2.0;
uniform sampler2D rough_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float rough_size = 2.0;
uniform sampler2D far_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float far_size = 15.0;
uniform vec3 mown = vec3(0.62, 0.78, 0.42);
uniform vec3 wild = vec3(0.95, 0.85, 0.6);
// Half-width of the mown lanes and how far they run.
uniform float lane_x = 34.0;
uniform float near_m = 25.0;
uniform float far_m = 90.0;
uniform sampler2D panorama : source_color, filter_linear, repeat_enable;
uniform bool photo = false;
uniform float yaw = 0.0;
uniform float energy = 1.0;
uniform vec2 photo_m = vec2(170.0, 320.0);

varying vec3 world;

void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

float wobble(vec2 p) {
	return 0.5 + 0.25 * sin(p.x * 0.031 + sin(p.y * 0.017) * 2.0) + 0.25 * sin(p.y * 0.023 + sin(p.x * 0.013) * 3.0);
}

void fragment() {
	vec2 p = world.xz;
	float dist = length(world - CAMERA_POSITION_WORLD);
	float far = clamp((dist - near_m) / (far_m - near_m) + (wobble(p) - 0.5) * 0.6, 0.0, 1.0);
	float lane = 1.0 - smoothstep(lane_x - 6.0, lane_x + 6.0, abs(p.x) + (wobble(p * 3.0) - 0.5) * 8.0);
	lane *= 1.0 - smoothstep(-160.0, -175.0, p.y);
	// Mower stripes down the lanes, 3 m wide: they give the eye something to judge distance by.
	float stripe = mix(0.88, 1.08, step(0.5, fract(p.x / 6.0)));
	vec3 grass = texture(near_albedo, p / near_size).rgb * mown * stripe;
	vec3 rough = texture(rough_albedo, p / rough_size).rgb * wild;
	vec3 close = mix(rough, grass, lane);
	vec3 big = texture(far_albedo, p / (far_size * 7.3)).rgb;
	vec3 aerial = texture(far_albedo, p / far_size).rgb * mix(wild, mown * stripe, lane);
	ALBEDO = mix(close, aerial, far) * mix(0.8, 1.15, smoothstep(0.2, 0.6, big.g));
	NORMAL_MAP = mix(texture(near_normal, p / near_size).rgb, vec3(0.5, 0.5, 1.0), far);
	ROUGHNESS = 0.95;
	if (photo) {
		float k = smoothstep(photo_m.x, photo_m.y, length(world.xz - CAMERA_POSITION_WORLD.xz));
		vec3 d = normalize(world - CAMERA_POSITION_WORLD);
		d = vec3(cos(yaw) * d.x - sin(yaw) * d.z, d.y, sin(yaw) * d.x + cos(yaw) * d.z);
		vec3 shot = texture(panorama, vec2(atan(d.x, -d.z) / TAU, acos(d.y) / PI)).rgb * energy;
		ALBEDO *= 1.0 - k;
		EMISSION = shot * k;
	}
}
