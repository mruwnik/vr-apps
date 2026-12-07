shader_type spatial;
// The wipe between scenes: ink seeps in from the edges of view with an ember rim on its front, until it covers
// everything; then recedes. Head-locked, drawn over the world.
render_mode unshaded, cull_disabled, depth_test_disabled, depth_draw_never, shadows_disabled, fog_disabled;

uniform float amount : hint_range(0.0, 1.0) = 0.0;
uniform vec4 ink : source_color = vec4(0.05, 0.035, 0.07, 1.0);
uniform vec4 ember : source_color = vec4(1.0, 0.45, 0.15, 1.0);

varying vec3 dir;

float hash(vec3 p) {
	return fract(sin(dot(p, vec3(127.1, 311.7, 74.7))) * 43758.5453);
}

float noise(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(hash(i), hash(i + vec3(1, 0, 0)), f.x), mix(hash(i + vec3(0, 1, 0)), hash(i + vec3(1, 1, 0)), f.x), f.y),
			mix(mix(hash(i + vec3(0, 0, 1)), hash(i + vec3(1, 0, 1)), f.x), mix(hash(i + vec3(0, 1, 1)), hash(i + vec3(1, 1, 1)), f.x), f.y), f.z);
}

void vertex() {
	dir = normalize(VERTEX);
}

void fragment() {
	vec3 d = normalize(dir);
	float wash = noise(d * 3.0) * 0.6 + noise(d * 7.0) * 0.4;
	// 0 straight ahead, 1 behind: the edges of view go first.
	float edge = (1.0 + d.z) * 0.5;
	float v = edge * 0.55 + wash * 0.45;
	float front = 1.0 - amount * 1.25;
	float cover = smoothstep(front - 0.04, front + 0.04, v);
	float rim = (1.0 - smoothstep(0.0, 0.07, abs(v - front + 0.06))) * (1.0 - amount * amount);
	ALBEDO = mix(ink.rgb, ember.rgb, rim * (1.0 - cover));
	ALPHA = clamp(max(cover, rim * 0.7), 0.0, 1.0);
}
