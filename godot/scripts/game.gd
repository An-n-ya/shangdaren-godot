class_name SdrGame
extends Node
## 牌桌控制器。收集玩家和 AI 的选择，把同步引擎返回的事件交给视图，并安排演出时间。

signal changed
signal turn_choice(choice: Dictionary)
signal round_event(event: Dictionary)
signal discard_committed(hand_index: int)
signal claim_made(choice: String)
signal deal_prepared(opening_hand: Array[int])
signal deal_made(seat: int, tile: int)

const RoundEngine := preload("res://scripts/round_engine.gd")
const NativeRound := preload("res://scripts/native_round.gd")
const Phase := RoundEngine.Phase
const Room := preload("res://scripts/room.gd")
const Strategy := preload("res://scripts/strategy.gd")

const TURN_TIME := 20.0
const CLAIM_TIME := 15.0
const AI_THINK := 0.85
const DISCARD_FLIGHT := 0.48
const AI_DISCARD_FLIGHT := 0.32
const DISCARD_HOLD := 0.16
const DRAW_FLIGHT := 0.40
const DEAL_SPEED := 2.0
const DEAL_INTERVAL := 0.074 / DEAL_SPEED
const DEAL_FLIGHT := DEAL_INTERVAL * Rules.SEATS

const ME := Rules.ME

var sleep_scale := 1.0
var policy := preload("res://scripts/mobile_policy.gd").new()
var seat_levels := []
var ai_level := Strategy.Level.V2
var rules: Rules:
	get: return engine.rules
var _table_rules: Rules
var _strategy: Strategy
var names := Room.NAMES.duplicate()
var ids := Room.IDS.duplicate()
var engine: NativeRound
var hands: Array:
	get: return engine.hands
var melds: Array:
	get: return engine.melds
var river: Array[int]:
	get: return engine.river
var wall_tiles: Array:
	get: return engine.wall_tiles
var wall: int:
	get: return engine.wall_tiles.size()
var current_seat: int:
	get: return engine.current_seat
var game_no := 1

var focus: Variant = null  # {kind, seat, tile, seq}
var pending_claim: Variant = null  # {tile, from, options}
var selected_index := -1
var result: Variant = null
var result_seq := 0
var claim_seq := 0
var drawn_tile := -1
var turn_remaining := 0.0
var claim_remaining := 0.0
var my_turn := false
var can_self_hu := false
var turn_gangs := {}  # 同一回合可能有多个可杠的字。
var running := false
var dealing := false

var _run_id := 0
var _turn_ticking := false
var _claim_ticking := false
var _focus_seq := 0
var _auto_discard := false


func _init(source: RuleSet = Rules.DEFAULT, replay := false) -> void:
	_table_rules = Rules.new(source)
	engine = NativeRound.new(_table_rules)
	_strategy = Strategy.new(rules)
	if not replay:
		policy.setup(engine)


func _process(delta: float) -> void:
	if _turn_ticking:
		turn_remaining = max(0.0, turn_remaining - delta)
		changed.emit()
		if turn_remaining <= 0.0 and my_turn:
			_turn_ticking = false
			turn_choice.emit({"type": "timeout"})
	if _claim_ticking:
		claim_remaining = max(0.0, claim_remaining - delta)
		changed.emit()
		if claim_remaining <= 0.0:
			_claim_ticking = false
			claim_made.emit("timeout")


func threshold(seat: int) -> int:
	return rules.threshold(seat)


func start(deck: Array = []) -> void:
	if not engine.start(deck):
		push_error("指定牌序与本桌牌组不符")
		return
	_strategy.rules = rules
	policy.attach(engine)
	_run_id += 1
	var rid := _run_id
	running = true
	_auto_discard = false
	focus = null
	pending_claim = null
	selected_index = -1
	result = null
	drawn_tile = -1
	turn_remaining = 0.0
	claim_remaining = 0.0
	my_turn = false
	can_self_hu = false
	turn_gangs.clear()
	_turn_ticking = false
	_claim_ticking = false
	dealing = true
	changed.emit()
	await _deal_cards(rid)
	if rid != _run_id or not running:
		return
	dealing = false
	changed.emit()
	_run_game(rid)


