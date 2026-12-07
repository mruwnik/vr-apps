shader_type spatial;
// An enemy's body part: ink with a backlit rim, so silhouettes read against the dusk at low headset brightness, and
// ember cracks that widen and brighten as the body takes damage. Model space is the part's capsule: Y along a->b.

uniform vec3 ink : source_color = vec3(0.035, 0.04, 0.07);
uniform vec3 rim_color : source_color = vec3(1.0, 0.58, 0.34);
uniform vec3 ember : source_color = vec3(1.0, 0.42, 0.1);
uniform vec3 ward_color : source_color = vec3(0.6, 0.85, 1.0);
uniform bool cracks = true;
instance uniform float half_len = 0.1;
// 1: the a end is cut; the cap beyond the cut plane is not drawn (the cut face closes it).
instance uniform float cut_a = 0.0;
// 0 whole .. 1 about to break.
instance uniform float damage = 0.0;
// Glow: 1 alive, flares above 1 on a hit, cools toward 0 once dead.
instance uniform float heat = 1.0;
instance uniform float rim = 1.0;
instance uniform float seed = 0.0;
// A blocked hit: the rim flashes cool.
instance uniform float ward = 0.0;

varying vec3 lp;

void vertex() {
	lp = VERTEX;
}

vec3 hash3(vec3 p) {
	p = vec3(dot(p, vec3(127.1, 311.7, 74.7)), dot(p, vec3(269.5, 183.3, 246.1)), dot(p, vec3(113.5, 271.9, 124.6)));
	return fract(sin(p) * 43758.5453);
}

// Distance to the nearest cell border of a 3D Voronoi pattern (F2 - F1), and a number in 0..1 for the border
// between those two cells: a crack shows once the damage passes it, so cracks spread border by border.
vec2 edge(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	float d1 = 8.0;
	float d2 = 8.0;
	vec3 c1 = vec3(0.0);
	vec3 c2 = vec3(0.0);
	for (int z = -1; z <= 1; z++)
	for (int y = -1; y <= 1; y++)
	for (int x = -1; x <= 1; x++) {
		vec3 g = vec3(float(x), float(y), float(z));
		vec3 r = g + hash3(i + g) - f;
		float d = dot(r, r);
		if (d < d1) { d2 = d1; c2 = c1; d1 = d; c1 = i + g; } else if (d < d2) { d2 = d; c2 = i + g; }
	}
	return vec2(sqrt(d2) - sqrt(d1), fract(sin(dot(c1 + c2, vec3(7.13, 3.71, 5.37))) * 4375.85));
}

void fragment() {
	if (cut_a > 0.5 && lp.y < -half_len) {
		discard;
	}
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 4.0);
	float w = clamp(ward, 0.0, 1.0);
	vec3 glow = mix(rim_color, ward_color, w) * (fres * 2.2 * rim + (fres * 3.0 + 0.15) * ward);
	if (cracks) {
		vec2 e = edge(lp * 8.0 + vec3(seed * 7.13));
		float width = mix(0.035, 0.06, damage);
		float line = (1.0 - smoothstep(width * 0.4, width, e.x)) * step(e.y, 0.1 + 0.55 * damage);
		glow += ember * line * heat * mix(0.8, 3.0, damage);
	}
	ALBEDO = ink;
	ROUGHNESS = 0.55;
	SPECULAR = 0.3;
	EMISSION = glow;
}
