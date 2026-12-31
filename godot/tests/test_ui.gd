extends SceneTree

var fails := 0


func _check(cond: bool, msg: String) -> void:
	if cond:
		print("  PASS ", msg)
	else:
		fails += 1
		printerr("  FAIL ", msg)


func _frames(n: int) -> void:
	for _i in n:
		await process_frame


func _initialize() -> void:
	var scene: Node = load("res://scenes/Main.tscn").instantiate()
	scene._preferences_path = ""  # 隔离玩家本机偏好
	root.add_child(scene)
	await _frames(3)
	var v = scene
	var music: AudioStreamPlayback = v._music.get_stream_playback()
	var track: AudioStreamWAV = v._music.stream
	_check(music != null and track.loop_mode == AudioStreamWAV.LOOP_FORWARD and track.loop_begin == 0
		and absf(float(track.loop_end) / track.mix_rate - track.get_length()) < 0.001, "大厅音乐整曲循环")
	_check_zones(v)
	await _check_update_notice(v)
	_check_title_cards(v)
	_check_long_card(v)
	await _check_deal(v)
	await _check_grip(v)
	await _check_drag_cards(v)
	await _check_merge_identical(v)
	await _check_hand_layers(v)
	await _check_draws(v)
	await _check_peng_spacing(v)
	await _check_duplicates(v)
	await _check_claims(v)
	_check(v.screen == "ready", "初始为准备界面")
	await _check_p1(v)
	v._handle_tap(v.START_RECT.get_center())
	await _frames(3)
	_check(v.screen == "creating" and v._hot.is_empty(), "题字牌合拢时锁定入口")
	await create_timer(v.CREATE_DURATION).timeout
	await _frames(2)
	_check(v.screen == "room" and not v._night._painting.region_enabled, "房间机位展示完整江景")
	if v.game.engine.guest_error().is_empty():
		v._guest_error = "模拟首次加载失败"
		v._handle_tap(v.RoomDraw.CENTERS[2])
		await _frames(2)
		_check(v._guest_error.is_empty() and v._can_invite(3) and v._can_invite(4) and v._can_invite(5), "打开左席重查三个新版策略")
		v._handle_tap(v.Guests.card(4).get_center())
		await _frames(2)
		_check(v._lineup[2] == 4, "红绡入座")
	var room_time: float = v._scene_time
	v._handle_tap(v.START_RECT.get_center())
	var match_deadline: float = v._time + 5.0
	while v.screen != "table" and v._time < match_deadline:
		await process_frame
	await _frames(2)
	_check(v.screen == "table" and v.game.running, "匹配结束进入牌桌并开局")
	if v._lineup[2] == 4:
		_check(v.game.names[2] == "红绡" and v.game.seat_levels[2] == 4, "红绡使用 V6 争先")
	_check(v._music.get_stream_playback() == music and not v._music.stream_paused, "进桌延续大厅音乐")
	_check(v._scene_time > room_time and v._night._painting.region_enabled, "入桌后夜景继续，裁去桌下的江面")
	_check(v._deal_active, "开局触发发牌动画")
	var deadline: float = v._time + 10.0
	while (v._deal_active or not v.game.my_turn) and v._time < deadline:
		await process_frame
	_check(v.game.my_turn, "轮到本家出牌")
	await _frames(2)
	var hand_rect: Rect2 = v._hand_slots.back().rect
	_check(v._hand_slot_at(hand_rect.get_center()).index == v._hand_slots.back().index, "手牌热区对应最前层的牌")
	var before: int = v.game.hands[0].size()
	v._handle_tap(hand_rect.get_center())
	await _frames(2)
	_check(v.game.selected_index >= 0, "点选手牌会抬起")
	var selected: Rect2
	for slot in v._hand_slots:
		if slot.index == v.game.selected_index:
			selected = slot.rect
	# 开局最后一张可能还在飞行，合拢动画只移动已落位的手牌。
	var visible_before: int = v._hand_slots.size()
	v._handle_tap(hand_rect.get_center())
	await _frames(2)
	_check(v.game.hands[0].size() == before - 1, "再点一次直接打出手牌")
	_check(v._fx != null and v._fx.kind == "discard" and v._fx.from == selected and v._fx.before.size() == visible_before - 1,
		"长牌从选中的牌位抽出，其余手牌保留合拢前的位置")

	v._handle_tap(Vector2(1238, 30))
	await _frames(2)
	_check(v._show_settings, "设置按钮打开设置")
	v._handle_tap(Vector2(740, 458))
	await _frames(2)
	_check(v._show_rules and not v._show_settings, "设置进入规则速查")
	_check(v._rules_page == v.RulesGuide.Page.WIN, "重新打开玩法说明先展示胡牌条件")
	v._handle_tap(v.RulesGuide.tab_rect(v.RulesGuide.Page.CARDS).get_center())
	await _frames(2)
	_check(v._rules_page == v.RulesGuide.Page.CARDS, "局中可查看当前精字所在的原句")
	v._handle_tap(Vector2(640, 638))
	await _frames(2)
	_check(not v._show_rules and v._show_settings, "规则返回设置")
	v._handle_tap(Vector2(380, 560))
	await create_timer(v.OPENING_DURATION).timeout
	await _frames(2)
	_check(v.screen == "room" and not v.game.running and not v._show_settings, "设置返回房间")
	_check(not v._night._painting.region_enabled, "退出牌桌后重新展示完整江景")
	_check(v._music.get_stream_playback() == music and not v._music.stream_paused, "退桌续播大厅音乐")

	v._handle_tap(v.START_RECT.get_center())
	await _frames(3)
	deadline = v._time + 10.0
	while not v.game.my_turn and v._time < deadline:
		await process_frame
	_check(v.game.my_turn, "再次开局轮到本家")
	_check(not v._show_counts and v.game.river.is_empty(), "默认收起未见牌，新局无旧牌")
	v._handle_tap(v._counts_button().get_center())
	await _frames(2)
	_check(v._show_counts, "桌边牌表入口可展开")
	v._handle_tap(v._counts_button().get_center())
	await _frames(2)
	_check(not v._show_counts, "牌表上方可收起")
	var tile: int = v.game.hands[Rules.OPP][0]
	var count: int = v.game.unseen_counts()[tile]
	v.game.engine.current_seat = Rules.OPP
	v.game.engine.step([{"seat": Rules.OPP, "type": "discard", "tile": tile}])
	v._handle_tap(v._counts_button().get_center())
	await _frames(2)
	_check(v._show_counts and v.game.unseen_counts()[tile] == count - 1, "重新展开计入隐藏期间的弃牌")
	v._handle_tap(v._counts_button().get_center())
	await _frames(2)

	var wh := [0, 0, 0, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 23, 23]
	v.game.hands[0] = wh
	v.game.engine.current_seat = Rules.ME
	v.game.engine.phase = SdrGame.Phase.TURN
	v.game._present(v.game.engine.step([{"seat": Rules.ME, "type": "self"}]))
	await _frames(3)
	_check(v.game.result != null and not v.hide_result, "胡牌弹出结算")
	_check_bill(v, Rules.ME)
	_check(not v._sealed and v._scored == 0, "结算先展示牌组")
	v._handle_tap(Vector2(600, 400))
	await _frames(2)
	_check(v._sealed and v._score_total() == v.game.result.hu, "轻点跳过计分，直接展示正确总数")
	v._handle_tap(v.REVIEW_RECT.get_center())
	await _frames(2)
	_check(v._review, "复盘可查看各家手牌")
	v._handle_tap(v.REVIEW_RECT.get_center())
	await _frames(2)
	_check(not v._review, "退出复盘不重复计分")
	v._handle_tap(v.SHARE_RECT.get_center())
	await _frames(2)
	_check(v._toast != "", "分享复制提示")
	v._handle_tap(v.TABLE_RECT.get_center())
	await _frames(2)
	_check(v.hide_result, "查看牌桌隐藏结算")
	v._handle_tap(Vector2(640, 228))
	await _frames(2)
	_check(not v.hide_result, "查看结算重新打开")
	v._handle_tap(v.NEXT_RECT.get_center())
	await _frames(3)
	_check(v.game.result == null and v.game.running and v.game.game_no == 2, "下一局开始第 2 局")
	_check(not v._show_counts and v.game.river.is_empty(), "下一局清空弃牌并保留隐藏选择")

	_check(v._music.get_stream_playback() == music and not v._music.stream_paused, "下一局不重播音乐")
	music = null
	v._music.stop()
	await create_timer(0.2).timeout
	print("== UI 交互测试：", "全部通过" if fails == 0 else "失败 %d 项" % fails, " ==")
	quit(0 if fails == 0 else 1)


