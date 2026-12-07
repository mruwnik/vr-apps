shader_type sky;
// Dusk: a low sun ahead of the player behind ink-wash ridges, so figures walking in are backlit against the glow.
// The visible sky drains with time like the world; the light it gives (the cubemap pass) does not change.

global uniform float lull_slow;
uniform vec3 top : source_color = vec3(0.09, 0.08, 0.22);
uniform vec3 horizon : source_color = vec3(1.0, 0.6, 0.38);
uniform vec3 glow : source_color = vec3(1.0, 0.72, 0.42);
uniform vec3 below : source_color = vec3(0.12, 0.09, 0.14);
uniform vec3 ridge_near : source_color = vec3(0.16, 0.1, 0.17);
uniform vec3 ridge_far : source_color = vec3(0.5, 0.3, 0.33);

float noise1(float x) {
	float i = floor(x);
	float f = fract(x);
	float a = fract(sin(i * 127.1) * 43758.5453);
	float b = fract(sin((i + 1.0) * 127.1) * 43758.5453);
	return mix(a, b, f * f * (3.0 - 2.0 * f));
}

float ridge(float az, float freq, float seed) {
	return noise1(az * freq + seed) * 0.6 + noise1(az * freq * 2.7 + seed * 3.0) * 0.3 + noise1(az * freq * 7.0 + seed) * 0.1;
}

void sky() {
	vec3 d = EYEDIR;
	float sun = max(dot(d, LIGHT0_DIRECTION), 0.0);
	float y = d.y;
	vec3 c = mix(horizon, top, pow(clamp(y, 0.0, 1.0), 0.45));
	c += glow * pow(sun, 8.0) * 0.6 * (1.0 - clamp(y * 2.0, 0.0, 1.0));
	c += vec3(1.0, 0.8, 0.55) * (smoothstep(0.9993, 0.9996, sun) * 2.5 + pow(sun, 200.0) * 0.8);
	float az = atan(d.x, d.z);
	// Three ridge lines, far to near, each darker and higher; seams at az = +-PI hidden by matching noise ends.
	for (int k = 0; k < 3; k++) {
		float fk = float(k);
		float h = 0.015 + 0.03 * fk + (0.03 + 0.03 * fk) * ridge(az, 2.0 + fk * 1.5, fk * 17.0);
		vec3 col = mix(ridge_far, ridge_near, fk / 2.0);
		col = mix(col, horizon, 0.35 * (1.0 - fk / 2.0) * pow(sun, 3.0));
		c = mix(c, col, 1.0 - smoothstep(h - 0.002, h + 0.002, y));
	}
	if (y < 0.0) {
		c = mix(ridge_near, below, smoothstep(0.0, 0.3, -y));
	}
	if (!AT_CUBEMAP_PASS) {
		float l = dot(c, vec3(0.3, 0.59, 0.11));
		c = mix(c, vec3(l) * vec3(0.82, 0.9, 1.12), lull_slow * 0.8);
	}
	COLOR = c;
}
