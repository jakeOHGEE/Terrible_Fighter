shader_type spatial;
// Blood, cuts and bruises painted ON the skin: a second pass over the fighter's own head and torso
// mesh (material next_pass). It has no geometry of its own, so it can't float, lag or clip.
// The blood itself is a mask SkinBlood.gd paints (r = how much, g = when, for drying); the four
// cuts are drawn from the fight state.
render_mode blend_mix, depth_draw_never, cull_back;

uniform sampler2D blood_map : repeat_enable, filter_linear;
uniform float map_rows = 416.0;
uniform float now = 0.0;
uniform bool is_head = true;
uniform vec4 region[3]; // first row, rows, core half-length, radius: head, neck, chest
uniform vec4 cuts[4];   // open 0..1, worst 0..1, bruising 0..1, taped 0/1
uniform vec4 spots[4];  // angle from the front, height, tilt, seed
uniform vec4 face[2];   // nose, mouth: bleeding 0..1, what it has taken 0..1, angle and height it bleeds from first
uniform vec2 face_other[2]; // the other nostril, the other corner of the mouth
uniform float stamp_seconds = 3.0;

varying vec3 lp;       // position on the body part at rest
varying flat int reg;  // which part, -1 = no blood here (arms)

float arc(float y, float c, float r) {
	float a = abs(y);
	return sign(y) * (a <= c ? a : c + r * asin(clamp((a - c) / r, 0.0, 1.0)));
}

float hash(float x) {
	return fract(sin(x * 91.17) * 4375.85);
}

float wobble(float x, float s) {
	float i = floor(x);
	return mix(hash(i + s), hash(i + 1.0 + s), smoothstep(0.0, 1.0, fract(x))) - 0.5;
}

void vertex() {
	if (is_head) {
		lp = VERTEX;
		reg = 0;
	} else {
		lp = vec3(UV.x, UV2.x, UV.y);
		reg = int(UV2.y + 0.5) - 1;
	}
	VERTEX += NORMAL * 0.0006;
}

// Lays `c` over what is there already.
void over(inout vec3 col, inout float a, vec3 c, float ca) {
	float out_a = ca + a * (1.0 - ca);
	col = out_a > 0.0001 ? (c * ca + col * a * (1.0 - ca)) / out_a : c;
	a = out_a;
}