func _check_deal(v) -> void:
	for fan in [false, true]:
		v._grip.values = Vector3i(88, 72, 92) if fan else Vector3i.ZERO
		seed(6213)  # 本家依次拿到大、上，后续还有多组同字牌。
		var received: Array[int] = []
		var record := func(seat: int, tile: int):
			if seat == Rules.ME:
				received.append(tile)
		v.game.deal_made.connect(record)
		var start_time: float = v._time
		v._begin_game()
		_check(v._incoming.level == v._full_deck() and v._incoming.level == v.game.wall + 1,
			"首张发牌从题字牌落点出发")
		var planned: Array = v._opening_hand.duplicate()
		var positions := {}
		var stationary := true
		var inserted := {}
		var stable := true
		var matched := true
		var duplicates := false
		var deadline: float = v._time + 10.0
		var longest_frame := 0.0
		var last_time := start_time
		while v._time < deadline:
			await process_frame
			longest_frame = maxf(longest_frame, v._time - last_time)
			last_time = v._time
			if not v._deal_active:
				break
			# 以完整手牌的下标区分同字牌，从第一次出现到发牌结束逐帧比较。
			for card in v._hand_slots:
				var location := [card.tile, card.rect, card.pose]
				if positions.has(card.index):
					stationary = stationary and positions[card.index] == location
				else:
					positions[card.index] = location
			if not v._incoming.has("target"):
				continue
			var incoming: Dictionary = v._incoming.target
			var current: MeshInstance3D = v._desk._pool[v._desk._used - 1]
			var angle: float = incoming.pose.get_rotation()
			var expected: Transform3D = v._desk.in_hand(incoming.rect, incoming.layer, angle)
			var delta: Vector3 = expected.affine_inverse() * current.position
			if not current.basis.is_equal_approx(expected.basis):
				continue
			stable = stable and absf(delta.x) < .001 and delta.z <= .001 and absf(delta.y) < .001
			duplicates = duplicates or planned.count(incoming.tile) > 1
			matched = matched and current.get_surface_override_material(0).get_shader_parameter("tile") == incoming.tile \
				and incoming.tile == planned[incoming.index] and not incoming.has("face_rect")
			inserted[incoming.index] = v._hand_slots.size()
		var elapsed: float = v._time - start_time
		await _frames(2)
		v.game.deal_made.disconnect(record)
		var grip := "扇形" if fan else "平铺"
		_check(v.game.hands[Rules.OPP].size() == 19 and v.game.hands[Rules.OPP2].size() == 19,
			grip + "两位闲家各发 19 张")
		var duration: float = (v.game.rules.config.opening_count(Rules.SEATS) - 1) * SdrGame.DEAL_INTERVAL + SdrGame.DEAL_FLIGHT
		_check(absf(elapsed - duration) <= 2.0 * longest_frame, grip + "发牌总时长不累积逐张取整误差")
		_check(received.slice(0, 2) == [1, 0] and inserted.get(0) == 2
			and inserted.get(1) == 1, grip + "先发大再发上，画面按最终牌位从下往上插")
		received.sort()
		_check(received == planned and planned == v.game.hands[Rules.ME], grip + "预排手牌与实际发牌一致")
		for card in v._hand_slots:
			stationary = stationary and positions.get(card.index) == [card.tile, card.rect, card.pose]
		_check(stationary and positions.size() == 20, grip + "从首次落位到进入首回合，每张牌的位置和角度都不变")
		_check(inserted.size() == 20 and stable, grip + "逐张插入 20 张等比例长牌，牌头与牌位对齐")
		_check(duplicates and matched, grip + "同字牌独立入手，飞行中不重复出现")
		_check(v.game.my_turn and v.game.wall == 38 and v._incoming.is_empty()
			and v._hand_slots.size() == 20 and v._deal_backs.is_empty(), grip + "最后一张落稳后进入首回合")
		v.game.stop_to_ready()
		v.screen = "ready"
		await _frames(2)
	v._grip.values = Vector3i.ZERO


func _check_title_cards(v) -> void:
	var desk = v._desk
	var total: int = v._full_deck()
	var fits := true
	var rigid := true
	var docked := true
	var letters: Array[Rect2] = []
	for step in 101:
		var t := step / 100.0
		desk.frame_table(t)
		for i in 3:
			var pose: Transform3D = desk.title_pose(i, t, total, v._scene_time + t * v.CREATE_DURATION)
			var local: Transform3D = desk.eye.transform.affine_inverse() * pose
			rigid = rigid and pose.basis.is_equal_approx(pose.basis.orthonormalized()) and pose.basis.determinant() > 0.0
			for x in [-desk.WIDTH * 0.5, desk.WIDTH * 0.5]:
				for z in [-desk.LENGTH * 0.5, desk.LENGTH * 0.5]:
					var point: Vector3 = local * Vector3(x, 0, z)
					var pixel: Vector2 = desk.CENTER + Vector2(point.x, -point.y) * desk.FOCAL / -point.z
					fits = fits and Rect2(0, 0, 1280, 455).has_point(pixel)
			if step == 0:
				var glyph: Vector3 = local * Vector3(0, 0, -0.14)
				var center: Vector2 = desk.CENTER + Vector2(glyph.x, -glyph.y) * desk.FOCAL / -glyph.z
				var letter := Rect2(center - Vector2(38, 38), Vector2(76, 76))
				for previous in letters:
					fits = fits and not previous.intersects(letter)
				letters.append(letter)
			if t >= desk.LAND_AT:
				docked = docked and pose.is_equal_approx(desk.deck_pose(total - [0, 2, 1][i]))
	_check(rigid and desk._titles[0].mesh == desk._mesh, "题字牌全程使用对局长牌网格，不缩放变形")
	_check(fits, "三张题字牌展开时字迹互不遮挡，全程不越界")
	_check(docked, "三张牌翻扣到牌堆顶部，落定后保持首张发牌的姿态")
	desk.frame_table(0.0)


