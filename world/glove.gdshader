shader_type spatial;
// Boxing glove leather (see GloveMesh.gd): grain, panels, seams, stitching and creases are all drawn here
// from where a point sits on the glove, so they need no textures and no extra geometry.
// COLOR.r says which piece it is: 0 shell, 0.5 thumb, 1 cuff.

uniform vec4 base_color : source_color = vec4(0.8, 0.1, 0.1, 1.0);
// Padding squashed flat against what it hits: xyz = direction in glove space, w = how far out the
// glove still reaches that way (m). 0 = not pressed.
instance uniform vec4 press = vec4(0.0);

varying vec3 p;      // glove space, cm
varying float piece;

float hash(vec3 q) {
	q = fract(q * 0.3183099 + vec3(0.1, 0.17, 0.13));
	q *= 17.0;
	return fract(q.x * q.y * q.z * (q.x + q.y + q.z));
}

float noise(vec3 q) {
	vec3 i = floor(q);
	vec3 f = fract(q);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(hash(i), hash(i + vec3(1, 0, 0)), f.x), mix(hash(i + vec3(0, 1, 0)), hash(i + vec3(1, 1, 0)), f.x), f.y),
		mix(mix(hash(i + vec3(0, 0, 1)), hash(i + vec3(1, 0, 1)), f.x), mix(hash(i + vec3(0, 1, 1)), hash(i + vec3(1, 1, 1)), f.x), f.y), f.z);
}

float round_box(vec2 q, vec2 half_size, float r) {
	vec2 d = abs(q) - half_size + r;
	return length(max(d, vec2(0.0))) + min(max(d.x, d.y), 0.0) - r;
}

void vertex() {
	p = VERTEX * 100.0;
	piece = COLOR.r;
	if (press.w > 0.0) {
		float over = dot(VERTEX, press.xyz) - press.w;
		if (over > 0.0) {
			VERTEX -= press.xyz * over * 0.92;
		}
		// The padding that is pushed in comes out round the edge.
		float near = smoothstep(-0.035, -0.004, over) * (1.0 - smoothstep(0.0, 0.012, over));
		vec3 side = VERTEX - press.xyz * dot(VERTEX, press.xyz);
		VERTEX += normalize(side + vec3(1e-5)) * near * 0.004;
	}
}

void fragment() {
	float px = max(length(fwidth(p)), 1e-4);            // cm per pixel: fine detail fades out with distance
	float near = 1.0 - smoothstep(0.12, 0.45, px);
	vec3 col = base_color.rgb;
	float rough = 0.42;
	float h = 0.0;                                      // surface height, cm
	float seam = 1e3;                                   // distance to the nearest seam, cm
	float along = 0.0;                                  // and how far along it (for the stitches)

	if (piece < 0.25) {
		// Palm: a softer, darker panel under the hand, sewn into the shell.
		float d = round_box(p.xy + vec2(0.0, 4.0), vec2(4.7, 6.6), 2.2);
		float under = smoothstep(-1.2, -2.0, p.z);
		float palm = under * smoothstep(0.04, -0.04, d);
		col = mix(col, base_color.rgb * 0.16 + vec3(0.02), palm);
		rough = mix(rough, 0.62, palm);
		if (p.z < -1.4) {
			seam = abs(d);
			along = p.x + p.y;
		}
		// The long seam down the little-finger side.
		float side_seam = length(vec2(p.z + 1.3, max(0.0, p.y - 5.0)));
		if (abs(p.x) > 3.0 && side_seam < seam) {
			seam = side_seam;
			along = p.y;
		}
		// Creases where the leather gathers over the closed fingers and behind the knuckles.
		float gather = smoothstep(2.0, 4.5, abs(p.x)) * smoothstep(-1.0, 3.0, p.y) * smoothstep(8.0, 4.5, p.y) * smoothstep(1.5, -2.5, p.z);
		h -= 0.05 * gather * smoothstep(0.45, 0.8, noise(vec3(p.x * 0.5, p.y * 2.3, p.z * 0.6)));
		// Binding where the shell meets the cuff.
		float bind = smoothstep(-8.75, -8.95, p.y);
		col = mix(col, base_color.rgb * 0.16 + vec3(0.02), bind);
		h += 0.1 * bind;
	} else if (piece < 0.75) {
		seam = abs(p.z + 0.35 * (p.y * 0.22) + 1.6);
		along = p.y;
		seam = p.y > 4.6 ? 1e3 : seam;
		h -= 0.03 * smoothstep(0.5, 0.85, noise(vec3(p.x * 0.6, p.y * 2.0, p.z * 0.6)));
	} else {
		// Cuff: strap in the dark leather, light trim at the opening, a plain label on the back of the wrist.
		vec3 dark = base_color.rgb * 0.16 + vec3(0.02);
		col = dark;
		rough = 0.5;
		float trim = smoothstep(-10.35, -10.45, p.y);
		col = mix(col, vec3(0.82, 0.8, 0.76), trim);
		float label = smoothstep(0.05, -0.05, round_box(p.xy + vec2(0.0, 7.4), vec2(2.7, 1.5), 0.3)) * step(0.0, p.z);
		col = mix(col, vec3(0.86, 0.84, 0.8), label);
		h += 0.03 * label;
		seam = min(abs(p.y + 5.3), abs(p.y + 9.7));
		along = atan(p.z, p.x) * 5.0;
	}

	// Seam: a groove with a row of stitches just beside it.
	float groove = 1.0 - smoothstep(0.02, 0.16 + px, seam);
	h -= 0.09 * groove;
	col *= 1.0 - 0.45 * groove * (1.0 - smoothstep(0.3, 1.2, px));
	float stitch = (1.0 - smoothstep(0.03, 0.06 + px * 0.5, abs(seam - 0.3))) * smoothstep(0.25, 0.4, abs(fract(along * 1.9) - 0.5) * 2.0);
	col = mix(col, vec3(0.8, 0.78, 0.72), stitch * 0.7 * near);
	h += 0.04 * stitch;

	// Leather: fine grain and a slightly uneven polish.
	h += 0.016 * near * (noise(p * 9.0) + 0.5 * noise(p * 21.0));
	float worn = noise(p * 0.7);
	rough += 0.12 * (worn - 0.5) + 0.05 * near * noise(p * 9.0);
	col *= 0.94 + 0.12 * worn;

	// Bump from the height, using how it changes across the screen.
	vec3 dx = dFdx(VERTEX) * 100.0;
	vec3 dy = dFdy(VERTEX) * 100.0;
	vec3 r1 = cross(dy, NORMAL);
	vec3 r2 = cross(NORMAL, dx);
	float det = dot(dx, r1);
	vec3 grad = sign(det) * (dFdx(h) * r1 + dFdy(h) * r2);
	NORMAL = normalize(abs(det) * NORMAL - grad * (1.0 - smoothstep(0.2, 0.8, px)));

	ALBEDO = col;
	ROUGHNESS = clamp(rough, 0.2, 0.9);
	SPECULAR = 0.5;
}
