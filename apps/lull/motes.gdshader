shader_type spatial;
// Dust in the air: each instance's origin is a seed position in a box round the player; it drifts with the wind
// on game time (`lull_now`), so it hangs still when time stops. Wrapped in the box, faded at its walls and near the eye.
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

global uniform float lull_now;
uniform vec3 box = vec3(16.0, 4.0, 16.0);
uniform vec3 color : source_color = vec3(1.0, 0.78, 0.55);
uniform float size = 0.006;

varying float fade;

void vertex() {
	vec3 seed = MODEL_MATRIX[3].xyz;
	float t = lull_now;
	vec3 drift = vec3(0.22, 0.03, 0.1) * t + 0.12 * vec3(sin(t * 0.7 + seed.y * 3.0), sin(t * 0.9 + seed.x * 2.0), cos(t * 0.6 + seed.z * 2.5));
	vec3 p = mod(seed + drift + vec3(box.x, 0.0, box.z) * 0.5, box) - vec3(box.x, 0.0, box.z) * 0.5;
	vec3 cam = INV_VIEW_MATRIX[3].xyz;
	vec3 rel = p - cam;
	vec3 edge = abs(vec3(p.x, p.y - box.y * 0.5, p.z)) / (box * 0.5);
	fade = (1.0 - smoothstep(0.75, 1.0, max(edge.x, max(edge.y, edge.z)))) * smoothstep(0.4, 1.0, length(rel));
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0] * size, INV_VIEW_MATRIX[1] * size, INV_VIEW_MATRIX[2], vec4(p, 1.0));
}

void fragment() {
	float r = length(UV - 0.5) * 2.0;
	ALBEDO = color * pow(max(1.0 - r, 0.0), 2.0) * fade * 1.5;
}