func _check_long_card(v) -> void:
	var origin := Rect2(376, 596, 60, 84)
	var start: Dictionary = v._discard_pose(origin, 0.0, 0.0)
	var pull: Dictionary = v._discard_pose(origin, 0.0, 0.2)
	var air: Dictionary = v._discard_pose(origin, 0.0, 0.5)
	var tip: Vector2 = start.center + Vector2.UP * start.size.y * 0.5
	_check(tip.is_equal_approx(origin.get_center() + Vector2.UP * origin.size.y * 0.5)
		and start.edge.y == origin.end.y, "抽牌首帧只露出原牌头")
	_check(start.size == v.CARD_SIZE and start.size == pull.size and start.edge == pull.edge
		and pull.center.x == start.center.x and pull.center.y < start.center.y, "遮挡边缘固定，整张长牌向上滑出")
	_check(air.lift > 0 and is_equal_approx(air.size.y / air.size.x, 11.8 / 2.9), "飞行中完整展示长牌比例")
	var angle := -0.54
	var fan_start: Dictionary = v._discard_pose(origin, angle, 0.0)
	var fan: Dictionary = v._discard_pose(origin, angle, 0.2)
	_check((fan.center - fan_start.center).normalized().is_equal_approx(Vector2.UP.rotated(angle)), "扇形沿牌面方向抽出")
	_check(air.center.y + air.size.y * 0.5 < origin.end.y, "牌尾已经抽出后开始飞向牌河")


func _check_zones(v) -> void:
	_check(Rect2(0, 0, 1280, 720).encloses(v.COUNTS_PANEL), "未见牌表不超出牌桌")
	var cells := []
	for i in Rules.CHARS.length():
		var cell: Rect2 = v._count_rect(i)
		if not v.COUNTS_PANEL.encloses(cell):
			_check(false, "牌表越界 " + Rules.char_of(i))
			return
		for other in cells:
			if cell.intersects(other):
				_check(false, "牌表单元格重叠")
				return
		cells.append(cell)
	_check(cells.size() == 24, "24 种牌各占一格")
	_check(Rect2(1040, 350, 240, 370).encloses(v.COUNTS_TOGGLE), "收起时仅在牌表区域显示入口")
	v._show_counts = true
	var close: Rect2 = v._counts_button()
	v._show_counts = false
	var rects := [v.COUNTS_PANEL, close, v.SETTINGS_RECT, v.AVATAR_RECT, v.AVATAR2_RECT,
		v.TRAY_RECT, Rect2(450, v.HINT_Y, 380, 32),
		Rect2(703, 237, 324, 110),
		Rect2(16, 638, 160, 70), Rect2(250, 353, 780, 327), v.CENTER_RECT]
	for seat in Rules.SEATS:
		for mi in 7:
			for i in 4:
				rects.append(v._meld_slot_rect(seat, mi, i))
	for i in rects.size():
		for j in i:
			if rects[i].intersects(rects[j]):
				_check(false, "区域重叠 %s 和 %s" % [rects[i], rects[j]])
				return
	_check(true, "三家明牌、未见牌表、手牌、焦点牌和工具入口不重叠")


func _check_update_notice(v) -> void:
	v._updates.current = 101
	v._updates.pending = 102
	await _frames(2)
	v._handle_tap(Vector2(886, 35))
	await _frames(2)
	_check(v._update_acknowledged and v.screen == "ready", "关闭更新提示不触发大厅操作")
	v._handle_tap(v.SETTINGS_RECT.get_center())
	await _frames(2)
	_check(v._show_settings and v._updates.pending == 102 and v._updates.version_label().ends_with("101"),
			"设置保留待重启版本，当前版本仍为已生效版本")
	v._handle_tap(Vector2(874, 560))
	v._updates.current = 0
	v._updates.pending = 0
	v._update_acknowledged = false
	await _frames(2)


