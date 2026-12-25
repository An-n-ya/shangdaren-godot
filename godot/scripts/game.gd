class_name SdrGame
extends Node
## 三人「上大人」对局引擎：本家（庄，玩家） vs 两位闲家（未央、阿杰，AI）。
## 规则沿用：6 组 + 2 口胡牌，庄 12 胡 / 闲 11 胡起胡，荤克 +6 胡、荤原句 +3 胡；
## 拆开成型组或有吃碰不选而过牌时二次确认，防误操作。

signal changed
signal discard_made(value: int)
signal discard_committed(hand_index: int)
signal claim_made(choice: String)
signal deal_prepared(opening_hand: Array[int])
signal deal_made(seat: int, tile: int)

const TURN_TIME := 20.0
const CLAIM_TIME := 15.0
const AI_THINK := 0.85
const DISCARD_FLIGHT := 0.48
const AI_DISCARD_FLIGHT := 0.32
const DISCARD_HOLD := 0.16
const OPENING_COUNT := 64
const DEAL_SPEED := 2.0
const DEAL_INTERVAL := 0.074 / DEAL_SPEED
const DEAL_FLIGHT := DEAL_INTERVAL * Rules.SEATS

const ME := Rules.ME
const OPP := Rules.OPP
const OPP2 := Rules.OPP2

var names := ["洋洋", "未央", "阿杰"]
var ids := ["603331", "402585", "318702"]
var hands: Array = [[], [], []]
var melds: Array = [[], [], []]
## 打出时立即入列，吃碰时移入明牌。只记录牌字。
var river: Array[int] = []
var wall_tiles: Array = []
var wall := 0
var game_no := 1

var focus: Variant = null  # {tile, label, seq}
var current_seat := ME
var pending_claim: Variant = null  # {tile, from, options}
var selected_index := -1
var confirm: Variant = null
var result: Variant = null
var result_seq := 0
var claim_seq := 0
var drawn_tile := -1
var turn_remaining := 0.0
var claim_remaining := 0.0
var my_turn := false
var can_self_hu := false
var running := false
var dealing := false

var _run_id := 0
var _turn_ticking := false
var _claim_ticking := false
var _focus_seq := 0


func _process(delta: float) -> void:
	if _turn_ticking:
		turn_remaining = max(0.0, turn_remaining - delta)
		changed.emit()
		if turn_remaining <= 0.0 and my_turn:
			confirm = null
			_turn_ticking = false
			discard_made.emit(-3)
	if _claim_ticking:
		claim_remaining = max(0.0, claim_remaining - delta)
		changed.emit()
		if claim_remaining <= 0.0:
			confirm = null
			_claim_ticking = false
			claim_made.emit("timeout")


func threshold(seat: int) -> int:
	return 12 if seat == ME else 11


func start() -> void:
	_run_id += 1
	var rid: int = _run_id
	running = true
	var deck: Array = []
	for t in 24:
		deck.append_array([t, t, t, t])
	deck.shuffle()
	wall_tiles = deck
	hands = [[], [], []]
	melds = [[], [], []]
	river.clear()
	wall = wall_tiles.size()
	focus = null
	pending_claim = null
	selected_index = -1
	confirm = null
	result = null
	drawn_tile = -1
	turn_remaining = 0.0
	claim_remaining = 0.0
	my_turn = false
	can_self_hu = false
	_turn_ticking = false
	_claim_ticking = false
	current_seat = ME
	dealing = true
	changed.emit()
	await _deal_cards(rid)
	if rid != _run_id or not running:
		return
	dealing = false
	wall = wall_tiles.size()
	changed.emit()
	_run_game(rid)


## 逐张发牌：本家与两位闲家轮流各领一张，本家 22 张、闲家各 21 张，共 64 张，牌墙剩 32 张。
func _deal_cards(rid: int) -> void:
	# 按 pop_back 的顺序只预读本家的起始牌，牌墙和三家的实际发牌顺序不变。
	var opening_hand: Array[int] = []
	for i in range(ME, OPENING_COUNT, Rules.SEATS):
		opening_hand.append(wall_tiles[-1 - i])
	deal_prepared.emit(opening_hand)
	var elapsed := 0.0
	for i in OPENING_COUNT:
		if rid != _run_id or not running:
			return
		var seat: int = i % Rules.SEATS
		var t: int = wall_tiles.pop_back()
		wall = wall_tiles.size()
		hands[seat].append(t)
		hands[seat].sort()
		deal_made.emit(seat, t)
		changed.emit()
		# 每帧超出的时间留给下一张，避免低帧率下逐张累积延迟。最后一张完整落位再开局。
		var interval := DEAL_FLIGHT if i == OPENING_COUNT - 1 else DEAL_INTERVAL
		var duration := interval * sleep_scale
		while elapsed < duration:
			await get_tree().process_frame
			if rid != _run_id or not running:
				return
			elapsed += get_process_delta_time()
		elapsed -= duration


