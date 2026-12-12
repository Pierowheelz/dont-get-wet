shader_type spatial;
// Peeling enamel exposes rust around the fixings and along the lower lip.
uniform sampler2D lettering : source_color, filter_linear_mipmap_anisotropic;
uniform sampler2D wear : repeat_enable, filter_linear_mipmap;
uniform float glow = 0.0;

void fragment() {
	vec2 edge = min(UV, 1.0 - UV);
	float grain = texture(wear, UV * vec2(1.4, 0.29)).r;
	float streak = texture(wear, UV * vec2(3.4, 0.19)).r;
	float rim = 1.0 - smoothstep(0.0, 0.15, min(edge.x * 5.0, edge.y));
	float chips = 1.0 - smoothstep(0.30, 0.38, grain - rim * 0.18);
	vec3 paint = texture(lettering, UV).rgb * vec3(0.91, 0.73, 0.48);
	paint *= clamp(grain + streak - 0.24, 0.14, 1.0);
	ALBEDO = mix(paint, vec3(0.12, 0.051, 0.02), chips);
	EMISSION = paint * (1.0 - chips) * glow;
	ROUGHNESS = 0.84;
}
