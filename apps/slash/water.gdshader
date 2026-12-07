shader_type spatial;
// A still dark sea that fakes the reflection of the sky gradient and the eclipse.
render_mode unshaded, shadows_disabled;

uniform vec3 deep : source_color = vec3(0.004, 0.004, 0.012);
uniform vec3 horizon : source_color = vec3(0.32, 0.09, 0.26);
uniform vec3 corona : source_color = vec3(1.0, 0.4, 0.22);
uniform vec3 sun_dir = vec3(0.0, 0.14, -0.99);
uniform float pulse = 0.0;

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = fract(sin(dot(i, vec2(127.1, 311.7))) * 43758.5);
	float b = fract(sin(dot(i + vec2(1, 0), vec2(127.1, 311.7))) * 43758.5);
	float c = fract(sin(dot(i + vec2(0, 1), vec2(127.1, 311.7))) * 43758.5);
	float d = fract(sin(dot(i + vec2(1, 1), vec2(127.1, 311.7))) * 43758.5);
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

varying vec3 world;

void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 eye = normalize(world - CAMERA_POSITION_WORLD);
	vec2 q = world.xz * vec2(0.6, 0.15);
	float n = vnoise(q + vec2(0.0, TIME * 0.12)) + 0.5 * vnoise(q * 2.7 - vec2(TIME * 0.07, 0.0));
	vec3 r = reflect(eye, normalize(vec3((n - 0.75) * 0.06, 1.0, 0.0)));
	float fres = pow(1.0 - max(-eye.y, 0.0), 5.0);
	vec3 c = mix(deep, horizon * 0.8, fres);
	vec3 s = normalize(vec3(sun_dir.x, sun_dir.y, sun_dir.z));
	float along = max(dot(normalize(r.xz), normalize(s.xz)), 0.0);
	float column = pow(along, 900.0) * smoothstep(0.0, 0.25, r.y) * (1.0 - smoothstep(0.2, 0.4, r.y));
	c += corona * column * (0.6 + 0.6 * n) * (1.0 + pulse);
	ALBEDO = c;
}
