extends RefCounted
## 房间与匹配共用一排茶席。坐标、头像和对局 HUD 共用同一个画布。
const Portraits := preload("res://scripts/portraits.gd")
const Room := preload("res://scripts/room.gd")
const GOLD := Color("f0cb89")
const JADE := Color("092d30")
const CENTERS := [Vector2(640, 318), Vector2(956, 318), Vector2(324, 318)]
const BACK := Rect2(24, 20, 138, 46)
const CANCEL := Rect2(535, 603, 210, 56)
const RULES := Rect2(1078, 10, 110, 40)


static func header(c: TableDraw, title: String, subtitle: String, opacity: float, dy: float) -> void:
	var tint := Color(1, 1, 1, opacity)
	c.draw_set_transform(Vector2.DOWN * dy)
	c.txt_outline_c(title, 640, 105, 54, Color("ffe6ac") * tint, Color("0c1928a0") * tint, c.BRUSH)
	for side in [-1, 1]:
		var point := Vector2(640 + side * 133, 86)
		c.draw_line(point, point + Vector2(side * 79, 0), GOLD * tint, 1.2, true)
		c.draw_set_transform(point, PI / 4)
		c.rrect(Rect2(-4, -4, 8, 8), GOLD * tint, 0)
		c.draw_set_transform(Vector2.DOWN * dy)
	c.txt_outline_c(subtitle, 640, 153, 21, c.C_CREAM * tint, Color("0b202aaa") * tint)
	c.draw_set_transform(Vector2.ZERO)


static func controls(c: TableDraw, opacity: float) -> void:
	var tint := Color(1, 1, 1, opacity)
	c.rrect(BACK, c.PANEL * tint, 10, c.TRIM * tint, 1)
	c.draw_polyline(PackedVector2Array([Vector2(53, 35), Vector2(45, 43), Vector2(53, 51)]), GOLD * tint, 2, true)
	c.txt_c("离开房间", 104, 50, 18, c.C_CREAM * tint)
	c.rrect(RULES, c.PANEL * tint, 10, c.TRIM * tint, 1)
	c.txt_c("玩法说明", RULES.get_center().x, 36, 16, c.C_CREAM * tint)


static func cancel(c: TableDraw, opacity: float) -> void:
	var tint := Color(1, 1, 1, opacity)
	c.rrect(CANCEL, JADE * tint, 12, GOLD * tint, 1)
	c.txt_c("取消匹配", 640, 639, 22, c.C_CREAM * tint)


# 茶盏的轮廓保持静止，热气与匹配光环只在允许动画时随场景时间移动。
static func _cup(c: TableDraw, center: Vector2, clock: float, ink: Color) -> void:
	c.draw_set_transform(center)
	c.draw_polyline(PackedVector2Array([Vector2(-30, -6), Vector2(30, -6),
		Vector2(24, 9), Vector2(13, 20), Vector2(-13, 20), Vector2(-24, 9), Vector2(-30, -6)]), ink, 2.4, true)
	c.draw_line(Vector2(-31, 26), Vector2(31, 26), ink, 2.4, true)
	c.draw_arc(Vector2(0, -6), 17, PI * 0.21, PI * 0.79, 24, ink, 1.5, true)
	for i in range(-1, 2):
		var steam := PackedVector2Array()
		for j in 14:
			var x := 12 * i + 2.2 * sin(0.38 * j + clock * 2.5 + i)
			steam.append(Vector2(x, -14 - j * (1.6 if i == 0 else 1.12)))
		c.draw_polyline(steam, ink, 2, true)
	c.draw_set_transform(Vector2.ZERO)


static func seat(c: TableDraw, portraits: Portraits, slot: int, member: Room.Member,
		target: Rect2, opacity: float, travel: float, arrival: float, searching: bool, clock: float, host := 0) -> void:
	var home: Vector2 = CENTERS[slot] + Vector2.DOWN * 24 * (1.0 - opacity)
	var center := home.lerp(target.get_center(), travel)
	var radius := lerpf(79 if slot == Rules.ME else 69, target.size.x / 2, travel)
	var trim := Color(1, 1, 1, opacity * (1.0 - smoothstep(0.0, 0.47, travel)))
	c.draw_circle(center, radius + 13, Color("041c23bf") * trim, true, -1, true)
	c.draw_circle(center, radius + 10, GOLD * trim, false, 1.3, true)
	if arrival < 1.0:
		var ink := Color(GOLD, opacity * (1.0 - arrival))
		c.draw_circle(center, radius + 2, Color("103336eb") * trim, true, -1, true)
		c.draw_circle(center, radius + 2, ink, false, 1.5, true)
		_cup(c, center, clock, ink)
		if searching:
			var angle := clock * 3.4 + slot * PI
			c.draw_arc(center, radius + 10, angle, angle + PI * 0.7, 48, c.C_GOLD * trim, 4, true)
			c.draw_circle(center + Vector2.RIGHT.rotated(angle + PI * 0.7) * (radius + 10), 4, c.C_CREAM * trim, true, -1, true)
	if member != null:
		portraits.draw(c, slot, center, radius * lerpf(0.78, 1.0, arrival), Portraits.Mood.IDLE,
			sin(PI * arrival), opacity * arrival)
	var y := home.y + 106
	var label := Rect2(home.x - 96, y - 24, 192, 48)
	c.rrect(label, JADE * trim, 24, GOLD * trim, 1)
	if arrival < 1.0:
		var empty := "匹配中" if searching else "空席"
		c.txt_c(empty, home.x, y + 8, 22, c.C_CREAM * trim * Color(1, 1, 1, 1 - arrival))
	if member != null:
		var tint := trim * Color(1, 1, 1, arrival)
		var tag := "房主" if slot == host else ("人机" if member.bot else "玩家")
		var color := Color("a43521") if slot == host else Color("21605a")
		c.rrect(Rect2(home.x - 69, y - 15, 53, 30), color * tint, 6, c.TRIM * tint, 1)
		c.txt_c(tag, home.x - 42, y + 6, 16, c.C_CREAM * tint)
		c.txt_c(member.name, home.x + 30, y + 9, 26, c.C_CREAM * tint, c.BRUSH)
