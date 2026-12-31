shader_type spatial;
render_mode unshaded;

// 题字与对局共用字模，三张纸沿用账页山水的相邻三幅。
uniform sampler2D atlas : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D paper : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform int tile;
uniform bool classic = false;

void fragment() {
	vec2 page = vec2(0.625 + (float(tile) + UV.x) * 0.12, UV.y);
	vec3 rice = texture(paper, page).rgb;
	vec2 xy = (UV - 0.5) * vec2(1.0, 118.0 / 29.0);
	vec2 glyph = vec2(xy.x, xy.y + 0.48) * 1.12 + vec2(0.50, 0.70);
	if (classic) {
		glyph = vec2(xy.x, xy.y + 0.48) * 1.03 + vec2(0.50, 0.68);
	}
	vec2 cell = vec2(float(tile) + glyph.x, glyph.y * 29.0 / 118.0);
	vec3 ink = texture(atlas, cell / vec2(6.0, 4.0)).rgb;
	float mask = smoothstep(0.0, 0.065, glyph.y) * (1.0 - smoothstep(1.35, 1.4, glyph.y));
	if (classic) {
		mask = smoothstep(0.315, 0.34, glyph.y) * (1.0 - smoothstep(1.06, 1.12, glyph.y));
	}
	rice *= mix(vec3(1.0), min(ink * 1.15, vec3(1.0)), mask);
	float edge = min(0.5 - abs(xy.x), 59.0 / 29.0 - abs(xy.y));
	float aa = max(fwidth(edge), 0.004);
	float trim = 1.0 - smoothstep(0.004, 0.004 + aa, abs(edge - 0.052));
	float y = abs(xy.y + 1.48);
	float ornament = 1.0 - smoothstep(0.042, 0.042 + aa, abs(xy.x) + y);
	if (abs(xy.x) > 0.092 && abs(xy.x) < 0.24) {
		ornament = 1.0 - smoothstep(0.003, 0.003 + aa, y);
	}
	ALBEDO = mix(rice, vec3(0.46, 0.23, 0.065), max(trim, ornament));
}
