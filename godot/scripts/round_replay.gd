extends RefCounted
## 完整对局回放控制器：解析 v2 指令流，维护步骤时间轴与内存检查点，支持任意步瞬间跳转。

const RoundEngine := preload("res://scripts/round_engine.gd")
const RoundSnapshot := preload("res://scripts/round_snapshot.gd")
const Phase := RoundEngine.Phase

const CHECKPOINT_INTERVAL := 10
const SPEEDS := [0.5, 1.0, 2.0, 4.0]
const BASE_STEP_INTERVAL := 1.0
const GOD_VIEW := -1

var config: RuleSet
var game_no := 1
var names := []
var deck: Array[int] = []
var actions := []
var events: Array[Dictionary] = []
var final_result: Dictionary = {}

var step_index := 0
var playing := false
var speed_index := 1
var perspective := GOD_VIEW
var _checkpoints := {}
var _focus_seq := 0
var _dealer := 0


static func from_bytes(bytes: PackedByteArray):
	var parsed := RoundSnapshot.parse_replay(bytes)
	if parsed.is_empty():
		return null
	var replay = new()
	replay.config = parsed.config
	replay.game_no = parsed.game_no
	replay.names = parsed.names
	replay.deck = parsed.deck
	replay.actions = parsed.actions
	if not replay._build_timeline():
		return null
	return replay


## 联机按服务端座次裁决，展示时才旋转到本家，保留同时响应的优先级。
static func from_online(data: Dictionary, game: SdrGame, dealer: int):
	var replay = new()
	replay.config = game.rules.config
	replay.game_no = game.game_no
	replay.names = game.names.duplicate()
	replay._dealer = dealer
	replay.deck.assign(data.deck)
	if not replay._build_timeline(data.decisions):
		return null
	return replay


func _local(seat: int) -> int:
	return (seat + _dealer) % Rules.SEATS if seat >= 0 else seat


func total_steps() -> int:
	return maxi(0, events.size() - 1)


func speed() -> float:
	return SPEEDS[speed_index]


func step_interval() -> float:
	return BASE_STEP_INTERVAL / speed()


func cycle_speed() -> float:
	speed_index = (speed_index + 1) % SPEEDS.size()
	return speed()


func speed_label() -> String:
	var s := speed()
	return "%s×" % (str(roundi(s)) if is_equal_approx(s, roundf(s)) else String.num(s, 1))


func cycle_perspective() -> int:
	if perspective == GOD_VIEW:
		perspective = Rules.ME
	elif perspective + 1 < Rules.SEATS:
		perspective += 1
	else:
		perspective = GOD_VIEW
	return perspective


func perspective_label() -> String:
	if perspective == GOD_VIEW:
		return "上帝视角"
	return "%s视角" % names[perspective]


func current_event() -> Dictionary:
	return events[step_index] if step_index >= 0 and step_index < events.size() else {}


func current_text() -> String:
	var ev := current_event()
	return ev.get("text", "")


func _gang_verb() -> String:
	return "抛" if config.flip_jing else "杠"


func _describe(ev: Dictionary, eng: RoundEngine) -> String:
	var kind: String = ev.kind
	if kind == "start":
		return "开局"
	if kind == "finished":
		if eng.result == null or eng.result.draw:
			return "流局"
		var winner: int = eng.result.winner_seat
		return "%s %s" % [names[_local(winner)], "自摸胡牌" if eng.result.self_draw else "接胡"]
	var who: String = names[_local(ev.seat)]
	var tile_ch := Rules.char_of(ev.tile) if ev.get("tile", -1) >= 0 else ""
	match kind:
		"draw":
			return "%s 摸「%s」" % [who, tile_ch]
		"discard":
			return "%s 打出「%s」" % [who, tile_ch]
		"chi":
			return "%s 吃「%s」" % [who, tile_ch]
		"peng":
			return "%s 碰「%s」" % [who, tile_ch]
		"gang":
			var prefix := "暗" if ev.get("mode") == "concealed" else ("补" if ev.get("mode") == "added" else "明")
			return "%s %s%s「%s」" % [who, prefix, _gang_verb(), tile_ch]
		"pass":
			return "%s 过胡" % who
	return ""


## 推进引擎直到产生下一个可见步骤（自动跳过发牌与无人响应的 CLAIM 过牌）。
func _advance_one(eng: RoundEngine, action_idx: int, decisions: Array = []) -> Dictionary:
	while eng.phase != Phase.FINISHED:
		var before_phase := eng.phase
		var before_seat := eng.current_seat
		var ev: Dictionary
		if before_phase in [Phase.DEAL, Phase.DRAW]:
			ev = eng.step()
		else:
			if action_idx < decisions.size():
				var codes: Array = decisions[action_idx]
				var seats := eng.actors()
				if codes.size() != seats.size():
					return {}
				var batch := []
				for j in seats.size():
					var action := SdrGame.NativeRound.decode_action(seats[j], int(codes[j]), eng.phase, eng.melds)
					if action.is_empty():
						return {}
					batch.append(action)
				actions.append(batch)
			if action_idx >= actions.size():
				return {}
			ev = eng.step(actions[action_idx])
			action_idx += 1
		if ev.is_empty():
			return {}
		if ev.kind == "deal":
			continue
		if ev.kind == "pass" and before_phase == Phase.CLAIM:
			continue
		if ev.kind == "pass":
			ev = {"kind": "pass", "seat": before_seat, "tile": -1}
		return {"event": ev, "action_idx": action_idx}
	return {}


