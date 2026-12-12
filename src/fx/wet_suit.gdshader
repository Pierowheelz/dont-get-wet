shader_type spatial;
// Cloth wicks unevenly across the weave. Use UVs so the wet boundary moves with the suit.
uniform sampler2D cloth : source_color, filter_linear_mipmap_anisotropic;
uniform float wetness = 0.0;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1,311.7))) * 43758.5453);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = smoothstep(vec2(0.0), vec2(1.0), fract(p));
	return mix(mix(hash(i), hash(i+vec2(1,0)), f.x),
		mix(hash(i+vec2(0,1)), hash(i+vec2(1,1)), f.x), f.y);
}

void fragment() {
	float patchiness = noise(UV * 18.0) * 0.7 + noise(UV * 58.0) * 0.3;
	float water = smoothstep(0.0, 0.36, wetness - patchiness * 0.64);
	ALBEDO = texture(cloth, UV).rgb * vec3(0.88,0.86,0.85) * mix(1.0, 0.38, water);
	ROUGHNESS = mix(0.87, 0.39, water);
	SPECULAR = mix(0.44, 0.62, water);
}
