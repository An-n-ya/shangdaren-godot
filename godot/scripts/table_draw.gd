class_name TableDraw
extends Control
## 录屏风格绘制基底：场景背景、蓝绒牌桌、竖排牌面、圆形按钮与通用控件绘制。

const BRUSH := preload("res://assets/fonts/MaShanZheng-Regular.ttf")
const UI := preload("res://assets/fonts/LXGWNeoXiHeiPlus.ttf")

const C_INK_RED := Color("bf3526")
const C_INK_BLACK := Color("1f1c1a")
const C_TILE_FACE := Color("f7f4ec")
const C_TILE_EDGE := Color("b8b0a0")
const C_GOLD := Color("ffe08a")
const C_GOLD_DEEP := Color("e8b64c")
const C_CREAM := Color("f6ecd6")
const C_MUTED := Color("b9c6dd")


func tw(text: String, size: int, font: Font = null) -> float:
	if font == null:
		font = UI
	return font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x


func txt(text: String, x: float, baseline: float, size: int, color: Color, font: Font = null) -> void:
	if font == null:
		font = UI
	draw_string(font, Vector2(x, baseline), text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, color)


func txt_c(text: String, cx: float, baseline: float, size: int, color: Color, font: Font = null) -> void:
	if font == null:
		font = UI
	draw_string(font, Vector2(cx - tw(text, size, font) * 0.5, baseline), text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, color)


func txt_r(text: String, rx: float, baseline: float, size: int, color: Color, font: Font = null) -> void:
	if font == null:
		font = UI
	draw_string(font, Vector2(rx - tw(text, size, font), baseline), text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, color)


func txt_outline_c(text: String, cx: float, baseline: float, size: int, color: Color, outline: Color, font: Font = null) -> void:
	if font == null:
		font = UI
	var p := Vector2(cx - tw(text, size, font) * 0.5, baseline)
	draw_string_outline(font, p, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, 4, outline)
	draw_string(font, p, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, color)


func rrect(rect: Rect2, color: Color, radius: int = 8, border: Color = Color.TRANSPARENT, border_w: int = 0) -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = color
	sb.set_corner_radius_all(radius)
	sb.anti_aliasing = true
	if border_w > 0:
		sb.border_color = border
		sb.set_border_width_all(border_w)
	draw_style_box(sb, rect)


func vgrad(rect: Rect2, top: Color, bottom: Color) -> void:
	var pts := PackedVector2Array([
		rect.position, Vector2(rect.end.x, rect.position.y),
		rect.end, Vector2(rect.position.x, rect.end.y)])
	draw_polygon(pts, PackedColorArray([top, top, bottom, bottom]))


func hgrad(rect: Rect2, left: Color, right: Color) -> void:
	var pts := PackedVector2Array([
		rect.position, Vector2(rect.end.x, rect.position.y),
		rect.end, Vector2(rect.position.x, rect.end.y)])
	draw_polygon(pts, PackedColorArray([left, right, right, left]))


func ellipse_pts(cx: float, cy: float, rx: float, ry: float, n: int = 72) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in n:
		var a := TAU * float(i) / float(n)
		pts.append(Vector2(cx + cos(a) * rx, cy + sin(a) * ry))
	return pts


func ellipse(cx: float, cy: float, rx: float, ry: float, color: Color) -> void:
	draw_colored_polygon(ellipse_pts(cx, cy, rx, ry), color)


func glossy_circle(center: Vector2, r: float, c_top: Color, c_bottom: Color) -> void:
	draw_circle(center + Vector2(0, 3), r + 2, Color(0, 0, 0, 0.35))
	draw_circle(center, r + 2.5, c_bottom.darkened(0.35))
	draw_circle(center, r, c_top.lerp(c_bottom, 0.45))
	draw_circle(center + Vector2(0, r * 0.12), r * 0.86, c_bottom)
	draw_circle(center + Vector2(-r * 0.22, -r * 0.34), r * 0.34, Color(1, 1, 1, 0.22))


## 竖排大牌：白底圆角 + 毛笔大字 + 右上角标 + 可选新摸红点/选中金边。
func draw_tile(rect: Rect2, tile: int, selected: bool = false, drawn: bool = false, scale_dot: bool = true) -> void:
	var red := Rules.is_red(tile)
	var ink := C_INK_RED if red else C_INK_BLACK
	var rad: int = max(4, int(rect.size.x * 0.12))
	draw_style_box(_sb(CardShadow_color(), rad), Rect2(rect.position + Vector2(0, max(2.0, rect.size.y * 0.025)), rect.size))
	rrect(rect, C_TILE_FACE, rad, C_GOLD if selected else C_TILE_EDGE, 3 if selected else 2)
	var ch := Rules.char_of(tile)
	var gsize := int(rect.size.y * 0.62)
	var gsize_x := tw(ch, gsize, BRUSH)
	var gpos := Vector2(rect.position.x + (rect.size.x - gsize_x) * 0.5, rect.position.y + rect.size.y * 0.80)
	draw_string(BRUSH, gpos, ch, HORIZONTAL_ALIGNMENT_LEFT, -1, gsize, ink)
	if rect.size.x >= 24:
		var lsize := int(clamp(rect.size.y * 0.15, 9.0, 15.0))
		var lw := tw(ch, lsize, UI)
		txt(ch, rect.end.x - lw - rect.size.x * 0.11, rect.position.y + rect.size.y * 0.25, lsize, ink)
	if drawn and scale_dot:
		var dr: float = max(3.5, rect.size.x * 0.09)
		draw_circle(Vector2(rect.position.x + dr + 2, rect.position.y + dr + 2), dr, Color("e23b2e"))
		draw_circle(Vector2(rect.position.x + dr + 2, rect.position.y + dr + 2), dr * 0.42, Color(1, 1, 1, 0.85))


