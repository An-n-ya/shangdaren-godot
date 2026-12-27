extends SceneTree
## 规则与对局引擎自检：godot --headless --path godot --script res://tests/test_rules.gd

var _fail := 0
var rules := Rules.new(Rules.DEFAULT, 4)


func _check(cond: bool, msg: String) -> void:
	if cond:
		print("  PASS ", msg)
	else:
		_fail += 1
		printerr("  FAIL ", msg)


func _initialize() -> void:
	print("== 规则测试 ==")
	var win_hand := [0, 0, 0, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 23, 23]
	var w = rules.find_wins(win_hand, [], rules.threshold(Rules.ME))
	_check(w != null, "胡牌牌型可识别")
	_check(w != null and w.hu == 16, "胡数 = 三上12 + 孔乙己4 = 16 (实际 %s)" % (str(w.hu) if w != null else "null"))
	_check(w != null and w.groups.size() == 6 and w.pairs == [[23, 23]], "6 组 + 1 个对子")
	var previous := win_hand.slice(0, 15) + [23, 23]
	_check(rules.find_wins(previous, [], rules.threshold(Rules.ME)) == null, "旧版 17 张五组一对即使达到起胡线也不能胡")
	var bad_hand := [0, 0, 0, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 22, 23]
	var mixed = rules.find_wins(bad_hand, [], 12)
	_check(mixed != null and mixed.pairs == [[22, 23]] and mixed.hu == 16, "六组加禄寿可自摸")
	var six := win_hand.slice(0, 18)
	for pair in [[21, 22], [21, 23], [22, 23]]:
		for tile in pair:
			_check(rules.find_wins(six + pair, [], 12, tile) != null, "同句异字可接胡补任一字")
	_check(rules.find_wins(six + [20, 21], [], 12) == null, "跨句散牌不能胡")
	_check(rules.find_wins(six + [3, 4], [], 12).hu == 20, "孔乙作收尾只计精字乙的 4 胡")
	_check(rules.find_wins(six + [21, 22], [], 17) == null, "同句异字仍须达到起胡线")
	_check_early_pairs()
	_check_jing_scoring()
	var a = rules.analyze(win_hand, [])
	_check(a.hu == 16 and a.done == 6, "analyze: 6 轮成型、16 胡 (实际 hu=%s done=%d)" % [a.hu, a.done])

	print("== 手牌列分组 ==")
	var hand := [1, 1, 2, 2, 3, 3, 3, 5, 5, 5, 10, 10, 10, 15, 15, 16, 17, 17]
	var cols = Rules.build_hand_columns(hand)
	var expect := [[1, 1, 2, 2], [3, 3, 3], [5, 5, 5], [10, 10, 10], [15, 15, 16], [17, 17]]
	_check(cols == expect, "列内从上到下按原句字序排列： %s" % str(cols))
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


func _check_early_pairs() -> void:
	# 上上、孔孔孔、化化化、七十士、尔小生、佳作仁、八九子
	var hand := [0, 0, 3, 3, 3, 6, 6, 6, 9, 10, 11, 12, 13, 14, 18, 19, 20, 15, 16, 17]
	var low := [3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 23, 23]
	var old := [0, 1, 2, 3, 4, 5, 8, 8, 8, 15, 16, 17, 18, 18, 18, 23, 23, 23, 14, 14, 22, 22]
	var game := SdrGame.new()
	game.hands[Rules.OPP] = old.slice(0, -1)
	_check(game.engine.win_for(Rules.OPP, 22) == null, "未央原 22 张六组两对即使有 12 胡也不能接胡")
	_check(rules.find_wins(low, [], rules.threshold(Rules.ME)) == null, "六组一对仅 4 胡不成立")
	for seat in Rules.SEATS:
		_check(game.threshold(seat) == 12, "座位 %d 起胡线为 12 胡" % seat)
		game.hands[seat] = low.duplicate()
		_check(game.engine.win_for(seat) == null, "座位 %d 不足 12 胡不能自摸" % seat)
		game.hands[seat].pop_back()
		_check(game.engine.win_for(seat, 23) == null, "座位 %d 不足 12 胡不能接胡" % seat)
		if seat == Rules.ME:
			_check("hu" not in SdrGame.claim_options(game.engine.claim_actions(Rules.ME, 23, Rules.OPP)), "未达起胡线不显示胡牌选项")
		game.hands[seat] = hand.duplicate()
		var w = game.engine.win_for(seat)
		_check(w != null and w.hu == 16 and w.pairs == [[0, 0]], "座位 %d 留上上作对可自摸" % seat)
		game.hands[seat].pop_back()
		w = game.engine.win_for(seat, 17)
		_check(w == null, "座位 %d 不能接胡补句" % seat)
	game.hands[0] = hand.duplicate()
	game.hands[0].erase(3)
	_check(game.engine.win_for(0, 3).hu == 16, "接胡补孔克按暗克计 4 胡")
	game.hands[0] = hand.slice(2)
	game.hands[0].append(0)
	_check("hu" in SdrGame.claim_options(game.engine.claim_actions(0, 0, 1)), "本家可接胡补上上对子")
	game.free()

	var melds := [{"type": Rules.MELD_PENG, "tiles": [3, 3, 3]}]
	var rest := [6, 6, 6, 9, 10, 11, 12, 13, 14, 18, 19, 20, 15, 16, 17]
	var win = rules.find_wins([0, 0] + rest, melds, rules.threshold(Rules.ME))
	_check(win != null and win.hu == 14 and win.pairs == [[0, 0]], "明碰计入六组，暗手只留一对")
	win = rules.find_wins([0, 0, 1, 1, 1, 2, 2, 2] + rest.slice(6), melds, rules.threshold(Rules.ME))
	_check(win != null and win.hu == 18, "可组原句时也能留上上作对，拆出大克和人克")
	_check(rules.find_wins([0, 0, 1, 1] + rest.slice(2), melds, rules.threshold(Rules.ME)) == null, "两对加散牌不能胡")
	var ambiguous := [0, 0, 0, 1, 1, 1, 2, 2, 2, 9, 10, 11, 12, 13, 14, 15, 16, 17, 23, 23]
	win = rules.find_wins(ambiguous, [], rules.threshold(Rules.ME))
	_check(win != null and win.hu == 20, "同牌能拆三句或三克时选择最高胡数")
	_check(rules.analyze(ambiguous, []).hu == 20, "牌桌胡息与最高分拆解一致")


