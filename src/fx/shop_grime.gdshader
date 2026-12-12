shader_type spatial;
// Window panes use individual 0..1 UVs. Keep the middle clearer than
// the putty lines, with old vertical water marks below the transom.
uniform sampler2D wear : repeat_enable, filter_linear_mipmap;
varying vec2 wall;

void vertex() {
	wall = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xy;
}

void fragment() {
	vec2 edge = min(UV, 1.0 - UV);
	float dust = texture(wear, wall * vec2(0.58, -0.43)).r;
	float run = texture(wear, wall * vec2(2.4, -0.16)).g;
	float dirt = 1.0 - smoothstep(0.0, 0.14, min(edge.x, edge.y) + 0.22 * (dust - 0.5));
	dirt = clamp(dirt + 0.55 * smoothstep(0.47, 0.73, run) + 0.35 * (1.0 - dust), 0.0, 1.0);
	ALBEDO = mix(vec3(0.052, 0.068, 0.064), vec3(0.13, 0.095, 0.058), dirt);
	ROUGHNESS = 0.13 + 0.47 * dirt;
	SPECULAR = 0.65;
	ALPHA = 0.14 + 0.48 * dirt;
}
