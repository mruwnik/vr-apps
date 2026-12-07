// Whitewater over a rapid: dashes of foam running downstream in narrow lanes, fading in and out with the rapid
// (vertex alpha). UV.x runs across the river (0..1), UV.y along it in metres.
shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, shadows_disabled, depth_draw_never;

uniform float flow = 2.0;
uniform float lanes = 40.0;

float hash(float n) {
	return fract(sin(n * 12.9898) * 43758.5453);
}

void fragment() {
	float x = UV.x * lanes + sin(UV.y * 0.15) * 1.5;
	float lane = floor(x);
	float line = 1.0 - abs(fract(x) - 0.5) * 2.0;
	float along = UV.y * (0.5 + hash(lane)) - TIME * flow + hash(lane + 7.0) * 40.0;
	float dash = smoothstep(0.55, 0.95, sin(along) * 0.5 + 0.5);
	float edge = smoothstep(0.0, 0.1, UV.x) * smoothstep(1.0, 0.9, UV.x);
	ALBEDO = vec3(0.93, 0.97, 1.0);
	ALPHA = dash * smoothstep(0.3, 0.8, line) * 0.75 * edge * COLOR.a;
}
