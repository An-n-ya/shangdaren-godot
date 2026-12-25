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

	print("== 未见牌 ==")
	_check_unseen()
	await _check_river()
	print("== 引擎自动对局 ==")
	await _auto_play(3)
	print("== 结果：", "全部通过" if _fail == 0 else "失败 %d 项" % _fail, " ==")
	quit(0 if _fail == 0 else 1)


func _check_unseen() -> void:
	var game := SdrGame.new()
	game.hands[Rules.ME] = [0, 0, 1, 1, 1, 1]
	game.hands[Rules.OPP] = [0, 0, 2]
	var counts := game.unseen_counts()
	_check(counts.size() == 24 and counts[0] == 2 and counts[1] == 0 and counts[2] == 4, "按每字四张减本家手牌，不扣对手暗手")
	game._play_tile(Rules.ME, 0)
	_check(game.unseen_counts() == counts, "自己的牌从手中打出，未见数不变")
	game._claim_meld(Rules.OPP, [0, 0])
	_check(game.unseen_counts()[0] == 0, "对手碰牌只扣新亮出的两张")
	game.wall_tiles = [2, 2]
	game._draw_to(Rules.OPP2)
	_check(game.unseen_counts()[2] == 4, "对手摸牌不改变未见数")
	game._draw_to(Rules.ME)
	_check(game.unseen_counts()[2] == 3, "本家摸牌立即扣除")
	game.free()


func _check_river() -> void:
	for action in ["pass", "peng", "chi"]:
		var game := SdrGame.new()
		root.add_child(game)
		game.sleep_scale = 0.0
		game.running = true
		# 本家和下家先各打一张「上」，上家再打出可吃或碰的「八」。
		game.hands[Rules.ME] = [0, 5, 16, 17] if action == "chi" else [0, 5, 15, 15]
		game.wall_tiles = [15, 0]
		game.wall = game.wall_tiles.size()
		game._run_game(game._run_id)
		var saw_claim := false
		var before: Array[int] = []
		for i in 100:
			await process_frame
			if game.result != null:
				break
			if game.my_turn:
				game.request_discard(0)
			elif game.pending_claim != null:
				saw_claim = true
				before = game.unseen_counts()
				_check(before[0] == 2 and before[15] == (3 if action == "chi" else 1), "已扣两家同字牌和待响应的八")
				game.choose_claim(action)
				if game.confirm != null:
					game.resolve_confirm()
		var expected := [0, 0, 15] if action == "pass" else [0, 0, 5]
		_check(saw_claim and game.result != null and game.river == expected, "%s 后仅按顺序保留无人收取的牌" % action)
		_check(game.unseen_counts() == before, "%s 后本家已见的牌不重复扣除" % action)
		game.queue_free()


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
		# 测试用完整牌局核对玩家视角的推算，覆盖发牌、摸牌、出牌、吃碰和结算。
		var hidden: Array[int] = []
		hidden.resize(Rules.CHARS.length())
		for tile in game.wall_tiles + game.hands[Rules.OPP] + game.hands[Rules.OPP2]:
			hidden[tile] += 1
		if game.unseen_counts() != hidden:
			_check(false, "第 %d 局第 %d 帧未见牌与实际暗牌不符" % [game.game_no, guard])
			return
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
	_check(finished == games, "逐帧核对全部 24 种牌的未见张数")
	for r in results:
		_check(r.draw or (r.win != null and r.hu >= r.threshold), "结算合法（达起胡线）")
