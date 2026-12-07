// Whitewater over a rapid: streaks of foam running downstream in lanes, fading in and out with the rapid (vertex
// alpha). UV.x runs across the river (0..1), UV.y along it in metres.
shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, shadows_disabled, depth_draw_never;

uniform float flow = 2.0;

void fragment() {
	float across = UV.x;
	float along = UV.y - TIME * flow;
	float lanes = smoothstep(0.3, 0.9, sin(across * 61.0 + sin(UV.y * 0.21) * 3.0) * 0.5 + 0.5);
	float streak = smoothstep(0.6, 0.95, sin(along * 2.3 + across * 31.0 + sin(across * 29.0) * 4.0) * 0.5 + 0.5);
	float chop = smoothstep(0.7, 1.0, sin(along * 3.7 - across * 41.0) * sin(along * 2.3 + across * 13.0));
	float edge = smoothstep(0.0, 0.12, across) * smoothstep(1.0, 0.88, across);
	ALBEDO = vec3(0.93, 0.97, 1.0);
	ALPHA = clamp(streak * lanes + chop * 0.5, 0.0, 1.0) * 0.65 * edge * COLOR.a;
}
