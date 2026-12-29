extends RefCounted
## 同步单局引擎。step 一次推进一个阶段，不读取时钟、场景树、玩家偏好或 AI。
## 主动回合提交一个动作，响应阶段同时提交两家的动作，发牌和摸牌阶段无需输入。
enum Phase { IDLE, DEAL, TURN, CLAIM, DISCARD_ONLY, DRAW, FINISHED }
const PRIORITY := {"pass": 0, "chi": 1, "peng": 2, "gang": 3, "hu": 4}

var rules: Rules
var hands: Array = [[], [], []]
var melds: Array = [[], [], []]
var river: Array[int] = []
var river_seats: Array[int] = []  # 与 river 同步，吃碰杠打断轮序时仍能定位出牌人。
var wall_tiles: Array = []
var initial_deck: Array[int] = []
var action_log: Array = []
var phase := Phase.IDLE
var current_seat := Rules.ME
var result: Variant = null
var _dealt := 0


func _init(table_rules: Rules) -> void:
	rules = table_rules


## 不指定牌序时只在开局洗牌；指定牌序时从数组尾部依次发牌，方便重放。
func start(deck: Array = []) -> bool:
	if not deck.is_empty():
		if deck.size() != Rules.CHARS.length() * rules.config.copies_per_tile:
			return false
		for t in Rules.CHARS.length():
			if deck.count(t) != rules.config.copies_per_tile:
				return false
	hands = [[], [], []]
	melds = [[], [], []]
	river.clear()
	river_seats.clear()
	wall_tiles = deck.duplicate()
	if deck.is_empty():
		for t in Rules.CHARS.length():
			for _copy in rules.config.copies_per_tile:
				wall_tiles.append(t)
		wall_tiles.shuffle()
	initial_deck.assign(wall_tiles)
	action_log.clear()
	# 牌墙底张翻精，仍参与正常摸牌。独立规则表让旧分支保留原精字。
	if rules.config.flip_jing:
		rules = Rules.new(rules.config, wall_tiles[0])
	result = null
	current_seat = Rules.ME
	_dealt = 0
	phase = Phase.DEAL
	return true


## 搜索分支共享只读规则表，所有可变牌局数据分别复制。
func fork():
	var branch = get_script().new(rules)
	branch.hands = hands.duplicate(true)
	branch.melds = melds.duplicate(true)
	branch.river = river.duplicate()
	branch.river_seats = river_seats.duplicate()
	branch.wall_tiles = wall_tiles.duplicate()
	branch.phase = phase
	branch.current_seat = current_seat
	branch.result = result.duplicate(true) if result != null else null
	branch._dealt = _dealt
	return branch


func opening_hand(seat: int) -> Array[int]:
	var hand: Array[int] = []
	if phase != Phase.DEAL or _dealt != 0 or seat < 0 or seat >= Rules.SEATS:
		return hand
	for i in range(seat, rules.config.opening_count(Rules.SEATS), Rules.SEATS):
		hand.append(wall_tiles[-1 - i])
	return hand


func unseen_counts(seat: int) -> Array[int]:
	var counts: Array[int] = []
	counts.resize(Rules.CHARS.length())
	counts.fill(rules.config.copies_per_tile)
	for t in hands[seat]:
		counts[t] -= 1
	for t in river:
		counts[t] -= 1
	for groups in melds:
		for group in groups:
			for t in group.tiles:
				counts[t] -= 1
	return counts


func win_for(seat: int, tile := -1) -> Variant:
	var hand: Array = hands[seat] if tile < 0 else hands[seat] + [tile]
	return rules.find_wins(hand, melds[seat], rules.threshold(seat), tile)


