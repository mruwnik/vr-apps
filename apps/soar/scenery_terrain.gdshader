// Puna grassland, rock where it is steep, snow on the high flats. Close up, metre-scale scans; further out, aerial
// scans of the same surfaces, mixed with distance. Rock maps triplanar (cliffs are near vertical), the rest from
// above. Normal maps blend in world space (UDN with axis signs, after Ben Golus) since the mesh has no tangents.
shader_type spatial;
render_mode specular_schlick_ggx;

uniform sampler2D rock_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rock_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float rock_size = 1.83;
// Strata about a metre thick read as a cliff rather than a wall.
uniform float rock_scale = 3.5;
uniform sampler2D crag_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D crag_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float crag_size = 50.0;
uniform sampler2D grass_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D grass_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float grass_size = 2.0;
uniform sampler2D field_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D field_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float field_size = 15.0;
uniform sampler2D snow_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D snow_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float snow_size = 80.0;
uniform vec3 grass_tint = vec3(0.85, 0.78, 0.58);
uniform vec3 field_tint = vec3(1.25, 1.05, 0.7);
uniform vec3 rock_tint = vec3(0.78, 0.8, 0.86);
uniform vec3 valley_tint = vec3(0.7, 0.95, 0.6);
uniform float snow_line = 700.0;
// The launch ledge is bare rock.
uniform vec3 ledge = vec3(0.0, -1000.0, 0.0);
uniform float ledge_r = 9.0;
// Beyond near_m only the aerial scans are sampled.
uniform float near_m = 260.0;

varying vec3 world;
varying vec3 wnormal;

void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnormal = (MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz;
}

vec3 unpack(vec3 t) {
	return t * 2.0 - 1.0;
}

// Albedo and world normal from the top projection.
vec3 top(sampler2D alb, sampler2D nor, vec3 n, float size, out vec3 wn) {
	vec2 uv = world.xz / size;
	vec3 t = unpack(texture(nor, uv).rgb);
	t.y = -t.y;
	wn = normalize(vec3(t.x + n.x, n.y, t.y + n.z));
	return texture(alb, uv).rgb;
}

vec3 triplanar(sampler2D alb, sampler2D nor, vec3 p, vec3 n, vec3 w, float size, out vec3 wn) {
	vec3 s = sign(n);
	vec2 ux = vec2(p.z * s.x, -p.y) / size;
	vec2 uy = p.xz / size;
	vec2 uz = vec2(-p.x * s.z, -p.y) / size;
	vec3 a = vec3(0.0);
	vec3 acc = vec3(0.0);
	if (w.x > 0.01) {
		vec3 t = unpack(texture(nor, ux).rgb);
		t.x *= s.x;
		acc += w.x * vec3(n.x, t.y + n.y, t.x + n.z);
		a += w.x * texture(alb, ux).rgb;
	}
	if (w.y > 0.01) {
		vec3 t = unpack(texture(nor, uy).rgb);
		acc += w.y * vec3(t.x + n.x, n.y, -t.y + n.z);
		a += w.y * texture(alb, uy).rgb;
	}
	if (w.z > 0.01) {
		vec3 t = unpack(texture(nor, uz).rgb);
		t.x *= -s.z;
		acc += w.z * vec3(t.x + n.x, t.y + n.y, n.z);
		a += w.z * texture(alb, uz).rgb;
	}
	wn = normalize(acc);
	return a;
}

vec3 tri_albedo(sampler2D alb, vec3 w, float size) {
	vec3 a = w.y * texture(alb, world.xz / size).rgb;
	if (w.x > 0.01) {
		a += w.x * texture(alb, world.zy / size).rgb;
	}
	if (w.z > 0.01) {
		a += w.z * texture(alb, world.xy / size).rgb;
	}
	return a;
}

void fragment() {
	vec3 n = normalize(wnormal);
	float dist = length(world - CAMERA_POSITION_WORLD);
	float near = 1.0 - smoothstep(near_m * 0.4, near_m, dist);
	// Slow mottling so neither scan's tiling lines up into a grid.
	float macro = textureLod(crag_albedo, world.xz / 1700.0, 6.0).g + textureLod(field_albedo, world.xz / 410.0, 6.0).g - 0.7;
	float slope = 1.0 - n.y;
	float outcrop = smoothstep(0.55, 0.68, texture(crag_albedo, world.xz / 230.0).r + macro * 0.2) * smoothstep(0.08, 0.2, slope);
	float shelf = 1.0 - smoothstep(ledge_r, ledge_r + 10.0, length(world.xz - ledge.xz));
	float rock = max(max(smoothstep(0.26, 0.4, slope + macro * 0.12), outcrop), shelf);
	float snow = smoothstep(snow_line - 40.0, snow_line + 60.0, world.y + macro * 160.0) * (1.0 - smoothstep(0.3, 0.5, slope));
	// Greener in the valley bottoms, where water collects; straw-coloured higher up.
	float low = 1.0 - smoothstep(40.0, 320.0, world.y + macro * 150.0);

	vec3 gn;
	vec3 ground = top(field_albedo, field_normal, n, field_size, gn);
	ground = (ground + texture(field_albedo, world.xz / (field_size * 4.3)).rgb) * 0.5 * field_tint;
	if (near > 0.0) {
		vec3 gn2;
		vec3 g2 = top(grass_albedo, grass_normal, n, grass_size, gn2) * grass_tint;
		ground = mix(ground, g2 * (0.5 + dot(ground, vec3(0.6))), near * 0.8);
		gn = normalize(mix(gn, gn2, near));
	}
	ground *= mix(vec3(1.0), valley_tint, low);
	ground *= mix(0.8, 1.15, clamp(macro + 0.5, 0.0, 1.0));

	vec3 albedo = ground;
	vec3 wn = gn;
	if (rock > 0.0) {
		vec3 w = pow(abs(n), vec3(4.0));
		w /= w.x + w.y + w.z;
		vec3 rn;
		vec3 r = (triplanar(crag_albedo, crag_normal, world, n, w, crag_size, rn) + tri_albedo(crag_albedo, w, crag_size * 3.3)) * 0.5;
		if (near > 0.0) {
			vec3 rn2;
			// Strata bend and dip across the face instead of running dead level.
			vec3 bent = world + vec3(0.0, (textureLod(crag_albedo, world.xz / 310.0, 8.0).g - 0.4) * 60.0 + world.x * 0.12, 0.0);
			vec3 r2 = triplanar(rock_albedo, rock_normal, bent, n, w, rock_size * rock_scale, rn2);
			// The crags' light and dark patches carry on close up, so the small scan's repeats don't line up.
			r = mix(r, r2 * (0.55 + 0.9 * dot(r, vec3(0.33))), near * 0.75);
			rn = normalize(mix(rn, rn2, near));
		}
		albedo = mix(albedo, r * rock_tint, rock);
		wn = normalize(mix(wn, rn, rock));
	}
	if (snow > 0.0) {
		vec3 sn;
		vec3 s = top(snow_albedo, snow_normal, n, snow_size, sn);
		albedo = mix(albedo, s * 1.1, snow);
		wn = normalize(mix(wn, sn, snow));
	}
	ALBEDO = albedo;
	ROUGHNESS = mix(0.95, 0.6, snow);
	SPECULAR = 0.3;
	NORMAL = normalize((VIEW_MATRIX * vec4(wn, 0.0)).xyz);
}
