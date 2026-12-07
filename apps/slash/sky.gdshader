shader_type sky;
// Static on purpose: a changing sky re-renders the radiance map every frame. The beat lives on meshes.

uniform vec3 zenith : source_color = vec3(0.008, 0.01, 0.03);
uniform vec3 mid : source_color = vec3(0.04, 0.025, 0.09);
uniform vec3 horizon : source_color = vec3(0.32, 0.09, 0.26);
uniform vec3 warm : source_color = vec3(0.9, 0.32, 0.18);
uniform vec3 sun_dir = vec3(0.0, 0.14, -0.99);

float hash(vec3 p) {
	p = fract(p * vec3(443.897, 441.423, 437.195));
	p += dot(p, p.yzx + 19.19);
	return fract((p.x + p.y) * p.z);
}

void sky() {
	vec3 d = EYEDIR;
	float h = max(d.y, 0.0);
	vec3 c = mix(horizon, mid, smoothstep(0.0, 0.22, h));
	c = mix(c, zenith, smoothstep(0.18, 0.75, h));
	float toward = max(dot(normalize(d.xz), normalize(sun_dir.xz)), 0.0);
	c += warm * pow(toward, 6.0) * exp(-h * 9.0) * 0.6;
	vec3 cell = floor(d * 220.0);
	float star = step(0.9965, hash(cell)) * smoothstep(0.08, 0.35, h);
	float tw = hash(cell + 7.0);
	c += vec3(0.75 + 0.25 * tw, 0.8, 1.0) * star * (0.4 + 1.6 * tw * tw);
	COLOR = d.y < 0.0 ? horizon * 0.25 : c;
}