func claim_actions(seat: int, tile: int, from_seat: int) -> Array:
	if seat == from_seat or seat < 0 or seat >= Rules.SEATS or from_seat < 0 or from_seat >= Rules.SEATS:
		return []
	if tile < 0 or tile >= Rules.CHARS.length():
		return []
	var options := []
	if win_for(seat, tile) != null:
		options.append({"type": "hu", "seat": seat, "tile": tile})
	var cfg := rules.config
	var hand: Array = hands[seat]
	if melds[seat].size() < cfg.win_groups and hand.size() > 2:
		if cfg.allow_gang and not wall_tiles.is_empty() and hand.count(tile) >= 3:
			options.append({"type": "gang", "seat": seat, "tile": tile, "mode": "open"})
		if cfg.allow_peng and hand.count(tile) >= 2:
			options.append({"type": "peng", "seat": seat, "tile": tile, "pair": [tile, tile]})
		if cfg.allow_chi and (not cfg.chi_only_previous or seat == (from_seat + 1) % Rules.SEATS):
			var base := Rules.round_of(tile) * 3
			var pair := [base, base + 1, base + 2]
			pair.erase(tile)
			if pair[0] in hand and pair[1] in hand:
				options.append({"type": "chi", "seat": seat, "tile": tile, "pair": pair})
	options.append({"type": "pass", "seat": seat, "tile": tile})
	return options


func _turn_gangs(seat: int) -> Array:
	var options := []
	if not rules.config.allow_gang or wall_tiles.is_empty():
		return options
	var hand: Array = hands[seat]
	var groups: Array = melds[seat]
	if groups.size() < rules.config.win_groups:
		var counts := {}
		for tile in hand:
			counts[tile] = counts.get(tile, 0) + 1
			if counts[tile] == 4:
				options.append({"type": "gang", "seat": seat, "tile": tile, "mode": "concealed"})
	if not rules.config.allow_added_gang:
		return options
	for i in groups.size():
		var group: Dictionary = groups[i]
		if group.type == Rules.MELD_PENG and group.tiles[0] in hand:
			options.append({"type": "gang", "seat": seat, "tile": group.tiles[0], "mode": "added", "index": i})
	return options


## 同时接胡时保留本家优先权，再按座位编号裁决。吃碰同级也按此顺序。
static func _beats(a: Dictionary, b: Dictionary) -> bool:
	if a.type == b.type:
		return a.seat < b.seat
	return PRIORITY[a.type] > PRIORITY[b.type]


## 已有响应只用于隐藏不可能生效的按钮。裁决时仍校验所有原始选择。
func legal_actions(seat: int, committed: Array = []) -> Array:
	if seat < 0 or seat >= Rules.SEATS:
		return []
	if phase == Phase.CLAIM and seat != current_seat:
		var options := claim_actions(seat, river.back(), current_seat)
		if committed.is_empty():
			return options
		var replies := []
		for action in options:
			var possible := true
			for other in committed:
				if action.type != "pass" and _beats(other, action):
					possible = false
					break
			if possible:
				replies.append(action)
		return replies
	if seat != current_seat or phase not in [Phase.TURN, Phase.DISCARD_ONLY]:
		return []
	var options := _turn_gangs(seat) if phase == Phase.TURN else []
	if phase == Phase.TURN and win_for(seat) != null:
		return [{"type": "self", "seat": seat}] + options + [{"type": "pass", "seat": seat}]
	var seen := {}
	for tile in hands[seat]:
		if not seen.has(tile):
			options.append({"type": "discard", "seat": seat, "tile": tile})
			seen[tile] = true
	return options


## 返回本步需要提交选择的座位。发牌、摸牌由 step 自动推进。
func actors() -> Array[int]:
	var seats: Array[int] = []
	if phase == Phase.CLAIM:
		for s in Rules.SEATS:
			if s != current_seat:
				seats.append(s)
	elif phase in [Phase.TURN, Phase.DISCARD_ONLY]:
		seats.append(current_seat)
	return seats


## 仅暴露当前座位能看到的牌和合法动作，策略没有对手暗手、牌墙或引擎引用。
func decision_for(seat: int) -> Dictionary:
	if seat < 0 or seat >= Rules.SEATS:
		return {}
	return {"actions": legal_actions(seat), "hand": hands[seat].duplicate(),
		"melds": melds[seat].duplicate(true), "unseen": unseen_counts(seat),
		"threshold": rules.threshold(seat), "jing_tile": rules.jing_tile}


