shader_type sky;
// Static on purpose: a changing sky re-renders the radiance map every frame.
// Night with a pale band of afterglow down the pass (-Z), where the enemies come from, so they stand out dark against
// it; stars overhead, the moon high on the left.

uniform vec3 zenith : source_color = vec3(0.015, 0.025, 0.07);
uniform vec3 horizon : source_color = vec3(0.16, 0.2, 0.34);
uniform vec3 afterglow : source_color = vec3(0.55, 0.42, 0.5);
uniform vec3 below : source_color = vec3(0.06, 0.07, 0.1);
uniform vec3 moon_dir = vec3(-0.45, 0.62, -0.64);
uniform vec3 moon_col : source_color = vec3(0.92, 0.95, 1.0);

float hash(vec3 p) {
	p = fract(p * vec3(443.897, 441.423, 437.195));
	p += dot(p, p.yzx + 19.19);
	return fract((p.x + p.y) * p.z);
}

void sky() {
	vec3 d = EYEDIR;
	float h = d.y;
	vec3 c = mix(horizon, zenith, pow(smoothstep(0.0, 0.6, h), 0.6));
	float down_pass = pow(max(-d.z, 0.0), 6.0);
	c += afterglow * down_pass * exp(-max(h, 0.0) * 9.0);
	vec3 cell = floor(d * 220.0);
	float star = step(0.9965, hash(cell)) * smoothstep(0.05, 0.3, h);
	c += vec3(star * (0.5 + 1.5 * hash(cell + 7.0)));
	float toward = dot(d, normalize(moon_dir));
	c += moon_col * 0.12 * pow(max(toward, 0.0), 40.0);
	c = mix(c, moon_col * 2.0, smoothstep(0.9993, 0.9995, toward));
	COLOR = h < 0.0 ? mix(horizon + afterglow * down_pass * 0.5, below, smoothstep(0.0, -0.1, h)) : c;
}
