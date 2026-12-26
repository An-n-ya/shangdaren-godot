shader_type spatial;

// 牌边在远处小于一个像素。仅保留成组的纸纹，随像素覆盖面积衰减。
varying float height;
void vertex() {
	height = (MODEL_MATRIX * vec4(VERTEX, 1.0)).y;
}

void fragment() {
	float band = height * 26.0;
	float contrast = 1.0 - smoothstep(0.18, 0.5, fwidth(band));
	float seam = smoothstep(0.44, 1.0, cos(band * TAU));
	vec3 paper = mix(vec3(0.48, 0.30, 0.145), vec3(0.77, 0.60, 0.36), smoothstep(0.0, 0.15, height));
	ALBEDO = mix(paper, vec3(0.36, 0.13, 0.04), seam * contrast * 0.65);
	ROUGHNESS = 0.87;
}
