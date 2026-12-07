shader_type spatial;
render_mode cull_disabled;

// A kelp frond: a tapering strip that sways more toward its tip.
uniform vec3 colour : source_color = vec3(0.35, 0.5, 0.15);

void vertex() {
	float h = 1.0 - UV.y;
	vec3 w = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	VERTEX.x *= mix(1.0, 0.4, h);
	VERTEX.x += sin(TIME * 0.8 + w.x * 0.5 + w.z * 0.3) * 0.25 * h * h;
	VERTEX.z += cos(TIME * 0.6 + w.z * 0.4) * 0.15 * h * h;
}

void fragment() {
	ALBEDO = colour * (0.7 + 0.3 * UV.y);
	ROUGHNESS = 0.7;
}
