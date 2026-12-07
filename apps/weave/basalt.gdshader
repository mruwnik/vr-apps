shader_type spatial;
// weave's one lit surface: faceted whatever the mesh's normals say, moonlight in two soft bands over a cool shadow
// side, and a rim so silhouettes read against the night (`rim_tint` lights it in a colour of its own). Vertex colour tints per facet or instance.
render_mode specular_disabled;

uniform vec3 albedo : source_color = vec3(0.3);
uniform vec3 glow : source_color = vec3(0.0);
uniform float energy = 0.0;
uniform vec3 shade : source_color = vec3(0.05, 0.06, 0.14);
uniform float rim = 0.35;
uniform vec3 rim_tint : source_color = vec3(0.0);

void fragment() {
	NORMAL = normalize(cross(dFdy(VERTEX), dFdx(VERTEX)));
	ALBEDO = albedo * COLOR.rgb;
	float edge = 1.0 - abs(dot(NORMAL, VIEW));
	EMISSION = glow * energy + (albedo * COLOR.rgb * rim + rim_tint) * edge * edge * edge;
}

void light() {
	float d = dot(NORMAL, LIGHT) * ATTENUATION;
	float band = smoothstep(0.0, 0.1, d) * 0.6 + smoothstep(0.45, 0.55, d) * 0.4;
	DIFFUSE_LIGHT += mix(shade, vec3(1.0), band) * LIGHT_COLOR / PI;
}
