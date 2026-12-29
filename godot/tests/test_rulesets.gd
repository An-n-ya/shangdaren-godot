extends SceneTree
## godot --headless --path godot --script res://tests/test_rulesets.gd

const LEGACY := preload("res://rulesets/legacy.tres")
const LEVELS := [SdrGame.Strategy.Level.V1, SdrGame.Strategy.Level.V2]
const WEIYANG := [0, 1, 2, 3, 4, 5, 8, 8, 8, 15, 16, 17, 18, 18, 18, 23, 23, 23, 14, 14, 22, 22]
const TWELVE := [0, 0, 0, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 23, 23]
var failures := 0


func _check(ok: bool, description: String) -> void:
	if ok:
		print("PASS ", description)
	else:
		failures += 1
		printerr("FAIL ", description)


func _initialize() -> void:
	await process_frame
	_check_scoring()
	_check_claims()
	await _check_deal(Rules.DEFAULT, 20, 38)
	await _check_deal(LEGACY, 22, 32)
	var custom := RuleSet.new()
	custom.win_groups = 4
	custom.win_pairs = 2
	custom.copies_per_tile = 3
	await _check_deal(custom, 16, 26)
	custom.copies_per_tile = 1
	_check(not custom.validation_error(Rules.ROUNDS, Rules.SEATS).is_empty(), "牌堆不足时报告配置错误")
	_check_waits()
	await _check_legacy_ui()
	print("玩法测试失败数 ", failures)
	quit(1 if failures else 0)


func _check_scoring() -> void:
	var cfg := RuleSet.new()
	cfg.dealer_min_hu = 17
	var game := SdrGame.new(cfg)
	cfg.dealer_min_hu = 9
	cfg.scoring_rounds.clear()
	cfg.jing_rounds.clear()
	_check(game.threshold(0) == 17 and game.rules.config.scoring_rounds == [0, 1, 2, 3, 4, 5, 6, 7] and game.rules.config.jing_rounds == [0], "每桌独立快照，外部修改不影响本局")
	for seat in Rules.SEATS:
		game.hands[seat] = TWELVE.duplicate()
		_check((game.engine.win_for(seat) != null) == (seat != Rules.ME), "座位 %d 按庄 17 闲 12 判断自摸" % seat)
		game.hands[seat].pop_back()
		_check((game.engine.win_for(seat, 23) != null) == (seat != Rules.ME), "座位 %d 按庄 17 闲 12 判断接胡" % seat)
		_check(_matches_waits(game, seat), "座位 %d AI 听牌与逐字判胡一致" % seat)
	_check("hu" not in SdrGame.claim_options(game.engine.claim_actions(Rules.ME, 23, Rules.OPP)), "玩家选项遵循本桌起胡线")
	var waiting := [0, 0, 0, 1, 1, 1, 2, 2, 2, 9, 10, 11, 12, 13, 14, 15, 16, 17, 23]
	_check(game.rules.analyze(waiting, []).hu == 31.5 and game.rules.analyze(waiting + [23], []).hu == 31.5,
			"上大人三克听寿，补对子前后均显示 31.5 胡")
	game.free()

	cfg = RuleSet.new()
	cfg.scoring_rounds.assign([0, 4, 7])
	cfg.jing_rounds.clear()
	cfg.sequence_hu = 4
	cfg.concealed_triplet_hu = 7
	cfg.exposed_triplet_hu = 2
	game = SdrGame.new(cfg)
	var melds := [{"type": "peng", "tiles": [0, 0, 0]}]
	var hand := [3, 4, 5, 9, 10, 11, 12, 13, 14, 18, 19, 20, 21, 21, 21, 15, 15]
	game.hands[1] = hand.duplicate()
	game.melds[1] = melds
	var win = game.engine.win_for(1)
	_check(win != null and win.hu == 13 and win.groups[0].hu == 2 and win.groups[0].exposed,
			"非连续荤轮按明克 2 + 原句 4 + 暗克 7 计分")
	game.hands[1].pop_back()
	_check(game.rules.analyze(game.hands[1], melds).hu == 13 and _matches_waits(game, 1),
			"明暗克不同分时，牌桌和两版 AI 与判胡一致")
	game.free()

	cfg = RuleSet.new()
	cfg.win_groups = 2
	cfg.copies_per_tile = 3
	cfg.player_min_hu = 0
	game = SdrGame.new(cfg)
	game.melds[1] = melds
	game.hands[1] = [0, 1, 2, 4, 4]
	_check(game.engine.win_for(1) == null, "明组与暗手合计不能超过每字配置张数")
	game.free()


func _check_claims() -> void:
	var cfg := RuleSet.new()
	cfg.allow_peng = false
	cfg.chi_only_previous = false
	var game := SdrGame.new(cfg)
	for seat in [0, 1]:
		game.hands[seat] = [0, 1, 1, 2]
		_check(game.engine.claim_actions(seat, 1, seat + 1) == [{"type": "chi", "seat": seat, "tile": 1, "pair": [0, 2]}, {"type": "pass", "seat": seat, "tile": 1}], "座位 %d 可跨家吃但不可碰" % seat)
	_check(SdrGame.claim_options(game.engine.claim_actions(Rules.ME, 1, 1)) == ["chi"], "玩家显示与配置一致")
	game.free()
	cfg.allow_chi = false
	cfg.allow_peng = true
	game = SdrGame.new(cfg)
	game.hands[0] = [0, 1, 1, 2]
	_check(SdrGame.claim_options(game.engine.claim_actions(Rules.ME, 1, 2)) == ["peng"], "禁吃时上家来牌只提示碰")
	game.free()