func next_game() -> void:
	game_no = game_no % Rules.GAMES_PER_ROOM + 1
	start()


func stop_to_ready() -> void:
	river.clear()
	focus = null
	_run_id += 1
	running = false
	_turn_ticking = false
	_claim_ticking = false
	my_turn = false
	can_self_hu = false
	dealing = false
	pending_claim = null
	confirm = null
	result = null
	selected_index = -1
	changed.emit()


var sleep_scale := 1.0


func _sleep(sec: float) -> void:
	await get_tree().create_timer(sec * sleep_scale).timeout


func _push_focus(tile: int, label: String, seat: int = ME) -> void:
	_focus_seq += 1
	focus = {"tile": tile, "label": label, "seat": seat, "seq": _focus_seq}
	changed.emit()


func _draw_to(seat: int) -> int:
	if wall_tiles.is_empty():
		return -1
	var t: int = wall_tiles.pop_back()
	wall = wall_tiles.size()
	hands[seat].append(t)
	hands[seat].sort()
	changed.emit()
	return t


func _win_for(seat: int) -> Variant:
	var w = Rules.find_wins(hands[seat], melds[seat])
	if w != null and w.hu >= threshold(seat):
		return w
	return null


func _win_with(seat: int, tile: int) -> Variant:
	var w = Rules.find_wins(hands[seat] + [tile], melds[seat])
	if w != null and w.hu >= threshold(seat):
		return w
	return null


func _pick_discard(seat: int) -> int:
	var hand: Array = hands[seat]
	var counts := []
	counts.resize(24)
	counts.fill(0)
	for t in hand:
		counts[t] += 1
	var distinct: Array = []
	for t in hand:
		if not distinct.has(t):
			distinct.append(t)
	var best_tile: int = distinct[0]
	var best_score := 999999
	var cands: Array = []
	for t in distinct:
		var s := 0
		var c: int = counts[t]
		if c >= 3:
			s += 100
		elif c == 2:
			s += 60
		var r: int = t / 3
		if counts[r * 3] > 0 and counts[r * 3 + 1] > 0 and counts[r * 3 + 2] > 0:
			s += 80
		if t % 3 == 0 and counts[t + 1] > 0:
			s += 5
		if t % 3 == 1 and counts[t - 1] > 0:
			s += 5
		if t % 3 == 2 and counts[t - 2] > 0:
			s += 5
		if s < best_score:
			best_score = s
			cands = [t]
		elif s == best_score:
			cands.append(t)
	best_tile = cands[randi() % cands.size()]
	return best_tile


## 玩家能推知的未见张数，包括牌墙和对手暗手，不读取二者的牌面。
func unseen_counts() -> Array[int]:
	var counts: Array[int] = []
	counts.resize(Rules.CHARS.length())
	counts.fill(4)
	for tile in hands[ME]:
		counts[tile] -= 1
	for tile in river:
		counts[tile] -= 1
	for groups in melds:
		for group in groups:
			for tile in group.tiles:
				counts[tile] -= 1
	return counts


func _play_tile(seat: int, tile: int) -> void:
	hands[seat].erase(tile)
	river.append(tile)
	_push_focus(tile, ("我" if seat == ME else names[seat]) + " 打出", seat)


func _claim_meld(seat: int, pair: Array) -> void:
	var tile: int = river.pop_back()
	for t in pair:
		hands[seat].erase(t)
	var tiles := pair + [tile]
	tiles.sort()
	var peng: bool = pair[0] == pair[1]
	melds[seat].append({"type": Rules.MELD_PENG if peng else Rules.MELD_SEQ, "tiles": tiles})
	_push_focus(tile, ("我" if seat == ME else names[seat]) + (" 碰" if peng else " 吃"), seat)


func tap_card(index: int) -> void:
	if not my_turn or result != null or confirm != null:
		return
	if index < 0 or index >= hands[ME].size():
		return
	if selected_index == index:
		request_discard(index)
	else:
		selected_index = index
		changed.emit()


func request_discard(index: int) -> void:
	if not my_turn or result != null or confirm != null:
		return
	if index < 0 or index >= hands[ME].size():
		return
	var tile: int = hands[ME][index]
	var br: Variant = _break_reason(tile)
	if br != null:
		confirm = {
			"title": "确认打出「%s」？" % Rules.char_of(tile),
			"body": "这张「%s」属于已成型%s。拆开%s打出可能影响牌型，确定仍要打出？" % [Rules.char_of(tile), br[0], br[1]],
			"confirm_label": "仍要打出",
			"cancel_label": "取消，换一张",
			"action": _do_confirm_discard.bind(index),
		}
		changed.emit()
	else:
		_emit_discard(index)


