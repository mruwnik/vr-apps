shader_type spatial;
// Walls and ceilings: a sheet of light with a bright frame. Additive, one layer, so overdraw stays cheap.
render_mode unshaded, blend_add, depth_draw_never, cull_back, shadows_disabled;

uniform vec3 col : source_color = vec3(0.75, 0.25, 1.0);
instance uniform vec3 size = vec3(1.0);

varying vec3 lp;
varying vec3 ln;

void vertex() {
	lp = VERTEX / (size * 0.5);
	ln = NORMAL;
}

void fragment() {
	vec3 an = abs(ln);
	vec2 f = an.z > 0.5 ? lp.xy : (an.x > 0.5 ? lp.zy : lp.xz);
	vec2 s = an.z > 0.5 ? size.xy : (an.x > 0.5 ? size.zy : size.xz);
	vec2 e = (1.0 - abs(f)) * s * 0.5;
	float m = min(e.x, e.y);
	float aa = fwidth(m);
	float frame = 1.0 - smoothstep(0.03 - aa, 0.03 + aa, m);
	float glow = exp(-m * 8.0);
	float scan = 0.5 + 0.5 * sin((lp.y * s.y * 0.5) * 40.0 - TIME * 6.0);
	ALBEDO = col * (0.05 + 0.04 * scan + glow * 0.35 + frame * 1.8);
}
