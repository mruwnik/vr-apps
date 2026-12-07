shader_type spatial;
render_mode blend_mix, cull_disabled, depth_draw_opaque, specular_schlick_ggx;

// The water surface: see-through blue from above, a bright silvery ceiling from below, small moving ripples.
uniform vec3 deep : source_color = vec3(0.05, 0.35, 0.5);
uniform vec3 under : source_color = vec3(0.6, 0.85, 0.95);

void fragment() {
	vec3 w = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float a = sin(w.x * 3.1 + TIME * 1.3) + sin(w.z * 2.3 - TIME * 1.1) + 0.5 * sin((w.x + w.z) * 5.7 + TIME * 2.0);
	float b = cos(w.x * 2.7 - TIME * 1.2) + cos(w.z * 3.3 + TIME * 0.9);
	NORMAL = normalize(NORMAL + (VIEW_MATRIX * vec4(0.04 * a, 0.0, 0.04 * b, 0.0)).xyz);
	ALBEDO = FRONT_FACING ? deep : under;
	ALPHA = FRONT_FACING ? 0.75 : 0.8;
	ROUGHNESS = 0.08;
	METALLIC = 0.2;
}
