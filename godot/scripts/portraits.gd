extends RefCounted
## 图集从上到下是阿杰、未央、洋洋。从左到右是闲坐、思考、庆祝。
enum Mood { IDLE, THINK, WIN }
const ATLAS := preload("res://assets/players/tea_guests.png")
const ATLASES := [ATLAS, preload("res://assets/players/jade.png"), preload("res://assets/players/peony.png")]
var selected := 0
var photo: Texture2D
var _photo_uv := PackedVector2Array()
const ROWS := [2, 1, 0]
const SEGMENTS := 48
var _circle := PackedVector2Array()
var _uv := []


func _init() -> void:
	for i in SEGMENTS:
		_circle.append(Vector2.RIGHT.rotated(TAU * i / SEGMENTS))
	for point in _circle:
		_photo_uv.append((point + Vector2.ONE) * 0.5)
	for seat in Rules.SEATS:
		var poses := []
		for mood in Mood.size():
			var cell := PackedVector2Array()
			var center := Vector2(mood + 0.5, ROWS[seat] + 0.5)
			for point in _circle:
				cell.append((center + point * 0.482) / 3.0)
			poses.append(cell)
		_uv.append(poses)


# 表情只由当前行动者和已揭晓的胜负决定，不接触暗手、听牌或 AI 决策。
static func mood_for(seat: int, active: bool, result: Variant) -> Mood:
	if result != null:
		return Mood.WIN if not result.draw and result.winner_seat == seat else Mood.IDLE
	return Mood.THINK if active else Mood.IDLE


func draw(canvas: CanvasItem, seat: int, center: Vector2, radius: float, mood: Mood, pulse := 0.0, opacity := 1.0) -> void:
	var tint := Color(1, 1, 1, opacity)
	var gold := Color("ddb378") if mood == Mood.IDLE else Color("ffde91")
	if pulse > 0.0:
		canvas.draw_circle(center, radius + 6 + pulse * 2, Color(gold, 0.14 + 0.16 * pulse) * tint, true, -1, true)
	canvas.draw_circle(center + Vector2.DOWN * 2, radius + 4, Color("160f0ab3") * tint, true, -1, true)
	canvas.draw_circle(center, radius + 3, gold * tint, true, -1, true)
	canvas.draw_circle(center, radius + 1.5, Color("312218") * tint, true, -1, true)
	var transform := Transform2D(0.0, Vector2.ONE * radius, 0.0, center)
	var index := selected if seat == Rules.ME else seat
	if index < 0 and photo != null:
		canvas.draw_colored_polygon(transform * _circle, tint, _photo_uv, photo)
	else:
		index = maxi(index, 0)
		canvas.draw_colored_polygon(transform * _circle, tint, _uv[index % 3][mood], ATLASES[floori(index / 3.0)])


func set_photo(bytes: PackedByteArray) -> void:
	photo = null
	var image := Image.new()
	if not bytes.is_empty() and image.load_png_from_buffer(bytes) == OK:
		photo = ImageTexture.create_from_image(image)
