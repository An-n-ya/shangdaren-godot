shader_type spatial;
render_mode specular_schlick_ggx;

uniform sampler2D atlas : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform int tile;
uniform bool marks;
uniform bool drawn;
uniform int accent;
// 手牌上端字印的等比缩放和水平偏移。背面、牌河以及明牌用原图。
uniform vec2 stamp = vec2(1.0, 0.0);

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
	if (accent != 0) {
		vec3 tint = accent == 1 ? vec3(0.16,0.70,0.52) : vec3(1.,0.56,0.08);
		float width = accent == 3 ? 0.065 : 0.04;
		ink = mix(ink, tint, 1.0 - smoothstep(width-aa, width+aa, dist));
		if (accent == 3) {
			EMISSION = vec3(0.15,0.075,0.004);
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
	ROUGHNESS = .74;
	SPECULAR = .17;
}