func _check_jing_scoring() -> void:
	for flipped in 24:
		var table := Rules.new(Rules.DEFAULT, flipped)
		var ok := true
		for tile in 24:
			var per := 4 * (int(tile == 0) + int(tile == flipped))
			var three := [tile, tile, tile]
			var four := three + [tile]
			var base := tile / 3 * 3
			var seq := [base, base + 1, base + 2]
			var seq_hu := 4 * (int(base == 0) + int(flipped in seq))
			var visible := 4 if tile in [1, 2] else 2
			ok = ok and table.analyze([tile], []).hu == per and table.analyze([tile, tile], []).hu == 2 * per
			ok = ok and table.group_hu("seq", seq, false) == seq_hu
			ok = ok and table.group_hu("peng", three, true) == (3 * per if per else visible)
			ok = ok and table.group_hu("peng", three, false) == (3 * per if per else 4)
			ok = ok and table.group_hu("gang", four, true) == (4 * per if per else 6)
			ok = ok and table.group_hu("gang", four, false) == (4 * per if per else 8)
		_check(ok, "翻「%s」逐字核对散牌、对、句、明暗克和抛" % Rules.char_of(flipped))

	_check(rules.is_jing(4) and not rules.is_jing(0) and rules.jing_mask() == (1 << 4), "翻精玩法仅翻出的字标记为精牌")
	var classic_rules := Rules.new(load("res://rulesets/classic.tres"))
	_check(classic_rules.is_jing(0) and classic_rules.is_jing(1) and classic_rules.is_jing(2) and not classic_rules.is_jing(3) and classic_rules.jing_mask() == 7,
		"经典玩法标记精轮全部三字")
	var legacy_rules := Rules.new(load("res://rulesets/legacy.tres"))
	_check(legacy_rules.jing_mask() == 0, "无精玩法不标记精牌")
	var exposed := [{"type": "peng", "tiles": [18, 18, 18]}]
	var example := [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 0, 0]
	_check(rules.find_wins(example, exposed, 12).hu == 18, "翻乙，明佳克，合计 18 胡")
	_check(rules.find_wins(example.slice(0, 3) + [15, 16, 17] + example.slice(6), exposed, 12).hu == 14,
		"孔乙己换八九子后为 14 胡")
	_check(rules.find_wins(example, exposed, 12, 4) == null, "精牌乙也不能接胡补句")
	var mixed := [3, 3, 3, 3, 4, 5, 0, 0, 0, 9, 10, 11, 12, 13, 14, 15, 16, 17, 23, 23]
	_check(rules.find_wins(mixed, [], 12, 3).hu == 20 and rules.find_wins(mixed, [], 12, 4) == null,
		"同字既能补克又能补句时可以接胡补克，只有句的字不可接胡")
	# 用户截图：明上大人、明七十士，暗七十士、生克、八对、九克、暗福禄寿。
	var game := SdrGame.new()
	game.melds[0] = [{"type": "seq", "tiles": [0, 1, 2]}, {"type": "seq", "tiles": [9, 10, 11]}]
	game.hands[0] = [9, 10, 11, 14, 14, 14, 15, 15, 16, 16, 21, 22, 23]
	_check(game.rules.analyze(game.hands[0], game.melds[0]).hu == 8, "截图摸九前为8胡")
	for level in [SdrGame.Strategy.Level.V1, SdrGame.Strategy.Level.V2]:
		var score := game._strategy.search(game.hands[0], game.melds[0], game.unseen_counts(0), 12, level, false)
		_check(score.shanten == 0 and score.effective == {15: 12.0, 16: 12.0}, "截图牌例听八或九，恰好12胡")
	game.engine.phase = SdrGame.Phase.DRAW
	game.engine.wall_tiles = [16]
	game.engine.step()
	_check(game.engine.legal_actions(0).has({"seat": 0, "type": "self"}), "实际摸九后可以自摸")
	game.engine.step([{"seat": 0, "type": "self"}])
	_check(game.engine.result != null and game.engine.result.hu == 12 and game.engine.result.self_draw, "截图原牌例自摸结算12胡")
	game.free()

	var classic := Rules.new(preload("res://rulesets/classic.tres"))
	# 11.5 不能因四舍五入达到起胡线；12.5 也不能丢掉半胡。
	var low_melds := [{"type": "peng", "tiles": [3, 3, 3]}, {"type": "peng", "tiles": [6, 6, 6]}, {"type": "seq", "tiles": [9, 10, 11]}]
	var low_hand := [12, 13, 14, 15, 15, 15, 18, 18, 18, 23, 23]
	_check(classic.analyze(low_hand, low_melds).hu == 11.5 and classic.find_wins(low_hand, low_melds, 12) == null, "11.5胡不能进位起胡")
	var high_melds := [{"type": "peng", "tiles": [3, 3, 3]}]
	var high_hand := [6, 6, 6, 9, 9, 9, 12, 13, 14, 15, 16, 17, 18, 19, 20, 23, 23]
	var high = classic.find_wins(high_hand, high_melds, 12)
	_check(high != null and high.hu == 12.5, "12.5胡保留半胡并允许胡牌")