func _break_reason(tile: int) -> Variant:
	var hand: Array = hands[ME]
	var c := hand.count(tile)
	var r: int = tile / 3
	var has_seq: bool = hand.count(r * 3) > 0 and hand.count(r * 3 + 1) > 0 and hand.count(r * 3 + 2) > 0
	if has_seq and c == 1:
		return ["原句「%s」" % Rules.round_name(tile), "原句"]
	if c >= 3:
		return ["克「%s」" % Rules.char_of(tile), "克"]
	return null


func _emit_discard(index: int) -> void:
	var tile: int = hands[ME][index]
	discard_committed.emit(index)
	selected_index = -1
	changed.emit()
	discard_made.emit(tile)


func declare_self_hu() -> void:
	if can_self_hu and pending_claim == null:
		can_self_hu = false
		_turn_ticking = false
		discard_made.emit(-1)


func skip_self_hu() -> void:
	if can_self_hu and pending_claim == null:
		can_self_hu = false
		discard_made.emit(-2)


func chi_pair(tile: int) -> Variant:
	var pos: int = tile % 3
	var r: int = tile / 3
	var others: Array = []
	for k in 3:
		if k != pos:
			others.append(r * 3 + k)
	var hand: Array = hands[ME]
	if hand.count(others[0]) >= 1 and hand.count(others[1]) >= 1:
		return [others[0], others[1]]
	return null


func claim_options(tile: int, from_seat: int) -> Array:
	var opts: Array = []
	var w = Rules.find_wins(hands[ME] + [tile], melds[ME])
	if w != null and w.hu >= threshold(ME):
		opts.append("hu")
	if hands[ME].count(tile) >= 2:
		opts.append("peng")
	# 只能吃上家（本家上家为座位 2，即阿杰）打出的牌
	if from_seat == OPP2 and chi_pair(tile) != null:
		opts.append("chi")
	return opts


func choose_claim(choice: String) -> void:
	if pending_claim == null:
		return
	if choice == "pass":
		var must_peng: bool = "peng" in pending_claim.options
		var must_chi: bool = "chi" in pending_claim.options
		if must_peng or must_chi:
			var t := Rules.char_of(pending_claim.tile)
			var reason := ""
			if must_peng and must_chi:
				reason = "「%s」可以碰，也可以吃成「%s」" % [t, Rules.round_name(pending_claim.tile)]
			elif must_peng:
				reason = "你有对子「%s」「%s」可碰，有对不碰" % [t, t]
			else:
				reason = "你有「%s」可吃成原句，有口不抵" % t
			confirm = {
				"title": "确认过牌？",
				"body": "%s，确定要过牌吗？" % reason,
				"confirm_label": "仍要过",
				"cancel_label": "重新选择",
				"action": _do_confirm_pass,
			}
			changed.emit()
			return
	_claim_ticking = false
	claim_made.emit(choice)


func _do_confirm_discard(index: int) -> void:
	confirm = null
	_emit_discard(index)


func _do_confirm_pass() -> void:
	confirm = null
	_claim_ticking = false
	claim_made.emit("pass")


func resolve_confirm() -> void:
	var c = confirm
	confirm = null
	changed.emit()
	if c != null and c.has("action"):
		c.action.call()


func cancel_confirm() -> void:
	confirm = null
	changed.emit()


func hint_text() -> String:
	if result != null or not running:
		return ""
	var w = pending_claim
	if w != null:
		var actions := PackedStringArray()
		if "hu" in w.options:
			actions.append("胡")
		if "peng" in w.options:
			actions.append("碰")
		if "chi" in w.options:
			actions.append("吃")
		return "%s打出「%s」  可%s" % [names[w.from], Rules.char_of(w.tile), "、".join(actions)]
	if can_self_hu:
		return "可自摸胡牌"
	if my_turn:
		return "您已摸牌，请出牌"
	if current_seat != ME:
		return "等待 %s 出牌…" % names[current_seat]
	return ""


func _await_discard(allow_hu: bool) -> int:
	var rid := _run_id
	my_turn = true
	can_self_hu = allow_hu
	turn_remaining = TURN_TIME
	_turn_ticking = true
	changed.emit()
	var val: int = await discard_made
	if rid != _run_id:
		return val
	_turn_ticking = false
	my_turn = false
	can_self_hu = false
	changed.emit()
	return val


func _await_claim(tile: int, from_seat: int) -> String:
	var rid := _run_id
	var opts := claim_options(tile, from_seat)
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
		if "hu" in opts:
			choice = "hu"
		elif "peng" in opts:
			choice = "peng"
		elif "chi" in opts:
			choice = "chi"
		else:
			choice = "pass"
	pending_claim = null
	claim_remaining = 0.0
	changed.emit()
	return choice


