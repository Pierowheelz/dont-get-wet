// Rain-soaked ground (sidewalk, asphalt). World-space XZ mapping so adjacent ground pieces tile
// seamlessly; darker albedo + low roughness everywhere (wetness), plus a noise-driven puddle mask
// where the surface becomes a near-mirror with animated rain ripples.
// Hand-written; its parameters are set per material by tools/blender/gen_materials.py.
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rough_tex : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D puddle_noise : hint_default_black, filter_linear_mipmap, repeat_enable;
uniform vec4 tint : source_color = vec4(1.0);
uniform float tile_size = 2.0;          // metres per texture repeat
uniform float wetness : hint_range(0.0, 1.0) = 1.0;
uniform float puddle_amount : hint_range(0.0, 1.0) = 0.35;
uniform float puddle_scale = 8.0;       // metres per puddle-noise repeat
uniform bool world_uv = true;
uniform float ripple_strength = 0.6;
uniform float ripple_density = 3.0;     // ripple cells per metre
uniform float ripple_speed = 1.1;

// Per street, shared with rain particles. Leave the asphalt and unbound previews wet.
uniform sampler2D cover_map : filter_nearest, repeat_disable;
uniform vec4 cover_rect = vec4(0.0);
varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

vec2 ripples(vec2 p, float t) {
	vec2 cell = floor(p);
	vec2 f = fract(p);
	vec2 acc = vec2(0.0);
	for (int i = -1; i <= 1; i++) {
		for (int j = -1; j <= 1; j++) {
			vec2 c = cell + vec2(float(i), float(j));
			float h = hash12(c);
			vec2 centre = vec2(float(i), float(j)) + vec2(hash12(c + 1.7), hash12(c + 3.1));
			float phase = fract(t + h);
			vec2 d = f - centre;
			float r = length(d);
			float ring = phase * 0.9;
			float w = sin((r - ring) * 40.0) * (1.0 - smoothstep(0.0, 0.12, abs(r - ring))) * (1.0 - phase);
			acc += d / max(r, 1e-3) * w;
		}
	}
	return acc;
}

void fragment() {
	vec2 uv = world_uv ? vec2(world_pos.x, world_pos.z) / tile_size : UV;
	vec3 base_color = texture(albedo_tex, uv).rgb;
	vec3 alb = base_color * tint.rgb;
	float base_r = texture(rough_tex, uv).r;
	vec3 nm = texture(normal_tex, uv).rgb;

	float exposed = 1.0;
	if (cover_rect.z > 0.0) {
		vec2 c = (world_pos.xz - cover_rect.xy) / cover_rect.zw;
		vec2 inset = vec2(0.16,0.21) / cover_rect.zw;
		float shelter = 0.0;
		for (int i = -1; i <= 1; i++) {
			float kind = texture(cover_map, c + inset * float(i)).g;
			shelter += (kind == 4.0 ? 0.44 : min(kind, 1.0)) / 3.0;
		}
		exposed -= shelter;
	}
	float n = texture(puddle_noise, world_pos.xz / puddle_scale).r;
	float thr = 1.0 - puddle_amount;
	// Water runs under awnings and collects in hollows even where no drops are falling.
	float puddle = smoothstep(thr, thr + 0.075, n) * wetness;
	float cavity = 1.0 - clamp(dot(base_color, vec3(0.333)) * 1.6, 0.0, 1.0);
	float damp = clamp(wetness * (0.75 + 0.25 * cavity) + smoothstep(thr - 0.12, thr, n) * 0.3, 0.0, 1.0);
	if (cover_rect.z > 0.0) {
		// Follow the concrete texture's three-by-six running bond. Its mortar
		// lines otherwise disappear into the mipmaps at the side camera angle.
		vec2 slab = uv * vec2(3.0, 6.0);
		slab.x += 0.5 * mod(floor(slab.y), 2.0);
		vec2 edge = (0.5 - abs(fract(slab) - 0.5)) * vec2(2.0, 1.0);
		float joint = 1.0 - smoothstep(0.008, 0.046, min(edge.x, edge.y));
		float shade = mix(0.84, 1.12, hash12(floor(slab)));
		alb *= shade * (1.0 - 0.62 * joint * (1.0 - puddle));
		damp *= mix(0.94, 1.0, exposed);
	}

	alb *= mix(1.0, 0.42, damp);
	alb = mix(alb, alb * 0.55, puddle);
	float rough = mix(base_r, base_r * 0.1 + 0.03, damp);
	rough = mix(rough, 0.03, puddle);

	// Rings only show on standing water: skip their cost on the two thirds of the ground that is merely damp.
	vec2 rp = vec2(0.0);
	if (puddle * exposed > 0.004) {
		rp = ripples(world_pos.xz * ripple_density, TIME * ripple_speed) * ripple_strength * puddle * exposed;
	}
	vec3 flat_n = vec3(0.5, 0.5, 1.0);
	nm = mix(nm, flat_n, clamp(puddle + damp * 0.42, 0.0, 1.0));
	nm.xy += rp * 0.5;

	ALBEDO = alb;
	// A narrow reflection of the sky remains visible between pools of street
	// light. A ripple catches it more strongly on the side facing the sky.
	float grazing = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	float glint = max(0.0, rp.y - 0.04);
	EMISSION = vec3(0.055, 0.085, 0.13) * (grazing * puddle * mix(0.25, 0.74, exposed) + glint);
	ROUGHNESS = clamp(rough, 0.02, 1.0);
	METALLIC = 0.0;
	SPECULAR = mix(0.5, 0.85, puddle);
	NORMAL_MAP = nm;
	NORMAL_MAP_DEPTH = 1.0;
}
