shader_type spatial;
// Polished black causeway: lane seams, edge lights, and beat lines that ride with the blocks, so a block reaches
// you as a line does.
render_mode shadows_disabled;

uniform vec3 edge_col : source_color = vec3(0.75, 0.55, 1.0);
uniform vec3 beat_col : source_color = vec3(1.0, 0.62, 0.42);
uniform float half_w = 1.5;
uniform float block_m = 3.0;
// Distance the blocks have travelled, mod block_m: lines sit at hit_z - k*block_m + scroll.
uniform float scroll = 0.0;
uniform float hit_z = -0.6;
uniform float pulse = 0.0;
uniform float hurt = 0.0;
uniform vec3 hurt_col : source_color = vec3(1.0, 0.08, 0.2);
uniform float lane_m = 0.6;

varying vec3 world;

void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

float line(float x, float w) {
	float aa = fwidth(x);
	return 1.0 - smoothstep(w - aa, w + aa, abs(x));
}

void fragment() {
	float far = clamp(-world.z / 45.0, 0.0, 1.0);
	float lx = world.x / lane_m;
	float seams = line((fract(lx + 0.5) - 0.5) * lane_m, 0.006) * step(abs(world.x), half_w - 0.2);
	float side = line(abs(world.x) - (half_w - 0.04), 0.025);
	float k = (world.z - hit_z - scroll) / block_m;
	float beat = line((fract(k + 0.5) - 0.5) * block_m, 0.02) * step(world.z, hit_z + 0.05) * (1.0 - far);
	ALBEDO = vec3(0.012, 0.011, 0.018);
	ROUGHNESS = 0.12;
	SPECULAR = 0.7;
	vec3 rim = mix(edge_col * (1.6 + 2.5 * pulse), hurt_col * 5.0, hurt);
	EMISSION = edge_col * seams * 0.35 + rim * side + beat_col * beat * (0.6 + 1.2 * pulse);
}