func _check_deal(cfg: RuleSet, dealer_count: int, wall: int) -> void:
	var game := SdrGame.new(cfg)
	root.add_child(game)
	game.sleep_scale = 0.0
	game.start()
	var deck := game.wall_tiles.duplicate()
	var ok := game.my_turn and game.wall == wall
	if cfg.flip_jing:
		ok = ok and game.rules.jing_tile == deck[0] and game.engine.decision_for(0).jing_tile == deck[0]
	for seat in Rules.SEATS:
		var hand: Array = game.hands[seat]
		ok = ok and hand.size() == dealer_count - int(seat != Rules.ME)
		deck.append_array(hand)
		var unseen := game.unseen_counts(seat)
		for t in Rules.CHARS.length():
			ok = ok and unseen[t] + hand.count(t) == cfg.copies_per_tile
	for t in Rules.CHARS.length():
		ok = ok and deck.count(t) == cfg.copies_per_tile
	_check(ok, "%d 组 %d 对、每字 %d 张，起手牌数、牌墙和未见牌一致" % [cfg.win_groups, cfg.win_pairs, cfg.copies_per_tile])
	game.stop_to_ready()
	game.queue_free()
	await process_frame


# 固定牌例独立验证分值，再对每一种拆掉的牌枚举全部可见进张，核对动态规划。
func _matches_waits(game: SdrGame, seat: int) -> bool:
	var unseen := game.unseen_counts(seat)
	var expected := {}
	for t in Rules.CHARS.length():
		if unseen[t] > 0:
			var w = game.rules.find_wins(game.hands[seat] + [t], game.melds[seat], game.threshold(seat))
			if w != null:
				expected[t] = w.hu
	for level in LEVELS:
		var score := game._strategy.search(game.hands[seat], game.melds[seat], unseen, game.threshold(seat), level, false)
		if expected.is_empty():
			if score.shanten <= 0:
				return false
		elif score.shanten != 0 or score.effective != expected:
			return false
	return true


func _check_waits() -> void:
	var five := RuleSet.new()
	five.win_groups = 5
	var six := RuleSet.new()
	six.player_min_hu = 15
	var two := RuleSet.new()
	two.win_groups = 5
	two.win_pairs = 2
	two.scoring_rounds.clear()
	two.jing_rounds.clear()
	two.player_min_hu = 0
	var no_pair := RuleSet.new()
	no_pair.win_groups = 3
	no_pair.win_pairs = 0
	no_pair.scoring_rounds.assign(range(Rules.ROUNDS))
	no_pair.player_min_hu = 9
	no_pair.sequence_hu = 3.0
	var cases := [
		[Rules.DEFAULT, TWELVE, 16.0],
		[five, TWELVE.slice(0, 15) + [23, 23], 15.0],
		[LEGACY, WEIYANG, 12],
		[six, [0, 0, 0, 3, 3, 3, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 22, 22], 18.0],
		[two, TWELVE.slice(0, 15) + [23, 23, 23, 23], 0],
		[no_pair, [3, 4, 5, 9, 10, 11, 21, 22, 23], 9],
	]
	for item in cases:
		var game := SdrGame.new(item[0])
		if item[0].flip_jing:
			game.engine.rules = Rules.new(item[0], 4)
			game._strategy.rules = game.rules
		var hand: Array = item[1]
		game.hands[1] = hand.duplicate()
		var w = game.engine.win_for(1)
		var ok: bool = w != null and w.hu == item[2] and w.pairs.size() == item[0].win_pairs
		for t in Rules.CHARS.length():
			if hand.has(t):
				game.hands[1] = hand.duplicate()
				game.hands[1].erase(t)
				ok = ok and _matches_waits(game, 1)
		_check(ok, "%d 组 %d 对，逐张拆牌后两版 AI 的听口与最高胡数正确" % [item[0].win_groups, item[0].win_pairs])
		game.free()


func _check_legacy_ui() -> void:
	var v = load("res://scenes/Main.tscn").instantiate()
	v.rule_set = LEGACY
	v._preferences_path = ""
	root.add_child(v)
	await process_frame
	var text: String = v.RulesGuide.target(v) + v.RulesGuide.opening(v.game.rules.config)
	_check("6 组" in text and "2 个对子" in text and "22 张" in text and "闲家至少 2.75 根" in text,
			"规则速查默认以根显示场景指定的历史玩法")
	v._use_roots = false
	_check("闲家至少 11 胡" in v.RulesGuide.target(v), "切换按胡后规则速查以胡显示")
	v._use_roots = true
	v._demo_base()
	v.game.hands[1] = WEIYANG.slice(0, -1)
	v.game.engine.phase = SdrGame.Phase.CLAIM
	v.game.river.append(22)
	v.game._present(v.game.engine.step([{"type": "hu", "seat": 1, "tile": 22},
		{"type": "pass", "seat": 2, "tile": 22}]))
	await process_frame
	var cols: Array = v._result_columns(1)
	_check(cols.size() == 8 and cols[6].tiles == [14, 14] and cols[7].tiles == [22, 22]
			and v.game.result.hu == 12 and v.game.result.threshold == 11, "历史玩法结算展示未央六组两对")
	v._music.stop()
	v.queue_free()
	await create_timer(0.2).timeout
