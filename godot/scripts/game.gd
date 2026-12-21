class_name SdrGame
extends Node
## 三人「上大人」对局引擎：本家（庄，玩家） vs 两位闲家（未央、阿杰，AI）。
## 规则沿用：6 组 + 2 口胡牌，庄 12 胡 / 闲 11 胡起胡，荤克 +6 胡、荤原句 +3 胡；
## 拆开成型组或有吃碰不选而过牌时二次确认，防误操作。

signal changed
signal discard_made(value: int)
signal claim_made(choice: String)
signal deal_made(seat: int, tile: int)

const TURN_TIME := 20.0
const CLAIM_TIME := 15.0
const AI_THINK := 0.85
const AI_ACTION := 0.45
const DEAL_INTERVAL := 0.032

const ME := Rules.ME
const OPP := Rules.OPP
const OPP2 := Rules.OPP2

var names := ["洋洋", "未央", "阿杰"]
var ids := ["603331", "402585", "318702"]
var hands: Array = [[], [], []]
var melds: Array = [[], [], []]
var rivers: Array = [[], [], []]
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
var events: Array = []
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
			_turn_ticking = false
			discard_made.emit(-3)
	if _claim_ticking:
		claim_remaining = max(0.0, claim_remaining - delta)
		changed.emit()
		if claim_remaining <= 0.0:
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
	rivers = [[], [], []]
	wall = wall_tiles.size()
	focus = null
	pending_claim = null
	selected_index = -1
	confirm = null
	result = null
	drawn_tile = -1
	events = ["牌局开始，庄家洋洋先出牌"]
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
	for i in 64:
		if rid != _run_id or not running:
			return
		var seat: int = i % 3
		var t: int = wall_tiles.pop_back()
		wall = wall_tiles.size()
		hands[seat].append(t)
		hands[seat].sort()
		deal_made.emit(seat, t)
		changed.emit()
		await _sleep(DEAL_INTERVAL)


func next_game() -> void:
	game_no = game_no % Rules.GAMES_PER_ROOM + 1
	start()


func stop_to_ready() -> void:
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
	events.append("%s「%s」" % [label, Rules.char_of(tile)])
	if events.size() > 30:
		events.pop_front()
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


func _ai_discard(seat: int) -> int:
	var t := _pick_discard(seat)
	hands[seat].erase(t)
	return t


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
			"action": _do_confirm_discard.bind(tile),
		}
		changed.emit()
	else:
		_emit_discard(tile)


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


func _emit_discard(tile: int) -> void:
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
			if must_peng:
				reason = "你有对子「%s」「%s」可碰，有对不碰" % [t, t]
			else:
				reason = "你有「%s」可吃成原句，有口不抵" % t
			confirm = {
				"title": "确认过牌？",
				"body": "%s，确定要过牌吗？" % reason,
				"confirm_label": "仍要过",
				"cancel_label": "取消，换一张",
				"action": _do_confirm_pass,
			}
			changed.emit()
			return
	_claim_ticking = false
	claim_made.emit(choice)


func _do_confirm_discard(tile: int) -> void:
	confirm = null
	_emit_discard(tile)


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
		var c := Rules.char_of(w.tile)
		if "hu" in w.options:
			return "可胡「%s」！" % c
		var from_name: String = names[int(w.from)]
		if "peng" in w.options:
			return "%s打出「%s」，可碰" % [from_name, c]
		if "chi" in w.options:
			return "%s打出「%s」，可吃成原句" % [from_name, c]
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
	events.append("%s %s胡牌，胡息 %d" % [names[seat], "自摸" if self_draw else "接胡", hu])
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
	events.append("流局，牌墩已摸完")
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
			hands[ME].erase(res)
			rivers[ME].append(res)
			_push_focus(res, "我 打出", ME)
			await _sleep(0.36)
			if rid != _run_id:
				return
			# 两位闲家依次判断接胡 / 碰牌
			for s in [OPP, OPP2]:
				var w_ai: Variant = _win_with(s, res)
				if w_ai != null:
					rivers[ME].pop_back()
					_end_win(w_ai, s, false)
					return
			var peng_seat := -1
			for s in [OPP, OPP2]:
				if hands[s].count(res) >= 2 and randf() < 0.75:
					peng_seat = s
					break
			if peng_seat >= 0:
				rivers[ME].pop_back()
				hands[peng_seat].erase(res)
				hands[peng_seat].erase(res)
				melds[peng_seat].append({"type": Rules.MELD_PENG, "tiles": [res, res, res]})
				_push_focus(res, names[peng_seat] + " 碰", peng_seat)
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
		var dd := _ai_discard(seat)
		rivers[seat].append(dd)
		_push_focus(dd, nm + " 打出", seat)
		await _sleep(AI_ACTION)
		if rid != _run_id:
			return
		var other: int = 3 - seat  # 另一位闲家（两闲家座位 1 + 2 = 3）
		var other_ai_hu: Variant = _win_with(other, dd)
		var my_hu: Variant = _win_with(ME, dd)
		if other_ai_hu != null and my_hu == null:
			rivers[seat].pop_back()
			_end_win(other_ai_hu, other, false)
			return
		var choice := await _await_claim(dd, seat)
		if rid != _run_id:
			return
		if choice == "hu":
			if my_hu != null:
				rivers[seat].pop_back()
				_end_win(my_hu, ME, false)
				return
		elif choice == "peng":
			rivers[seat].pop_back()
			hands[ME].erase(dd)
			hands[ME].erase(dd)
			melds[ME].append({"type": Rules.MELD_PENG, "tiles": [dd, dd, dd]})
			_push_focus(dd, "我 碰", ME)
			await _sleep(0.42)
			if rid != _run_id:
				return
			seat = ME
			need_draw = false
			skip_hu = true
			continue
		elif choice == "chi":
			var pair = chi_pair(dd)
			if pair != null:
				rivers[seat].pop_back()
				hands[ME].erase(pair[0])
				hands[ME].erase(pair[1])
				var mt: Array = [pair[0], pair[1], dd]
				mt.sort()
				melds[ME].append({"type": Rules.MELD_SEQ, "tiles": mt})
				_push_focus(dd, "我 吃", ME)
				await _sleep(0.42)
				if rid != _run_id:
					return
				seat = ME
				need_draw = false
				skip_hu = true
				continue
		# 本家过牌后，另一位闲家仍可接胡或碰牌
		if other_ai_hu != null:
			rivers[seat].pop_back()
			_end_win(other_ai_hu, other, false)
			return
		if hands[other].count(dd) >= 2 and randf() < 0.75:
			rivers[seat].pop_back()
			hands[other].erase(dd)
			hands[other].erase(dd)
			melds[other].append({"type": Rules.MELD_PENG, "tiles": [dd, dd, dd]})
			_push_focus(dd, names[other] + " 碰", other)
			await _sleep(0.52)
			if rid != _run_id:
				return
			seat = other
			need_draw = false
			skip_hu = true
			continue
		seat = _next_seat(seat)
		need_draw = true
