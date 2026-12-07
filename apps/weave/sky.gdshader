shader_type sky;
// Static on purpose (a changing sky re-renders the radiance map every frame). Deep indigo overhead, a teal glow along
// the horizon ahead, stars, and a big pale moon low over the gorge.

uniform vec3 zenith : source_color = vec3(0.012, 0.014, 0.05);
uniform vec3 horizon : source_color = vec3(0.05, 0.16, 0.22);
uniform vec3 ground : source_color = vec3(0.02, 0.025, 0.05);
uniform vec3 moon_col : source_color = vec3(0.85, 0.9, 1.0);
uniform vec3 moon_dir = vec3(-0.35, 0.3, -0.9);
uniform float moon_size = 0.07;

float hash(vec3 p) {
	p = fract(p * 0.3183099 + 0.1);
	p *= 17.0;
	return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
}

void sky() {
	vec3 d = EYEDIR;
	float h = d.y;
	float ahead = 0.5 + 0.5 * max(-d.z, 0.0);
	vec3 c = mix(horizon * ahead, zenith, pow(smoothstep(-0.02, 0.5, h), 0.6));
	vec3 cell = floor(d * 160.0);
	float s = hash(cell);
	c += vec3(0.8, 0.85, 1.0) * step(0.997, s) * smoothstep(0.05, 0.3, h) * (0.5 + 0.5 * hash(cell + 3.0));
	vec3 md = normalize(moon_dir);
	float toward = dot(d, md);
	c += moon_col * 0.12 * pow(max(toward, 0.0), 24.0);
	float a = acos(clamp(toward, -1.0, 1.0));
	float disc = 1.0 - smoothstep(moon_size - 0.003, moon_size, a);
	float crater = 0.85 + 0.15 * hash(floor(d * 90.0));
	c = mix(c, moon_col * 1.4 * crater, disc);
	COLOR = h < 0.0 ? mix(horizon * ahead, ground, smoothstep(0.0, -0.1, h)) : c;
}
