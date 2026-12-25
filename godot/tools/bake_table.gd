extends SceneTree
## 离线烘焙桌沿和绒布。godot --headless --path godot --script res://tools/bake_table.gd
## 运行时只绘制一张透明纹理，避免每帧计算噪声、木纹和光照。

const SCALE := 1.5
const TOP := 144
const EDGE := Color("103a34")
const LIGHT := Color("306e5d")
const BRASS := Color("d4ac6b")


func _initialize() -> void:
	var img := Image.create(int(1280 * SCALE), int((720 - TOP) * SCALE), false, Image.FORMAT_RGBA8)
	var random := RandomNumberGenerator.new()
	random.seed = 1942
	for ix in img.get_width():
		var x := (ix + 0.5) / SCALE
		var u := (x - 640.0) / 640.0
		var rim := 163.0 + 98.0 * u * u + 16.0 * pow(u, 4)
		for iy in img.get_height():
			var y := TOP + (iy + 0.5) / SCALE
			var d := y - rim
			var noise := random.randf() + random.randf() - 1.0
			var c: Color
			if d < -1.0:
				c = Color(0.05, 0.025, 0.01, 0.45 * smoothstep(-18, 0, d))
			elif d < 22.0:
				c = _wood(x, d, noise)
			else:
				var v := (y - 449.0) / 365.0
				var light := clampf(1.0 - 0.77 * u * u - 0.64 * v * v, 0.0, 1.0)
				c = EDGE.lerp(LIGHT, light)
				# 交错的细纤维和桌沿下的接触阴影。
				var weave := sin((x + y) * 2.65) * cos((x - y) * 1.95)
				c *= (0.62 + 0.38 * smoothstep(22, 42, d)) * (1.0 + 0.105 * noise + 0.019 * weave)
				c.a = 1.0
				var stitch := smoothstep(0.72, 0.94, sin(x * 0.49))
				c = c.lerp(BRASS, (1.0 - smoothstep(0.3, 1.15, absf(d - 40.0))) * (0.09 + 0.16 * stitch))
			img.set_pixel(ix, iy, c)
	var err := img.save_webp("res://assets/table/walnut_felt.webp", true, 0.94)
	quit(err)


func _wood(x: float, d: float, noise: float) -> Color:
	var grain := d * 2.5 + sin(x * 0.034) + 2.3 * sin(x * 0.012 + d * 0.35)
	var t := 0.42 + 0.12 * sin(grain) + 0.08 * sin(grain * 2.6) + 0.08 * noise
	t += 0.36 * exp(-pow((d - 5.0) / 4.0, 2)) - 0.3 * smoothstep(14, 22, d)
	var c := Color("29140e").lerp(Color("965834"), t)
	var shine := 0.85 + 0.14 * sin(x * 0.023)
	var trim := Color(BRASS * shine, 1.0)
	c = c.lerp(trim, 1.0 - smoothstep(0.5, 1.5, absf(d - 1.0)))
	c = c.lerp(trim, 1.0 - smoothstep(0.7, 1.4, absf(d - 15.0)))
	return c
