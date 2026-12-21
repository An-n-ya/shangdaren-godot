extends SceneTree
## 规则与对局引擎自检：godot --headless --path godot --script res://tests/test_rules.gd

var _fail := 0


func _check(cond: bool, msg: String) -> void:
	if cond:
		print("  PASS ", msg)
	else:
		_fail += 1
		printerr("  FAIL ", msg)


func _initialize() -> void:
	print("== 规则测试 ==")
	var win_hand := [0, 0, 0, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 21, 21, 23, 23]
	var w = Rules.find_wins(win_hand, [])
	_check(w != null, "胡牌牌型可识别")
	_check(w != null and w.hu == 12, "胡数 = 上大人克6 + 原句3 + 原句3 = 12 (实际 %s)" % (str(w.hu) if w != null else "null"))
	_check(w != null and w.groups.size() == 6 and w.pairs.size() == 2, "6 组 + 2 口")
	var bad_hand := [0, 0, 0, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 21, 22, 23, 23]
	_check(Rules.find_wins(bad_hand, []) == null, "散牌不能胡")
	var a = Rules.analyze(win_hand, [])
	_check(a.hu == 12 and a.done == 6, "analyze: 6 轮成型、12 胡 (实际 hu=%d done=%d)" % [a.hu, a.done])

	print("== 手牌列分组 ==")
	var hand := [1, 1, 2, 2, 3, 3, 3, 5, 5, 5, 10, 10, 10, 15, 15, 16, 17, 17]
	var cols = Rules.build_hand_columns(hand)
	var expect := [[2, 2, 1, 1], [3, 3, 3], [5, 5, 5], [10, 10, 10], [16, 15, 15], [17, 17]]
	_check(cols == expect, "列分组与录屏一致: %s" % str(cols))
	var total := 0
	for c in cols:
		total += c.size()
	_check(total == hand.size(), "列分组不丢牌")
	_check(Rules.build_hand_columns([]) == [], "空手无列")
	var all4 := [7, 7, 7, 7]
	_check(Rules.build_hand_columns(all4) == [[7, 7, 7, 7]], "四张同字成一列")

	print("== 引擎自动对局 ==")
	await _auto_play(3)
	print("== 结果：", "全部通过" if _fail == 0 else "失败 %d 项" % _fail, " ==")
	quit(0 if _fail == 0 else 1)


func _auto_play(games: int) -> void:
	var game := SdrGame.new()
	root.add_child(game)
	await process_frame
	game.sleep_scale = 0.02
	game.start()
	var finished := 0
	var guard := 0
	var results: Array = []
	var saw_result := false
	while finished < games and guard < 400000:
		guard += 1
		await process_frame
		if game.result != null and not saw_result:
			saw_result = true
			finished += 1
			results.append(game.result)
			if finished < games:
				game.next_game()
				saw_result = false
			continue
		if game.confirm != null:
			game.resolve_confirm()
			continue
		if game.pending_claim != null:
			var opts: Array = game.pending_claim.options
			if "hu" in opts:
				game.choose_claim("hu")
			elif "peng" in opts:
				game.choose_claim("peng")
			elif "chi" in opts:
				game.choose_claim("chi")
			else:
				game.choose_claim("pass")
			continue
		if game.can_self_hu:
			game.declare_self_hu()
			continue
		if game.my_turn and game.hands[Rules.ME].size() > 0:
			game.request_discard(0)
			if game.confirm != null:
				game.resolve_confirm()
			continue
	for r in results:
		print("  对局结束：", "流局" if r.draw else "%s %s 胡息 %d 总分 %+d" % [r.winner_name, "自摸" if r.self_draw else "接胡", r.hu, r.fan])
	_check(finished == games, "完成 %d 局自动对局 (实际 %d, guard %d)" % [games, finished, guard])
	for r in results:
		_check(r.draw or (r.win != null and r.hu >= r.threshold), "结算合法（达起胡线）")
