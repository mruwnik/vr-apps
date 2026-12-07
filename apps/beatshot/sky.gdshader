shader_type sky;
// Static on purpose: a changing sky re-renders the radiance map every frame. The beat lives on meshes.
// Turquoise overhead, peach at the horizon, a big pale sun low ahead, and below the horizon the sand's own colour so
// the far ground melts into it.

uniform vec3 zenith : source_color = vec3(0.04, 0.36, 0.58);
uniform vec3 horizon : source_color = vec3(1.0, 0.74, 0.52);
uniform vec3 ground : source_color = vec3(0.9, 0.58, 0.34);
uniform vec3 sun_col : source_color = vec3(1.0, 0.95, 0.75);
uniform vec3 sun_dir = vec3(0.0, 0.2, -1.0);
uniform float sun_size = 0.06;

void sky() {
	vec3 d = EYEDIR;
	float h = d.y;
	vec3 c = mix(horizon, zenith, pow(smoothstep(0.0, 0.7, h), 0.7));
	float toward = dot(d, normalize(sun_dir));
	c += sun_col * 0.35 * pow(max(toward, 0.0), 8.0) * smoothstep(-0.05, 0.2, h);
	float a = acos(clamp(toward, -1.0, 1.0));
	float disc = 1.0 - smoothstep(sun_size - 0.002, sun_size, a);
	c = mix(c, sun_col * 1.6, disc);
	COLOR = h < 0.0 ? mix(horizon, ground, smoothstep(0.0, -0.08, h)) : c;
}
