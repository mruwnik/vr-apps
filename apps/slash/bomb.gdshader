shader_type spatial;
// Black glass with white-hot cracks: belongs to neither hand.

uniform vec3 crack_col : source_color = vec3(0.85, 0.9, 1.0);

varying vec3 lp;

void vertex() {
	lp = VERTEX * 9.0;
}

vec3 h3(vec3 p) {
	p = vec3(dot(p, vec3(127.1, 311.7, 74.7)), dot(p, vec3(269.5, 183.3, 246.1)), dot(p, vec3(113.5, 271.9, 124.6)));
	return fract(sin(p) * 43758.5453);
}

void fragment() {
	vec3 i = floor(lp);
	vec3 f = fract(lp);
	float d1 = 8.0;
	float d2 = 8.0;
	for (int x = -1; x <= 1; x++) for (int y = -1; y <= 1; y++) for (int z = -1; z <= 1; z++) {
		vec3 o = vec3(float(x), float(y), float(z));
		float d = length(o + h3(i + o) - f);
		if (d < d1) { d2 = d1; d1 = d; } else if (d < d2) { d2 = d; }
	}
	float crack = 1.0 - smoothstep(0.0, 0.08 + fwidth(d2 - d1), d2 - d1);
	float rim = pow(1.0 - abs(dot(NORMAL, VIEW)), 3.0);
	float throb = 0.6 + 0.4 * sin(TIME * 9.0);
	ALBEDO = vec3(0.01);
	ROUGHNESS = 0.08;
	SPECULAR = 0.9;
	EMISSION = crack_col * (crack * 2.5 * throb + rim * 0.6);
}