## 逐张发牌：本家与两位闲家轮流各领一张，庄家多领一张先出牌。
func _deal_cards(rid: int) -> void:
	deal_prepared.emit(engine.opening_hand(ME))
	var elapsed := 0.0
	while engine.phase == Phase.DEAL:
		if rid != _run_id or not running:
			return
		var event := engine.step()
		_present(event)
		# 每帧超出的时间留给下一张，避免低帧率下逐张累积延迟。最后一张完整落位再开局。
		var interval := DEAL_INTERVAL if engine.phase == Phase.DEAL else DEAL_FLIGHT
		var duration := interval * sleep_scale
		while elapsed < duration:
			await get_tree().process_frame
			if rid != _run_id or not running:
				return
			elapsed += get_process_delta_time()
		elapsed -= duration


func next_game() -> void:
	game_no = game_no % rules.config.games_per_room + 1
	start()


func stop_to_ready() -> void:
	engine = NativeRound.new(_table_rules)
	_strategy.rules = rules
	focus = null
	_run_id += 1
	running = false
	_turn_ticking = false
	_claim_ticking = false
	my_turn = false
	can_self_hu = false
	turn_gangs.clear()
	dealing = false
	pending_claim = null
	result = null
	selected_index = -1
	changed.emit()


func _sleep(sec: float) -> void:
	await get_tree().create_timer(sec * sleep_scale).timeout


func unseen_counts(seat: int = ME) -> Array[int]:
	return engine.unseen_counts(seat)


func _ai_action(seat: int) -> Dictionary:
	return strategy_action(seat, seat_levels[seat] if seat != ME and not seat_levels.is_empty() else ai_level)


func strategy_action(seat: int, level: Strategy.Level) -> Dictionary:
	var actions := engine.legal_actions(seat)
	if actions.is_empty():
		return {}
	var allowed := PackedInt32Array()
	for i in actions.size():
		if seat == ME and pending_claim != null and actions[i].type != "pass" and actions[i].type not in pending_claim.options:
			continue
		allowed.append(i)
	if allowed.size() == 1:
		return actions[allowed[0]]
	if engine.has_native_state():
		if level >= Strategy.Level.V4 and engine.backend.has_method("guest_move"):
			var move: int = engine.backend.guest_move(seat, level)
			if move in allowed:
				return actions[move]
		if level == Strategy.Level.V3 and policy.available():
			var idx: int = engine.backend.predict(seat, allowed)
			if idx in allowed:
				return actions[idx]
			policy.failed = true
		var choice: int = engine.backend.decide(seat, level != Strategy.Level.V1)
		if choice in allowed:
			return actions[choice]
	var view := engine.decision_for(seat)
	view.actions = []
	for i in allowed:
		view.actions.append(actions[i])
	return _strategy.decide(view, Strategy.Level.V1 if level == Strategy.Level.V1 else Strategy.Level.V2)


func tap_card(index: int) -> void:
	if not my_turn or can_self_hu or result != null:
		return
	if index < 0 or index >= hands[ME].size():
		return
	if selected_index == index:
		request_discard(index)
	else:
		selected_index = index
		changed.emit()


func request_discard(index: int) -> void:
	if not my_turn or can_self_hu or result != null:
		return
	if index < 0 or index >= hands[ME].size():
		return
	_emit_discard(index)


func _emit_discard(index: int) -> void:
	var tile: int = hands[ME][index]
	discard_committed.emit(index)
	selected_index = -1
	changed.emit()
	turn_choice.emit({"type": "discard", "tile": tile})


func declare_gang(action: Dictionary) -> void:
	if my_turn and turn_gangs.find_key(action) != null:
		turn_choice.emit(action)


func declare_self_hu() -> void:
	if can_self_hu and pending_claim == null:
		can_self_hu = false
		_turn_ticking = false
		turn_choice.emit({"type": "self"})


func skip_self_hu() -> void:
	if can_self_hu and pending_claim == null:
		can_self_hu = false
		turn_choice.emit({"type": "pass"})


static func claim_options(actions: Array) -> Array:
	var opts := []
	for action in actions:
		if action.type != "pass":
			opts.append(action.type)
	return opts


func choose_claim(choice: String) -> void:
	if pending_claim == null or (choice != "pass" and choice not in pending_claim.options):
		return
	_claim_ticking = false
	claim_made.emit(choice)


func hint_text() -> String:
	if result != null or not running:
		return ""
	var w = pending_claim
	if w != null:
		var actions := PackedStringArray()
		if "hu" in w.options:
			actions.append("胡")
		if "gang" in w.options:
			actions.append("抛" if rules.config.flip_jing else "杠")
		if "peng" in w.options:
			actions.append("碰")
		if "chi" in w.options:
			actions.append("吃")
		return "%s打出「%s」  可%s" % [names[w.from], Rules.char_of(w.tile), "、".join(actions)]
	if not turn_gangs.is_empty():
		var verb := "抛" if rules.config.flip_jing else "杠"
		return "可自摸或" + verb if can_self_hu else "可" + verb + "，也可直接出牌"
	if can_self_hu:
		return "可自摸胡牌"
	if my_turn:
		return "您已摸牌，请出牌"
	if current_seat != ME:
		return "等待 %s 出牌…" % names[current_seat]
	return ""


