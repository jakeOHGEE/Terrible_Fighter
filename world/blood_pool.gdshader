shader_type spatial;
// Blood on the canvas: flat quads with a ragged round edge, one draw call for all of them.
// INSTANCE_CUSTOM: x = when it last got fresh blood, y = seed.
render_mode blend_mix, depth_draw_never, cull_back;

uniform float now = 0.0;

varying flat vec2 info;

void vertex() {
	info = INSTANCE_CUSTOM.xy;
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float an = atan(p.y, p.x);
	float edge = 0.78 + 0.1 * sin(an * 3.0 + info.y * 6.0) + 0.07 * sin(an * 7.0 + info.y * 17.0);
	float r = length(p) / edge;
	float wet = 1.0 - smoothstep(10.0, 90.0, now - info.x);
	ALBEDO = mix(vec3(0.15, 0.018, 0.014), vec3(0.33, 0.006, 0.01), wet) * mix(1.0, 0.8, smoothstep(0.5, 0.9, r));
	ALPHA = (1.0 - smoothstep(0.88, 1.0, r)) * mix(0.8, 0.94, wet);
	ROUGHNESS = mix(0.75, 0.15, wet);
	SPECULAR = 0.55;
}
