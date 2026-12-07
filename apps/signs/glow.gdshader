shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled;
// Additive glow for every spell effect. Unlike an unshaded StandardMaterial3D it goes above 1 (`energy`), so cores
// still read white-hot after tone mapping and the headset's low brightness. Vertex colour (particle colour ramps,
// ribbon alphas) multiplies `colour`; `billboard` turns quads to face the eye, keeping their scale.

uniform vec4 colour : source_color = vec4(1.0);
uniform float energy = 2.5;
uniform bool billboard = true;
uniform bool textured = true;
uniform sampler2D tex : source_color, hint_default_white, filter_linear;

void vertex() {
	if (billboard) {
		MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
		MODELVIEW_MATRIX = MODELVIEW_MATRIX * mat4(vec4(length(MODEL_MATRIX[0].xyz), 0.0, 0.0, 0.0),
				vec4(0.0, length(MODEL_MATRIX[1].xyz), 0.0, 0.0), vec4(0.0, 0.0, length(MODEL_MATRIX[2].xyz), 0.0),
				vec4(0.0, 0.0, 0.0, 1.0));
		MODELVIEW_NORMAL_MATRIX = mat3(MODELVIEW_MATRIX);
	}
}

void fragment() {
	vec4 t = textured ? texture(tex, UV) : vec4(1.0);
	vec4 c = colour * COLOR * t;
	ALBEDO = c.rgb * c.a * energy;
}
