shader_type spatial;
render_mode blend_add, depth_draw_never, cull_disabled, shadows_disabled, ambient_light_disabled;
uniform float opacity = 0.3;

void fragment() {
	// A soft needle with a bright leading end. The quad faces the side camera.
	float core = 1.0 - smoothstep(0.04, 0.5, abs(UV.x - 0.5));
	float taper = smoothstep(0.0, 0.24, UV.y) * (1.0 - smoothstep(0.32, 1.0, UV.y));
	ALPHA = opacity * core * taper * COLOR.a;
	ALBEDO = vec3(0.58, 0.68, 0.8);
	EMISSION = vec3(0.46, 0.60, 0.78);
}

void light() {
	// Light scatters through the drop from either side, including shop lights behind it.
	if (!LIGHT_IS_DIRECTIONAL) {
		DIFFUSE_LIGHT += ALBEDO * LIGHT_COLOR * ATTENUATION * 0.46;
	}
}
