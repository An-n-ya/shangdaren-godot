extends SceneTree

var failed := 0


func check(ok: bool, label: String) -> void:
	if ok:
		print("PASS ", label)
	else:
		failed += 1
		printerr("FAIL ", label)


func _initialize() -> void:
	var view = load("res://scenes/Main.tscn").instantiate()
	view._preferences_path = ""
	root.add_child(view)
	await process_frame
	await view._run_demo("desk", "")
	for i in 3:
		await process_frame
	var desk = view._desk
	check(root.get_camera_3d() == desk.eye and desk.visible and desk._used == 43,
		"同一相机下有 14 张弃牌、12 张明牌和 17 张手牌")
	var aligned := true
	for slot in view._hand_slots:
		var pose: Transform3D = desk.in_hand(slot.rect, slot.row)
		var tip: Vector3 = pose * Vector3(0,0,-.59)
		var local: Vector3 = desk.eye.transform.affine_inverse() * tip
		var screen: Vector2 = Vector2(640,360) + Vector2(local.x,-local.y) * desk.FOCAL / -local.z
		var expected := Vector2(slot.rect.get_center().x, slot.rect.position.y)
		aligned = aligned and screen.distance_to(expected) < .01
	check(aligned, "平铺长牌投影到原点击区域的上沿")
	view._grip.values = Vector3i(85, 67, 92)
	await process_frame
	await process_frame
	check(desk.visible and desk._used == 43 and desk._top.visible and desk._top.transform.is_equal_approx(desk.deck_pose(24)),
		"调整握法保留同一张桌和牌堆，明牌、手牌和弃牌均保留 3D 模型")
	var prev_col := -1
	var prev_layer := -1
	var prev_col_base := 1 << 30
	for i in view._hand_slots.size():
		var slot: Dictionary = view._hand_slots[i]
		var pose: Transform3D = desk._pool[desk._used - view._hand_slots.size() + i].transform
		for x in [-1, 1]:
			var corner: Vector3 = pose * Vector3(x * desk.WIDTH * .5, 0, -desk.LENGTH * .5)
			var local: Vector3 = desk.eye.transform.affine_inverse() * corner
			var point: Vector2 = desk.CENTER + Vector2(local.x, -local.y) * desk.FOCAL / -local.z
			var expected: Vector2 = slot.pose * Vector2(x * 30, slot.local_rect.position.y)
			aligned = aligned and point.distance_to(expected) < .01
		if slot.col == prev_col:
			aligned = aligned and slot.layer > prev_layer
		else:
			aligned = aligned and slot.layer < prev_col_base
			prev_col = slot.col
			prev_col_base = slot.layer
		prev_layer = slot.layer
	check(aligned, "倾斜和重叠时牌头两角仍与点击区域对齐，从右向左且列内由上而下叠放")
	view._grip.values = Vector3i.ZERO
	await process_frame
	await process_frame
	check(desk.visible and desk._used == 43, "切回平铺保留同一局所有牌")
	view.game.engine.rules = Rules.new(Rules.DEFAULT, 4)
	await process_frame
	await process_frame
	var jing_ok := true
	var jing_hits := 0
	var jing_mat: ShaderMaterial = null
	for i in desk._used:
		var mat := desk._pool[i].get_surface_override_material(0) as ShaderMaterial
		var t: int = mat.get_shader_parameter("tile")
		var on: bool = mat.get_shader_parameter("jing")
		jing_ok = jing_ok and on == (t == 4)
		if on:
			jing_hits += 1
			jing_mat = mat
	check(jing_ok and jing_hits > 0 and desk._used == 43, "精牌通过牌面 shader 渲染状态，非精牌不受影响，桌面不额外摆放指示牌")
	view._reduced_motion = true
	await process_frame
	var frozen_t: float = jing_mat.get_shader_parameter("seconds")
	await process_frame
	await process_frame
	check(is_equal_approx(jing_mat.get_shader_parameter("seconds"), frozen_t), "减少动画时精牌流光同步静止")
	view._reduced_motion = false
	view.game.engine.rules = Rules.new(Rules.DEFAULT)
	var seats := []
	var tiles := []
	for i in 39:
		seats.append([2,1,2,0][i % 4])
		tiles.append((i*7) % 24)
	desk.sync_river(tiles, seats, 5)
	var seated := true
	var clear := true
	var stacked := false
	var stable: Array = desk._river.duplicate()
	for i in tiles.size():
		var p: Transform3D = desk.river_pose(i)
		var forward := Vector3.BACK.rotated(Vector3.UP, -desk.ANGLES[seats[i]])
		seated = seated and p.basis.z.dot(forward) > cos(.49)
		for j in i:
			var lower: Transform3D = desk.river_pose(j)
			if desk._overlaps(lower, p):
				stacked = true
				clear = clear and p.origin.y - lower.origin.y > .008
	check(seated, "吃碰打断轮序后，每张弃牌仍按实际座位定向")
	check(stacked and clear, "有交叠的牌分层，纸面之间不穿插")
	tiles.pop_back()
	seats.pop_back()
	desk.sync_river(tiles, seats, 5)
	check(desk.claimed == stable.pop_back() and desk._river == stable,
		"吃碰从最后一张的实际落点起飞，剩余弃牌不漂移")
	desk.sync_river([], [], 6)
	check(desk._river.is_empty(), "新局清空所有摆位")
	desk.show_deck(1, false, 1.0)
	check(not desk._stock.visible and desk._top.visible and desk._top.position.is_equal_approx(desk.DECK_POS),
		"最后一张牌落在桌面")
	desk.show_deck(0, false, 1.0)
	check(not desk._stock.visible and not desk._top.visible, "牌堆摸空后不再显示")
	# 观察入树和显示瞬间，帧末检查无法发现先显示再定位的错误。
	var entered := []
	var shown := []
	var observe := func(node: Node):
		if node is MeshInstance3D:
			entered.append(node.visible)
			node.visibility_changed.connect(func():
				if node.visible:
					shown.append([node.transform, node.get_surface_override_material(0).get_shader_parameter("tile")]))
	desk.child_entered_tree.connect(observe)
	var start: Transform3D = desk.deck_pose(35)
	var target: Transform3D = desk.hand_pose(Vector2(925, 520))
	var used: int = desk._used
	desk.fly(21, start, target, 0.0)
	check(entered == [false] and shown.size() == 1 and shown[0][0].is_equal_approx(start) and shown[0][1] == 21,
		"新增的福牌隐藏入树，首次显示时已在牌堆顶")
	desk._used = used
	desk.end_frame()
	shown.clear()
	desk.card(5, target)
	check(shown == [[target, 5]], "复用隐藏牌时先更新位置和牌面，再显示")
	desk.child_entered_tree.disconnect(observe)
	view.game.stop_to_ready()
	view.screen = "ready"
	view._reduced_motion = true
	await process_frame
	await process_frame
	var still: Transform3D = desk._titles[1].transform
	await process_frame
	await process_frame
	check(still.is_equal_approx(desk._titles[1].transform), "减少动画时封面题字保持静止")
	var period: float = desk.TITLE_BREATH_PERIOD
	var total: int = view._full_deck()
	var floats := true
	var settles := true
	for i in 3:
		var high: Transform3D = desk.title_pose(i, 0.0, total, period * 0.25)
		var low: Transform3D = desk.title_pose(i, 0.0, total, period * 0.75)
		var shift: Vector3 = desk.eye.basis.inverse() * (high.origin - low.origin)
		var depth: float = -(desk.eye.transform.affine_inverse() * high.origin).z
		var rise_px: float = shift.y * desk.FOCAL / depth
		floats = floats and rise_px > 2.0 and rise_px < 7.0 and absf(shift.z) < 0.0001
		floats = floats and high.is_equal_approx(desk.title_pose(i, 0.0, total, period * 1.25))
		var closed: Transform3D = desk.title_pose(i, 0.38, total, period * 0.25)
		settles = settles and closed.is_equal_approx(desk.title_pose(i, 0.38, total, period * 0.75))
	check(floats, "三张题字牌轻微起伏、不推近，完整周期后回到原位")
	check(settles, "从起伏的不同位置收牌，翻扣前回到同一轨迹")
	view._start_opening()
	await process_frame
	await process_frame
	check(view.screen == "table" and view.game.dealing and is_equal_approx(desk.eye.rotation_degrees.x, -55)
		and not desk._titles[0].visible, "减少动画直接使用对局机位，不残留封面牌")
	view._music.stop()
	view.queue_free()
	await create_timer(0.2).timeout
	quit(1 if failed else 0)