func _await_turn(allow_hu: bool, options: Array) -> Dictionary:
	var rid := _run_id
	my_turn = true
	can_self_hu = allow_hu
	for action in options:
		if action.type == "gang":
			turn_gangs["gang_%s_%d" % [action.mode, action.tile]] = action
	turn_remaining = TURN_TIME
	_turn_ticking = true
	changed.emit()
	var val: Dictionary = await turn_choice
	if rid != _run_id:
		return val
	_turn_ticking = false
	my_turn = false
	can_self_hu = false
	turn_gangs.clear()
	changed.emit()
	return val


func _await_claim(tile: int, from_seat: int, opts: Array) -> String:
	var rid := _run_id
	if opts.is_empty():
		return "pass"
	claim_seq += 1
	pending_claim = {"tile": tile, "from": from_seat, "options": opts}
	claim_remaining = CLAIM_TIME
	_claim_ticking = true
	changed.emit()
	var choice: String = await claim_made
	if rid != _run_id:
		return "pass"
	_claim_ticking = false
	if choice == "timeout":
		choice = opts[0]
	pending_claim = null
	claim_remaining = 0.0
	changed.emit()
	return choice


## 动作只从本步引擎给出的候选中选取，手牌下标仅用于前端动画。
func _player_action(options: Array, rid: int) -> Dictionary:
	var choice: Dictionary
	if engine.phase == Phase.CLAIM:
		var kind := await _await_claim(river.back(), current_seat, claim_options(options))
		choice = {"type": kind}
	else:
		var self_hu := options.any(func(action): return action.type == "self")
		choice = await _await_turn(self_hu, options)
		if rid != _run_id:
			return {}
		if choice.type == "timeout":
			if not self_hu:
				return _ai_action(ME)
			# 自摸提示超时沿用自动弃牌，先过胡再由策略选牌。
			_auto_discard = true
			choice = {"type": "pass"}
		if choice.type == "gang":
			return choice if choice in options else {}
	for action in options:
		if action.type == choice.type and (choice.type != "discard" or action.tile == choice.tile):
			return action
	return {}


func _present(event: Dictionary) -> void:
	match event.kind:
		"deal":
			deal_made.emit(event.seat, event.tile)
		"finished":
			_turn_ticking = false
			_claim_ticking = false
			pending_claim = null
			my_turn = false
			can_self_hu = false
			running = false
			result = engine.result.duplicate(true)
			result.winner_name = "" if result.draw else names[result.winner_seat]
			result_seq += 1
		"draw", "discard", "chi", "peng", "gang":
			_focus_seq += 1
			focus = event.duplicate()
			focus.seq = _focus_seq
			drawn_tile = event.tile if event.kind == "draw" and event.seat == ME else -1
			selected_index = -1
			if event.kind == "draw" and event.seat != ME:
				turn_remaining = 15.0
				_turn_ticking = true
	round_event.emit(event.duplicate())
	changed.emit()


func _duration(event: Dictionary) -> float:
	match event.kind:
		"draw":
			return DRAW_FLIGHT + 0.04 if event.seat == ME else AI_THINK
		"discard":
			return (DISCARD_FLIGHT if event.seat == ME else AI_DISCARD_FLIGHT) + DISCARD_HOLD
		"chi", "peng", "gang":
			return 0.42 if event.seat == ME else 0.52
	return 0.0


func _run_game(rid: int) -> void:
	while running and rid == _run_id:
		var actors := engine.actors()
		var actions := []
		for seat in actors:
			if seat != ME:
				actions.append(_ai_action(seat))
		if ME in actors:
			if _auto_discard:
				_auto_discard = false
				actions.append(_ai_action(ME))
			else:
				var chosen := await _player_action(engine.legal_actions(ME, actions), rid)
				if rid != _run_id:
					return
				actions.append(chosen)
		var event := engine.step(actions)
		if event.is_empty():
			push_error("引擎拒绝了本步操作：%s" % str(actions))
			return
		_present(event)
		if rid != _run_id or not running:
			return
		var duration := _duration(event)
		if duration > 0.0:
			await _sleep(duration)
			if rid != _run_id:
				return
			_turn_ticking = false
