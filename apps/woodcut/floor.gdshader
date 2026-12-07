shader_type spatial;
// Leaf litter around the work, fading into whatever ground lies beyond (the photo's or the procedural grass).

uniform sampler2D litter_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D litter_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D litter_rough : hint_roughness_g, filter_linear_mipmap_anisotropic, repeat_enable;
uniform bool scanned = true;
uniform float per_m = 0.8;
uniform float inner_m = 2.2;
uniform float outer_m = 3.4;

varying vec2 world_xz;
varying vec2 local_xz;

void vertex() {
	world_xz = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
	local_xz = VERTEX.xz;
}

void fragment() {
	vec2 uv = world_xz * per_m;
	ALBEDO = scanned ? texture(litter_albedo, uv).rgb * 0.9 : vec3(0.18, 0.14, 0.09);
	if (scanned) {
		NORMAL_MAP = texture(litter_normal, uv).rgb;
		ROUGHNESS = texture(litter_rough, uv).g;
	}

	// Dithered edge rather than blending: stays in the opaque pass, so chips and shadows sort as usual.
	float keep = 1.0 - smoothstep(inner_m, outer_m, length(local_xz));
	if (keep < fract(sin(dot(floor(FRAGCOORD.xy), vec2(12.9898, 78.233))) * 43758.5453)) {
		discard;
	}
}