func _check_grip(v) -> void:
	_check(v._grip.values == Vector3i.ZERO, "默认平铺")
	v._handle_tap(v.SETTINGS_RECT.get_center())
	await _frames(2)
	if v.game.policy.available():
		_check(v.game.ai_level == SdrGame.Strategy.Level.V3 and v._coach == 2, "默认 V3 并展示双版选牌")
	else:
		_check(v.game.ai_level == SdrGame.Strategy.Level.V2, "模型不可用时回退 V2")
	v._handle_tap(Vector2(380, 458))
	await _frames(2)
	_check(v._settings_tab == v.SettingsTab.AI, "切到智能对局")
	v._handle_tap(Vector2(680, 230))
	await _frames(2)
	_check(v._guest_slot == 2, "左席打开牌友选择")
	v._handle_tap(v.Guests.card(0).get_center())
	await _frames(2)
	_check(v._lineup[2] == 0 and v._guest_slot == 0, "小满入座")
	v._handle_tap(Vector2(850, 230))
	await _frames(2)
	v._handle_tap(v.Guests.card(0).get_center())
	await _frames(2)
	_check(v._lineup[1] == 0 and v._lineup[2] != 0, "同名牌友换席")
	var temp := FileAccess.create_temp(FileAccess.WRITE, "grip-test-", "cfg", true)
	var path := temp.get_path_absolute()
	temp.close()
	v._preferences_path = path
	var prev_hand: Array = v._hand_slots.duplicate(true)
	v._handle_tap(Vector2(380, 310))
	await _frames(2)
	_check(v._settings_tab == v.SettingsTab.DISPLAY, "切到显示与手牌")
	var title: ShaderMaterial = v._desk._titles[0].get_surface_override_material(0)
	_check(not v._classic_faces and title.get_shader_parameter("atlas") == v._desk.ATLAS,
		"默认使用实拍牌面")
	v._handle_tap(v.FACE_PREVIEWS[1].get_center())
	await _frames(2)
	_check(v._classic_faces and title.get_shader_parameter("atlas") == v._desk.CLASSIC_ATLAS,
		"点击毛笔字预览立即切换封面")
	v._handle_tap(v.FACE_PREVIEWS[0].get_center())
	await _frames(2)
	_check(not v._classic_faces and title.get_shader_parameter("atlas") == v._desk.ATLAS,
		"点击实拍预览立即切回实拍牌面")
	v._handle_tap(v.FACE_PREVIEWS[1].get_center())
	v._set_classic_faces(false)
	v._load_preferences()
	_check(v._classic_faces, "重新读取设置保留旧版牌面")
	v._handle_tap(v.GRIP_BUTTON.get_center())
	await _frames(2)
	var preview: ShaderMaterial = v._desk._pool[0].get_surface_override_material(0)
	_check(preview.get_shader_parameter("atlas") == v._desk.CLASSIC_ATLAS, "手牌预览使用旧版图集")
	v._set_classic_faces(false)
	_check(preview.get_shader_parameter("atlas") == v._desk.ATLAS, "切回实拍时刷新已创建的手牌")
	_check(v._editing_grip and v._desk._used == 20 and v._hand_slots == prev_hand, "准备页预览示例牌，不改动真实手牌")
	var target := Vector3i(83, 45, 92)
	for i in 3:
		var track: Rect2 = v._grip_track(i)
		v._on_pointer_down(track.get_center())
		v._on_pointer_move(track.end + Vector2(200, 90))
		_check(v._grip.values[i] == 100, "滑杆越界封顶，纵向滑出仍控制原滑杆")
		v._on_pointer_up(track.position.lerp(track.end, target[i] / 100.0))
		await _frames(2)
	v._handle_tap(v.GRIP_DONE.get_center())
	v._grip.values = Vector3i.ZERO
	v._load_preferences()
	_check(v._grip.values == target and not v._show_settings, "三项独立调整，完成后重载保留")
	DirAccess.remove_absolute(path)
	v._preferences_path = ""
	var legacy := ConfigFile.new()
	legacy.set_value("hand", "fan", true)
	v._grip.load_config(legacy)
	_check(v._grip.values == v.Grip.LEGACY_FAN, "旧扇形偏好迁移为弧形紧凑手牌")
	v._grip.values = target
	v._demo_base()
	v.game.my_turn = true
	v.game.hands[0] = [0, 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 23]
	await _frames(3)
	v._grip.values = Vector3i(0, 50, 0)
	var single: Dictionary = v._column_layout(0, 1)
	v._grip.values = Vector3i(100, 50, 100)
	_check(single == v._column_layout(0, 1), "仅剩一列时弧度和列间覆盖不改变牌位")
	var hit_ok := true
	var bounds_ok := true
	for values in [Vector3i.ZERO, Vector3i(100, 0, 0), Vector3i(0, 100, 100), Vector3i(100, 100, 100), target]:
		v._grip.values = values
		for counts in [true, false]:
			v._show_counts = counts
			await _frames(2)
			for slot in v._hand_slots:
				var point: Vector2 = slot.rect.get_center()
				hit_ok = hit_ok and v._hand_slot_at(point).get("index", -1) == slot.index
			var limit: float = v.COUNTS_PANEL.position.x if counts else v.COUNTS_TOGGLE.position.x
			for n in range(1, v.game.rules.config.win_tile_count() + 1):
				for i in n:
					var layout: Dictionary = v._column_layout(i, n)
					var area: Rect2 = layout.area.grow_individual(0, 15, 0, 0)
					var box: Rect2 = layout.frame * area
					bounds_ok = bounds_ok and Rect2(239, 348, 802, 372).encloses(box)
					bounds_ok = bounds_ok and box.end.x + v.Grip.DRAW_GAP + v.CARD_SIZE.x < limit
	_check(hit_ok and v._hand_slots.size() == 20, "不同握法下 20 张牌逐一命中露出的牌头，包括两侧叠牌")
	_check(bounds_ok, "极值组合下牌头、抬牌和新摸的牌均不遮挡牌表与明牌")
	var first: Dictionary = v._hand_slots[0]
	var point: Vector2 = first.rect.get_center()
	v._on_pointer_down(point)
	v._on_pointer_up(point)
	await _frames(2)
	_check(v.game.selected_index == first.index and v._hand_slots[0].rect.position.y < first.rect.position.y, "扇形点选抬起对应同字牌")
	var selected: Rect2 = v._hand_slots[0].rect
	v._on_pointer_down(selected.get_center())
	v._on_pointer_up(selected.get_center())
	_check(v._discard_origin == selected and v._hand_cols[0] == [0, 1, 2], "扇形再次点选从原位出牌")

	v._demo_base()
	v.game.hands[0] = [0, 1, 2, 3, 6, 9, 12, 15, 18]
	v._hand_cols = [[1, 2], [3], [6], [9], [12], [15], [18], [0]]
	v.game._run_game(v.game._run_id)
	await _frames(2)
	var src: Vector2 = v._hand_slots.back().rect.get_center()
	var dest: Vector2 = v._hand_slots[0].rect.get_center()
	v._on_pointer_down(src)
	v._on_pointer_move(dest)
	await _frames(2)
	_check(v._drop_col_at(dest) == 0, "从扇形最右拖到最左的倾斜列")
	v._on_pointer_up(dest)
	await _frames(2)
	_check(v._hand_cols[0] == [0, 1, 2] and v._hand_cols.size() == 7, "扇形拖牌成句")
	v._on_pointer_down(v._hand_slots[0].rect.get_center())
	v._on_pointer_move(Vector2(640, 220))
	await _frames(2)
	v._on_pointer_up(Vector2(640, 220))
	await _frames(2)
	_check(v.game.river.back() == 0
		and v._hand_cols[0] == [1, 2], "扇形划出虚线直接拆句出牌")
	var grouped: Array = v._hand_cols.duplicate(true)
	v._handle_tap(v.SETTINGS_RECT.get_center())
	await _frames(2)
	v._handle_tap(Vector2(380, 310))
	await _frames(2)
	_check(v._settings_tab == v.SettingsTab.DISPLAY, "切到显示与手牌")
	v._handle_tap(v.GRIP_BUTTON.get_center())
	await _frames(2)
	var original_pose: Transform2D = v._hand_slots[0].pose
	v._handle_tap(v.GRIP_RESET.get_center())
	await _frames(2)
	_check(original_pose != v._hand_slots[0].pose and not v._can_drag_hand() and not v.game.is_processing(),
		"局中实时预览更新倾角，暂停玩家倒计时并阻止误出牌")
	v._handle_tap(v.GRIP_CANCEL.get_center())
	await _frames(2)
	_check(v._grip.values == target and v.game.is_processing(), "取消恢复原握法和计时")
	v._handle_tap(v.GRIP_BUTTON.get_center())
	await _frames(2)
	v._handle_tap(v.GRIP_RESET.get_center())
	v._handle_tap(v.GRIP_DONE.get_center())
	await _frames(2)
	_check(v._grip.values == Vector3i.ZERO and not v._show_settings and v._hand_cols == grouped, "局中切回平铺保留手动分组")
	v.game.stop_to_ready()
	v.screen = "ready"
	await _frames(2)


func _check_pull(v, slot: Dictionary, pose: Dictionary) -> bool:
	var moving: MeshInstance3D = v._desk._pool[v._desk._used-1]
	return moving.visible and moving.transform.is_equal_approx(v._desk.hand_pose(pose.center, pose.angle, slot.layer)) \
		and moving.get_surface_override_material(0).get_shader_parameter("tile") == slot.tile


