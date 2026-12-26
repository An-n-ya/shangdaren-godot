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
	view._set_grip(true)
	await process_frame
	await process_frame
	check(not desk.visible, "切换扇形时隐藏 3D 场景")
	view._set_grip(false)
	await process_frame
	await process_frame
	check(desk.visible and desk._used == 43, "切回平铺保留同一局所有牌")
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
	view.queue_free()
	await process_frame
	quit(1 if failed else 0)
