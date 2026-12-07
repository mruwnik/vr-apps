// The sky only: a photo's upper half or a procedural gradient. Below the horizon there is real terrain, so instead of
// the photo's ground this returns the haze just above its horizon; aerial-perspective fog takes its colour from here,
// which melts the far terrain into the horizon whichever way you look.
shader_type sky;

uniform sampler2D panorama : source_color, filter_linear_mipmap, repeat_enable;
uniform bool photo = false;
uniform float energy = 1.0;
uniform float yaw = 0.0;
// Sine of the elevation below which the photo's own landscape gives way to haze.
uniform float band = 0.18;
uniform vec3 zenith : source_color = vec3(0.16, 0.32, 0.62);
uniform vec3 horizon : source_color = vec3(0.68, 0.76, 0.84);
uniform vec3 sun_colour : source_color = vec3(1.0, 0.95, 0.85);

vec3 haze_of(vec2 uv) {
	return textureLod(panorama, vec2(uv.x, 0.5 - band * 0.35), 6.0).rgb * energy;
}

void sky() {
	vec3 d = EYEDIR;
	float up = max(d.y, 0.0);
	if (photo) {
		vec3 p = vec3(cos(yaw) * d.x - sin(yaw) * d.z, d.y, sin(yaw) * d.x + cos(yaw) * d.z);
		vec2 uv = vec2(atan(p.x, -p.z) / TAU, acos(clamp(p.y, -1.0, 1.0)) / PI);
		vec3 haze = haze_of(uv);
		vec3 shot = textureLod(panorama, uv, 0.0).rgb * energy;
		// The photo's own horizon (trees, hills) dissolves into the haze.
		COLOR = mix(haze, shot, smoothstep(band * 0.3, band, up));
		if (d.y < 0.0) {
			COLOR = haze * mix(1.0, 0.85, smoothstep(0.0, -0.4, d.y));
		}
	} else {
		float g = pow(1.0 - up, 4.0);
		vec3 c = mix(zenith, horizon, g);
		float sun = max(dot(d, LIGHT0_DIRECTION), 0.0);
		c += sun_colour * (0.25 * pow(sun, 8.0) + 0.6 * pow(sun, 64.0));
		c += sun_colour * 40.0 * smoothstep(0.99985, 0.99995, sun) * LIGHT0_ENERGY;
		if (d.y < 0.0) {
			c = horizon * mix(1.0, 0.85, smoothstep(0.0, -0.4, d.y)) + sun_colour * 0.25 * pow(sun, 8.0);
		}
		COLOR = c;
	}
}
