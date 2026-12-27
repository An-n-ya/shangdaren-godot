shader_type spatial;
render_mode specular_schlick_ggx;

uniform sampler2D atlas : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform int tile;
uniform bool marks;
uniform bool drawn;
uniform int accent;
uniform bool jing = false;
uniform float seconds = 0.0;
// 手牌上端字印的等比缩放和水平偏移。背面、牌河以及明牌用原图。
uniform vec2 stamp = vec2(1.0, 0.0);

float _hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float _flecks(vec2 xy, float scale, float threshold) {
	vec2 g = xy * scale;
	vec2 id = floor(g);
	vec2 f = fract(g) - 0.5;
	float h = _hash12(id);
	if (h < threshold) {
		return 0.0;
	}
	vec2 jitter = (vec2(_hash12(id + 17.3), _hash12(id + 41.7)) - 0.5) * 0.48;
	vec2 d = f - jitter;
	float ang = h * 6.2831853;
	float c = cos(ang);
	float s = sin(ang);
	vec2 r = vec2(d.x * c - d.y * s, d.x * s + d.y * c);
	// Irregular hammered gold-leaf flake (洒金箔)
	float shape = abs(r.x) * 1.1 + abs(r.y) * 1.65;
	float radius = mix(0.08, 0.22, fract(h * 19.3));
	return 1.0 - smoothstep(radius * 0.55, radius, shape);
}

void fragment() {
	vec2 cell = vec2(float(tile % 6), float(tile / 6));
	vec2 paper = UV;
	if (stamp.x < 1.0 && UV.y < 0.32) {
		paper.x = clamp((UV.x - 0.5 - stamp.y) / stamp.x + 0.5, 0.0, 1.0);
		paper.y = min(UV.y / stamp.x, 0.32);
	}
	vec2 at = (cell + mix(vec2(0.018,0.005), vec2(0.982,0.995), paper)) / vec2(6.,4.);
	vec3 ink = texture(atlas, at).rgb;
	vec2 xy = UV * vec2(1., 118./29.);
	vec2 edge = min(xy, vec2(1.,118./29.) - xy);
	float dist = min(edge.x, edge.y);
	float aa = max(fwidth(dist), 0.003);
	vec3 glow = vec3(0.0);
	float rough = 0.74;
	float spec = 0.17;
	float metal = 0.0;
	if (jing) {
		// Isolate xuan paper from red/green/black calligraphy strokes in linear RGB.
		float paper_mask = smoothstep(0.22, 0.55, min(ink.r, min(ink.g, ink.b)));
		// Mirrored longitudinal coordinate so both card heads catch light symmetrically.
		float sy = min(xy.y, 118.0 / 29.0 - xy.y);
		float edge_fade = exp(-dist * 8.5);
		// Natural antique gilded xuan paper (淡金洒金笺): warm parchment center, softly aged gold edge.
		vec3 tint_center = vec3(1.0, 0.90, 0.64);
		vec3 tint_edge = vec3(0.92, 0.72, 0.34);
		vec3 paper_col = ink * mix(tint_center, tint_edge, edge_fade * 0.78);
		// Keep calligraphy strokes natural and crisp.
		vec3 stroke_col = ink * 0.92;
		ink = mix(stroke_col, paper_col, paper_mask);

		// Fine, restrained gold-leaf flecks (细洒金箔) catching subtle light.
		float flake_lg = _flecks(xy + vec2(0.3, 0.7), 12.5, 0.74);
		float flake_sm = _flecks(xy + vec2(4.1, 1.9), 24.0, 0.68);
		float flecks = clamp(flake_lg * 0.85 + flake_sm * 0.55, 0.0, 1.0) * paper_mask;

		// Slow, silky paper sheen gliding like warm lantern reflection.
		float breath = 0.5 + 0.5 * sin(seconds * 1.5);
		float diag = xy.x * 0.62 + sy * 0.52;
		float sweep = fract(seconds * 0.22 + 0.24) * 3.2 - 0.60;
		float d_sweep = diag - sweep;
		float sheen = exp(-d_sweep * d_sweep * 9.0);
		float sheen_core = exp(-d_sweep * d_sweep * 46.0);
		float ndotv = clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0);
		float fresnel = pow(1.0 - ndotv, 2.6);

		// Refined antique-bronze hairline inner frame (古金细框) & subtle edge warmth.
		float inner_line = 1.0 - smoothstep(0.008, 0.008 + aa, abs(dist - 0.068));
		float corner_d = max(edge.x, edge.y);
		float corner_notch = (1.0 - smoothstep(0.028, 0.028 + aa, abs(edge.x - 0.068) + abs(edge.y - 0.068)))
			* step(corner_d, 0.125);
		float filigree = max(inner_line, corner_notch) * paper_mask;
		float rim_wash = (1.0 - smoothstep(0.032 - aa, 0.032 + aa, dist)) * 0.42;

		// Blend delicate antique gold flecks, fine trim, and translucent silk sheen.
		vec3 antique_gold = vec3(0.70, 0.45, 0.12);
		vec3 pale_gold = vec3(0.98, 0.86, 0.52);
		vec3 soft_pearl = vec3(1.0, 0.94, 0.76);
		ink = mix(ink, mix(antique_gold, pale_gold, 0.45 + 0.55 * sheen), flecks * 0.48);
		ink = mix(ink, antique_gold, filigree * 0.58);
		ink = mix(ink, vec3(0.82, 0.58, 0.20), rim_wash);
		ink += paper_mask * (pale_gold * sheen * 0.10 + soft_pearl * sheen_core * 0.12);

		// Understated physical sheen: feels like real gilded rice paper under lantern light.
		float foil_factor = clamp(flecks * 0.75 + filigree * 0.65 + sheen * 0.60, 0.0, 1.0);
		rough = mix(0.68, 0.30, foil_factor);
		metal = clamp(0.04 + flecks * 0.28 + filigree * 0.24 + sheen * 0.10, 0.0, 0.36) * paper_mask;
		spec = 0.34;
		glow = paper_mask * (
			vec3(0.022, 0.015, 0.004) * (0.85 + 0.30 * breath)
			+ vec3(0.045, 0.030, 0.007) * edge_fade * 0.55
			+ vec3(0.11, 0.082, 0.026) * (sheen * 0.45 + sheen_core * 0.65)
			+ vec3(0.09, 0.064, 0.016) * flecks * (0.20 + 0.80 * sheen)
			+ vec3(0.04, 0.028, 0.007) * fresnel
		);
	}
	if (accent != 0) {
		vec3 tint = accent == 1 ? vec3(0.16,0.70,0.52) : vec3(1.,0.56,0.08);
		float width = accent == 3 ? 0.065 : 0.04;
		ink = mix(ink, tint, 1.0 - smoothstep(width-aa, width+aa, dist));
		if (accent == 3) {
			glow += vec3(0.15,0.075,0.004);
		}
	}
	if (drawn) {
		float r = distance(xy, vec2(.18,.17));
		ink = mix(ink,vec3(0.62,0.035,0.015), (1.-smoothstep(.068,.092,r))*smoothstep(.024,.05,r));
	}
	if (marks) {
		for (int i=0; i<3; i++) {
			if (i <= tile % 3) {
				ink = mix(ink,vec3(.022),1.-smoothstep(.028,.05,distance(xy,vec2(.12+float(i)*.104,.091))));
			}
		}
	}
	// Leave headroom for the warm key and the lantern on the right rail.
	ALBEDO = ink * .77;
	EMISSION = glow;
	ROUGHNESS = rough;
	METALLIC = metal;
	SPECULAR = spec;
}
