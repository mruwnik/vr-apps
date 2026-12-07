shader_type spatial;
// Obelisks standing in the sea. Each carries a seam of light; the beat rolls outward from the player along them.
render_mode shadows_disabled;

uniform vec3 seam_col : source_color = vec3(0.7, 0.45, 1.0);
uniform vec3 flash_col : source_color = vec3(1.0, 0.55, 0.35);
// Seconds since the last beat.
uniform float since = 10.0;
uniform float wave_mps = 60.0;

varying vec3 world;
varying vec3 lp;
varying vec3 ln;

void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	lp = VERTEX;
	ln = NORMAL;
}

void fragment() {
	float across = abs(ln.x) > 0.5 ? lp.z : lp.x;
	float aa = fwidth(across);
	float seam = (1.0 - smoothstep(0.015 - aa, 0.015 + aa, abs(across))) * step(abs(ln.y), 0.5);
	float dist = length(world.xz);
	float front = since * wave_mps;
	float wave = exp(-pow((dist - front) / 4.0, 2.0)) * exp(-since * 1.5);
	float height = smoothstep(-1.0, 1.0, lp.y);
	ALBEDO = vec3(0.015, 0.012, 0.025);
	ROUGHNESS = 0.75;
	SPECULAR = 0.2;
	EMISSION = seam * (seam_col * (0.25 + 0.5 * height) + flash_col * wave * 4.0) + flash_col * wave * 0.08;
}
