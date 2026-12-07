shader_type spatial;
// Obstacles: flat colour with a little grain and darker lower edges, drained toward cool grey as time stops
// (`lull_slow`, 0 running .. 1 stopped), so enemies, shots and hits keep their heat against it.

global uniform float lull_slow;
uniform vec3 color : source_color = vec3(0.7);
uniform float rough = 0.85;
uniform float metal = 0.0;
uniform float grain = 0.12;
uniform vec3 emit : source_color = vec3(0.0);

varying vec3 wp;

void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

float hash(vec3 p) {
	return fract(sin(dot(floor(p), vec3(12.9898, 78.233, 37.719))) * 43758.5453);
}

void fragment() {
	float g = mix(hash(wp * 23.0), hash(wp * 5.0 + 3.1), 0.5);
	vec3 c = color * (1.0 - grain + 2.0 * grain * g) * mix(0.7, 1.0, smoothstep(0.0, 0.6, wp.y));
	float l = dot(c, vec3(0.3, 0.59, 0.11));
	c = mix(c, vec3(l) * vec3(0.82, 0.9, 1.12), lull_slow * 0.85);
	ALBEDO = c;
	ROUGHNESS = rough;
	METALLIC = metal;
	EMISSION = emit * (1.0 - 0.6 * lull_slow);
}