func _check_drag_cards(v) -> void:
	for fan in [false, true]:
		v._demo_base()
		v._grip.values = Vector3i(88, 72, 92) if fan else Vector3i.ZERO
		v.game.hands[0] = [0, 0, 3, 4, 6, 7, 9, 11, 13, 15, 17, 18, 20, 23]
		v.game._run_game(v.game._run_id)
		await _frames(3)
		var slot: Dictionary = v._hand_slots[0]
		var src: Vector2 = slot.rect.get_center()
		var near := src + Vector2(8, -8)
		var dest := Vector2(493, 248)
		v._on_pointer_down(src)
		v._on_pointer_move(near)
		var start: Dictionary = v._drag_pose(v._drag, near)
		var full: Dictionary = v._drag_pose(v._drag, dest)
		_check(start.size == v.CARD_SIZE and start.size == full.size and start.has("edge")
			and not full.has("edge"), "整张牌尺寸不变，离开手牌后解除遮挡")
		await _frames(12)
		_check(_check_pull(v, slot, start) and v._drag_pose(v._drag, near) == start,
			"停手时牌尾保持遮挡，不自动伸出")
		if not fan:
			var initial: Dictionary = v._drag_pose(v._drag, src)
			_check(initial.edge.y == v._hand_slots[1].rect.position.y, "牌尾被下一张牌的上沿遮住")
			for distance in [24, 120, 175, 180, 224]:
				var offset: Vector2 = Vector2.UP * distance
				var moved: Dictionary = v._drag_pose(v._drag, src + offset)
				_check(moved.center.is_equal_approx(initial.center + offset), "直抽 %d 像素，牌面与手指同步" % distance)
		var sideways: Dictionary = v._drag_pose(v._drag, src + Vector2(160, 0))
		_check(not sideways.has("edge") and sideways.size == start.size, "横向理牌也抽出完整长牌")
		v._on_pointer_move(dest)
		await _frames(2)
		var airborne: Dictionary = v._drag_pose(v._drag, dest)
		_check(v._desk._pool[v._desk._used - 1].transform.is_equal_approx(
			v._desk.hand_pose(airborne.center, airborne.angle, v.Grip.FRONT)), "抽出后位于手牌最前层")
		v._on_pointer_move(near)
		await _frames(2)
		_check(_check_pull(v, slot, start), "拖回原处时牌尾重新插回牌叠")
		for corner in [Vector2.ZERO, Vector2(1280, 720)]:
			var edge: Dictionary = v._drag_pose(v._drag, corner)
			var bounds: Rect2 = Transform2D(edge.angle, edge.center) * Rect2(-edge.size * 0.5, edge.size)
			_check(Rect2(0, 0, 1280, 720).encloses(bounds), "拖到屏幕边缘仍能看到两端牌字")
		var below := Vector2(src.x, v.DISCARD_LINE_Y + 30)
		var river_before: int = v.game.river.size()
		v._on_pointer_move(below)
		v._on_pointer_up(below)
		await _frames(2)
		_check(v.game.my_turn and v._release == null and v.game.river.size() == river_before, "牌头越过虚线但手指未越线时不出牌")
		v._on_pointer_down(src)
		v._on_pointer_move(dest)
		await _frames(2)
		var released: Dictionary = v._drag_pose(v._drag, dest)
		v._on_pointer_up(dest)
		await _frames(2)
		v._desk.begin_frame(false)
		v._action_3d(0.0)
		var first: Transform3D = v._desk._pool[0].transform
		v._action_3d(0.9999)
		var last: Transform3D = v._desk._pool[1].transform
		_check(first.is_equal_approx(v._desk.hand_pose(released.center, released.angle, v.Grip.FRONT)), "从松手位置接续飞行")
		_check(last.is_equal_approx(v._desk.river_pose(-1)) and v.game.river.size() == river_before + 1
			and v.game.river.back() == slot.tile and v._release == null, "长牌落桌且只打出所拖的牌")
	v._grip.values = Vector3i.ZERO


func _check_merge_identical(v) -> void:
	# 截图牌例：两张小与单张小分列，正在等吃「士」。
	for fan in [false, true]:
		v._demo_base()
		v._grip.values = Vector3i(88, 72, 92) if fan else Vector3i.ZERO
		v.game.hands[0] = [9, 9, 9, 9, 10, 11, 13, 13, 13, 19, 19, 23, 23]
		v._hand_cols = [[9, 9, 9, 9], [10, 11], [13, 13], [13], [19, 19], [23, 23]]
		v.game.pending_claim = {"tile": 11, "from": Rules.OPP2, "options": ["chi"]}
		v.game.claim_remaining = 14.0
		await _frames(2)
		var original_hand: Array = v.game.hands[0].duplicate()
		var original_river: Array = v.game.river.duplicate()
		var src: Vector2 = v._hand_slots.filter(func(s): return s.col == 3)[0].rect.get_center()
		var dest: Vector2 = v._hand_slots.filter(func(s): return s.col == 2)[0].rect.get_center()
		_check(v._can_drag_hand() and not v._can_discard_hand(), "待吃牌时可理牌但不可出牌")
		_check(v._col_accepts_tile(2, 13) and not v._col_accepts_tile(0, 9)
			and not v._col_accepts_tile(4, 13), "允许同字合并，拒绝满列和无关牌")
		v._on_pointer_down(src)
		v._on_pointer_move(Vector2(640, 230))
		await _frames(2)
		v._on_pointer_up(Vector2(640, 230))
		_check(v.game.hands[0] == original_hand and v.game.river == original_river
			and v._hand_cols[3] == [13], "等待时划过出牌线不出牌")
		v._on_pointer_down(src)
		v._on_pointer_move(dest)
		await _frames(2)
		_check(v._drop_col_at(dest) == 2, "单张小可命中两张小所在列")
		v._on_pointer_up(dest)
		await _frames(2)
		_check(v._hand_cols == [[9, 9, 9, 9], [10, 11], [13, 13, 13], [19, 19], [23, 23]]
			and v.game.hands[0] == original_hand and v.game.river == original_river
			and v.game.pending_claim != null, "三个小合列，手牌、弃牌和吃牌机会不变")
		# 从左向右合并同字也必须保持目标列的下标正确。
		v.game.pending_claim = null
		v.game.my_turn = true
		v._hand_cols = [[9, 9, 9, 9], [10, 11], [13], [13, 13], [19, 19], [23, 23]]
		await _frames(2)
		_check(v._can_discard_hand(), "轮到自己时恢复正常出牌")
		src = v._hand_slots.filter(func(s): return s.col == 2)[0].rect.get_center()
		dest = v._hand_slots.filter(func(s): return s.col == 3)[0].rect.get_center()
		v._on_pointer_down(src)
		v._on_pointer_move(dest)
		v._on_pointer_up(dest)
		await _frames(2)
		_check(v._hand_cols[2] == [13, 13, 13] and v._hand_cols.size() == 5
			and v.game.hands[0] == original_hand, "自己回合从左向右合并同字")
	v._grip.values = Vector3i.ZERO


