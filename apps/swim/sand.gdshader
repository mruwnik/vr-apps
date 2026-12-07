shader_type spatial;

// Seabed sand: ripples across the current, a little grain, and moving caustics from the waves above.
uniform vec3 sand : source_color = vec3(0.82, 0.72, 0.5);
varying vec3 world;

void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

float caustic(vec2 p, float t) {
	float c = sin(p.x * 1.9 + t) + sin(p.y * 1.6 - t * 0.8) + sin((p.x + p.y) * 1.2 + t * 1.3) + sin((p.x - p.y) * 2.1 - t);
	return pow(clamp(1.0 - abs(c) * 0.5, 0.0, 1.0), 6.0);
}

void fragment() {
	float ripple = sin(world.x * 4.0 + sin(world.z * 0.7) * 2.0) * 0.5 + 0.5;
	float grain = fract(sin(dot(floor(world.xz * 40.0), vec2(12.9898, 78.233))) * 43758.5453);
	ALBEDO = sand * (0.82 + 0.12 * ripple + 0.06 * grain);
	EMISSION = vec3(0.16, 0.22, 0.2) * caustic(world.xz, TIME * 0.9);
	ROUGHNESS = 0.95;
}