func _build_timeline(decisions: Array = []) -> bool:
	var eng := RoundEngine.new(Rules.new(config))
	if not eng.start(deck):
		return false
	while eng.phase == Phase.DEAL:
		if eng.step().is_empty():
			return false
	events.clear()
	_checkpoints.clear()
	var start_ev := {"kind": "start", "seat": _dealer, "tile": -1, "text": "开局", "key": false}
	events.append(start_ev)
	_checkpoints[0] = {"engine": eng.fork(), "action_idx": 0, "last_draw": {}}
	var action_idx := 0
	var last_draw := {}
	while eng.phase != Phase.FINISHED:
		var res := _advance_one(eng, action_idx, decisions)
		if res.is_empty():
			return false
		action_idx = res.action_idx
		var ev: Dictionary = res.event.duplicate()
		if ev.kind == "draw":
			last_draw = res.event
		ev.text = _describe(ev, eng)
		ev.key = ev.kind in ["chi", "peng", "gang", "pass", "finished"]
		ev.seat = _local(ev.seat)
		events.append(ev)
		var idx := events.size() - 1
		if idx % CHECKPOINT_INTERVAL == 0 or eng.phase == Phase.FINISHED:
			_checkpoints[idx] = {"engine": eng.fork(), "action_idx": action_idx, "last_draw": last_draw.duplicate()}
	if eng.result == null or action_idx != actions.size() or action_idx < decisions.size():
		return false
	final_result = eng.result.duplicate(true)
	final_result.winner_seat = _local(final_result.winner_seat)
	if _dealer != 0:
		final_result.fan = final_result.hu if final_result.winner_seat == Rules.ME else -final_result.hu
	final_result.winner_name = "" if final_result.draw else names[final_result.winner_seat]
	return true


func create_game() -> SdrGame:
	var game := SdrGame.new(config, true)
	game.game_no = game_no
	game.names = names.duplicate()
	seek(0, game, false)
	return game


func seek(target: int, game: SdrGame, animate := false) -> Dictionary:
	target = clampi(target, 0, total_steps())
	var cp_idx := (target / CHECKPOINT_INTERVAL) * CHECKPOINT_INTERVAL
	if _checkpoints.has(target):
		cp_idx = target
	var cp: Dictionary = _checkpoints[cp_idx]
	var eng: RoundEngine = cp.engine.fork()
	var action_idx: int = cp.action_idx
	var last_draw: Dictionary = cp.last_draw.duplicate()
	var cur := cp_idx
	while cur < target:
		var res := _advance_one(eng, action_idx)
		if res.is_empty():
			return {}
		action_idx = res.action_idx
		if res.event.kind == "draw":
			last_draw = res.event
		cur += 1
	step_index = target
	_apply_to_game(eng, last_draw, game, animate)
	return current_event()


func _apply_to_game(eng: RoundEngine, last_draw: Dictionary, game: SdrGame, animate: bool) -> void:
	var target_eng := game.engine
	target_eng.backend = null
	target_eng.rules = eng.rules
	for s in Rules.SEATS:
		target_eng.hands[_local(s)] = eng.hands[s].duplicate()
		target_eng.melds[_local(s)] = eng.melds[s].duplicate(true)
	target_eng.river = eng.river.duplicate()
	target_eng.river_seats = eng.river_seats.duplicate()
	if _dealer != 0:
		for i in target_eng.river_seats.size():
			target_eng.river_seats[i] = _local(eng.river_seats[i])
	target_eng.wall_tiles = eng.wall_tiles.duplicate()
	target_eng.phase = eng.phase
	target_eng.current_seat = _local(eng.current_seat)
	target_eng.result = final_result.duplicate(true) if eng.result != null else null
	target_eng._dealt = eng._dealt

	game.game_no = game_no
	game.names = names.duplicate()
	game.running = eng.phase != Phase.FINISHED
	game.dealing = false
	game.my_turn = false
	game.can_self_hu = false
	game.pending_claim = null
	game.turn_gangs.clear()
	game.selected_index = -1
	game.turn_remaining = 0.0
	game.claim_remaining = 0.0

	var ev := current_event()
	game.drawn_tile = -1
	if eng.phase == Phase.FINISHED:
		game.result = final_result.duplicate(true)
		if game.result.self_draw and not last_draw.is_empty() and _local(last_draw.seat) == game.result.winner_seat:
			game.focus = {"kind": "draw", "seat": game.result.winner_seat, "tile": last_draw.tile, "seq": _focus_seq}
			if game.result.winner_seat == Rules.ME:
				game.drawn_tile = last_draw.tile
		else:
			game.focus = null
	else:
		game.result = null
		if ev.kind in ["draw", "discard", "chi", "peng", "gang"]:
			if animate:
				_focus_seq += 1
			game.focus = ev.duplicate()
			game.focus.seq = _focus_seq
			if ev.kind == "draw":
				game.drawn_tile = ev.tile
		else:
			game.focus = null


func step_next(game: SdrGame, animate := true) -> bool:
	if step_index >= total_steps():
		playing = false
		return false
	seek(step_index + 1, game, animate)
	if step_index >= total_steps():
		playing = false
	return true


func step_prev(game: SdrGame) -> bool:
	if step_index <= 0:
		return false
	playing = false
	seek(step_index - 1, game, false)
	return true
