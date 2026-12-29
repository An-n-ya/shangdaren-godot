extends SceneTree

const Profile := preload("res://scripts/player_profile.gd")
const Room := preload("res://scripts/room.gd")


func _initialize() -> void:
	var roster := preload("res://scripts/guests.gd")
	var portraits := preload("res://scripts/portraits.gd")
	assert(portraits.PLAYER_COUNT == Profile.PRESETS)
	assert(roster.NAMES.size() == portraits.GUEST_ATLASES.size() * 3)
	for id in roster.NAMES.size():
		assert(roster.face(id) == Profile.PRESETS + id)
	for atlas in portraits.GUEST_ATLASES:
		assert(atlas not in portraits.ATLASES)
	var path := "user://test-profile-%d.dat" % OS.get_process_id()
	var profile := Profile.new(path)
	assert(profile.points == 0 and profile.history.count == 0)
	assert(not profile.edit("   ", 1, PackedByteArray()))
	assert(not profile.edit("名字太长了", 1, PackedByteArray()))
	assert(profile.edit(" 晓月 ", 7, PackedByteArray()))
	var image := Image.create(600, 300, false, Image.FORMAT_RGB8)
	image.fill(Color.RED)
	image.fill_rect(Rect2i(150, 0, 300, 300), Color.BLUE)
	var bytes := Profile.crop(image)
	assert(image.load_png_from_buffer(bytes) == OK)
	assert(image.get_size() == Vector2i(256, 256) and image.get_pixel(0, 0) == Color.BLUE)
	assert(profile.edit(profile.nickname, Profile.CUSTOM, bytes))
	for i in 6:
		var result := {"draw": i == 2, "winner_seat": i % 2, "self_draw": true,
			"fan": 20.5 if i % 2 == 0 else -10.0}
		assert(profile.record(result, Room.NAMES))
	var restored := Profile.new(path)
	assert(restored.nickname == "晓月" and restored.avatar == Profile.CUSTOM and restored.photo == bytes)
	assert(restored.points == 11.0 and restored.wins == 2 and restored.draws == 1)
	assert(restored.history.count == 6 and restored.history.at(2).delta == 0)
	assert(restored.history.at(5).detail == "未央自摸")

	var view = load("res://scenes/Main.tscn").instantiate()
	view._preferences_path = ""
	root.add_child(view)
	await process_frame
	await process_frame
	view._profile = restored
	view._apply_profile()
	var page = view._profile_page
	page.open(restored)
	for encoded in [image.save_png_to_buffer(), image.save_jpg_to_buffer(), image.save_webp_to_buffer()]:
		var photo_path := path + ".image"
		var file := FileAccess.open(photo_path, FileAccess.WRITE)
		file.store_buffer(encoded)
		file.close()
		page._preview.selected = 0
		page._choose_photo(photo_path)
		DirAccess.remove_absolute(photo_path)
		assert(page._preview.selected == Profile.CUSTOM and page._preview.photo != null)
	var tap := InputEventMouseButton.new()
	tap.button_index = MOUSE_BUTTON_LEFT
	tap.pressed = true
	tap.position = page.NEXT.get_center()
	page._gui_input(tap)
	assert(page._page == 1)
	page._name.text = "云舟"
	tap.position = page._cell(6)
	page._gui_input(tap)
	tap.position = page.SAVE.get_center()
	page._gui_input(tap)
	assert(not page.visible and view.game.names[Rules.ME] == "云舟" and view._portraits.selected == 6)
	view._create_room()
	assert(view._room.seats[Rules.ME].name == "云舟")
	view.game.engine._finish()
	view.game._present({"kind": "finished"})
	view.game.changed.emit()
	view.game.changed.emit()
	assert(restored.history.count == 7 and Profile.new(path).draws == 2)
	for suffix in ["", ".history/head", ".history"]:
		DirAccess.remove_absolute(path + suffix)
	view._music.stop()
	view.queue_free()
	await create_timer(0.4).timeout
	print("玩家档案、头像裁切、历史分页、积分与本地读写测试通过")
	quit()