void fragment() {
	if (reg < 0) {
		discard;
	}
	vec4 rg = region[reg];
	float ang = atan(lp.x, -lp.z);
	float s = arc(lp.y, rg.z, rg.w);
	float half_len = rg.z + rg.w * PI * 0.5;
	vec2 uv = vec2(ang / TAU + 0.5, (rg.x + 1.0 + (s + half_len) / (2.0 * half_len) * (rg.y - 2.0)) / map_rows);
	vec2 b = textureLod(blood_map, uv, 0.0).rg;

	vec3 col = vec3(0.0);
	float a = 0.0;
	float rough = 0.6;
	float height = 0.0;

	// Bruising first: it is under the skin.
	if (is_head) {
		for (int i = 0; i < 4; i++) {
			vec2 d = vec2(ang - spots[i].x, 0.0) * rg.w;
			d.y = s - arc(spots[i].y, rg.z, rg.w);
			float size = 0.024 + 0.016 * cuts[i].z;
			float m = exp(-dot(d, d) / (size * size)) * smoothstep(0.12, 1.0, cuts[i].z);
			over(col, a, mix(vec3(0.5, 0.12, 0.12), vec3(0.26, 0.06, 0.16), cuts[i].z), m * 0.6);
		}
	}

	// A nose and a mouth that have been hit a lot are red and puffy.
	if (is_head) {
		vec2 nd = vec2(ang * rg.w / 0.016, (s - arc(face[0].w + 0.014, rg.z, rg.w)) / 0.021);
		over(col, a, vec3(0.62, 0.13, 0.12), exp(-dot(nd, nd)) * smoothstep(0.1, 1.0, face[0].y) * 0.5);
		vec2 md = vec2(ang * rg.w / 0.027, (s - arc(face[1].w, rg.z, rg.w)) / 0.011);
		over(col, a, vec3(0.52, 0.07, 0.09), exp(-dot(md, md)) * smoothstep(0.1, 1.0, face[1].y) * 0.55);
	}

	// Blood on the skin.
	float cover = smoothstep(0.1, 0.5, b.r);
	float age = max(0.0, now - b.g * 255.0 * stamp_seconds);
	float wet = 1.0 - smoothstep(6.0, 50.0, age);
	vec3 blood = mix(vec3(0.2, 0.022, 0.016), vec3(0.56, 0.01, 0.018), wet);
	blood *= mix(1.0, 0.6, smoothstep(0.7, 1.0, b.r)); // deep where it runs thick
	over(col, a, blood, cover * mix(0.8, 0.95, wet));
	rough = mix(rough, mix(0.62, 0.16, wet), cover);
	height = cover * wet * 0.0016;

	if (is_head) {
		// The nostrils it comes out of, and the lips it seeps between.
		float side_a = face[0].x * smoothstep(0.0, 0.12, face[0].x);
		float side_b = smoothstep(0.32, 0.55, face[0].x);
		vec2 n1 = vec2((ang - face[0].z) * rg.w, s - arc(face[0].w, rg.z, rg.w));
		vec2 n2 = vec2((ang - face_other[0].x) * rg.w, s - arc(face_other[0].y, rg.z, rg.w));
		float rag = (sin(ang * 41.0 + 1.3 + s * 260.0) + sin(s * 610.0 - ang * 23.0)) * 0.00045;
		float rim = max((1.0 - smoothstep(0.0032, 0.0062, length(n1 * vec2(1.0, 0.8)) + rag)) * step(0.001, face[0].x),
			(1.0 - smoothstep(0.0030, 0.0058, length(n2 * vec2(1.0, 0.8)) - rag)) * side_b);
		// Under it the upper lip stays smeared: wider the longer it has bled.
		float lip_y = s - arc(mix(face[0].w, face[1].w, 0.45), rg.z, rg.w);
		float smear = (1.0 - smoothstep(0.35, 1.0, length(vec2(ang * rg.w / mix(0.007, 0.019, side_a), lip_y / 0.0155)) + rag * 160.0)) * smoothstep(0.1, 0.5, face[0].x);
		float seam_y = s - arc(face[1].w, rg.z, rg.w) - ang * ang * 0.012;
		float wide = mix(0.010, 0.027, smoothstep(0.0, 0.8, face[1].x));
		float seam_x = ang - face[1].z * (1.0 - smoothstep(0.1, 0.6, face[1].x));
		float seam = (1.0 - smoothstep(0.7, 1.0, abs(seam_x) * rg.w / wide))
			* (1.0 - smoothstep(0.0, 1.0, abs(seam_y + rag * 0.6) / mix(0.0022, 0.0062, face[1].x))) * step(0.001, face[1].x);
		over(col, a, vec3(0.42, 0.012, 0.018), smear * 0.7);
		float deep = max(rim, seam);
		over(col, a, vec3(0.36, 0.006, 0.012), deep * 0.92);
		rough = mix(rough, 0.18, max(deep, smear * 0.7));
		for (int i = 0; i < 4; i++) {
			float open = cuts[i].x;
			float worst = cuts[i].y;
			if (worst <= 0.0) {
				continue;
			}
			vec2 d = vec2((ang - spots[i].x) * rg.w, s - arc(spots[i].y, rg.z, rg.w));
			float ct = cos(spots[i].z);
			float st = sin(spots[i].z);
			d = vec2(d.x * ct + d.y * st, d.y * ct - d.x * st);
			float len = mix(0.011, 0.031, worst);
			float e = 1.0 - (d.x * d.x) / (len * len);
			// A split, not a drawn line: ragged edges, widest in the middle, no two the same.
			float jag = wobble(d.x * 170.0, spots[i].w) * 0.0035 * (0.35 + worst) + wobble(d.x * 900.0, spots[i].w + 7.0) * 0.0012;
			float across = abs(d.y + jag);
			float gap = open > 0.0 ? mix(0.0011, 0.0062, open) * max(e, 0.0) : 0.0;
			float on = smoothstep(0.0, 0.12, e);
			float raw = (1.0 - smoothstep(gap + 0.0008, gap + 0.0055, across)) * on;
			over(col, a, vec3(0.55, 0.06, 0.06), raw * mix(0.35, 0.85, open));
			float line = (1.0 - smoothstep(max(gap - 0.0008, 0.0004), gap + 0.0009, across)) * on;
			over(col, a, vec3(0.13, 0.004, 0.008), line * 0.96);
			rough = mix(rough, mix(0.5, 0.12, step(0.001, open)), line);
			height = mix(height, -0.0022 * open, line);
			// Closed up by the corner: strips across the cut.
			if (cuts[i].w > 0.0) {
				float n = 0.0;
				for (int k = -1; k <= 1; k++) {
					float x0 = float(k) * (len * 0.55 + 0.002);
					n = max(n, (1.0 - smoothstep(0.0028, 0.0036, abs(d.x - x0)))
						* (1.0 - smoothstep(0.0125, 0.0135, abs(d.y))));
				}
				n *= cuts[i].w;
				over(col, a, vec3(0.86, 0.82, 0.74), n);
				rough = mix(rough, 0.9, n);
				height = mix(height, 0.0012, n);
			}
		}
	}
	if (a < 0.01) {
		discard;
	}
	// A slight ridge, so wet blood and the edges of a cut catch the light.
	vec3 dx = dFdx(VERTEX);
	vec3 dy = dFdy(VERTEX);
	vec3 r1 = cross(dy, NORMAL);
	vec3 r2 = cross(NORMAL, dx);
	float det = dot(dx, r1);
	vec3 grad = sign(det) * (dFdx(height) * r1 + dFdy(height) * r2);
	NORMAL = normalize(max(abs(det), 1e-12) * NORMAL - grad);
	ALBEDO = col;
	ALPHA = a;
	ROUGHNESS = rough;
	SPECULAR = 0.55;
}
