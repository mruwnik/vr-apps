shader_type spatial;
// The one surface of beatshot: faceted (every triangle flat, whatever the mesh's normals say), lit in two soft
// bands with a cool shadow side, plus a rim so silhouettes read against the sky and sand. Vertex colour tints per facet.
render_mode specular_disabled;

uniform vec3 albedo : source_color = vec3(0.8);
uniform vec3 glow : source_color = vec3(0.0);
uniform float energy = 0.0;
uniform vec3 shade : source_color = vec3(0.32, 0.22, 0.45);
uniform float rim = 0.25;
uniform vec3 rim_color : source_color = vec3(1.0);

void fragment() {
	NORMAL = normalize(cross(dFdy(VERTEX), dFdx(VERTEX)));
	ALBEDO = albedo * COLOR.rgb;
	float edge = 1.0 - abs(dot(NORMAL, VIEW));
	EMISSION = glow * energy + rim_color * rim * edge * edge * edge;
}

void light() {
	float d = dot(NORMAL, LIGHT) * ATTENUATION;
	float band = smoothstep(0.0, 0.08, d) * 0.65 + smoothstep(0.45, 0.55, d) * 0.35;
	DIFFUSE_LIGHT += mix(shade * 0.6, vec3(1.0), band) * LIGHT_COLOR / PI;
}
