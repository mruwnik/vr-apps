shader_type spatial;
// Wall and ceiling linings, projected in world space from the three axes (the generated shell has no UVs). The
// texture's grain stands upright on walls and runs across the van overhead, so boards climb the walls and arch over.

uniform sampler2D albedo_map : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_map : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rough_map : filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 tint : source_color = vec3(1.0);
uniform float lime = 0.0;
// The scans are photographed lacquered and come out orange under the van's light; below 1 greys them.
uniform float saturation = 1.0;
uniform float roughness = 1.0;
uniform float bump = 1.0;
// Metres per texture repeat along u and v.
uniform vec2 tile = vec2(1.0);
uniform bool grain_v = false;

varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

// One projection: `g` and `a` are the world axes the grain and the other texture axis follow, `n` the face's axis.
void project(vec3 g, vec3 a, vec3 n, float w, inout vec3 colour, inout float rough, inout vec3 normal) {
	vec2 ga = vec2(dot(world_pos, g), dot(world_pos, a));
	vec2 uv = (grain_v ? ga.yx : ga) / tile;
	vec3 tu = grain_v ? a : g;
	vec3 tv = grain_v ? g : a;
	vec2 t = texture(normal_map, uv).rg * 2.0 - 1.0;
	colour += texture(albedo_map, uv).rgb * w;
	rough += texture(rough_map, uv).r * w;
	normal += (tu * t.x * bump - tv * t.y * bump + n * sqrt(max(1.0 - dot(t, t), 0.0))) * w;
}

void fragment() {
	vec3 n = (INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz;
	vec3 w = pow(abs(n), vec3(8.0));
	w /= w.x + w.y + w.z;
	vec3 colour = vec3(0.0);
	float rough = 0.0;
	vec3 normal = vec3(0.0);
	// Projections that barely contribute are skipped: most fragments sample one.
	if (w.x > 0.02) {
		project(vec3(0, 1, 0), vec3(0, 0, 1), vec3(sign(n.x), 0, 0), w.x, colour, rough, normal);
	}
	if (w.y > 0.02) {
		project(vec3(0, 0, 1), vec3(1, 0, 0), vec3(0, sign(n.y), 0), w.y, colour, rough, normal);
	}
	if (w.z > 0.02) {
		project(vec3(0, 1, 0), vec3(1, 0, 0), vec3(0, 0, sign(n.z)), w.z, colour, rough, normal);
	}
	float used = (w.x > 0.02 ? w.x : 0.0) + (w.y > 0.02 ? w.y : 0.0) + (w.z > 0.02 ? w.z : 0.0);
	vec3 c = colour / used;
	c = mix(vec3(dot(c, vec3(0.3, 0.59, 0.11))), c, saturation);
	ALBEDO = mix(c * tint, vec3(0.93, 0.92, 0.88), lime);
	ROUGHNESS = clamp(rough / used * roughness, 0.0, 1.0);
	NORMAL = normalize(mat3(VIEW_MATRIX) * normal);
}