func _draw(seat: int) -> int:
	var tile: int = wall_tiles.pop_back()
	hands[seat].append(tile)
	hands[seat].sort()
	return tile


func _finish(seat := -1, self_draw := false) -> Dictionary:
	var draw := seat < 0
	var win: Variant = null if draw else win_for(seat, -1 if self_draw else river.back())
	var hu: float = 0.0 if draw else win.hu
	result = {"draw": draw, "win": win, "hu": hu, "threshold": rules.threshold(Rules.ME if draw else seat),
		"jing_tile": rules.jing_tile, "fan": hu if seat == Rules.ME else -hu, "winner_seat": seat, "self_draw": self_draw}
	if rules.config.flip_jing:
		result.roots = hu / 4.0
	phase = Phase.FINISHED
	return {"kind": "finished", "seat": seat}


func _resolve(actions: Array) -> Dictionary:
	var best: Dictionary = actions[0]
	for action in actions:
		if _beats(action, best):
			best = action
	if best.type == "hu":
		return _finish(best.seat)
	if best.type == "pass":
		current_seat = (current_seat + 1) % Rules.SEATS
		phase = Phase.DRAW
		return {"kind": "pass"}
	river.pop_back()
	river_seats.pop_back()
	current_seat = best.seat
	return _meld(best)


func _meld(action: Dictionary) -> Dictionary:
	Rules.apply_meld(action, hands[current_seat], melds[current_seat])
	var event := {"kind": action.type, "seat": current_seat, "tile": action.tile}
	if action.type == "gang":
		# 保留当前座位，补摸后仍可自摸或继续杠。
		phase = Phase.DRAW
		event.mode = action.mode
		event.index = action.get("index", melds[current_seat].size() - 1)
	else:
		phase = Phase.DISCARD_ONLY
	return event


func _record_step(before_phase: int, actions: Array) -> void:
	if initial_deck.is_empty() or actions.is_empty():
		return
	var entry_actions := []
	if before_phase == Phase.CLAIM:
		var ordered := actions.duplicate()
		ordered.sort_custom(func(a, b): return a.seat < b.seat)
		for action in ordered:
			entry_actions.append(action.duplicate())
	else:
		entry_actions.append(actions[0].duplicate())
	action_log.append({"phase": before_phase, "actions": entry_actions})


## 非法动作返回空字典。整批响应验证通过后才会修改牌局。
func step(actions: Array = []) -> Dictionary:
	if phase in [Phase.IDLE, Phase.FINISHED]:
		return {}
	if phase in [Phase.DEAL, Phase.DRAW]:
		if not actions.is_empty():
			return {}
		if phase == Phase.DEAL:
			var seat := _dealt % Rules.SEATS
			var tile := _draw(seat)
			_dealt += 1
			if _dealt == rules.config.opening_count(Rules.SEATS):
				phase = Phase.TURN
			return {"kind": "deal", "seat": seat, "tile": tile}
		if wall_tiles.is_empty():
			return _finish()
		phase = Phase.TURN
		return {"kind": "draw", "seat": current_seat, "tile": _draw(current_seat)}
	if actions.size() != (Rules.SEATS - 1 if phase == Phase.CLAIM else 1):
		return {}
	var seen := {}
	for action in actions:
		if not action is Dictionary or not action.get("seat") is int:
			return {}
		if seen.has(action.seat) or action not in legal_actions(action.seat):
			return {}
		seen[action.seat] = true
	_record_step(phase, actions)
	if phase == Phase.CLAIM:
		return _resolve(actions)
	var chosen: Dictionary = actions[0]
	if chosen.type == "self":
		return _finish(current_seat, true)
	if chosen.type == "gang":
		return _meld(chosen)
	if chosen.type == "pass":
		phase = Phase.DISCARD_ONLY
		return {"kind": "pass"}
	hands[current_seat].erase(chosen.tile)
	river.append(chosen.tile)
	river_seats.append(current_seat)
	phase = Phase.CLAIM
	return {"kind": "discard", "seat": current_seat, "tile": chosen.tile}