func _check_hand_layers(v) -> void:
	for fan in [false, true]:
		v._demo_base()
		v._grip.values = Vector3i(88, 72, 92) if fan else Vector3i.ZERO
		v.game.hands[0] = [3, 4, 5, 5]
		v._hand_cols = [[3, 4, 5, 5]]
		v.game.my_turn = true
		await _frames(2)
		var row := 2
		var src: Vector2 = v._hand_slots[row].rect.get_center()
		var below: Rect2 = v._hand_slots[row - 1].local_rect
		var covered: Rect2 = v._hand_slots[row].local_rect
		var dest := Vector2(800, 220)
		v._on_pointer_down(src)
		v._on_pointer_move(dest)
		await _frames(2)
		var back: Dictionary = v._hand_slots[row - 1]
		_check(back.local_rect == below and back.face_rect.position == below.position
			and back.face_rect.has_point(covered.get_center()) and back.face_rect.end.y >= v._hand_slots[row + 1].local_rect.position.y,
			"抽出己后，底牌牌头不动，露出的牌身延伸到下一张")
		v._on_pointer_up(src)
		await _frames(2)
		_check(v._hand_slots[row - 1].face_rect == below, "放回后恢复原叠放范围")
		v._on_pointer_down(src)
		v._on_pointer_move(dest)
		v._on_pointer_up(dest)
		v.game.my_turn = false
		v.game._present(v.game.engine.step([{"seat": Rules.ME, "type": "discard", "tile": 5}]))
		await _frames(2)
		_check(v._hand_slots[row - 1].face_rect.has_point(covered.get_center()), "松手后合拢前仍显示被遮住的牌身")
		await create_timer(SdrGame.DISCARD_FLIGHT).timeout
		_check(v._hand_slots[row - 1].face_rect == v._hand_slots[row - 1].local_rect, "合拢后下一张牌重新遮住牌身")
	v._grip.values = Vector3i.ZERO


func _check_draws(v) -> void:
	for fan in [false, true]:
		var grip := "扇形" if fan else "平铺"
		v._demo_base()
		v._grip.values = Vector3i(88, 72, 92) if fan else Vector3i.ZERO
		v.game.hands[Rules.ME] = [0, 1, 2]
		await _frames(2)
		var slots: Array = v._hand_slots
		_check(slots.map(func(s): return s.tile) == [0, 1, 2]
			and slots[0].rect.position.y < slots[1].rect.position.y
			and slots[1].rect.position.y < slots[2].rect.position.y, grip + "从上往下读上大人")
		var original := slots.map(func(s): return s.rect)
		v.game.engine.phase = SdrGame.Phase.DRAW
		v.game.wall_tiles.append(1)
		v.game._present(v.game.engine.step())
		await _frames(2)
		var loose: Dictionary = slots.back()
		_check(slots.map(func(s): return s.tile) == [0, 1, 2, 1] and loose.drawn and loose.index == 2
			and v._hand_cols == [[0, 1, 2]] and slots.slice(0, 3).map(func(s): return s.rect) == original,
			grip + "摸到同字牌保留旧牌位置，最后一张大独立编号")
		_check(v._draw_in_flight() and v._fx.target == loose and not loose.has("face_rect")
			and slots[1].has("face_rect"), grip + "新牌飞行中只绘制一次")
		v._focus_t = v._time
		v._desk.begin_frame(false)
		v._draw_action_fx()
		_check(v._desk._pool[0].transform.is_equal_approx(v._desk.deck_pose(v.game.wall + 1)),
			grip + "从原牌堆顶部飞往右侧")
		v.game._run_game(v.game._run_id)
		_check(not v._can_drag_hand(), grip + "摸牌飞行时不能点选或拖出手牌")
		v._focus_t = v._time - SdrGame.DRAW_FLIGHT
		await _frames(2)
		loose = slots.back()
		var right: Rect2 = v._hand_layout.back().frame * v._hand_layout.back().area
		_check(loose.rect.position.x > right.end.x and loose.face_rect.size == v.CARD_SIZE
			and v._can_drag_hand() and v._hand_slot_at(loose.rect.get_center()).index == 2,
			grip + "右边整张悬牌独立可操作")
		var src: Vector2 = loose.rect.get_center()
		var dst: Vector2 = slots[1].rect.get_center()
		v._on_pointer_down(src)
		v._on_pointer_move(dst)
		_check(v._drag_pose(v._drag, dst).center.is_equal_approx(dst) and v._drop_col_at(dst) == -1,
			grip + "悬牌完整跟手且不能提前并入同字列")
		v._on_pointer_up(dst)
		await create_timer(v.RETURN_TIME + 0.02).timeout
		_check(v._hand_cols == [[0, 1, 2]] and slots.back().drawn and slots.back().rect == loose.rect,
			grip + "取消拖拽回到右侧")
		v.game.request_discard(0)
		await _frames(2)
		_check(v._fx.join_index == 0 and v._fx.before[0].rect == loose.rect
			and v._fx.before[1].rect == original[1] and not slots[0].has("face_rect"),
			grip + "打出上之后新大从右侧补位，旧大保留自己的起点")
		v._focus_t = v._time - SdrGame.DISCARD_FLIGHT * 0.78
		await _frames(2)
		_check(v._fx.target == slots[0] and not slots[0].has("face_rect") and slots[1].has("face_rect")
			and v._desk._pool[v._desk._used - 2].visible,
			grip + "插入时新牌只绘制动态牌面，原来的同字牌仍在")
		v._focus_t = v._time - SdrGame.DISCARD_FLIGHT
		await _frames(2)
		_check(v._hand_cols == [[1, 1, 2]] and slots.size() == 3
			and slots.all(func(s): return not s.drawn and s.has("face_rect")),
			grip + "归位后没有残留悬牌或红点")

		for discard_new in [false, true]:
			v._demo_base()
			v.game.hands[0] = [0, 0, 1, 2, 3]
			v._hand_cols = [[0, 1, 2], [3]]
			v.game.drawn_tile = 0
			v.game._run_game(v.game._run_id)
			await _frames(2)
			var point: Vector2 = slots.back().rect.get_center() if discard_new else slots[0].rect.get_center()
			v._on_pointer_down(point)
			if discard_new:
				var end := Vector2(750, 260)
				v._on_pointer_move(end)
				v._on_pointer_up(end)
			else:
				v._on_pointer_up(point)
				await _frames(2)
				v._handle_tap(slots[0].rect.get_center())
			await _frames(2)
			_check(v.game.river.back() == 0 and v._fx.join_index == (-1 if discard_new else 0)
				and v._hand_cols == [[0, 1, 2], [3]] and slots.size() == 4,
				grip + ("拖出新上不重排旧牌" if discard_new else "打出旧上时新上补入原句"))

		v._demo_base()
		v._reduced_motion = true
		v._show_counts = true
		v.game.hands[0] = [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18]
		for tile in v.game.hands[0]:
			v._hand_cols.append([tile])
		v.game.engine.phase = SdrGame.Phase.DRAW
		v.game.wall_tiles.append(0)
		v.game._present(v.game.engine.step())
		await _frames(2)
		_check(slots.back().drawn and slots.back().has("face_rect") and slots.back().rect.end.x < v.COUNTS_PANEL.position.x,
			grip + "减少动画时仍独立显示新牌，最宽布局避开牌表")
		v.game._present(v.game.engine.step([{"seat": 0, "type": "discard", "tile": 18}]))
		await _frames(2)
		_check(v._hand_cols[0] == [0, 0] and slots.size() == 19 and not slots.back().drawn,
			grip + "托管打出旧牌后新牌立即归位")
		v._show_counts = false
		v._reduced_motion = false
	v._grip.values = Vector3i.ZERO
	v._demo_base()
	v._hand_cols = [[0, 2], [1, 2]]
	v._insert_tile_into_cols(1)
	_check(v._hand_cols == [[0, 2], [1, 1, 2]], "同轮有多个空位时优先靠近同字")
	v._hand_cols = [[0, 1, 1, 2], [0, 2]]
	v._insert_tile_into_cols(1)
	_check(v._hand_cols == [[0, 1, 1, 2], [0, 1, 2]], "同字列满时按字序补入同轮空位")
	v._hand_cols = [[0, 1, 1, 2], [3, 4, 5]]
	v._insert_tile_into_cols(1)
	_check(v._hand_cols == [[0, 1, 1, 2], [1], [3, 4, 5]], "无空位时在同字列旁开新列")

	for seat in Rules.SEATS:
		v._demo_base()
		v.game.engine.current_seat = seat
		v.game.hands[seat] = [23]
		v.game.wall_tiles.append(1)
		v.game._present(v.game.engine.step([{"seat": seat, "type": "discard", "tile": 23}]))
		await _frames(2)
		_check(v._fx != null and v._fx.kind == "discard", "座位 %d 出牌仍飞到桌心" % seat)
		var passes := []
		for other in v.game.engine.actors():
			passes.append({"seat": other, "type": "pass", "tile": 23})
		v.game._present(v.game.engine.step(passes))
		v.game._present(v.game.engine.step())
		await _frames(2)
		var own_draw := (seat + 1) % Rules.SEATS == Rules.ME
		_check(v.game.river.back() == 23 and v.game.focus.kind == "draw"
			and (v._draw_in_flight() if own_draw else v._fx == null),
			"座位 %d 出牌无人吃碰，弃牌留在牌河，仅本家摸牌有入手动画" % seat)

	for kind in ["chi", "peng"]:
		v._demo_base()
		if kind == "chi":
			v.game.engine.rules = Rules.new(preload("res://rulesets/classic.tres"))
		v.game.engine.current_seat = Rules.OPP2
		v.game.hands[Rules.ME] = [0, 2, 3] if kind == "chi" else [1, 1, 3]
		v.game.hands[Rules.OPP2] = [1]
		v.game._present(v.game.engine.step([{"seat": Rules.OPP2, "type": "discard", "tile": 1}]))
		await _frames(2)
		var claim: Dictionary = v.game.engine.legal_actions(Rules.ME)[0]
		v.game._present(v.game.engine.step([claim, {"seat": Rules.OPP, "type": "pass", "tile": 1}]))
		await _frames(2)
		_check(claim.type == kind and v._fx != null and v._fx.kind == "claim"
			and v._fx.items.filter(func(item): return item.from == v.CENTER_RECT).size() == 1,
			kind + " 成功时仍有一张牌从桌心移入明牌")