func _end_win(win: Dictionary, seat: int, self_draw: bool) -> void:
	_turn_ticking = false
	_claim_ticking = false
	pending_claim = null
	my_turn = false
	can_self_hu = false
	running = false
	var hu: int = win.hu
	result = {
		"draw": false,
		"win": win,
		"threshold": threshold(seat),
		"hu": hu,
		"fan": hu if seat == ME else -hu,
		"winner_seat": seat,
		"self_draw": self_draw,
		"winner_name": names[seat],
	}
	result_seq += 1
	changed.emit()


func _end_draw() -> void:
	_turn_ticking = false
	_claim_ticking = false
	pending_claim = null
	my_turn = false
	can_self_hu = false
	running = false
	result = {
		"draw": true,
		"win": null,
		"threshold": threshold(ME),
		"hu": 0,
		"fan": 0,
		"winner_seat": -1,
		"self_draw": false,
		"winner_name": "",
	}
	result_seq += 1
	changed.emit()


func _next_seat(seat: int) -> int:
	return (seat + 1) % Rules.SEATS


func _run_game(rid: int) -> void:
	var seat := ME
	var need_draw := false
	var skip_hu := false
	while result == null and rid == _run_id:
		current_seat = seat
		drawn_tile = -1
		if seat == ME:
			if need_draw:
				var d := _draw_to(ME)
				if d < 0:
					_end_draw()
					return
				drawn_tile = d
				_push_focus(d, "我 摸牌", ME)
				await _sleep(0.30)
				if rid != _run_id:
					return
			var win: Variant = null
			if not skip_hu:
				win = _win_for(ME)
			skip_hu = false
			var res: int = await _await_discard(win != null)
			if rid != _run_id:
				return
			if res == -1:
				if win != null:
					_end_win(win, ME, true)
					return
				res = -2
			if res == -2:
				res = await _await_discard(false)
				if rid != _run_id:
					return
			if res < 0:
				res = _pick_discard(ME)
			drawn_tile = -1
			selected_index = -1
			_play_tile(ME, res)
			await _sleep(DISCARD_FLIGHT + DISCARD_HOLD)
			if rid != _run_id:
				return
			# 两位闲家依次判断接胡 / 碰牌
			for s in [OPP, OPP2]:
				var w_ai: Variant = _win_with(s, res)
				if w_ai != null:
					_end_win(w_ai, s, false)
					return
			var peng_seat := -1
			for s in [OPP, OPP2]:
				if hands[s].count(res) >= 2 and randf() < 0.75:
					peng_seat = s
					break
			if peng_seat >= 0:
				_claim_meld(peng_seat, [res, res])
				await _sleep(0.52)
				if rid != _run_id:
					return
				seat = peng_seat
				need_draw = false
				skip_hu = true
				continue
			seat = OPP
			need_draw = true
			continue
		# 闲家回合（未央 / 阿杰）
		var nm: String = names[seat]
		if need_draw:
			var d3 := _draw_to(seat)
			if d3 < 0:
				_end_draw()
				return
			_push_focus(d3, nm + " 摸牌", seat)
			turn_remaining = 15.0
			_turn_ticking = true
			changed.emit()
			await _sleep(AI_THINK)
			if rid != _run_id:
				return
			_turn_ticking = false
		var ai_win: Variant = null
		if not skip_hu:
			ai_win = _win_for(seat)
		skip_hu = false
		if ai_win != null:
			_end_win(ai_win, seat, true)
			return
		var dd := _pick_discard(seat)
		_play_tile(seat, dd)
		await _sleep(AI_DISCARD_FLIGHT + DISCARD_HOLD)
		if rid != _run_id:
			return
		var other: int = 3 - seat  # 另一位闲家（两闲家座位 1 + 2 = 3）
		var other_ai_hu: Variant = _win_with(other, dd)
		var my_hu: Variant = _win_with(ME, dd)
		if other_ai_hu != null and my_hu == null:
			_end_win(other_ai_hu, other, false)
			return
		var choice := await _await_claim(dd, seat)
		if rid != _run_id:
			return
		if choice == "hu":
			if my_hu != null:
				_end_win(my_hu, ME, false)
				return
		elif choice == "peng" or choice == "chi":
			var pair = [dd, dd] if choice == "peng" else chi_pair(dd)
			if pair != null:
				_claim_meld(ME, pair)
				await _sleep(0.42)
				if rid != _run_id:
					return
				seat = ME
				need_draw = false
				skip_hu = true
				continue
		# 本家过牌后，另一位闲家仍可接胡或碰牌
		if other_ai_hu != null:
			_end_win(other_ai_hu, other, false)
			return
		if hands[other].count(dd) >= 2 and randf() < 0.75:
			_claim_meld(other, [dd, dd])
			await _sleep(0.52)
			if rid != _run_id:
				return
			seat = other
			need_draw = false
			skip_hu = true
			continue
		seat = _next_seat(seat)
		need_draw = true
