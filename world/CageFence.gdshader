// Cage fence material: procedural chain-link (or solid, for posts and rails) that turns
// see-through wherever it would block the view of the fight:
//   - near the camera (the camera can move through or behind the fence)
//   - between the camera and either fighter
shader_type spatial;
render_mode blend_mix, cull_disabled, depth_draw_never, specular_schlick_ggx;

uniform vec4 color : source_color = vec4(0.12, 0.12, 0.14, 1.0);
uniform bool chain_link = true;
uniform vec2 panel_size = vec2(3.5, 1.7);   // metres: UV 0..1 maps to this
uniform float cell = 0.075;                 // diamond size (metres)
uniform float wire = 0.11;                  // wire thickness as a share of the cell
uniform float max_alpha = 0.92;
// Fighters' chest/head points in world space (set every frame by the arena).
uniform vec3 focus_a = vec3(0.0, 1.3, 0.5);
uniform vec3 focus_b = vec3(0.0, 1.3, -0.5);
uniform float clear_radius = 0.9;           // see-through tunnel radius around each sight line
uniform float near_fade_start = 0.6;        // fully clear this close to the camera...
uniform float near_fade_end = 2.2;          // ...fully visible from here

varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

// 0 inside the tunnel from the camera to `target`, 1 outside it.
float sight_clear(vec3 cam, vec3 target, vec3 p) {
	vec3 seg = target - cam;
	float len2 = max(dot(seg, seg), 0.0001);
	float t = clamp(dot(p - cam, seg) / len2, 0.0, 1.0);
	float d = length(p - (cam + seg * t));
	// Only fade fence in FRONT of the fighter (t < 1), never behind them.
	float in_front = 1.0 - step(0.999, t);
	return mix(1.0, smoothstep(clear_radius * 0.55, clear_radius, d), in_front);
}

void fragment() {
	float coverage = 1.0;
	if (chain_link) {
		// Diamond mesh: two families of diagonal wires, anti-aliased with screen derivatives.
		vec2 uv = UV * panel_size / cell;
		vec2 diag = vec2(uv.x + uv.y, uv.x - uv.y);
		vec2 to_wire = 0.5 - abs(fract(diag) - 0.5); // 0 on a wire, 0.5 mid-diamond
		vec2 w = fwidth(diag);
		float a1 = 1.0 - smoothstep(wire - w.x, wire + w.x, to_wire.x);
		float a2 = 1.0 - smoothstep(wire - w.y, wire + w.y, to_wire.y);
		coverage = max(a1, a2);
		// Far away the wires blend into a light haze instead of shimmering.
		float far = clamp(max(w.x, w.y) * 1.5, 0.0, 1.0);
		coverage = mix(coverage, 0.35, far);
	}
	vec3 cam = CAMERA_POSITION_WORLD;
	float fade = smoothstep(near_fade_start, near_fade_end, distance(world_pos, cam));
	fade = min(fade, sight_clear(cam, focus_a, world_pos));
	fade = min(fade, sight_clear(cam, focus_b, world_pos));
	ALBEDO = color.rgb;
	ROUGHNESS = chain_link ? 0.45 : 0.7;
	METALLIC = chain_link ? 0.6 : 0.0;
	ALPHA = coverage * fade * max_alpha * color.a;
}
