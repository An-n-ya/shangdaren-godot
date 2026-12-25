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
	_check_zones(v)
	await _check_duplicates(v)
	await _check_claims(v)
	_check(v.screen == "ready", "初始为准备界面")
	await _check_p1(v)
	v._handle_tap(v.START_RECT.get_center())
	await _frames(3)
	_check(v.screen == "opening" and v._hot.is_empty(), "题字牌合拢时锁定入口")
	await create_timer(v.OPENING_DURATION).timeout
	await _frames(2)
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

	v._handle_tap(v.START_RECT.get_center())
	await _frames(3)
	f = 0
	while not v.game.my_turn and f < 600:
		await process_frame
		f += 1
	_check(v.game.my_turn, "再次开局轮到本家")
	_check(v._show_counts and v.game.river.is_empty(), "默认显示未见牌，新局无旧牌")
	v._handle_tap(v.COUNTS_TOGGLE.get_center())
	await _frames(2)
	_check(not v._show_counts, "右上角隐藏牌表")
	var tile: int = v.game.hands[Rules.OPP][0]
	var count: int = v.game.unseen_counts()[tile]
	v.game._play_tile(Rules.OPP, tile)
	v._handle_tap(v.COUNTS_TOGGLE.get_center())
	await _frames(2)
	_check(v._show_counts and v.game.unseen_counts()[tile] == count - 1, "重新展开计入隐藏期间的弃牌")
	v._handle_tap(v.COUNTS_TOGGLE.get_center())
	await _frames(2)

	var wh := [0, 0, 0, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 21, 21, 23, 23]
	v.game.hands[0] = wh
	v.game._end_win(Rules.find_wins(wh, []), 0, true)
	await _frames(3)
	_check(v.game.result != null and not v.hide_result, "胡牌弹出结算")
	_check_bill(v, Rules.ME)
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
	var rects := [v.COUNTS_PANEL, v.COUNTS_TOGGLE, v.SETTINGS_RECT, v.AVATAR_RECT, v.AVATAR2_RECT,
		Rect2(703, 237, 324, 110),
		Rect2(16, 638, 160, 70), Rect2(250, 353, 780, 327), v.CENTER_RECT]
	for seat in Rules.SEATS:
		for mi in 7:
			for i in 3:
				rects.append(v._meld_slot_rect(seat, mi, i))
	for i in rects.size():
		for j in i:
			if rects[i].intersects(rects[j]):
				_check(false, "区域重叠 %s 和 %s" % [rects[i], rects[j]])
				return
	_check(true, "三家明牌、未见牌表、手牌、焦点牌和工具入口不重叠")


func _check_duplicates(v) -> void:
	v._demo_base()
	v.game.hands[0] = [0, 0, 1, 2]
	v._hand_cols = [[0], [2, 1, 0]]
	v.game.my_turn = true
	v.game.drawn_tile = 0
	await _frames(3)
	var first: Rect2 = v._hand_slots[0].rect
	var last: Rect2 = v._hand_slots.back().rect
	v._handle_tap(first.get_center())
	await _frames(2)
	_check(v._hand_slots[0].rect.position.y < first.position.y and v._hand_slots.back().rect == last, "只抬起点中的同字牌")
	v._handle_tap(last.get_center())
	await _frames(2)
	_check(v.game.selected_index == 1 and v._hand_slots[0].rect == first, "点另一张同字牌切换选中")
	v._handle_tap(first.get_center())
	await _frames(2)
	var origin: Rect2 = v._hand_slots[0].rect
	v._handle_tap(origin.get_center())
	_check(v._hand_cols == [[2, 1, 0]] and v._discard_origin == origin, "出牌保留另一列原句且从所选位置飞出")

	v._demo_base()
	v.game.hands[0] = [0, 0, 0, 1, 2]
	v._hand_cols = [[0, 0], [2, 1, 0]]
	v.game.my_turn = true
	await _frames(3)
	var src: Rect2 = v._hand_slots[0].rect
	var dst := Vector2(640, 220)
	v._on_pointer_down(src.get_center())
	v._on_pointer_move(dst)
	await _frames(2)
	v._on_pointer_up(dst)
	_check(v.game.confirm != null, "拖动重复牌拆克需要确认")
	v.game.cancel_confirm()
	await _frames(2)
	_check(v._hand_cols == [[0, 0], [2, 1, 0]], "取消拆牌不影响分组")
	v._on_pointer_down(src.get_center())
	v._on_pointer_move(dst)
	await _frames(2)
	v._on_pointer_up(dst)
	v.game.resolve_confirm()
	_check(v._hand_cols == [[0], [2, 1, 0]] and v._discard_origin == src, "确认后从拖拽起点出牌")


