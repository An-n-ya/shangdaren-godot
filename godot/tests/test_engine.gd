extends SceneTree
## godot --headless --path godot --script res://tests/test_engine.gd
const RoundEngine := preload("res://scripts/round_engine.gd")
const Strategy := preload("res://scripts/strategy.gd")
const Phase := RoundEngine.Phase
const WAITING := [0, 0, 0, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 23]
var failures := 0


func _check(ok: bool, message: String) -> void:
	if ok:
		print("PASS ", message)
	else:
		failures += 1
		printerr("FAIL ", message)


func _initialize() -> void:
	seed(20261226)
	_check_actions()
	_check_priorities()
	# 第一帧之前，在不挂载节点的情况下跑完两套配置。
	var replay := _simulate(Rules.DEFAULT, Strategy.Level.V2)
	_simulate(preload("res://rulesets/legacy.tres"), Strategy.Level.V1)
	await process_frame
	await _check_controller(replay)
	await _check_timeout()
	print("同步引擎测试失败数 ", failures)
	quit(1 if failures else 0)


func _check_actions() -> void:
	var engine := RoundEngine.new(Rules.new())
	_check(not engine.start([0, 1]) and engine.phase == Phase.IDLE, "拒绝残缺牌序")
	engine.phase = Phase.TURN
	engine.hands[0] = WAITING + [23]
	_check(engine.legal_actions(0) == [{"seat": 0, "type": "self"}, {"seat": 0, "type": "pass"}]
		and engine.legal_actions(1).is_empty(), "可自摸时只允许本家自摸或过")
	var branch = engine.fork()
	branch.step([{"seat": 0, "type": "self"}])
	_check(branch.result.hu == 16.5 and branch.result.self_draw and branch.step().is_empty()
		and engine.result == null, "分支自摸后停止，原局未改变")
	engine.step([{"seat": 0, "type": "pass"}])
	_check(engine.phase == Phase.DISCARD_ONLY and engine.legal_actions(0).size() == 17
		and engine.step([{"seat": 0, "type": "self"}]).is_empty(), "过自摸后只可弃牌，同字牌不重复列出")
	_check(engine.step([{"seat": 1, "type": "discard", "tile": 0}]).is_empty()
		and engine.step([{"seat": 0, "type": "discard", "tile": 22}]).is_empty()
		and engine.hands[0] == WAITING + [23] and engine.river.is_empty(), "拒绝越权出牌和手中没有的牌")
	var view := engine.decision_for(0)
	view.hand.clear()
	_check(not view.has("wall_tiles") and not view.has("hands") and engine.hands[0].size() == 20,
			"策略视角不含暗牌和牌墙，修改副本不影响引擎")
	engine.step([{"seat": 0, "type": "discard", "tile": 23}])
	engine.step([{"seat": 1, "type": "pass", "tile": 23}, {"seat": 2, "type": "pass", "tile": 23}])
	_check(engine.current_seat == 1 and engine.phase == Phase.DRAW and engine.river == [23],
			"全过保留弃牌，下一家进入摸牌阶段")
	engine.step()
	_check(engine.result.draw and engine.result.fan == 0, "牌墙耗尽流局")


