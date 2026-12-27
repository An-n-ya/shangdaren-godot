extends SceneTree
## godot --headless --path godot --script res://tests/test_strategy.gd
const Strategy := preload("res://scripts/strategy.gd")
const V1 := Strategy.Level.V1
const V2 := Strategy.Level.V2
var failures := 0


func _check(ok: bool, description: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL ", description)
	else:
		print("PASS ", description)


func _initialize() -> void:
	_check_waits()
	_check_value()
	_check_claims()
	await process_frame
	await _play_claim(false)
	await _play_claim(true)
	print("策略测试失败数 ", failures)
	quit(1 if failures else 0)


# 保留旧计分的固定策略收益/优先级牌例，新计分的听口另由 _check_waits、test_rulesets 覆盖。
func _old_scoring_game() -> SdrGame:
	var cfg: RuleSet = preload("res://rulesets/legacy.tres").duplicate(true)
	cfg.win_pairs = 1
	cfg.player_min_hu = 12
	return SdrGame.new(cfg)


func _five_groups() -> Array:
	return [{"type": "peng", "tiles": [3, 3, 3]}, {"type": "peng", "tiles": [6, 6, 6]},
		{"type": "seq", "tiles": [9, 10, 11]}, {"type": "seq", "tiles": [12, 13, 14]},
		{"type": "seq", "tiles": [15, 16, 17]}]


func _check_waits() -> void:
	var game := SdrGame.new()
	game.engine.rules = Rules.new(Rules.DEFAULT, 4)
	game._strategy.rules = game.rules
	# 上人、孔孔孔、化化化、七十士、尔小生、八九子、福福、寿。
	var hand := [0, 2, 3, 3, 3, 6, 6, 6, 9, 10, 11, 12, 13, 14, 15, 16, 17, 21, 21, 23]
	game.hands[1] = hand.duplicate()
	game.engine.current_seat = 1
	game.engine.phase = SdrGame.Phase.TURN
	for level in [V1, V2]:
		game.ai_level = level
		_check(game._ai_action(1).tile == 21, "V%d 打福听大或禄" % (level + 1))
	_check(game.hands[1] == hand and game.river.is_empty(), "搜索不动真实手牌和牌河")
	game.engine.step([{"seat": 1, "type": "discard", "tile": 23}])
	var ai := Strategy.new(game.rules)
	var score := ai.search(game.hands[1], [], game.unseen_counts(1), game.threshold(1), V2, false)
	_check(score.shanten == 0 and score.effective == {1: 12.0, 21: 16.0} and score.ukeire == 6
			and game.engine.win_for(1, 1) == null and game.engine.win_for(1, 21).hu == 16, "自摸大补句，接福成克留上人")
	game.hands[0] = [1, 1]
	game.engine.wall_tiles = [1, 1]
	_check(ai.search(game.hands[1], [], game.unseen_counts(1), game.threshold(1), V2, false) == score,
			"对手暗手和牌墙内容不影响决策")
	game.river.append(1)
	game.hands[0].pop_back()
	_check(ai.search(game.hands[1], [], game.unseen_counts(1), game.threshold(1), V2, false).ukeire == 5, "按可见张数扣进张")
	game.melds[2] = [{"type": "peng", "tiles": [1, 1, 1]}]
	game.hands[0].clear()
	game.wall_tiles.clear()
	score = ai.search(game.hands[1], [], game.unseen_counts(1), game.threshold(1), V2, false)
	_check(score.shanten == 0 and score.effective == {21: 16.0}, "四张大都已亮出，只听福")
	# 上大人、孔乙己、千千千、八九子、佳佳佳、生生、禄禄。
	game.hands[1] = [0, 1, 2, 3, 4, 5, 8, 8, 8, 15, 16, 17, 18, 18, 18, 14, 14, 22, 22]
	game.melds[2].clear()
	game.river.clear()
	score = ai.search(game.hands[1], [], game.unseen_counts(1), game.threshold(1), V2, false)
	_check(game.engine.win_for(1) == null and score.shanten == 0 and score.effective == {14: 20.0, 22: 20.0},
			"五组两对只听生或禄")
	_check(game.engine.win_for(1, 14) != null and game.engine.win_for(1, 22) != null, "生或禄任一成克，另一对保留即可胡")
	game.free()


func _check_value() -> void:
	var game := _old_scoring_game()
	var ai := Strategy.new(game.rules)
	var groups := _five_groups()
	game.melds[1] = groups
	var hand := [0, 0, 0, 22, 23]
	game.hands[1] = hand
	var unseen := game.unseen_counts(1)
	var v1 := ai.search(hand, groups, unseen, game.threshold(1), V1)
	var v2 := ai.search(hand, groups, unseen, game.threshold(1), V2)
	_check(v1.tile == 0 and v1.ukeire == 4 and v1.effective == {21: 12.0}, "V1 优先四张福")
	_check(v2.tile == 22 and v2.ukeire == 3 and v2.effective == {23: 18.0}, "V2 选择三张寿，保留上克")
	_check(is_equal_approx(v1.expected_hu, 48.0 / 76) and is_equal_approx(v2.expected_hu, 54.0 / 76),
			"下一摸期望按未见总数加权，弃牌不放回")
	# 枚举每一种弃牌和下一摸，用实际判胡器独立核对每个听口与最高胡数。
	var matches := true
	for discard in [0, 22, 23]:
		var rest := hand.duplicate()
		rest.erase(discard)
		var expected := {}
		for t in 24:
			if unseen[t] > 0:
				var win = game.rules.find_wins(rest + [t], groups, game.threshold(1))
				if win != null:
					expected[t] = win.hu
		var score := ai.search(rest, groups, unseen, game.threshold(1), V2, false)
		if expected.is_empty():
			matches = matches and score.shanten > 0
		else:
			matches = matches and score.shanten == 0 and score.effective == expected
	_check(matches, "听口与逐张试胡一致")
	groups[0] = {"type": "seq", "tiles": [3, 4, 5]}
	game.hands[1] = [0, 0, 22, 23]
	var low := ai.search(game.hands[1], groups, game.unseen_counts(1), game.threshold(1), V2, false)
	_check(low.shanten > 0, "能凑齐六组一对但只有 9 胡不算听牌")
	game.free()


func _check_claims() -> void:
	var game := _old_scoring_game()
	game.melds[1] = _five_groups()
	game.hands[1] = [0, 2, 21, 23]
	game.river.assign([1])
	game.engine.phase = SdrGame.Phase.CLAIM
	game.engine.current_seat = 0
	var chi := game._ai_action(1)
	_check(chi.get("pair") == [0, 2] and chi.type == "chi", "可吃上家的大")
	game.engine.current_seat = 2
	_check(game._ai_action(1).type == "pass", "不能吃下家")
	game.hands[1] = [0, 0, 21, 23]
	game.river.assign([0])
	_check(game._ai_action(1).get("pair") == [0, 0], "V2 碰上可增加期望胡数")
	game.ai_level = V1
	_check(game._ai_action(1).type == "pass", "V1 过牌保留更多进张")
	game.ai_level = V2
	game.hands[1] = [18, 18, 21, 23]
	game.river.assign([18])
	_check(game._ai_action(1).type == "pass", "碰佳会降低收益，主动过牌")
	game.hands[1] = [0, 1, 2, 21]
	game.river.assign([0])
	game.engine.current_seat = 0
	_check(game._ai_action(1).type == "pass", "无收益时不吃")
	game.free()


func _play_claim(competing: bool) -> void:
	var game := _old_scoring_game()
	root.add_child(game)
	game.sleep_scale = 0
	game.hands[0] = [1]
	game.melds[1] = _five_groups()
	game.hands[1] = [0, 2, 21, 23]
	if competing:
		game.melds[2] = _five_groups()
		game.melds[2][0] = {"type": "peng", "tiles": [4, 4, 4]}
		game.melds[2][1] = {"type": "peng", "tiles": [7, 7, 7]}
		game.hands[2] = [1, 1, 21, 23]
	game.running = true
	game.engine.phase = SdrGame.Phase.TURN
	game._run_game(game._run_id)
	game.request_discard(0)
	for i in 30:
		await process_frame
		if game.result != null:
			break
	var seat := 2 if competing else 1
	var kind := Rules.MELD_PENG if competing else Rules.MELD_SEQ
	_check(game.melds[seat].size() == 6 and game.melds[seat].back().type == kind
			and game.river == [21] and game.hands[seat].size() == 1 and game.result != null,
			"碰优先于吃，碰后不摸直接打福" if competing else "闲家吃牌后不摸直接打福")
	game.queue_free()
