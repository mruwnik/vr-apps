shader_type spatial;
// The face of a cut: a ring of ink skin round a molten ember core that cools with `heat`. Drawn on a flat cylinder
// (model Y across the cut); the radial coordinate is model XZ over `radius`.

uniform vec3 ink : source_color = vec3(0.035, 0.04, 0.07);
uniform vec3 hot : source_color = vec3(1.0, 0.82, 0.45);
uniform vec3 ember : source_color = vec3(0.95, 0.3, 0.06);
instance uniform float radius = 0.05;
instance uniform float heat = 1.0;

varying vec3 lp;

void vertex() {
	lp = VERTEX;
}

void fragment() {
	float r = length(lp.xz) / radius;
	float skin = smoothstep(0.78, 0.86, r);
	float a = atan(lp.z, lp.x);
	float grain = 0.75 + 0.25 * sin(a * 7.0 + r * 13.0) * sin(a * 3.0 - r * 21.0);
	vec3 core = mix(hot, ember, smoothstep(0.0, 0.8, r)) * grain;
	ALBEDO = mix(ink * 1.5, ink, skin);
	ROUGHNESS = 0.6;
	EMISSION = core * (1.0 - skin) * (0.25 + 2.5 * heat);
}
