shader_type spatial;
// Coordinates in the original Blender module, before it is fitted to its lot.
uniform bool barber = false;
uniform float power = 1.35;
varying vec3 p;

void vertex() {
	p = VERTEX;
}

void fragment() {
	vec3 col;
	if (barber) {
		float phase = fract(2.25 * p.y + atan(p.z - 0.33, p.x - 0.24) / TAU - TIME * 0.35);
		col = mix(vec3(0.88), phase < 0.5 ? vec3(0.8,0.025,0.03) : vec3(0.025,0.12,0.48),
			smoothstep(0.20, 0.24, fract(phase * 2.0)) * (1.0 - smoothstep(0.74, 0.78, fract(phase * 2.0))));
	} else {
		vec2 screen = floor(vec2((p.x - 0.4) / 0.91, (p.y - 0.67) / 0.68));
		float id = dot(screen, vec2(19.1, 5.3));
		float flicker = fract(sin(id + floor(TIME * 11.0)) * 456.9);
		float roll = smoothstep(0.7, 1.0, fract(p.y * 1.8 - TIME * 0.45 + id));
		col = mix(vec3(0.12,0.46,0.55), vec3(0.57,0.78,0.8), 0.5 + 0.5 * sin(id));
		col *= (0.78 + flicker * 0.22 - 0.34 * roll) * (0.92 + 0.08 * sin(p.y * 185.0));
	}
	ALBEDO = col;
	EMISSION = col * power;
	ROUGHNESS = 0.19;
}
