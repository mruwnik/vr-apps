shader_type spatial;
render_mode unshaded, cull_front, depth_test_disabled, blend_mix, shadows_disabled;

// A sphere around the camera, its child: the rim beyond `inner` radians from straight ahead goes dark.
uniform float inner = 1.6;
uniform float feather = 0.3;
varying vec3 local;

void vertex() {
	local = VERTEX;
}

void fragment() {
	float off = acos(clamp(dot(normalize(local), vec3(0.0, 0.0, -1.0)), -1.0, 1.0));
	ALBEDO = vec3(0.0);
	ALPHA = smoothstep(inner, inner + feather, off);
}
