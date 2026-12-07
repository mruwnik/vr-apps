shader_type spatial;
// A glowing line round an enemy's silhouette: the part's back faces pushed out along their normals by a constant
// width on screen, so a figure reads at any distance against the dusk. Rides on ink.gdshader as its next pass.
render_mode unshaded, cull_front, shadows_disabled;

uniform vec3 color : source_color = vec3(1.0, 0.55, 0.28);
uniform float width = 0.0016;
instance uniform float half_len = 0.1;
instance uniform float cut_a = 0.0;
instance uniform float rim = 1.0;
instance uniform float ward = 0.0;
uniform vec3 ward_color : source_color = vec3(0.6, 0.85, 1.0);

varying float cut;

void vertex() {
	cut = (cut_a > 0.5 && VERTEX.y < -half_len) ? 1.0 : 0.0;
	vec4 view = MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	vec3 n = normalize((MODELVIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	VERTEX = (inverse(MODELVIEW_MATRIX) * vec4(view.xyz + n * width * -view.z, 1.0)).xyz;
}

void fragment() {
	if (cut > 0.0) {
		discard;
	}
	ALBEDO = mix(color, ward_color, clamp(ward, 0.0, 1.0)) * (1.2 + 2.0 * ward) * rim;
}