func _check_peng_spacing(v) -> void:
	v._demo_base()
	v.set_process(false)
	var grip: Vector3i = v._grip.values
	v._grip.values = Vector3i(95, 50, 30)
	v.game.hands[0] = [3, 3, 5, 8, 8, 10, 10, 15, 16, 20, 20, 23, 23]
	v._hand_cols = [[3, 3, 5], [8, 8], [10, 10], [15, 16], [20, 20], [23, 23]]
	v.game.river.append(8)
	v.game.engine.river_seats.append(Rules.OPP2)
	v.queue_redraw()
	await _frames(2)
	var gap := func():
		return v._hand_cache[10][0].get_center().x - v._hand_cache[3][0].get_center().x
	var initial: float = gap.call()
	v.game.river.pop_back()
	v.game.engine.river_seats.pop_back()
	v.game.hands[0].erase(8)
	v.game.hands[0].erase(8)
	v.game.melds[0] = [{"type": "peng", "tiles": [8, 8, 8]}]
	v.game.focus = {"tile": 8, "kind": "peng", "seat": 0, "seq": -2}
	v.queue_redraw()
	await _frames(2)
	_check(is_equal_approx(initial, gap.call()), "碰千首帧孔、十两列保留原位")
	v._focus_t = v._time - 0.65 * v.CLAIM_FLY
	v.queue_redraw()
	await _frames(2)
	var middle: float = gap.call()
	v._focus_t = v._time - v.CLAIM_FLY - 0.01
	v.queue_redraw()
	await _frames(2)
	_check(initial > middle and middle > gap.call() and v._hand_cols.size() == 5,
		"两张千飞出时两侧手牌逐渐收拢，落牌时补齐空列")
	v._grip.values = grip
	v.set_process(true)


func _check_duplicates(v) -> void:
	v._demo_base()
	v.game.hands[0] = [0, 0, 1, 2]
	v._hand_cols = [[0], [0, 1, 2]]
	v.game.my_turn = true
	await _frames(3)
	var first: Rect2 = v._hand_slots[0].rect
	var second: Rect2 = v._hand_slots[1].rect
	v._handle_tap(first.get_center())
	await _frames(2)
	_check(v._hand_slots[0].rect.position.y < first.position.y and v._hand_slots[1].rect == second, "只抬起点中的同字牌")
	v._handle_tap(second.get_center())
	await _frames(2)
	_check(v.game.selected_index == 1 and v._hand_slots[0].rect == first, "点另一张同字牌切换选中")
	v._handle_tap(first.get_center())
	await _frames(2)
	var origin: Rect2 = v._hand_slots[0].rect
	v._handle_tap(origin.get_center())
	_check(v._hand_cols == [[0, 1, 2]] and v._discard_origin == origin, "出牌保留另一列原句且从所选位置飞出")

	v._demo_base()
	v.game.hands[0] = [0, 0, 0, 1, 2]
	v._hand_cols = [[0, 0], [0, 1, 2]]
	v.game._run_game(v.game._run_id)
	await _frames(3)
	var src: Rect2 = v._hand_slots[0].rect
	var dst := Vector2(640, 220)
	v._on_pointer_down(src.get_center())
	v._on_pointer_move(dst)
	await _frames(2)
	v._on_pointer_up(dst)
	await _frames(2)
	_check(v.game.river.back() == 0
		and v._hand_cols == [[0], [0, 1, 2]] and v._fx.release != null, "拖动重复牌拆克时直接从松手位置出牌")
	v._demo_base()
	v.game.hands[0] = [3, 3, 3, 6]
	v.game._run_game(v.game._run_id)
	await _frames(2)
	var point: Vector2 = v._hand_slots[0].rect.get_center()
	v._handle_tap(point)
	await _frames(2)
	v._handle_tap(point)
	await _frames(2)
	_check(v.game.river.back() == 3
		and v.game.hands[0] == [3, 3, 6], "点选暗克再点一次直接出牌")


