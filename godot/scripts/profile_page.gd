extends TableDraw

signal saved
signal replay_requested(index: int)

const Profile := preload("res://scripts/player_profile.gd")
const Portraits := preload("res://scripts/portraits.gd")
const RoundSnapshot := preload("res://scripts/round_snapshot.gd")
const INK := Color("33261c")
const MUTED := Color("755b40")
const LINE := Color("996d3e89")
const JADE := Color("15483f")
const PAGE_SIZE := 5
const CLOSE := Rect2(1074, 73, 96, 46)
const SAVE := Rect2(272, 577, 194, 54)
const UPLOAD := Rect2(119, 577, 140, 54)
const PREV := Rect2(849, 586, 96, 46)
const NEXT := Rect2(1054, 586, 96, 46)

var profile: Profile
var _name := LineEdit.new()
var _picker := FileDialog.new()
var _preview := Portraits.new()
var _png := PackedByteArray()
var _page := 0
var _message := ""


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_name.position = Vector2(250, 179)
	_name.size = Vector2(202, 48)
	_name.max_length = Profile.NAME_LIMIT
	_name.placeholder_text = "输入昵称"
	_name.add_theme_font_override("font", UI)
	_name.add_theme_font_size_override("font_size", 23)
	_name.add_theme_color_override("font_color", C_CREAM)
	var field := StyleBoxFlat.new()
	field.bg_color = Color("163b35")
	field.set_corner_radius_all(8)
	field.content_margin_left = 12
	_name.add_theme_stylebox_override("normal", field)
	_name.text_submitted.connect(func(_value): _name.release_focus())
	add_child(_name)
	_picker.access = FileDialog.ACCESS_FILESYSTEM
	_picker.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	_picker.use_native_dialog = true
	_picker.title = "选择头像"
	_picker.filters = PackedStringArray(["*.jpg,*.jpeg,*.png,*.webp ; 图片 ; image/jpeg,image/png,image/webp"])
	_picker.file_selected.connect(_choose_photo)
	add_child(_picker)


func open(data: Profile) -> void:
	profile = data
	_name.text = profile.nickname
	_png = profile.photo
	_preview.set_photo(_png)
	_preview.selected = profile.avatar
	_message = "" if profile.readable else "本地档案无法读取，已暂停保存"
	_page = 0
	show()
	queue_redraw()


func _choose_photo(path: String) -> void:
	var file := FileAccess.open(path, FileAccess.READ)
	var bytes := PackedByteArray()
	if file and file.get_length() <= 16 * 1024 * 1024:
		bytes = file.get_buffer(file.get_length())
	var image := Image.new()
	var error := ERR_FILE_UNRECOGNIZED
	# Android 文件选择器返回的 URI 可能没有扩展名。
	if bytes.size() >= 12:
		if bytes[0] == 0x89:
			error = image.load_png_from_buffer(bytes)
		elif bytes[0] == 0xff:
			error = image.load_jpg_from_buffer(bytes)
		elif bytes.slice(8, 12).get_string_from_ascii() == "WEBP":
			error = image.load_webp_from_buffer(bytes)
	if error != OK:
		_message = "请选择 16 MB 以内的 PNG、JPG 或 WebP"
	else:
		_png = Profile.crop(image)
		_preview.set_photo(_png)
		_preview.selected = Profile.CUSTOM
		_message = "已居中裁切，保存后生效"
	queue_redraw()


func _cell(i: int) -> Vector2:
	return Vector2(165 + (i % 3) * 128, 318 + floori(i / 3.0) * 94)


func _gui_input(event: InputEvent) -> void:
	if not (event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT):
		return
	accept_event()
	_name.release_focus()
	var pos: Vector2 = event.position
	if CLOSE.has_point(pos):
		hide()
	elif SAVE.has_point(pos):
		if _name.text.strip_edges().is_empty():
			_message = "请先填写昵称"
		elif profile.edit(_name.text, _preview.selected, _png):
			saved.emit()
			hide()
		else:
			_message = "保存失败，请检查本机存储空间"
	elif _preview.photo != null and Rect2(246, 231, 208, 40).has_point(pos):
		_preview.selected = Profile.CUSTOM
		_message = ""
	elif UPLOAD.has_point(pos):
		_picker.popup_centered_ratio(0.8)
	elif Rect2(530, 342, 620, 46 * PAGE_SIZE).has_point(pos):
		var index := profile.history.count - 1 - _page * PAGE_SIZE - floori((pos.y - 342) / 46)
		if index >= 0:
			var row := profile.history.at(index)
			if row.is_empty():
				_message = "这组记录无法读取"
			elif row.has("snapshot"):
				replay_requested.emit(index)
			else:
				_message = "这条旧记录没有保存盘面"
	elif PREV.has_point(pos) and _page > 0:
		_page -= 1
	elif NEXT.has_point(pos) and (_page + 1) * PAGE_SIZE < profile.history.count:
		_page += 1
	else:
		for i in Profile.PRESETS:
			if pos.distance_to(_cell(i)) <= 46:
				_preview.selected = i
				_message = ""
	queue_redraw()


