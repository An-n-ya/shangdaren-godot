extends RefCounted
## 清江茶馆。山水、灯影和悬灯分别绘制，开场时远岸与近处桌沿有不同景深。

const NIGHT := preload("res://assets/table/qingjiang_night.png")
const LANTERN := preload("res://assets/table/lantern.png")
# 原画中的窗灯位置。水面倒影以同一水平坐标为中心。
const WINDOWS := [Vector2(565, 380), Vector2(613, 375), Vector2(927, 378),
	Vector2(1174, 343), Vector2(1251, 369), Vector2(1370, 359), Vector2(1469, 296),
	Vector2(1570, 339), Vector2(1669, 305), Vector2(1812, 260), Vector2(1899, 245),
	Vector2(1972, 300), Vector2(2081, 258)]
const HANGER := Vector2(289, -6)
const AMBER := Color("ffc263")
var _glow := GradientTexture2D.new()


func _init() -> void:
	var ramp := Gradient.new()
	ramp.offsets = PackedFloat32Array([0, 0.22, 0.54, 1])
	ramp.colors = PackedColorArray([Color.WHITE, Color(1, 1, 1, 0.64), Color(1, 1, 1, 0.18), Color(1, 1, 1, 0)])
	_glow.width = 128
	_glow.height = 128
	_glow.fill = GradientTexture2D.FILL_RADIAL
	_glow.fill_from = Vector2(0.5, 0.5)
	_glow.fill_to = Vector2(1.0, 0.5)
	_glow.gradient = ramp


func _light(canvas: CanvasItem, center: Vector2, size: Vector2, color: Color) -> void:
	canvas.draw_texture_rect(_glow, Rect2(center - size * 0.5, size), false, color)


func landscape(opening: float) -> Rect2:
	# 桌面抬起时露出村落与一线水光，准备页保留月亮。
	var width := lerpf(1296, 1510, opening)
	return Rect2(-8, lerpf(-86, -1, opening), width, width / 3)


func draw(canvas: CanvasItem, opening: float, time: float) -> void:
	var frame := landscape(opening)
	canvas.draw_texture_rect(NIGHT, frame, false)
	var scale := frame.size.x / NIGHT.get_width()
	# 两层薄雾沿山谷移动，窗灯和水面高光的频率相互独立。
	for i in 4:
		var drift := sin(time * (0.085 + i * 0.014) + 2.4 * i)
		var pos := Vector2(422 + i * 298 + 116 * drift, 252 + 53 * sin(i * 2.5 + time * 0.054))
		_light(canvas, frame.position + pos * scale, Vector2(550, 76) * scale, Color("b6dafa24"))
	for i in WINDOWS.size():
		var window: Vector2 = WINDOWS[i]
		var light := 0.19 + 0.095 * sin(time * 1.3 + i * 2.3) + 0.04 * sin(time * 3.4 - i)
		_light(canvas, frame.position + window * scale, Vector2(95, 58) * scale, Color(AMBER, light))
		for j in 4:
			var phase := time * (1.8 + 0.17 * j) + i * 1.9 + j * 3.7
			var wave := Vector2(window.x + 10 * sin(phase * 0.7), 417 + j * 21 + 5 * sin(phase))
			var shimmer := 0.5 + 0.5 * sin(phase)
			_light(canvas, frame.position + wave * scale, Vector2(10 + 44 * shimmer, 4) * scale,
				Color(AMBER, shimmer * 0.64))
	_draw_lantern(canvas, opening, time)


func swing(time: float) -> float:
	return 0.065 * sin(1.51 * time) + 0.023 * sin(2.17 * time)


func _draw_lantern(canvas: CanvasItem, opening: float, time: float) -> void:
	var size := lerpf(116, 148, opening)
	var angle := swing(time)
	var pivot := HANGER + Vector2(-39 * opening, -196 * (1.0 - opening))
	var axis := Vector2.DOWN.rotated(angle)
	var top := pivot + axis * (18 + 22 * opening)
	var bottom := top + axis * (0.916 * size)
	var center := (top + bottom) * 0.5
	var warmth := 0.92 + 0.045 * sin(2.8 * time) + 0.024 * sin(5.3 * time)
	_light(canvas, center, Vector2.ONE * size * 2.2, Color(Color("ff8c30"), 0.34 * warmth))
	canvas.draw_line(pivot, top, Color("341811"), 4.0, true)
	canvas.draw_line(pivot, top, Color("be7438"), 1.0, true)
	canvas.draw_set_transform(center, angle)
	canvas.draw_texture_rect(LANTERN, Rect2(-Vector2.ONE * size * 0.5, Vector2.ONE * size),
		false, Color(warmth, warmth, warmth))
	canvas.draw_set_transform(Vector2.ZERO)
	# 流苏接在灯底，以另一周期滞后摆动。丝束从同一个结自然散开。
	var tail := Vector2.DOWN.rotated(swing(time - 0.42) * 1.65 + 0.04 * sin(3.3 * time))
	var knot := bottom + tail * 11
	canvas.draw_line(bottom, knot, Color("a44320"), 3.0, true)
	canvas.draw_circle(knot, 4, Color("772315"))
	canvas.draw_circle(knot - Vector2(1, 1), 2, Color("e9ac54"))
	for i in range(-4, 5):
		var end := knot + tail.rotated(0.028 * i) * (size * 0.30 - absf(i))
		canvas.draw_line(knot + tail * 3, end, Color("792115") if i % 2 == 0 else Color("bf4722"), 1.5, true)