func _check_unseen() -> void:
	var game := SdrGame.new()
	game.hands[Rules.ME] = [0, 0, 1, 1, 1, 1]
	game.hands[Rules.OPP] = [0, 0, 2]
	var counts := game.unseen_counts()
	_check(counts.size() == 24 and counts[0] == 2 and counts[1] == 0 and counts[2] == 4, "按每字四张减本家手牌，不扣对手暗手")
	game.engine.phase = SdrGame.Phase.TURN
	game.engine.step([{"type": "discard", "seat": Rules.ME, "tile": 0}])
	_check(game.unseen_counts() == counts, "自己的牌从手中打出，未见数不变")
	game.engine.step([{"type": "peng", "seat": Rules.OPP, "tile": 0, "pair": [0, 0]},
		{"type": "pass", "seat": Rules.OPP2, "tile": 0}])
	_check(game.unseen_counts()[0] == 0, "对手碰牌只扣新亮出的两张")
	game.engine.wall_tiles = [2, 2]
	game.engine.phase = SdrGame.Phase.DRAW
	game.engine.current_seat = Rules.OPP2
	game.engine.step()
	_check(game.unseen_counts()[2] == 4, "对手摸牌不改变未见数")
	game.engine.phase = SdrGame.Phase.DRAW
	game.engine.current_seat = Rules.ME
	game.engine.step()
	_check(game.unseen_counts()[2] == 3, "本家摸牌立即扣除")
	game.free()


func _check_river() -> void:
	for action in ["pass", "peng", "chi"]:
		var game := SdrGame.new(preload("res://rulesets/classic.tres") if action == "chi" else Rules.DEFAULT)
		root.add_child(game)
		game.sleep_scale = 0.0
		game.running = true
		game.engine.phase = SdrGame.Phase.TURN
		# 本家和下家先各打一张「上」，上家再打出可吃或碰的「八」。
		game.hands[Rules.ME] = [0, 5, 16, 17] if action == "chi" else [0, 5, 15, 15]
		game.engine.wall_tiles = [15, 0]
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
			continue
	for r in results:
		print("  对局结束：", "流局" if r.draw else "%s %s 胡息 %s 总分 %s" % [r.winner_name, "自摸" if r.self_draw else "接胡", r.hu, r.fan])
	_check(finished == games, "完成 %d 局自动对局 (实际 %d, guard %d)" % [games, finished, guard])
	_check(finished == games, "逐帧核对全部 24 种牌的未见张数")
	for r in results:
		_check(r.draw or (r.win != null and r.win.groups.size() == 6 and r.win.pairs.size() == 1 and r.hu >= 12 and r.threshold == 12), "结算合法（六组一对且达到 12 胡）")
