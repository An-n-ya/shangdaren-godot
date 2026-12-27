shader_type canvas_item;
render_mode unshaded;

// 使用 2172 × 724 原画坐标，镜头推进时月亮、山谷、岸线与遮罩一起移动。
uniform sampler2D currents : filter_linear, repeat_enable;
uniform float seconds;

const vec2 MOON = vec2(1279.0, 83.0);

float field(vec2 p) {
	return texture(currents, p / 256.0).r;
}

float band(float d, float width) {
	return 1.0 - smoothstep(0.0, width, abs(d));
}

// 月晕与江心的月影都取月心处的云量。
float cloud(vec2 p) {
	vec2 q = vec2(p.x + 17.0 * seconds, p.y * 4.0 + p.x * 0.52);
	float wisps = field(q * 0.38) + 0.32 * field(q * 0.84 + vec2(0.0, seconds));
	return smoothstep(0.52, 0.91, wisps);
}

void fragment() {
	vec2 p = UV / TEXTURE_PIXEL_SIZE;
	vec2 sample_pos = p;
	float t = seconds;
	float shore = 408.0 - 14.0 * band(p.x - 948.0, 540.0)
		+ 11.0 * smoothstep(1510.0, 2172.0, p.x);
	float water = smoothstep(shore, shore + 18.0, p.y);
	float crest = 0.0;
	if (water > 0.0) {
		// 岸边波纹密而细，近处波长与振幅随距离增大。
		float depth = max(p.y - shore, 0.0);
		float reach = 1.0 + depth * 0.008;
		vec2 q = vec2(p.x * 0.37, 432.0 * log(1.0 + (p.y - 390.0) * 0.008));
		float swell = field(q + vec2(t * 10.0, -t * 13.0)) - 0.5;
		float chop = field(q * 2.13 + vec2(-t * 18.0, -t * 8.0)) - 0.5;
		crest = sin(q.y * 0.32 - t * 2.4 + swell * 6.0 + chop * 2.5);
		sample_pos += water * reach * vec2(14.0 * swell + 6.0 * chop, 1.9 * swell + 0.42 * crest);
	} else if (p.x < 666.0 && p.y < 224.0) {
		// 风吹竹梢，避开屋檐。
		float leaves = smoothstep(91.0, 172.0, p.y + p.x * 0.19)
			* smoothstep(52.0, 116.0, p.x) * band(p.x - 334.0, 332.0)
			* (1.0 - smoothstep(171.0, 224.0, p.y));
		sample_pos += leaves * vec2(4.7, 2.1) * (sin(1.54 * t + p.x * 0.016)
			+ 0.36 * sin(2.23 * t - p.y * 0.033));
	}

	// 按原图梯度选取 mip 层级，避免倒影因水波位移忽清忽糊。
	vec3 rgb = textureGrad(TEXTURE, sample_pos * TEXTURE_PIXEL_SIZE, dFdx(UV), dFdy(UV)).rgb;
	if (water > 0.0) {
		float warm = smoothstep(0.04, 0.47, rgb.r - rgb.b * 0.80);
		float moon_path = band(p.x - 1269.0, 58.0 + 0.21 * (p.y - shore));
		float light = 0.0;
		if (moon_path > 0.0) {
			light = moon_path * (0.15 - 0.45 * cloud(MOON));
		}
		float glint = smoothstep(0.73, 1.0, crest);
		vec3 tint = mix(vec3(0.40, 0.76, 1.0), vec3(1.0, 0.84, 0.52), warm);
		rgb *= 1.0 + water * (light * warm + crest * (0.08 + 0.15 * warm));
		rgb += water * tint * glint * (0.043 + warm * 0.21);
	} else {
		float radius = length(p - MOON);
		if (radius < 320.0) {
			float veil = cloud(p);
			float halo = band(radius, 170.0);
			float sky = band(radius, 320.0) * band(p.y - 91.0, 107.0);
			rgb += vec3(0.38, 0.44, 0.55) * sky * veil * 0.30 * (1.0 - rgb.r);
			rgb += vec3(1.0, 0.88, 0.66) * halo * (0.18 - 0.24 * cloud(MOON)) * smoothstep(22.0, 49.0, radius);
			rgb = mix(rgb, vec3(0.55, 0.64, 0.78), veil * halo * 0.42);
		}
		// 两道薄雾沿山谷流过，用冷色遮罩避开窗灯。
		if (p.y > 94.0 && p.y < 387.0 && p.x > 264.0) {
			float valley = band(p.y - 270.0 - 0.19 * (p.x - 480.0), 67.0) * band(p.x - 660.0, 396.0);
			valley += band(p.y - 289.0 + 0.21 * (p.x - 1110.0), 54.0) * band(p.x - 1490.0, 628.0);
			float mist = field(vec2(p.x * 0.24 - t * 4.5, p.y * 1.27));
			mist += 0.44 * field(vec2(p.x * 0.43 - t * 11.0, p.y * 2.55 + t * 1.6));
			float density = smoothstep(0.53, 1.05, mist) * valley * smoothstep(0.05, 0.26, rgb.b - rgb.r);
			rgb = mix(rgb, vec3(0.63, 0.81, 0.95), density * 0.43);
		}
		if (p.x > 526.0 && p.y > 190.0 && p.y < 394.0) {
			// 窗灯始终常亮，用原图的低分辨率暖色区域做柔光。
			vec3 bloom = textureLod(TEXTURE, UV, 5.0).rgb;
			float spill = smoothstep(0.0, 0.38, bloom.r - bloom.b);
			rgb += vec3(1.0, 0.52, 0.15) * spill * 0.15;
		}
	}
	COLOR = vec4(rgb, 1.0);
}
