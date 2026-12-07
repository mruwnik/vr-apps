// The ocular lens. Each eye looks through it along its own ray; the ray's angle off the scope axis, times the
// power, picks the texel of the scope camera's picture (an image at infinity: it does not swim as the head moves).
// The exit pupil vignettes an eye that is off the axis or too far back; the reticle is drawn in the same angular
// space, so it sits on the target wherever the eye is.
shader_type spatial;
render_mode unshaded, cull_back;

uniform sampler2D view_tex : source_color, filter_linear;
uniform mat4 to_scope;
uniform float power = 4.0;
uniform float tan_half = 0.06;
uniform float lens_r = 0.018;
uniform bool live = false;

void fragment() {
	vec2 rim = UV * 2.0 - 1.0;
	if (dot(rim, rim) > 1.0) {
		discard;
	}
	vec3 eye_view = EYE_OFFSET;
	vec3 eye = (INV_VIEW_MATRIX * vec4(eye_view, 1.0)).xyz;
	vec3 at = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 d = (to_scope * vec4(at - eye, 0.0)).xyz;
	vec3 e = (to_scope * vec4(eye, 1.0)).xyz;
	vec2 ndc = (d.xy / max(-d.z, 1e-4)) / (power * tan_half);
	float field = 1.0 - smoothstep(0.92, 1.0, length(ndc));
	float pupil = 1.0 - smoothstep(0.012, 0.026, length(e.xy));
	float relief = 1.0 - smoothstep(0.16, 0.28, e.z);
	vec3 glass = vec3(0.02, 0.035, 0.05) + vec3(0.06, 0.08, 0.1) * pow(1.0 - abs(dot(rim, rim) - 0.4), 8.0);
	vec3 img = texture(view_tex, vec2(0.5 + 0.5 * ndc.x, 0.5 - 0.5 * ndc.y)).rgb;
	// Duplex reticle: fine cross in the middle, heavy posts outside, a small lit red dot at the centre.
	vec2 a = abs(ndc);
	float fine = step(min(a.x, a.y), 0.004) * step(max(a.x, a.y), 0.4);
	float post = step(min(a.x, a.y), 0.018) * step(0.4, max(a.x, a.y));
	float reticle = max(fine, post);
	img = mix(img, vec3(0.01), reticle);
	img = mix(img, vec3(1.0, 0.12, 0.05) * 1.4, 1.0 - smoothstep(0.006, 0.011, length(ndc)));
	ALBEDO = live ? mix(glass, img * field, pupil * relief) : glass;
}
