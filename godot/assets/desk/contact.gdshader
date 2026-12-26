shader_type spatial;
render_mode unshaded, shadows_disabled, depth_draw_never;
void fragment() {
	vec2 delta = abs(UV - .5) * vec2(.398, 1.288) - vec2(.128, .573);
	float sdf = length(max(delta, vec2(0.))) - .017;
	ALBEDO = vec3(.016,.008,.004);
	ALPHA = .36 * (1. - smoothstep(-.012, .046, sdf));
}
