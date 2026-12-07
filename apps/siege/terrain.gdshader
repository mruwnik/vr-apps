// The field: a close-up scan where you look down at it, a wide aerial scan further out, mixed by a slow noise
// so neither scan's tiling lines up into a grid. Far out it turns into the sky photo's own ground, projected from
// the eye as common/ground.gdshader does, so the field runs into the photo's horizon without a seam.
shader_type spatial;

uniform sampler2D near_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D near_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D near_rough : filter_linear_mipmap, repeat_enable;
uniform float near_size = 2.0;
uniform sampler2D far_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D far_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float far_size = 15.0;
uniform vec3 tint = vec3(0.6, 0.7, 0.45);
uniform float near_m = 18.0;
uniform float far_m = 60.0;
uniform sampler2D panorama : source_color, filter_linear, repeat_enable;
uniform bool photo = false;
uniform vec3 eye = vec3(0.0, 1.7, 0.0);
uniform float yaw = 0.0;
uniform float energy = 1.0;
uniform vec2 photo_m = vec2(90.0, 220.0);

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
	float far = clamp((dist - near_m) / (far_m - near_m), 0.0, 1.0);
	far = clamp(far + (wobble(p) - 0.5) * 0.8, 0.0, 1.0);
	vec3 a = texture(near_albedo, p / near_size).rgb;
	vec3 b = texture(far_albedo, p / far_size).rgb;
	vec3 big = texture(far_albedo, p / (far_size * 7.3)).rgb;
	ALBEDO = mix(a, b, far) * tint * mix(0.75, 1.25, smoothstep(0.2, 0.6, big.g));
	NORMAL_MAP = mix(texture(near_normal, p / near_size).rgb, texture(far_normal, p / far_size).rgb, far);
	ROUGHNESS = mix(texture(near_rough, p / near_size).g, 0.95, far);
	if (photo) {
		float k = smoothstep(photo_m.x, photo_m.y, length(world.xz - eye.xz));
		vec3 d = normalize(world - eye);
		d = vec3(cos(yaw) * d.x - sin(yaw) * d.z, d.y, sin(yaw) * d.x + cos(yaw) * d.z);
		vec3 shot = texture(panorama, vec2(atan(d.x, -d.z) / TAU, acos(d.y) / PI)).rgb * energy;
		ALBEDO *= 1.0 - k;
		EMISSION = shot * k;
	}
}