func _button(rect: Rect2, label: String, enabled := true) -> void:
	rrect(rect, JADE if enabled else Color("77593522"), 8, LINE, 1)
	txt_c(label, rect.get_center().x, rect.get_center().y + 7, 19, C_CREAM if enabled else MUTED)


func _draw() -> void:
	if profile == null:
		return
	draw_rect(Rect2(0, 0, 1280, 720), Color("031511bc"))
	var page := Rect2(82, 48, 1116, 624)
	rrect(page.grow(9), Color("392116"), 9, TRIM, 2)
	draw_texture_rect(PAPER, page, false)
	rrect(page.grow(-11), Color.TRANSPARENT, 2, LINE, 1)
	txt("玩家档案", 122, 111, 38, INK, BRUSH)
	txt("仅保存在本机", 307, 106, 17, MUTED)
	_button(CLOSE, "返回")
	draw_line(Vector2(112, 132), Vector2(1168, 132), LINE)
	draw_line(Vector2(495, 151), Vector2(495, 636), LINE)
	_preview.draw(self, Rules.ME, Vector2(173, 203), 52, Portraits.Mood.IDLE)
	txt("昵称   ·   最多 4 个字", 252, 169, 17, MUTED)
	if _preview.photo != null:
		txt("使用已上传的头像" if _preview.selected != Profile.CUSTOM else "已选择自定义头像", 252, 257, 17, JADE)
	var selected := _preview.selected
	for i in Profile.PRESETS:
		if i == selected:
			draw_circle(_cell(i), 45, C_INK_RED, true, -1, true)
		_preview.selected = i
		_preview.draw(self, Rules.ME, _cell(i), 37, Portraits.Mood.IDLE)
	_preview.selected = selected
	_button(UPLOAD, "上传头像")
	draw_lacquer_button(SAVE, "保存修改", 24)
	txt_c(_message, 292, 570, 15, C_INK_RED)
	_draw_history()


func _draw_history() -> void:
	var n := profile.history.count
	var stats := [
		["累计积分", String.num(profile.points, 3)], ["对局", str(n)], ["胜率", "%.1f%%" % (100.0 * profile.wins / n) if n else "—"],
		["胜 / 负 / 流局", "%d / %d / %d" % [profile.wins, n - profile.wins - profile.draws, profile.draws]]]
	rrect(Rect2(526, 153, 628, 94), JADE, 12, TRIM, 2)
	for i in stats.size():
		var x := 608 + i * 152
		txt_c(stats[i][0], x, 184, 17, C_CREAM)
		txt_c(stats[i][1], x, 226, 22 if stats[i][1].length() > 10 else 29, C_GOLD)
	txt("每胡 1 分，胜加负减，流局 0 分。胜率按全部对局计算。", 531, 276, 17, MUTED)
	txt("对战记录", 529, 324, 30, INK, BRUSH)
	txt_r("点击记录回放或回看结局", 1149, 320, 16, MUTED)
	if n == 0:
		txt_c("完成第一局后，这里会显示战绩和积分变化", 840, 458, 20, MUTED)
		return
	for i in PAGE_SIZE:
		var index := n - 1 - _page * PAGE_SIZE - i
		if index < 0:
			break
		var row: Dictionary = profile.history.at(index)
		var y := 342 + i * 46
		if row.is_empty():
			txt("记录无法读取", 534, y + 30, 17, MUTED)
			continue
		var ink := C_INK_RED if row.outcome == "胜" else (JADE if row.outcome == "负" else MUTED)
		draw_line(Vector2(530, y), Vector2(1150, y), LINE)
		rrect(Rect2(534, y + 7, 34, 32), ink, 5)
		txt_c(row.outcome, 551, y + 30, 20, C_CREAM, BRUSH)
		txt(row.time, 590, y + 30, 18, MUTED)
		txt(row.detail, 805, y + 30, 19, INK)
		txt_r(("+" if row.delta > 0 else "") + String.num(row.delta, 3) + " 分", 1046, y + 30, 20, ink)
		if row.has("snapshot"):
			var is_full := row.snapshot is PackedByteArray and RoundSnapshot.is_replay(row.snapshot)
			rrect(Rect2(1070, y + 6, 78, 34), Color("15483f26") if is_full else Color("15483f16"), 6, JADE if is_full else LINE, 1)
			txt_c("回放" if is_full else "回看", 1109, y + 29, 17, JADE)
		else:
			txt_c("无盘面", 1109, y + 29, 16, MUTED)
	var pages := ceili(float(n) / PAGE_SIZE)
	_button(PREV, "上一页", _page > 0)
	_button(NEXT, "下一页", _page + 1 < pages)
	txt_c("%d / %d" % [_page + 1, pages], 1000, 616, 17, INK)
