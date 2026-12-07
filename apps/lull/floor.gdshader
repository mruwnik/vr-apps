shader_type spatial;
// The ground: worn sandstone flags in irregular courses with dark joints, dust gathering toward the edge of the
// level; drained like the obstacles as time stops.

global uniform float lull_slow;
uniform vec3 stone : source_color = vec3(0.42, 0.3, 0.26);
uniform vec3 joint : source_color = vec3(0.1, 0.08, 0.11);
uniform vec2 half_size = vec2(10.0, 10.0);

varying vec3 wp;

void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void fragment() {
	// Courses 0.6 m deep, each offset; flags 0.5-1.1 m long.
	float row = floor(wp.z / 0.6);
	float x = wp.x + hash(vec2(row, 1.0)) * 3.0;
	float len = 0.5 + 0.6 * hash(vec2(row, 2.0));
	float col = floor(x / len);
	vec2 f = vec2(fract(x / len) * len, fract(wp.z / 0.6) * 0.6);
	float d = min(min(f.x, len - f.x), min(f.y, 0.6 - f.y));
	float w = fwidth(wp.x) + fwidth(wp.z);
	float seam = 1.0 - smoothstep(0.008, 0.008 + w * 1.5, d);
	float tone = 0.8 + 0.35 * hash(vec2(row, col));
	vec2 edge = abs(wp.xz) / half_size;
	float dust = smoothstep(0.6, 1.0, max(edge.x, edge.y));
	vec3 c = mix(stone * tone, joint, seam * 0.8);
	c = mix(c, stone * 0.6, dust * 0.5);
	float l = dot(c, vec3(0.3, 0.59, 0.11));
	c = mix(c, vec3(l) * vec3(0.82, 0.9, 1.12), lull_slow * 0.85);
	ALBEDO = c;
	ROUGHNESS = mix(0.9, 0.75, seam);
}
