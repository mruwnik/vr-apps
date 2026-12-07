shader_type spatial;
render_mode blend_mix, cull_disabled, depth_draw_opaque, specular_schlick_ggx;

// The water surface. From above: deep teal you can see into when looking down, turning to a sky reflection toward
// the horizon (Fresnel), so it reads as a surface; anything under it is tinted. From below: a bright ceiling, clear
// straight up and mirror-like at a slant. Small moving ripples.
uniform vec3 deep : source_color = vec3(0.02, 0.2, 0.3);
uniform vec3 sky : source_color = vec3(0.32, 0.52, 0.68);
uniform vec3 under : source_color = vec3(0.55, 0.8, 0.9);

void fragment() {
	vec3 w = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float a = sin(w.x * 3.1 + TIME * 1.3) + sin(w.z * 2.3 - TIME * 1.1) + 0.5 * sin((w.x + w.z) * 5.7 + TIME * 2.0);
	float b = cos(w.x * 2.7 - TIME * 1.2) + cos(w.z * 3.3 + TIME * 0.9);
	NORMAL = normalize(NORMAL + (VIEW_MATRIX * vec4(0.05 * a, 0.0, 0.05 * b, 0.0)).xyz);
	float fresnel = pow(1.0 - clamp(abs(dot(NORMAL, VIEW)), 0.0, 1.0), 3.0);
	if (FRONT_FACING) {
		ALBEDO = mix(deep, sky, fresnel);
		ALPHA = mix(0.62, 0.97, fresnel);
	} else {
		ALBEDO = under;
		ALPHA = mix(0.3, 0.95, fresnel);
	}
	ROUGHNESS = 0.06;
	SPECULAR = 0.8;
}
