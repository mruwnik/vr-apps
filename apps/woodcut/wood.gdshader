shader_type spatial;
// One surface for every piece of wood: what a fragment shows depends on where it lies relative to the log's axis
// (model space, axis along Y through ring_centre). Within bark_m of bark_radius it is bark (the outside a scan,
// cut faces a dark cross-section); deeper it is fresh wood with growth rings, so a flat cut shows end grain and a
// cut along the axis shows long grain without any UVs. Kerfs (trunk only) strip the bark around their mouths,
// darken toward their floor and flash on a fresh bite; the guide draws where the axe's blade plane meets the wood.

uniform sampler2D bark_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D bark_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D bark_rough : hint_roughness_g, filter_linear_mipmap_anisotropic, repeat_enable;
uniform bool scanned = true;
uniform vec3 bark_tint : source_color = vec3(1.0);
// Tiles of the scan around the circumference, a whole number so the wrap has no seam, and per metre up the log.
uniform float bark_around = 2.0;
uniform float bark_per_m = 1.0;
uniform float bark_radius = 0.25;
uniform float bark_m = 0.012;
uniform vec2 ring_centre = vec2(0.0);
uniform float ring_m = 0.0065;
uniform float heart = 0.55;
uniform vec3 sap_color : source_color = vec3(0.93, 0.80, 0.58);
uniform vec3 heart_color : source_color = vec3(0.86, 0.66, 0.44);
uniform vec3 bast_color : source_color = vec3(0.6, 0.38, 0.2);
uniform vec3 cross_color : source_color = vec3(0.22, 0.13, 0.08);
// Weathered wood (the chopping block) is greyer and darker.
uniform float age = 0.0;

const int MAX_KERFS = 16;
uniform int kerf_count = 0;
// xyz anchor on the surface, w half the mouth's thickness.
uniform vec4 kerf_point[MAX_KERFS];
// xyz blade-plane normal, w half the width.
uniform vec4 kerf_normal[MAX_KERFS];
// xyz inward along the plane, w how far the bark is torn beyond the mouth.
uniform vec4 kerf_in[MAX_KERFS];
uniform int flash_kerf = -1;
uniform float flash = 0.0;

uniform vec3 guide_point;
uniform vec3 guide_normal = vec3(0.0, 1.0, 0.0);
uniform float guide = 0.0;
uniform vec3 guide_color : source_color = vec3(1.0, 0.95, 0.8);

varying vec3 local;

float hash(vec3 p) {
	p = fract(p * 0.3183099 + 0.1);
	p *= 17.0;
	return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
}

float noise(vec3 x) {
	vec3 i = floor(x);
	vec3 f = fract(x);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(hash(i), hash(i + vec3(1, 0, 0)), f.x), mix(hash(i + vec3(0, 1, 0)), hash(i + vec3(1, 1, 0)), f.x), f.y),
			mix(mix(hash(i + vec3(0, 0, 1)), hash(i + vec3(1, 0, 1)), f.x), mix(hash(i + vec3(0, 1, 1)), hash(i + vec3(1, 1, 1)), f.x), f.y), f.z);
}

void vertex() {
	local = VERTEX;
	vec2 r = VERTEX.xz - ring_centre;
	TANGENT = normalize(vec3(-r.y, 0.0, r.x) + vec3(1e-5, 0.0, 0.0));
	BINORMAL = vec3(0.0, 1.0, 0.0);
}

vec3 rings(vec3 p, float rad) {
	float warp = noise(vec3(p.xz * 9.0, p.y * 0.6)) * 1.6 + noise(p * vec3(30.0, 2.0, 30.0)) * 0.3;
	float t = rad / ring_m + warp;
	float late = smoothstep(0.55, 0.95, fract(t)) * (1.0 - smoothstep(0.95, 1.0, fract(t)));
	vec3 base = mix(heart_color, sap_color, smoothstep(heart - 0.04, heart + 0.04, rad / bark_radius));
	float fibre = noise(p * vec3(260.0, 6.0, 260.0));
	return base * (1.0 - 0.35 * late) * (0.93 + 0.1 * fibre);
}

void fragment() {
	vec2 r = local.xz - ring_centre;
	float rad = length(r);
	float outer = 1.0 - step(rad, bark_radius - 0.004);
	bool bark = rad > bark_radius - bark_m;
	float torn = 0.0;
	float deep = 0.0;
	float bite = 0.0;
	for (int i = 0; i < MAX_KERFS; i++) {
		if (i >= kerf_count) {
			break;
		}
		vec3 d = local - kerf_point[i].xyz;
		vec3 n = kerf_normal[i].xyz;
		vec3 in_dir = kerf_in[i].xyz;
		float across = abs(dot(d, n));
		float side = abs(dot(d, cross(n, in_dir)));
		float rag = (noise(local * 55.0) - 0.5) * 0.02;
		float margin = kerf_in[i].w + rag;
		float in_zone = step(across, kerf_point[i].w + margin) * step(side, kerf_normal[i].w + margin);
		torn = max(torn, in_zone);
		float inside = step(across, kerf_point[i].w + 0.004) * step(side, kerf_normal[i].w + 0.004);
		deep = max(deep, inside * clamp(dot(d, in_dir) / 0.12, 0.0, 1.0));
		bite = max(bite, inside * (i == flash_kerf ? flash : 0.0));
	}
	vec3 albedo;
	float rough = 0.8;
	if (bark && outer > 0.5 && torn < 0.5) {
		vec2 uv = vec2(atan(r.x, r.y) / 6.2831853 * bark_around, local.y * bark_per_m);
		albedo = scanned ? texture(bark_albedo, uv).rgb * bark_tint : bark_tint * 0.35;
		if (scanned) {
			NORMAL_MAP = texture(bark_normal, uv).rgb;
			NORMAL_MAP_DEPTH = 1.4;
			rough = texture(bark_rough, uv).g;
		}
	} else if (bark && outer > 0.5) {
		// Bark torn off: the pale inner bark under it, stringy along the grain.
		albedo = bast_color * (0.8 + 0.25 * noise(local * vec3(200.0, 8.0, 200.0)));
		rough = 0.85;
	} else if (bark) {
		albedo = cross_color * (0.8 + 0.4 * noise(local * 150.0));
		rough = 0.95;
	} else {
		albedo = rings(local, rad);
		rough = 0.75;
	}
	albedo = mix(albedo, vec3(dot(albedo, vec3(0.33))) * vec3(0.8, 0.78, 0.74), age) * (1.0 - 0.4 * age);
	ALBEDO = albedo * (1.0 - 0.45 * deep);
	ROUGHNESS = rough;
	EMISSION = sap_color * bite * 0.5;
	if (guide > 0.0) {
		vec3 d = local - guide_point;
		float off = abs(dot(d, guide_normal));
		float along = length(d - guide_normal * dot(d, guide_normal));
		float line = 1.0 - smoothstep(0.0012, 0.0035, off);
		EMISSION += guide_color * line * guide * (1.0 - smoothstep(0.07, 0.16, along));
	}
}
