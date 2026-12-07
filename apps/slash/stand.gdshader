shader_type spatial;
// The stand pad: a lit outline with a soft inner glow, flat on the causeway. Additive, so it reads as light on the
// polished stone rather than a sticker.
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled;

uniform vec3 col : source_color = vec3(0.85, 0.75, 1.0);
uniform vec2 size = vec2(0.6, 0.4);
uniform float throb = 0.0;

varying vec2 p;

void vertex() {
	p = VERTEX.xz;
}

void fragment() {
	vec2 q = abs(p) - (size * 0.5 - 0.06);
	float d = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - 0.06;
	float aa = fwidth(d);
	float outline = 1.0 - smoothstep(0.008 - aa, 0.008 + aa, abs(d));
	float glow = max(exp(-abs(d) * 30.0) - exp(-3.0), 0.0) * 0.55;
	float fill = (1.0 - smoothstep(-aa, aa, d)) * 0.06;
	ALBEDO = col * (outline * 2.2 + glow + fill) * (1.0 + throb);
}