func _check_priorities() -> void:
	var engine := RoundEngine.new(Rules.new())
	engine.phase = Phase.CLAIM
	engine.current_seat = 2
	engine.river.assign([9, 1])
	engine.river_seats.assign([1, 2])
	engine.hands[0] = [0, 2, 12]
	engine.hands[1] = [1, 1, 16]
	var chi := {"type": "chi", "seat": 0, "tile": 1, "pair": [0, 2]}
	var peng := {"type": "peng", "seat": 1, "tile": 1, "pair": [1, 1]}
	var forged := chi.duplicate(true)
	forged.pair = [0, 12]
	_check(engine.step([chi]).is_empty() and engine.step([chi, chi]).is_empty()
		and engine.step([peng, forged]).is_empty() and engine.river == [9, 1]
		and engine.hands[1] == [1, 1, 16], "整批拒绝漏选、重复座位及伪造的吃牌组合")
	_check(engine.legal_actions(0, [peng]) == [{"type": "pass", "seat": 0, "tile": 1}],
			"另一家已碰时不再提示吃")
	var copy = engine.fork()
	var event := engine.step([chi, peng])
	_check(event == copy.step([peng, chi]) and event.kind == "peng" and engine.current_seat == 1
		and engine.river_seats == [1] and copy.river_seats == [1]
		and engine.river == [9] and engine.hands[1] == [16] and engine.melds[1][0].tiles == [1, 1, 1],
			"碰优先于吃，与提交顺序无关，牌河只移走最后一张")
	_check(engine.phase == Phase.DISCARD_ONLY and engine.legal_actions(1) == [{"type": "discard", "seat": 1, "tile": 16}],
			"吃碰后不摸牌，必须打出一张")
	copy.melds[1][0].tiles.clear()
	copy.river.clear()
	_check(engine.melds[1][0].tiles.size() == 3 and engine.river == [9], "分支不共享明组和牌河")

	engine.phase = Phase.CLAIM
	engine.current_seat = 2
	engine.river.assign([23])
	engine.melds[1] = []
	engine.hands[0] = [23, 23, 12]
	engine.hands[1] = WAITING.duplicate()
	var hu := {"seat": 1, "type": "hu", "tile": 23}
	copy = engine.fork()
	copy.step([hu, {"seat": 0, "type": "peng", "pair": [23, 23], "tile": 23}])
	_check(copy.result.winner_seat == 1 and not copy.result.self_draw and copy.river == [23],
			"接胡优先于碰，和牌留在牌河")
	engine.hands[0] = [1, 1, 1, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 23]
	copy = engine.fork()
	engine.step([hu, {"seat": 0, "type": "hu", "tile": 23}])
	copy.step([{"seat": 0, "type": "pass", "tile": 23}, hu])
	_check(engine.result.winner_seat == 0 and copy.result.winner_seat == 1, "双响时本家优先，本家过牌则另一家接胡")


func _conserved(engine: RoundEngine) -> bool:
	var counts := engine.unseen_counts(0)
	for t in engine.wall_tiles + engine.hands[1] + engine.hands[2]:
		counts[t] -= 1
	return counts.count(0) == Rules.CHARS.length() and engine.river_seats.size() == engine.river.size()


func _simulate(config: RuleSet, level: Strategy.Level) -> Dictionary:
	var engine := RoundEngine.new(Rules.new(config))
	var ai := Strategy.new(engine.rules)
	engine.start()
	var deck := engine.wall_tiles.duplicate()
	var events := []
	var ok := true
	while engine.result == null and events.size() < 500:
		var choices := []
		for seat in engine.actors():
			var action := ai.decide(engine.decision_for(seat), level)
			ok = ok and action in engine.legal_actions(seat)
			choices.append(action)
		var event := engine.step(choices)
		if event.is_empty():
			break
		events.append(event)
		ok = ok and _conserved(engine)
	_check(ok and engine.result != null, "无节点 V%d 完整自对局，%d 步行动合法且牌张守恒" % [level + 1, events.size()])
	return {"deck": deck, "events": events, "engine": engine}


func _check_controller(replay: Dictionary) -> void:
	var game := SdrGame.new()
	root.add_child(game)
	game.sleep_scale = 0.0
	var observed := []
	game.round_event.connect(func(event): observed.append(event))
	game.start(replay.deck)
	for i in 1500:
		if game.result != null:
			break
		if game.pending_claim != null:
			var action := game._ai_action(0)
			game.choose_claim(action.type if action.type in game.pending_claim.options else "pass")
		elif game.can_self_hu:
			game.declare_self_hu()
		elif game.my_turn:
			game.request_discard(game.hands[0].find(game._ai_action(0).tile))
		await process_frame
	var other: RoundEngine = replay.engine
	_check(observed == replay.events and game.result != null, "同一初始牌序，控制器和纯引擎逐步事件一致")
	_check(game.engine.result == other.result and game.hands == other.hands and game.melds == other.melds
		and game.river == other.river and game.wall_tiles == other.wall_tiles, "两条路径最终手牌、明组、牌河、牌墙与结算一致")
	game.queue_free()
	await process_frame


func _check_timeout() -> void:
	var game := SdrGame.new()
	root.add_child(game)
	game.running = true
	game.engine.phase = Phase.TURN
	game.hands[0] = WAITING + [23]
	game._run_game(game._run_id)
	game._process(21.0)
	_check(not game.can_self_hu and game.river.size() == 1 and game.engine.phase == Phase.CLAIM,
		"自摸超时先过再自动弃牌")
	game.stop_to_ready()
	game.running = true
	game.engine.phase = Phase.CLAIM
	game.engine.current_seat = 2
	game.hands[0] = WAITING.duplicate()
	game.river.append(23)
	game._run_game(game._run_id)
	game._process(16.0)
	_check(game.result != null and game.result.winner_seat == 0 and not game.result.self_draw, "响应超时按最高优先级接胡")
	game.queue_free()
	await process_frame
