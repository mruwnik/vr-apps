shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled;

// Walls of the boundary and obstacles: a grid that shows only near the head (by floor distance, so the whole wall
// height appears) or a hand.
uniform vec3 head;
uniform vec3 left;
uniform vec3 right;
uniform float reach = 0.6;
uniform vec4 color : source_color = vec4(0.25, 0.85, 1.0, 1.0);
uniform float cell = 0.25;

varying vec3 world;

void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float d = min(distance(world.xz, head.xz), min(distance(world, left), distance(world, right)));
	float near = 1.0 - smoothstep(reach * 0.25, reach, d);
	vec2 g = UV / cell;
	vec2 w = abs(fract(g - 0.5) - 0.5) / fwidth(g);
	float line = 1.0 - min(min(w.x, w.y), 1.0);
	ALBEDO = color.rgb;
	ALPHA = near * max(line, 0.12) * color.a;
}
