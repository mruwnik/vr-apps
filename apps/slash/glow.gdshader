shader_type spatial;
// Soft additive light: blade sheaths, trails, flashes. Vertex colour alpha scales it.
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

uniform vec3 col : source_color = vec3(1.0);
uniform float energy = 1.0;
// 1: fade toward silhouette edges (tubes); 0: flat.
uniform float soft = 1.0;

void fragment() {
	float facing = abs(dot(NORMAL, VIEW));
	ALBEDO = col * COLOR.rgb * energy * COLOR.a * mix(1.0, facing * facing, soft);
}
