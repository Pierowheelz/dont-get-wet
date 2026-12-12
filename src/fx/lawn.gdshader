shader_type spatial;
uniform bool wild;
varying vec2 ground;
void vertex() {
	ground = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
}
float hash(vec2 p) {
	return fract(sin(dot(p, vec2(59.8, 73.7))) * 43758.54);
}
float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = smoothstep(vec2(0.0), vec2(1.0), fract(p));
	return mix(mix(hash(i), hash(i+vec2(1,0)), f.x),
		mix(hash(i+vec2(0,1)), hash(i+vec2(1,1)), f.x), f.y);
}
void fragment() {
	float growth = noise(ground * 1.2) * 0.64 + noise(ground * 5.4) * 0.36;
	float blade = noise(ground * vec2(37.0, 13.0));
	vec3 tips = wild ? vec3(0.23,0.17,0.046) : vec3(0.094,0.18,0.04);
	ALBEDO = mix(vec3(0.02,0.045,0.012), tips, smoothstep(0.25,0.87,growth)) * (0.58 + blade * 0.75);
	ROUGHNESS = mix(0.43,0.88,growth);
}