func _check_claims(v) -> void:
	v._demo_base()
	v.game.hands[0] = [15, 15, 16, 17]
	var opts: Array = SdrGame.claim_options(v.game.engine.claim_actions(Rules.ME, 15, Rules.OPP2))
	v.game.pending_claim = {"from": Rules.OPP2, "tile": 15, "options": opts}
	_check(v.game.hint_text() == "阿杰打出「八」  可碰", "上家来牌也不吃")
	v.game.pending_claim.options = ["hu", "peng", "gang"]
	_check("可胡、抛、碰" in v.game.hint_text(), "可胡时仍展示其他选项")
	v.game.pending_claim.options = SdrGame.claim_options(v.game.engine.claim_actions(Rules.ME, 15, Rules.OPP))
	v.game.pending_claim.from = Rules.OPP
	_check(v.game.hint_text() == "未央打出「八」  可碰", "下家打出的牌不提示吃")
	v.game.pending_claim = null

	# 使用真正的响应流程，确保一次点击就结束等待、停止计时并撤下按钮。
	var choices: Array[String] = []
	var record := func(choice: String): choices.append(choice)
	v.game.claim_made.connect(record)
	for options in [["peng"], ["gang"], ["hu"], ["peng", "gang"], ["hu", "peng", "gang"]]:
		choices.clear()
		v.game._await_claim(15, Rules.OPP2, options)
		await _frames(2)
		v.game.choose_claim("invalid")
		_check(choices.is_empty() and v.game.pending_claim != null, "非法响应不会结束等待")
		var pass_center: Vector2 = v._action_hits["pass"].get_center()
		v._handle_tap(pass_center)
		_check(choices == ["pass"] and v.game.pending_claim == null and not v.game._claim_ticking
			and v.game.claim_remaining == 0.0, "%s：一次点击过牌立即结束响应" % str(options))
		await _frames(2)
		v._handle_tap(pass_center)
		_check(choices == ["pass"], "过牌按钮消失，不重复响应")
	v.game.claim_made.disconnect(record)
	v.game.stop_to_ready()
	v.screen = "ready"
	await _frames(2)


func _check_bill(v, seat: int) -> void:
	var cols: Array = v._result_columns(seat)
	_check(cols[1].tiles == [3, 4, 5], "结算页从上往下读孔乙己")
	var hu := 0.0
	var pairs := 0
	for col in cols:
		hu += col.hu
		if col.tiles.size() == 2:
			pairs += 1
	_check(cols.size() == 7 and pairs == 1 and hu == v.game.result.hu, "六组一对的明细与结算胡息一致")


func _check_p1(v) -> void:
	var regions := []
	for i in Rules.CHARS.length():
		var region: Rect2 = v.glyph_region(i)
		if region in regions or not Rect2(Vector2.ZERO, v.LETTERING.get_size()).encloses(region):
			_check(false, "牌字图集越界或重复")
			return
		regions.append(region)
	_check(regions.size() == 24, "24 个字形分别映射到独立图块")
	v._handle_tap(v.RULES_RECT.get_center())
	await _frames(2)
	_check(v._show_rules and not v.game.running, "准备页可直接打开玩法说明")
	for page in v.RulesGuide.TABS.size():
		v._handle_tap(v.RulesGuide.tab_rect(page).get_center())
		await _frames(2)
		_check(v._rules_page == page and v._show_rules and v.screen == "ready",
				"查看「%s」不触发底层按钮" % v.RulesGuide.TABS[page])
	v._handle_tap(Vector2(640, 638))
	await _frames(2)
	_check(not v._show_settings and not v._show_rules and v.screen == "ready", "从玩法说明直接回到准备页")
	v._demo_base()
	v.game.engine.phase = SdrGame.Phase.DRAW
	v.game._present(v.game.engine.step())
	await _frames(2)
	_check(v.game.result.fan == 0 and v._hot.size() == 4, "流局展示零分，含返回房间的四个结算入口可用")
	v._demo_base()
	var hand := [0, 0, 0, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 22, 23]
	v.game.engine.rules = Rules.new(Rules.DEFAULT, 4)
	v.game.hands[Rules.OPP] = hand.slice(0, -1)
	v.game.engine.phase = SdrGame.Phase.CLAIM
	v.game.river.append(hand.back())
	v.game._present(v.game.engine.step([{"type": "hu", "seat": 1, "tile": hand.back()},
		{"type": "pass", "seat": 2, "tile": hand.back()}]))
	await _frames(2)
	_check_bill(v, Rules.OPP)
	_check(v._score_columns.back().get("winning") == 1 and v._score_columns.back().tiles == [22, 23], "接胡补寿，结算标记禄寿中的寿")
	_check(v.game.result.fan == -16 and v.game.result.threshold == 12, "闲家接胡的负分和起胡线正确")
	var summary: String = v._share_text()
	_check("我的得分 -4 根" in summary and "上上上 +3 根" in summary and "孔乙己 +1 根" in summary and "折 16 胡" in summary and "翻精「乙」" in summary, "分享文本默认以根展示且计分一致")
	v._use_roots = false
	var hu_summary: String = v._share_text()
	_check("我的得分 -16" in hu_summary and "上上上 +12 胡" in hu_summary and "孔乙己 +4 胡" in hu_summary and "折 4 根" in hu_summary and "翻精「乙」" in hu_summary, "切回胡单位后分享文本和牌组计分一致")
	v._use_roots = true
	v._demo_base()
	v.game.engine.rules = Rules.new(Rules.DEFAULT, 4)
	v.game.hands[0] = [0, 0, 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14]
	v.game.melds[0] = [{"type": "peng", "tiles": [18, 18, 18]}]
	v.game._present(v.game.engine.step([{"type": "self", "seat": 0}]))
	await _frames(2)
	var pair_cols: Array = v._result_columns(0)
	_check(pair_cols.back().tiles == [0, 0] and pair_cols.back().hu == 8 and "上上 +2 根" in v._share_text()
		and "共 4.5 根" in v._share_text(), "上上对子在结算和分享中计 2 根（8 胡）")
	v._demo_base()
	v.game.hands[0] = hand
	v.game.my_turn = true
	v.game.can_self_hu = true
	v.game.turn_remaining = 14
	await _frames(2)
	v._handle_tap(v._hand_slots[0].rect.get_center())
	_check(v.game.selected_index == -1, "等待自摸选择时不能误出手牌")
	v._handle_tap(v._action_hits["pass"].get_center())
	_check(not v.game.can_self_hu, "自摸的过牌位置与吃碰一致")
	v.game.stop_to_ready()
	v.screen = "ready"
	await _frames(2)
