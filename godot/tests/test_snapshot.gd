extends SceneTree

const Snapshot := preload("res://scripts/round_snapshot.gd")
const Profile := preload("res://scripts/player_profile.gd")
const CONFIGS := [Rules.DEFAULT, preload("res://rulesets/classic.tres"), preload("res://rulesets/legacy.tres")]
const WAITING := [0, 0, 0, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 23]


func _check_round(game: SdrGame) -> PackedByteArray:
	var packed := Snapshot.encode(game)
	assert(not packed.is_empty())
	var restored := Snapshot.decode(packed)
	assert(restored != null)
	assert(restored.names == game.names and restored.game_no == game.game_no)
	assert(restored.hands == game.hands and restored.melds == game.melds)
	assert(restored.river == game.river and restored.engine.river_seats == game.engine.river_seats)
	assert(restored.wall_tiles == game.wall_tiles and restored.current_seat == game.current_seat)
	assert(restored.result == game.result)
	assert(Snapshot.encode(restored) == packed)
	assert(Snapshot.decode(packed.slice(0, -1)) == null)
	restored.free()
	return packed


func _initialize() -> void:
	seed(20261229)
	var path := "user://test-snapshot-%d.dat" % OS.get_process_id()
	# 第一版档案仅有摘要，升级时仍需保留原始记录。
	var legacy := FileAccess.open(path, FileAccess.WRITE)
	var old := {"time": "2026-12-01 20:00", "outcome": "流", "detail": "流局", "delta": 0.0}
	legacy.store_var({"nickname": "云舟", "avatar": 0, "photo": PackedByteArray(), "history": [old]})
	legacy.close()
	var profile := Profile.new(path)
	assert(profile.readable and profile.history.at(0) == old)
	assert(profile.edit("云舟", 1, PackedByteArray()) and Profile.new(path).history.at(0) == old)
	DirAccess.remove_absolute(path)
	profile = Profile.new(path)
	var total := 0
	var raw := 0
	for i in 100:
		var game := SdrGame.new(CONFIGS[i % CONFIGS.size()], true)
		game.game_no = 1 + i % 6
		game.names[0] = "云舟"
		var engine := game.engine
		assert(engine.start())
		while engine.result == null:
			var choices := []
			for seat in engine.actors():
				var actions := engine.legal_actions(seat)
				var choice: Dictionary = actions.pick_random()
				for a in actions:
					if a.type in ["self", "hu", "gang"]:
						choice = a
						break
				choices.append(choice)
			var event := engine.step(choices)
			assert(not event.is_empty())
			game._present(event)
		var packed := _check_round(game)
		total += packed.size()
		raw += var_to_bytes([game.names, game.game_no, game.hands, game.melds, game.river,
			engine.river_seats, game.wall_tiles, game.result]).size()
		assert(profile.record(game.result, game.names, packed))
		game.free()
	var size := 0
	for suffix in ["", ".history/head", ".history/0"]:
		size += FileAccess.get_file_as_bytes(path + suffix).size()
	print("100 局：普通序列化 %d 字节，快照 %d 字节，含战绩的整个档案 %d 字节" % [raw, total, size])
	assert(total < raw / 5 and size < 15000)
	var loaded := Profile.new(path)
	assert(loaded.readable and loaded.history.count == profile.history.count)
	for i in 100:
		assert(loaded.history.at(i) == profile.history.at(i))

	for self_draw in [false, true]:
		var game := SdrGame.new(Rules.DEFAULT, true)
		var winner := 0 if self_draw else 1
		game.engine.hands[winner] = WAITING.duplicate()
		if self_draw:
			game.engine.hands[winner].append(23)
			game.focus = {"kind": "draw", "seat": winner, "tile": 23}
		else:
			game.engine.river.append(23)
			game.engine.river_seats.append(0)
		game._present(game.engine._finish(winner, self_draw))
		var packed := _check_round(game)
		loaded.record(game.result, game.names, packed)
		game.free()
	await _check_page(Profile.new(path))
	for suffix in ["", ".history/0", ".history/head", ".history"]:
		DirAccess.remove_absolute(path + suffix)
	print("终局编码、解码与回看测试通过")
	quit()


func _check_page(profile: Profile) -> void:
	var view = load("res://scenes/Main.tscn").instantiate()
	view._preferences_path = ""
	root.add_child(view)
	await process_frame
	await process_frame
	var live: SdrGame = view.game
	var count := profile.history.count
	var points := profile.points
	view._profile = profile
	var page = view._profile_page
	page.open(profile)
	page._name.text = "未保存"
	var tap := InputEventMouseButton.new()
	tap.button_index = MOUSE_BUTTON_LEFT
	tap.pressed = true
	for i in 3:
		tap.position = Vector2(900, 360 + i * 46)
		page._gui_input(tap)
		await process_frame
		await process_frame
		assert(not page.visible and view.game != live and view.screen == "table")
		if view._replay != null:
			assert(view.hide_result and view._replay.step_index == 0)
			view._replay_jump_end()
			await process_frame
			await process_frame
		assert(view._sealed and view.game.result != null)
		if i == 0:
			assert(view._winning_tile == 23)
		if not view.game.result.draw:
			view._handle_tap(view.REVIEW_RECT.get_center())
			await process_frame
			assert(view._review)
		view._handle_tap(view.TABLE_RECT.get_center())
		await process_frame
		await process_frame
		assert(view.hide_result)
		if view._replay != null:
			view._replay_jump_end()
		else:
			view._handle_tap(Vector2(1154, 28))
		await process_frame
		await process_frame
		view._handle_tap(view.NEXT_RECT.get_center())
		assert(view.game == live and page.visible and page._name.text == "未保存")
		assert(view.screen == "ready" and profile.history.count == count and profile.points == points)
	view._music.stop()
	view.queue_free()
	await create_timer(0.3).timeout
