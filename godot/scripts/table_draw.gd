class_name TableDraw
extends Control
## 清江茶馆背景、青绒牌桌、竖排牌面和通用控件。

var _night := preload("res://scripts/river_night.gd").new()
const FELT := preload("res://assets/table/walnut_felt.webp")
const LETTERING := preload("res://assets/cards/lettering.svg")
const REVERSE := preload("res://assets/cards/reverse.svg")
const COIN := preload("res://assets/cards/coin.svg")
const PAPER := preload("res://assets/table/ledger.webp")
const PANEL := Color("102a26e8")
const TRIM := Color("c6a263a0")
const BRUSH := preload("res://assets/fonts/MaShanZheng-Regular.ttf")
const UI := preload("res://assets/fonts/LXGWNeoXiHeiPlus.ttf")

const C_INK_RED := Color("bf3526")
const C_INK_BLACK := Color("1f1c1a")
const C_TILE_FACE := Color("fff2d9")
var _colorblind := false
const C_GOLD := Color("ffe08a")
const C_GOLD_DEEP := Color("e8b64c")
const C_CREAM := Color("f6ecd6")
const C_MUTED := Color("b9c6dd")
const LONG_RATIO := 11.8 / 2.9
const LONG_INKS := [Color("c4221e"), Color("137638"), Color("191717")]
const TRAY_RECT := Rect2(576, 24, 128, 38)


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


## 同一张字形图集提供所有尺寸，角标只在大牌上出现。
func glyph_region(tile: int) -> Rect2:
	var cell := LETTERING.get_size() / Vector2(6, 4)
	return Rect2(Vector2(tile % 6, tile / 6) * cell, cell)


func draw_tile(rect: Rect2, tile: int, selected: bool = false, drawn: bool = false) -> void:
	var w := rect.size.x
	var rad := maxi(2, roundi(w * 0.068))
	var lift := maxf(1.0, w * 0.042)
	var shadow := rect.grow(1.0)
	shadow.position.y += lift + (5.0 if selected else 1.0)
	rrect(shadow, Color("0e100f61"), rad + 1)
	rrect(Rect2(rect.position + Vector2(0, lift), rect.size), Color("b49b75"), rad)
	if selected:
		rrect(rect.grow(3), C_GOLD, rad + 2, Color("ad6a24"), 1)
	rrect(rect, C_TILE_FACE, rad, Color("d4bb94"), 1)
	var large := w >= 44.0
	var side := minf(w * (0.83 if large else 0.91), rect.size.y * 0.75)
	var center := rect.get_center()
	if large:
		var pad := w * 0.058
		draw_texture_rect_region(PAPER, rect.grow(-pad), Rect2(340 + tile % 6 * 125, 60 + tile / 6 * 130, 106, 148))
		rrect(rect.grow(-pad), Color.TRANSPARENT, maxi(1, rad - 2), Color("bc925e7a"), 1)
		var size := roundi(w * 0.215)
		var ink := C_INK_RED if Rules.is_red(tile) else C_INK_BLACK
		txt_r(Rules.char_of(tile), rect.end.x - w * 0.10, rect.position.y + w * 0.30, size, ink)
		center.y += w * 0.07
	if _colorblind and Rules.is_red(tile):
		rrect(Rect2(rect.position + Vector2(w * 0.34, 1), Vector2(w * 0.32, maxf(3.0, w * 0.07))), C_INK_RED, 1)
	draw_texture_rect_region(LETTERING, Rect2(center - Vector2.ONE * side / 2, Vector2.ONE * side), glyph_region(tile))
	if drawn:
		var p := rect.position + Vector2(w * 0.19, w * 0.21)
		draw_circle(p, w * 0.09, C_INK_RED)
		draw_circle(p, w * 0.036, C_CREAM)


## 手牌与打出的长牌共用同一副字模，叠放时只显示露出的牌头。
func draw_long_card(center: Vector2, size: Vector2, angle: float, tile: int, lift: float = 0.0,
		selected: bool = false, drawn: bool = false, fan: bool = false, head_height: float = 0.0) -> void:
	draw_long_card_at(Transform2D(angle, center), size, tile, lift, selected, drawn, fan, head_height)


