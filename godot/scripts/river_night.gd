extends Node2D
## 清江茶馆。山水、灯影和悬灯分别绘制，开场时远岸与近处桌沿有不同景深。

const NIGHT := preload("res://assets/table/qingjiang_night.png")
const LANTERN := preload("res://assets/table/lantern.png")
const RIVER := preload("res://assets/table/river_night.gdshader")
const HANGER := Vector2(289, -6)

var _painting := Sprite2D.new()
var _weather := ShaderMaterial.new()
var _opening := 1.0
var _time := 0.0
var _glow := GradientTexture2D.new()


func _ready() -> void:
	# 小块可平铺噪声由薄雾和水波共用。只生成一次，首帧即可取样。
	var noise := FastNoiseLite.new()
	noise.frequency = 0.046
	noise.fractal_octaves = 3
	var currents := ImageTexture.create_from_image(noise.get_seamless_image(256, 256))
	_weather.shader = RIVER
	_weather.set_shader_parameter("currents", currents)
	_painting.texture = NIGHT
	_painting.texture_filter = TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_painting.material = _weather
	_painting.centered = false
	# 对局机位下江面完全被牌桌挡住，省去下方不可见的水波运算。
	_painting.region_rect = Rect2(0, 0, NIGHT.get_width(), 390)
	_painting.show_behind_parent = true
	add_child(_painting)
	var ramp := Gradient.new()
	ramp.offsets = PackedFloat32Array([0, 0.22, 0.54, 1])
	ramp.colors = PackedColorArray([Color.WHITE, Color(1, 1, 1, 0.64), Color(1, 1, 1, 0.18), Color(1, 1, 1, 0)])
	_glow.width = 128
	_glow.height = 128
	_glow.fill = GradientTexture2D.FILL_RADIAL
	_glow.fill_from = Vector2(0.5, 0.5)
	_glow.fill_to = Vector2(1.0, 0.5)
	_glow.gradient = ramp
	update_scene(_opening, _time)


func _light(canvas: CanvasItem, center: Vector2, size: Vector2, color: Color) -> void:
	canvas.draw_texture_rect(_glow, Rect2(center - size * 0.5, size), false, color)


func landscape(opening: float) -> Rect2:
	# 桌面抬起时露出村落与一线水光，准备页保留月亮。
	var width := lerpf(1296, 1510, opening)
	return Rect2(-8, lerpf(-86, -1, opening), width, width / 3)


func update_scene(opening: float, time: float) -> void:
	_opening = opening
	_time = time
	var frame := landscape(opening)
	_painting.region_enabled = opening == 0.0
	_painting.position = frame.position
	_painting.scale = frame.size / NIGHT.get_size()
	_weather.set_shader_parameter("seconds", time)
	queue_redraw()


func _draw() -> void:
	_draw_lantern(self, _opening, _time)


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
