extends SceneTree

var fails := 0
var confirm_hit := false


func _mark() -> void:
	confirm_hit = true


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
	root.add_child(scene)
	await _frames(3)
	var v = scene
	_check(v.screen == "ready", "初始为准备界面")
	v._handle_tap(Vector2(200, 480))
	await _frames(3)
	_check(v.screen == "table" and v.game.running, "点准备进入牌桌并开局")
	_check(v._deal_active, "开局触发发牌动画")
	var f := 0
	while (v._deal_active or not v.game.my_turn) and f < 900:
		await process_frame
		f += 1
	_check(v.game.my_turn, "轮到本家出牌")
	await _frames(2)
	var hand_rect: Variant = null
	for h in v._hot:
		if h.rect.size.x == 60.0 and h.rect.position.y > 560.0:
			hand_rect = h.rect
	_check(hand_rect != null, "手牌热区存在")
	var before: int = v.game.hands[0].size()
	v._handle_tap(hand_rect.get_center())
	await _frames(2)
	_check(v.game.selected_index >= 0, "点选手牌会抬起")
	v._handle_tap(hand_rect.get_center())
	await _frames(2)
	if v.game.confirm != null:
		v._handle_tap(Vector2(763, 448))
		await _frames(2)
	_check(v.game.hands[0].size() == before - 1, "再点一次打出手牌")

	v._handle_tap(Vector2(1238, 30))
	await _frames(2)
	_check(v._show_settings, "设置按钮打开设置")
	v._handle_tap(Vector2(640, 357))
	await _frames(2)
	_check(v._show_rules and not v._show_settings, "设置进入规则速查")
	v._handle_tap(Vector2(640, 638))
	await _frames(2)
	_check(not v._show_rules and v._show_settings, "规则返回设置")
	v._handle_tap(Vector2(640, 415))
	await _frames(2)
	_check(v.screen == "ready" and not v.game.running and not v._show_settings, "设置返回准备界面")

	v._handle_tap(Vector2(200, 480))
	await _frames(3)
	f = 0
	while not v.game.my_turn and f < 600:
		await process_frame
		f += 1
	_check(v.game.my_turn, "再次开局轮到本家")
	v._handle_tap(Vector2(1238, 196))
	await _frames(2)
	_check(v._show_log, "聊天气泡打开对局记录")
	v._handle_tap(Vector2(1238, 196))
	await _frames(2)
	_check(not v._show_log, "再点收起对局记录")

	var wh := [0, 0, 0, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 21, 21, 23, 23]
	v.game.hands[0] = wh
	v.game._end_win(Rules.find_wins(wh, []), 0, true)
	await _frames(3)
	_check(v.game.result != null and not v.hide_result, "胡牌弹出结算")
	v._handle_tap(Vector2(761, 627))
	await _frames(2)
	_check(v._toast != "", "分享复制提示")
	v._handle_tap(Vector2(565, 627))
	await _frames(2)
	_check(v.hide_result, "查看牌桌隐藏结算")
	v._handle_tap(Vector2(640, 228))
	await _frames(2)
	_check(not v.hide_result, "查看结算重新打开")
	v._handle_tap(Vector2(957, 627))
	await _frames(3)
	_check(v.game.result == null and v.game.running and v.game.game_no == 2, "下一局开始第 2 局")

	v.game.confirm = {
		"title": "测试", "body": "测试", "confirm_label": "确定", "cancel_label": "取消",
		"action": Callable(self, "_mark"),
	}
	await _frames(2)
	v._handle_tap(Vector2(517, 448))
	await _frames(2)
	_check(v.game.confirm == null, "确认弹窗取消")
	v.game.confirm = {
		"title": "测试", "body": "测试", "confirm_label": "确定", "cancel_label": "取消",
		"action": Callable(self, "_mark"),
	}
	await _frames(2)
	v._handle_tap(Vector2(763, 448))
	await _frames(2)
	_check(v.game.confirm == null and confirm_hit, "确认弹窗确定触发回调")

	print("== UI 交互测试：", "全部通过" if fails == 0 else "失败 %d 项" % fails, " ==")
	quit(0 if fails == 0 else 1)