## 牌身与两端字印共用局部坐标。
func draw_long_card_at(frame: Transform2D, size: Vector2, tile: int, lift: float = 0.0,
		selected: bool = false, drawn: bool = false, fan: bool = false, head_height: float = 0.0) -> void:
	var w := size.x
	var face := Rect2(-size * 0.5, size)
	var radius := clampi(roundi(w * 0.07), 2, 6)
	var shadow := Vector2(1 + lift * 8, 3 + lift * 12)
	draw_set_transform_matrix(frame.translated(shadow))
	if lift > 0.0:
		var shade := StyleBoxFlat.new()
		shade.bg_color = Color.TRANSPARENT
		shade.shadow_color = Color(0.016, 0.07, 0.055, 0.23 * lift)
		shade.shadow_size = ceili(14.0 * lift)
		shade.set_corner_radius_all(radius)
		draw_style_box(shade, face)
	rrect(face.grow(lift * 1.5), Color("08161048"), radius)
	draw_set_transform_matrix(frame)
	rrect(Rect2(face.position + Vector2(0, 2), size), Color("b9b5a7"), radius)
	if selected:
		rrect(face.grow(3), C_GOLD, radius + 2, Color("ac671c"), 1)
	rrect(face, Color("fffcf3"), radius, Color("e2d9c6"), 1)
	if w >= 36:
		draw_texture_rect_region(PAPER, face.grow(-2), Rect2(370 + tile * 9, 184, w * 2, size.y * 2), Color(1, 1, 1, 0.16))
		vgrad(face.grow(-2), Color(1, 1, 1, 0.22 + 0.26 * lift), Color(0.67, 0.52, 0.3, 0.045))
	if selected:
		rrect(face, Color("ffcc4226"), radius, C_GOLD_DEEP, 2)
	if drawn:
		var dot := face.position + Vector2(10, 10)
		draw_circle(dot, 5, C_INK_RED)
		draw_circle(dot, 2, C_CREAM)
	# 扇形朝握点收窄，牌头向左让出下一列覆盖的部分。
	# 相邻的牌被抽走时，只露出下方的空白牌身，原牌头的字不移动、不放大。
	var band := head_height if head_height > 0.0 else size.y
	var head_width := minf(w, band * 0.94)
	var offset := Vector2.ZERO
	if fan:
		head_width = minf(head_width, w * 0.68)
		offset = Vector2(-w * 0.13, 0 if band < 70 else minf(24, band * 0.10))
	var tip := Vector2.UP * size.y * 0.5 + offset
	_draw_card_stamp(frame.translated_local(tip), head_width, tile, 1.0)
	var reveal := smoothstep(0.79, 1.0, size.y / (w * LONG_RATIO))
	if reveal > 0.0 and (not fan or is_equal_approx(size.y, w * LONG_RATIO)):
		_draw_card_stamp(frame.translated_local(-tip).rotated_local(PI), head_width, tile, reveal)
	draw_set_transform(Vector2.ZERO)


func _draw_card_stamp(frame: Transform2D, width: float, tile: int, alpha: float) -> void:
	draw_set_transform_matrix(frame.scaled_local(Vector2.ONE * (width / 58.0)))
	var color := Color(LONG_INKS[tile % 3], alpha)
	var ch := Rules.char_of(tile)
	txt_outline_c(ch, 0, 55, 45, color, color, BRUSH)
	if width >= 35:
		txt_c(ch, 18, 15, 14, color, UI)
	if _colorblind:
		for i in tile % 3 + 1:
			draw_circle(Vector2(-21 + i * 6, 9), 2, color)


func draw_card_head(rect: Rect2, tile: int) -> void:
	draw_long_card(rect.get_center(), rect.size, 0.0, tile)


func draw_card_back(rect: Rect2) -> void:
	rrect(Rect2(rect.position + Vector2(0, 2), rect.size), Color("15100b66"), 4)
	draw_texture_rect(REVERSE, rect, false)


func draw_coin(center: Vector2, radius: float, label: String, lacquer: Color, accent: bool) -> void:
	var half := Vector2.ONE * radius
	draw_circle(center + Vector2(0, 4), radius + 1, Color("100d0a75"))
	draw_circle(center, radius, Color("412212"))
	draw_circle(center, radius - 1, lacquer)
	draw_texture_rect(COIN, Rect2(center - half, half * 2.0), false)
	var size := roundi(radius * (0.67 if label.length() > 1 else 1.02))
	txt_c(label, center.x, center.y + size * 0.34, size, C_GOLD if accent else C_CREAM, BRUSH)


func draw_lacquer_button(rect: Rect2, label: String, size: int, opacity := 1.0) -> void:
	var tint := Color(1, 1, 1, opacity)
	var trim := Color("e7be78") * tint
	rrect(Rect2(rect.position + Vector2(0, 4), rect.size), Color("190e0980") * tint, 12)
	rrect(rect, Color("79281a") * tint, 12, trim, 2)
	rrect(rect.grow(-4), Color("a43521") * tint, 8, trim, 1)
	for side in [-1, 1]:
		var c := rect.get_center() + Vector2(side * (rect.size.x * 0.5 - 25), 0)
		draw_set_transform(c, PI * 0.25)
		rrect(Rect2(-4, -4, 8, 8), Color.TRANSPARENT, 1, C_GOLD * tint, 1)
	draw_set_transform(Vector2.ZERO)
	txt_c(label, rect.get_center().x, rect.get_center().y + size * 0.34, size, Color("fff1ca") * tint, BRUSH)


## 远景的光效在桌沿下方截断，牌面和提示保持原色。
func draw_scene(opening: float, time: float) -> void:
	_night.draw(self, opening, time)
	vgrad(Rect2(0, 0, 1280, 100), Color("04152138"), Color("04152100"))
	vgrad(Rect2(0, 110 + 100 * opening, 1280, 200), Color("04152100"), Color("0618209c"))
	draw_texture_rect(FELT, Rect2(0, 144 + opening * 140, 1280, 576 - opening * 140), false, Color("c0d6e2"))


func draw_tray(wall: int, game_no: int, total: int) -> void:
	var tray := TRAY_RECT.grow_individual(76, 4, 76, 4)
	rrect(tray.grow(3), Color("271b12"), 10, Color("845c38"), 2)
	rrect(tray, Color("38271cf8"), 7, Color("d8b273"), 1)
	for x in [514, 766]:
		draw_circle(Vector2(x, tray.get_center().y), 3, Color("b18a52"))
	txt_c("第 %d / %d 局" % [game_no, total], 579, 50, 19, C_CREAM)
	draw_line(Vector2(640, 31), Vector2(640, 55), TRIM)
	txt_c("余 %d 张" % wall, 701, 50, 20, C_GOLD)
