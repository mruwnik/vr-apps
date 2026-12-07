shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled;
// A ward: faint across its face, bright at its rim and edges (fresnel), a hex weave drifting over it, and a ripple
// from `hit` (object space) for a moment after something strikes it.

uniform vec4 colour : source_color = vec4(0.4, 0.6, 1.0, 1.0);
uniform float strength = 1.0;
uniform vec3 hit = vec3(0.0);
uniform float hit_age = 10.0;
// A disc (cylinder about Y) glows at this radius instead of at its silhouette.
uniform float disc_r = 0.0;

varying vec3 obj;

void vertex() {
	obj = VERTEX;
}

float hex(vec2 p) {
	p.x *= 1.1547;
	p.y += mod(floor(p.x), 2.0) * 0.5;
	p = abs(fract(p) - 0.5);
	return abs(max(p.x * 1.5 + p.y, p.y * 2.0) - 1.0);
}

void fragment() {
	float facing = abs(dot(normalize(NORMAL), normalize(VIEW)));
	float rim = disc_r > 0.0 ? smoothstep(disc_r * 0.82, disc_r, length(obj.xz)) : pow(1.0 - facing, 2.5);
	float weave = 1.0 - smoothstep(0.0, 0.12, hex(obj.xz * 6.0 + obj.y * 3.0 + vec2(TIME * 0.15, 0.0)));
	float d = distance(obj, hit);
	float ripple = exp(-hit_age * 4.0) * smoothstep(0.15, 0.0, abs(d - hit_age * 3.0));
	float a = strength * (0.12 + 0.9 * rim + 0.25 * weave) + ripple * 2.0;
	ALBEDO = (colour.rgb * a + vec3(ripple)) * colour.a;
}
