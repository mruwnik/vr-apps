// A cumulus puff: a camera-facing disc shaded as if it were a sphere, sunlit on top, grey beneath, and cut flat at
// the cloudbase the thermal condenses at.
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled;

uniform vec3 sun_dir = vec3(0.0, 1.0, 0.0);
uniform vec3 lit : source_color = vec3(1.0, 0.98, 0.95);
uniform vec3 shade : source_color = vec3(0.42, 0.45, 0.52);
uniform float base_y = 1500.0;
uniform float energy = 1.0;
uniform sampler2D noise : filter_linear_mipmap, repeat_enable;
instance uniform float fade = 1.0;
instance uniform float top_y = 1900.0;

varying vec3 world;
varying vec3 centre;

void vertex() {
	vec3 scale = vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz));
	centre = MODEL_MATRIX[3].xyz;
	vec3 right = INV_VIEW_MATRIX[0].xyz;
	vec3 up = INV_VIEW_MATRIX[1].xyz;
	world = centre + right * VERTEX.x * scale.x + up * VERTEX.y * scale.y;
	POSITION = PROJECTION_MATRIX * VIEW_MATRIX * vec4(world, 1.0);
}

void fragment() {
	vec2 q = UV * 2.0 - 1.0;
	float r2 = dot(q, q);
	if (r2 > 1.0) {
		discard;
	}
	vec3 n = normalize((INV_VIEW_MATRIX * vec4(q.x, -q.y, sqrt(1.0 - r2), 0.0)).xyz);
	float wisp = texture(noise, UV * 0.7 + centre.xz * 0.001).r;
	float light = clamp(dot(n, sun_dir) * 0.5 + 0.5, 0.0, 1.0);
	float h = clamp((world.y - base_y) / max(top_y - base_y, 1.0), 0.0, 1.0);
	vec3 c = mix(shade, lit, clamp(light * 0.55 + h * 0.6 - 0.1, 0.0, 1.0)) * energy;
	float a = smoothstep(1.0, 0.15 + 0.5 * wisp, r2) * fade;
	a *= smoothstep(base_y, base_y + 25.0, world.y);
	ALBEDO = c;
	ALPHA = clamp(a, 0.0, 1.0);
}