## 牌背（用于发牌/对手摸牌的飞行牌）。
func draw_card_back(rect: Rect2) -> void:
	var rad: int = max(3, int(rect.size.x * 0.14))
	draw_style_box(_sb(CardShadow_color(), rad), Rect2(rect.position + Vector2(0, max(1.5, rect.size.y * 0.04)), rect.size))
	rrect(rect, Color("8e2a1c"), rad, C_GOLD_DEEP, 2)
	rrect(rect.grow(-rect.size.x * 0.14), Color("b23a2a"), max(2, rad - 2), Color(1, 0.86, 0.62, 0.55), 1)
	var cx := rect.position.x + rect.size.x * 0.5
	var cy := rect.position.y + rect.size.y * 0.5
	var d: float = rect.size.x * 0.16
	draw_colored_polygon(PackedVector2Array([Vector2(cx, cy - d), Vector2(cx + d, cy), Vector2(cx, cy + d), Vector2(cx - d, cy)]), Color("e7b25a"))


func _sb(color: Color, radius: int) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = color
	sb.set_corner_radius_all(radius)
	return sb


func CardShadow_color() -> Color:
	return Color(0.05, 0.08, 0.14, 0.35)


## 背景场景：暮色山水、土家吊脚楼、灯笼、棕榈、蓝绒椭圆牌桌与烫金包边。
func draw_scene(time: float = 0.0) -> void:
	var w := 1280.0
	var h := 720.0
	# 天空
	vgrad(Rect2(0, 0, w, 330), Color("24305e"), Color("e19a72"))
	draw_circle(Vector2(800, 205), 150, Color(1.0, 0.72, 0.42, 0.16))
	draw_circle(Vector2(800, 205), 90, Color(1.0, 0.82, 0.55, 0.22))
	# 远山
	draw_colored_polygon(PackedVector2Array([Vector2(0, 232), Vector2(140, 150), Vector2(250, 205), Vector2(380, 120), Vector2(520, 210), Vector2(660, 150), Vector2(800, 220), Vector2(960, 140), Vector2(1100, 205), Vector2(1280, 130), Vector2(1280, 320), Vector2(0, 320)]), Color("55436f"))
	draw_colored_polygon(PackedVector2Array([Vector2(0, 268), Vector2(180, 205), Vector2(340, 255), Vector2(520, 195), Vector2(700, 260), Vector2(900, 205), Vector2(1080, 262), Vector2(1280, 215), Vector2(1280, 330), Vector2(0, 330)]), Color("3d3a66"))
	# 湖面
	vgrad(Rect2(0, 285, w, 150), Color("6d5d92"), Color("354d84"))
	for i in 7:
		var y := 295.0 + i * 16.0
		draw_line(Vector2(520 + i * 26, y), Vector2(880 + i * 12, y), Color(1.0, 0.78, 0.52, 0.10), 2.0)
	# 吊脚楼（右岸）
	var roof := PackedVector2Array([Vector2(930, 170), Vector2(1010, 118), Vector2(1090, 92), Vector2(1175, 122), Vector2(1255, 170), Vector2(1225, 176), Vector2(1180, 152), Vector2(1090, 140), Vector2(1000, 154), Vector2(960, 178)])
	draw_colored_polygon(roof, Color("2c2544"))
	draw_colored_polygon(PackedVector2Array([Vector2(985, 175), Vector2(1215, 175), Vector2(1200, 232), Vector2(1000, 232)]), Color("322a4e"))
	draw_colored_polygon(PackedVector2Array([Vector2(1020, 232), Vector2(1032, 232), Vector2(1030, 286), Vector2(1022, 286)]), Color("241f3a"))
	draw_colored_polygon(PackedVector2Array([Vector2(1170, 232), Vector2(1182, 232), Vector2(1180, 286), Vector2(1172, 286)]), Color("241f3a"))
	var flick := 0.75 + 0.25 * sin(time * 3.0)
	for i in 4:
		var wx := 1030.0 + i * 42.0
		rrect(Rect2(wx, 188, 24, 30), Color(0.98, 0.72, 0.34, 0.85 * flick), 3)
		draw_line(Vector2(wx + 12, 188), Vector2(wx + 12, 218), Color(0.25, 0.16, 0.2, 0.7), 2.0)
		rrect(Rect2(wx + 2, 292, 20, 5), Color(0.95, 0.65, 0.3, 0.16 * flick), 2)
	for i in 3:
		var lx := 980.0 + i * 108.0
		draw_line(Vector2(lx, 150), Vector2(lx, 168), Color(0.2, 0.16, 0.3, 0.8), 2.0)
		draw_circle(Vector2(lx, 174), 7, Color(1.0, 0.62, 0.32, 0.85))
		draw_circle(Vector2(lx, 174), 14, Color(1.0, 0.62, 0.32, 0.18))
	# 左岸棕榈叶剪影
	draw_colored_polygon(PackedVector2Array([Vector2(0, 190), Vector2(88, 76), Vector2(118, 88), Vector2(20, 214)]), Color("241f3a"))
	draw_colored_polygon(PackedVector2Array([Vector2(0, 128), Vector2(58, 62), Vector2(86, 58), Vector2(12, 164)]), Color("2b2444"))
	draw_colored_polygon(PackedVector2Array([Vector2(0, 258), Vector2(124, 172), Vector2(150, 182), Vector2(14, 286)]), Color("241f3a"))
	draw_line(Vector2(10, 300), Vector2(36, 156), Color("241f3a"), 9.0)
	# 左上灯笼
	draw_line(Vector2(40, 0), Vector2(52, 44), Color("2a1f2e"), 3.0)
	var sway := sin(time * 1.6) * 4.0
	rrect(Rect2(28 + sway, 44, 52, 62), Color("c23a2a"), 10, Color("e7b25a"), 3)
	rrect(Rect2(36 + sway, 38, 36, 9), Color("e7b25a"), 3)
	rrect(Rect2(36 + sway, 104, 36, 8), Color("e7b25a"), 3)
	draw_line(Vector2(54 + sway, 112), Vector2(56 + sway, 142), Color("d8a345"), 4.0)
	# 牌桌：椭圆烫金包边 + 蓝绒
	var cx := 640.0
	var cy := 640.0
	var rx := 816.0
	var ry := 478.0
	ellipse(cx, cy + 16, rx + 12, ry + 12, Color(0, 0, 0, 0.35))
	ellipse(cx, cy, rx + 12, ry + 12, Color("9a6a2c"))
	ellipse(cx, cy - 2, rx + 8, ry + 8, Color("e6c079"))
	ellipse(cx, cy, rx, ry, Color("c79a4e"))
	ellipse(cx, cy - 5, rx - 6, ry - 6, Color("8a5c2a"))
	# 内绒：同心椭圆近似径向渐变
	var layers := 18
	for i in layers:
		var f := float(i) / float(layers - 1)
		var c := Color("21509a").lerp(Color("3f86dc"), f)
		ellipse(cx, cy - 4, rx, ry, c)
		rx -= 26.0
		ry -= 17.0
	# 桌布斜纹
	for i in 26:
		var x0 := 60.0 + i * 48.0
		draw_line(Vector2(x0, 300), Vector2(x0 + 220, 720), Color(1, 1, 1, 0.025), 2.0)
	# 桌面暗角
	ellipse(640, 700, 900, 120, Color(0.04, 0.10, 0.26, 0.25))
	# 桌面水印
	draw_string(BRUSH, Vector2(548, 262), "上大人", HORIZONTAL_ALIGNMENT_LEFT, -1, 52, Color(0.09, 0.24, 0.52, 0.50))
	rrect(Rect2(748, 232, 26, 34), Color(0.55, 0.14, 0.12, 0.65), 4)
	txt("恩", 752, 246, 12, Color(1, 0.9, 0.8, 0.85))
	txt("施", 752, 260, 12, Color(1, 0.9, 0.8, 0.85))


## 红绒牌堆托盘（顶部中央）。返回托盘矩形。
func draw_tray(wall: int, time: float = 0.0) -> Rect2:
	var tray := Rect2(528, 170, 224, 28)
	draw_colored_polygon(PackedVector2Array([Vector2(540, 170), Vector2(740, 170), Vector2(758, 198), Vector2(522, 198)]), Color("5c1512"))
	draw_colored_polygon(PackedVector2Array([Vector2(545, 170), Vector2(735, 170), Vector2(751, 193), Vector2(529, 193)]), Color("8e2320"))
	draw_polyline(PackedVector2Array([Vector2(545, 171), Vector2(735, 171), Vector2(751, 193), Vector2(529, 193), Vector2(545, 171)]), Color("e0a64b"), 2.5)
	for ix in 14:
		for iy in 3:
			var px := 552.0 + ix * 13.5 + iy * 3.0
			var py := 176.0 + iy * 6.0
			draw_circle(Vector2(px, py), 1.4, Color(1.0, 0.78, 0.5, 0.35))
	txt_outline_c(str(wall), 640, 160, 26, Color("ffd447"), Color(0.25, 0.08, 0.05, 0.9))
	return tray
