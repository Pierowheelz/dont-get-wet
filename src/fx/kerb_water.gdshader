shader_type spatial;
render_mode depth_draw_never;
varying vec2 pos;
void vertex() {
	pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
}
void fragment() {
	float u = pos.x - TIME * 0.58;
	float eddy = sin(pos.y * 53.0 + 1.6 * sin(u * 4.0)) + sin(u * 13.0 + pos.y * 22.0);
	float width = 0.74 + sin(pos.x * 3.8) * 0.12 + eddy * 0.05;
	ALPHA = (1.0 - smoothstep(width - 0.19, width, UV.y)) * 0.86;
	NORMAL_MAP = vec3(0.5 + 0.04 * sin(u * 8.0), 0.5 + 0.075 * eddy, 1.0);
	ALBEDO = vec3(0.016, 0.022, 0.029);
	EMISSION = vec3(0.055, 0.069, 0.088) * smoothstep(1.32, 2.0, eddy);
	ROUGHNESS = 0.04;
	SPECULAR = 0.96;
}
