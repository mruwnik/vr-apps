// A photo's lower half projected onto the ground from `eye` (see backgrounds.gd), darkened where the sun's shadow falls.
shader_type spatial;
render_mode ambient_light_disabled, specular_disabled;

uniform sampler2D panorama : filter_linear, repeat_enable;
uniform vec3 eye;
uniform float yaw;
uniform float energy = 1.0;
// Share of the ground's light that came from the sun, taken away in shadow.
uniform float shade = 0.6;

varying vec3 world;

void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 d = normalize(world - eye);
	d = vec3(cos(yaw) * d.x - sin(yaw) * d.z, d.y, sin(yaw) * d.x + cos(yaw) * d.z);
	vec2 uv = vec2(atan(d.x, -d.z) / TAU, acos(d.y) / PI);
	ALBEDO = texture(panorama, uv).rgb * energy;
}

void light() {
	if (LIGHT_IS_DIRECTIONAL) {
		DIFFUSE_LIGHT += vec3(1.0 - shade + shade * ATTENUATION);
	}
}
