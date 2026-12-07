// Lacquered block: dark body in the hand's colour, lit bevel frame, a white dart on the face the player sees.
// Shapes come from model-space position, so they stay crisp at any distance and need no texture or UVs.
uniform vec3 tint : source_color = vec3(1.0, 0.4, 0.1);
uniform float half_size = 0.25;
// Cut direction in the player's view (x right, y up); (0, 0) draws a dot: any direction.
instance uniform vec2 arrow = vec2(0.0, 1.0);
instance uniform float glow = 1.0;
#ifdef HALF
// Local cut plane normal (xyz) and the side kept (w = +-1).
instance uniform vec4 clip = vec4(0.0, 1.0, 0.0, 1.0);
#endif

varying vec3 lp;
varying vec3 ln;

void vertex() {
	lp = VERTEX / half_size;
	ln = NORMAL;
}

float cross2(vec2 a, vec2 b) { return a.x * b.y - a.y * b.x; }

// Signed distance to an arrow (head and shaft) pointing along +y, in face units (-1..1). The shaft keeps it
// unambiguous on diagonals, where a bare arrowhead reads as a triangle with no clear tip.
float arrow_sdf(vec2 p) {
	vec2 v[3] = vec2[3](vec2(0.0, 0.72), vec2(0.52, 0.02), vec2(-0.52, 0.02));
	float d = 8.0;
	float s = 1.0;
	for (int i = 0; i < 3; i++) {
		int j = (i + 2) % 3;
		vec2 e = v[j] - v[i];
		vec2 w = p - v[i];
		vec2 b = w - e * clamp(dot(w, e) / dot(e, e), 0.0, 1.0);
		d = min(d, dot(b, b));
		bvec3 c = bvec3(p.y >= v[i].y, p.y < v[j].y, e.x * w.y > e.y * w.x);
		if (all(c) || all(not(c))) s = -s;
	}
	vec2 q = abs(p - vec2(0.0, -0.3)) - vec2(0.15, 0.36);
	float shaft = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0);
	return min(s * sqrt(d), shaft);
}

void fragment() {
#ifdef HALF
	if (dot(lp, clip.xyz) * clip.w < 0.0) discard;
	if (!FRONT_FACING) {
		// The inside of a cut block: molten core.
		ALBEDO = vec3(0.0);
		EMISSION = mix(tint, vec3(1.0), 0.3) * 2.6 * glow;
		ROUGHNESS = 1.0;
	} else {
#endif
	vec3 an = abs(ln);
	vec2 f = an.z > 0.5 ? lp.xy : (an.x > 0.5 ? lp.zy : lp.xz);
	float edge = 1.0 - max(abs(f.x), abs(f.y));
	float aa = fwidth(edge) * 1.5;
	float frame = 1.0 - smoothstep(0.1 - aa, 0.1 + aa, edge);
	float rim = 1.0 - smoothstep(0.0, 0.035 + aa, edge);
	float inner = smoothstep(0.16, 0.9, edge);
	vec3 body = tint * (0.08 + 0.1 * inner);
	ALBEDO = mix(body, tint * 0.5, frame);
	ROUGHNESS = mix(0.18, 0.5, frame);
	METALLIC = 0.2;
	SPECULAR = 0.6;
	vec3 emit = tint * (0.18 + frame * 2.2 + rim * 2.5) * glow;
	if (ln.z > 0.5) {
		float d;
		if (dot(arrow, arrow) < 0.01) {
			d = length(f) - 0.3;
		} else {
			vec2 a = normalize(arrow);
			d = arrow_sdf(vec2(-cross2(a, f), dot(a, f)));
		}
		float w = fwidth(d) * 1.2;
		float mark = 1.0 - smoothstep(-w, w, d);
		float halo = 1.0 - smoothstep(0.0, 0.14, d);
		ALBEDO = mix(ALBEDO * (1.0 - 0.8 * halo), vec3(1.0), mark);
		emit = mix(emit * (1.0 - 0.85 * halo), vec3(1.0, 0.97, 0.92) * 2.2, mark);
		ROUGHNESS = mix(ROUGHNESS, 0.6, mark);
	}
	EMISSION = emit;
#ifdef HALF
	}
#endif
}
