shader_type spatial;
render_mode unshaded, fog_disabled, shadows_disabled, cull_disabled;

uniform vec3 base : source_color = vec3(0.01, 0.006, 0.02);
uniform vec3 rim : source_color = vec3(0.35, 0.1, 0.3);

void fragment() {
	// COLOR.r: 0 at the foot, 1 at the ridge.
	ALBEDO = mix(base, rim, pow(COLOR.r, 6.0) * 0.5);
}
