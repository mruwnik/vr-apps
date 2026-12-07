shader_type spatial;
// The black sun at the end of the track. Premultiplied: the disc occludes the sky, the corona adds light.
render_mode unshaded, blend_premul_alpha, depth_draw_never, cull_disabled, fog_disabled, shadows_disabled;

uniform vec3 hot : source_color = vec3(1.0, 0.86, 0.7);
uniform vec3 corona : source_color = vec3(1.0, 0.35, 0.22);
uniform vec3 outer : source_color = vec3(0.55, 0.12, 0.45);
uniform float pulse = 0.0;
uniform float light = 1.0;
// Disc radius in quad units (quad spans -1..1).
uniform float disc = 0.34;

float noise(float a) {
	return sin(a * 7.0) * 0.5 + sin(a * 13.0 + 1.7) * 0.3 + sin(a * 29.0 + 4.1) * 0.2;
}

void vertex() {
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p) / disc;
	float a = atan(p.y, p.x);
	float streak = 0.75 + 0.25 * noise(a + TIME * 0.03) + 0.15 * noise(a * 3.0 - TIME * 0.05);
	float out_r = max(r - 1.0, 0.0);
	float ring = exp(-out_r * 26.0) * (1.0 + pulse * 1.5);
	float glow = exp(-out_r * (3.2 - pulse * 0.8)) * streak * (0.55 + pulse * 0.6);
	float halo = exp(-out_r * 0.9) * 0.18;
	vec3 c = (hot * ring * 3.0 + corona * glow * 1.6 + outer * halo) * light;
	float edge = smoothstep(0.0, 1.0, (1.0 - r) / fwidth(r));
	ALBEDO = mix(c, vec3(0.012, 0.006, 0.02), edge) * (1.0 - smoothstep(0.85, 1.0, length(p)));
	ALPHA = edge;
}