func _check_claims(v) -> void:
	v._demo_base()
	v.game.hands[0] = [15, 15, 16, 17]
	var opts: Array = v.game.claim_options(15, Rules.OPP2)
	v.game.pending_claim = {"from": Rules.OPP2, "tile": 15, "options": opts}
	_check(v.game.hint_text() == "阿杰打出「八」  可碰、吃", "同时提示碰和吃")
	await _frames(2)
	v._handle_tap(Vector2(988, 282))
	_check("碰" in v.game.confirm.body and "八九子" in v.game.confirm.body, "过牌确认列出碰和能吃成的原句")
	await _frames(2)
	v._handle_tap(Vector2(988, 282))
	_check(v.game.confirm != null and v._hot.size() == 2, "过牌确认弹窗阻止点击穿透")
	v.game.cancel_confirm()
	v.game.pending_claim.options = ["hu", "peng", "chi"]
	_check("可胡、碰、吃" in v.game.hint_text(), "可胡时仍展示其他选项")
	v.game.pending_claim.options = v.game.claim_options(15, Rules.OPP)
	v.game.pending_claim.from = Rules.OPP
	_check(v.game.hint_text() == "未央打出「八」  可碰", "下家打出的牌不提示吃")
	v.game.stop_to_ready()
	v.screen = "ready"
	await _frames(2)

func _check_bill(v, seat: int) -> void:
	var cols: Array = v._result_columns(seat)
	var hu := 0
	var pairs := 0
	for col in cols:
		hu += int(col.hu)
		if col.tiles.size() == 2:
			pairs += 1
	_check(cols.size() == 8 and pairs == 2 and hu == v.game.result.hu, "六组两口的明细与结算胡息一致")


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
	v._handle_tap(Vector2(640, 638))
	await _frames(2)
	_check(not v._show_settings and not v._show_rules and v.screen == "ready", "从玩法说明直接回到准备页")
	v._demo_base()
	v.game._end_draw()
	await _frames(2)
	_check(v.game.result.fan == 0 and v._hot.size() == 3, "流局展示零分，三个结算入口可用")
	v._demo_base()
	var hand := [0, 0, 0, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 21, 21, 23, 23]
	v.game.hands[Rules.OPP] = hand.slice(0, -1)
	v.game._end_win(Rules.find_wins(hand, []), Rules.OPP, false)
	await _frames(2)
	_check_bill(v, Rules.OPP)
	_check(v.game.result.fan == -12 and v.game.result.threshold == 11, "闲家接胡的负分和起胡线正确")
	var summary: String = v._share_text()
	_check("我的得分 -12" in summary and "上上上 +6 胡" in summary and "孔乙己 +3 胡" in summary and "化三千 +3 胡" in summary, "分享文本和牌组计分一致")
	v._demo_base()
	v.game.hands[0] = hand
	v.game.my_turn = true
	v.game.can_self_hu = true
	v.game.turn_remaining = 14
	await _frames(2)
	v._handle_tap(v._hand_slots[0].rect.get_center())
	_check(v.game.selected_index == -1, "等待自摸选择时不能误出手牌")
	v._handle_tap(Vector2(988, 282))
	_check(not v.game.can_self_hu, "自摸的过牌位置与吃碰一致")
	v.game.stop_to_ready()
	v.screen = "ready"
	await _frames(2)
