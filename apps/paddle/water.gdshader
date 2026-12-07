// Open water, patterned in world space so the boat's motion shows: sums of travelling sines give the normal and a
// faint large-scale mottling gives the colour.
shader_type spatial;
render_mode specular_schlick_ggx;

uniform vec3 deep : source_color = vec3(0.04, 0.16, 0.22);
uniform vec3 light : source_color = vec3(0.10, 0.30, 0.36);
uniform float chop = 0.12;

varying vec3 world;

void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

vec2 slope(vec2 p) {
	vec2 g = vec2(0.0);
	vec4 waves[5] = vec4[](vec4(0.8, 0.6, 1.3, 1.1), vec4(-0.5, 0.85, 1.9, 1.4), vec4(0.2, -0.98, 3.1, 1.9),
			vec4(-0.9, -0.3, 4.7, 2.4), vec4(0.6, -0.7, 7.3, 3.1));
	for (int i = 0; i < 5; i++) {
		vec2 d = waves[i].xy;
		float k = waves[i].z;
		g += d * k * cos(dot(p, d) * k + TIME * waves[i].w) / (k * 1.4);
	}
	return g * chop;
}

void fragment() {
	vec2 p = world.xz;
	vec2 g = slope(p);
	vec3 n = normalize(vec3(-g.x, 1.0, -g.y));
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
	float mottle = 0.5 + 0.25 * sin(p.x * 0.11 + sin(p.y * 0.07) * 2.0) + 0.25 * sin(p.y * 0.13 + sin(p.x * 0.05) * 2.0);
	ALBEDO = mix(deep, light, mottle);
	ROUGHNESS = 0.12;
	SPECULAR = 0.6;
}
