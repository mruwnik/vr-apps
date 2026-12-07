shader_type spatial;
// Wood on axis-aligned box panels. Faces take the finish's texture in the panel's own frame at real size (metres, from
// the model's scale), so resized panels keep their grain scale and opening doors don't swim; the grain runs along the
// panel's longer side. Edges show plies, or for solid wood the face's texture along the edge.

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
uniform bool ply_edge = true;
uniform vec3 light_ply : source_color = vec3(0.89, 0.8, 0.64);
uniform vec3 dark_ply : source_color = vec3(0.7, 0.55, 0.36);
uniform vec3 glue : source_color = vec3(0.42, 0.32, 0.22);

// x: thin axis, y: grain axis, z/w: panel extent along the thin axis in local space.
instance uniform vec4 panel = vec4(1.0, 0.0, 0.0, 0.018);
// x: ply count, y: per-panel texture offset.
instance uniform vec2 plies = vec2(13.0, 0.0);

varying vec3 local_pos;
varying vec3 local_normal;
varying vec3 metres;

void vertex() {
	local_pos = VERTEX;
	local_normal = NORMAL;
	metres = VERTEX * vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz));
}

float axis_of(vec3 v, int a) {
	return a == 0 ? v.x : (a == 1 ? v.y : v.z);
}

vec3 unit(int a) {
	return vec3(float(a == 0), float(a == 1), float(a == 2));
}

void fragment() {
	vec3 n = abs(local_normal);
	int face = n.x > n.y && n.x > n.z ? 0 : (n.y > n.z ? 1 : 2);
	int thin = int(panel.x);
	int along = int(panel.y);
	int across = 3 - thin - along;
	// The face's own wood, or for solid edges the wood running along the edge.
	int g = face == thin ? along : 3 - thin - face;
	int a = face == thin ? across : thin;
	vec2 ga = vec2(axis_of(metres, g), axis_of(metres, a)) + plies.y;
	vec2 uv = (grain_v ? ga.yx : ga) / tile;
	vec3 colour = texture(albedo_map, uv).rgb;
	float rough = texture(rough_map, uv).r;
	if (face == thin) {
		vec2 t = texture(normal_map, uv).rg * 2.0 - 1.0;
		vec3 tu = unit(grain_v ? a : g);
		vec3 tv = unit(grain_v ? g : a);
		vec3 bent = tu * t.x * bump - tv * t.y * bump + local_normal * sqrt(max(1.0 - dot(t, t), 0.0));
		NORMAL = normalize(mat3(VIEW_MATRIX) * (MODEL_NORMAL_MATRIX * bent));
	} else if (ply_edge) {
		// Plies alternate grain direction; glue lines between them. Faded to their average where they get sub-pixel.
		float t = (axis_of(local_pos, thin) - panel.z) / (panel.w - panel.z) * plies.x;
		float w = fwidth(t);
		float ply = fract(t);
		float stripe = mod(floor(t), 2.0);
		float edge = smoothstep(0.0, 0.12 + w, ply) * smoothstep(1.0, 0.88 - w, ply);
		vec3 sharp = mix(glue, mix(light_ply, dark_ply, stripe), edge);
		vec3 average = mix(glue, (light_ply + dark_ply) * 0.5, 0.75);
		colour = mix(sharp, average, smoothstep(0.3, 0.8, w)) * (0.9 + 0.1 * colour.r);
		rough = 0.8;
	}
	colour = mix(vec3(dot(colour, vec3(0.3, 0.59, 0.11))), colour, saturation);
	ALBEDO = mix(colour * tint, vec3(0.93, 0.92, 0.88), lime);
	ROUGHNESS = clamp(rough * roughness, 0.0, 1.0);
	SPECULAR = 0.35;
}
