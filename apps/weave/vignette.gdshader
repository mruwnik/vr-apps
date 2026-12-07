shader_type spatial;
// Damage vignette on a quad just in front of the eye: ember at the rim, clear in the middle, `amount` 0..1. The
// side the hit came from (`from`, -1 left .. 1 right) burns brighter.
render_mode unshaded, blend_mix, depth_draw_never, depth_test_disabled, cull_disabled, shadows_disabled, fog_disabled;

uniform float amount = 0.0;
uniform float from = 0.0;
uniform vec3 tint : source_color = vec3(1.0, 0.3, 0.05);

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p * vec2(1.0, 1.15));
	float rim = smoothstep(0.35, 1.05, r);
	float side = 1.0 + 0.8 * from * p.x;
	ALBEDO = tint * (0.6 + 0.6 * rim);
	ALPHA = clamp(amount * rim * side, 0.0, 0.85);
}
