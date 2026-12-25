extends TableDraw
## 牌桌主界面：准备/对局/结算，全自绘 UI 与点击命中。

var game: SdrGame
var screen := "ready"
var hide_result := false
var _hot: Array = []
var _show_counts := true
var _show_settings := false
var _show_rules := false
var _vibrate := true
var _rules_from_settings := false
var _opening_t := 0.0
var _action_t := 0.0
var _self_available := false
var _time := 0.0
var _focus_seq_seen := -1
var _focus_t := -99.0
var _result_seq_seen := 0
var _claim_seq_seen := 0
var _toast := ""
var _toast_t := -99.0
var _demo_mode := ""
var _deal_active := false
var _fly_target: Variant = null
var _deal_flys: Array = []
var _deal_targets: Dictionary = {}
var _hand_cache: Dictionary = {}
var _discard_origin := Rect2()
var _fx: Variant = null

const BOOK_INK := Color("33261c")
const BOOK_MUTED := Color("755b40")
const BOOK_LINE := Color("996d3e89")
const TABLE_RECT := Rect2(134, 596, 154, 50)
const SHARE_RECT := Rect2(304, 596, 110, 50)
const NEXT_RECT := Rect2(898, 591, 244, 60)
const START_RECT := Rect2(484, 508, 312, 78)
const RULES_RECT := Rect2(547, 604, 186, 58)
const OPENING_DURATION := 0.46
const DEAL_CARD_FLY := 0.16
const DRAW_FLY := 0.28
const DISCARD_FLY := 0.26
const CLAIM_FLY := 0.34
const CENTER_RECT := Rect2(602, 240, 76, 106)
const AVATAR_RECT := Rect2(1202, 66, 54, 54)
const AVATAR2_RECT := Rect2(24, 66, 54, 54)
const COUNTS_TOGGLE := Rect2(1092, 10, 100, 40)
const COUNTS_PANEL := Rect2(1046, 356, 218, 325)
const COUNT_CELL := Vector2(66, 34)
const SETTINGS_RECT := Rect2(1200, 10, 64, 40)
const DISCARD_LINE_Y := 300.0

var _hand_cols: Array = []
var _hand_slots: Array = []
var _hand_col_rects: Array = []
var _press: Variant = null
var _drag: Variant = null


func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	game = SdrGame.new()
	add_child(game)
	game.changed.connect(_on_changed)
	game.discard_committed.connect(_on_discard_committed)
	game.deal_made.connect(_on_deal_made)
	set_process(true)
	_handle_cmdline()


func _on_changed() -> void:
	if game.can_self_hu and not _self_available:
		_action_t = _time
	_self_available = game.can_self_hu
	if game.pending_claim != null and game.claim_seq != _claim_seq_seen:
		_claim_seq_seen = game.claim_seq
		_action_t = _time
		if _vibrate:
			Input.vibrate_handheld(18)
	if game.result != null and game.result_seq != _result_seq_seen:
		_result_seq_seen = game.result_seq
		_deal_active = false
		_show_settings = false
		_show_rules = false
		hide_result = false
		if _vibrate:
			Input.vibrate_handheld(60)
	queue_redraw()


# 同字牌可能已被手动分到不同列。只在确认出牌后移除实际点击的那一张。
func _on_discard_committed(index: int) -> void:
	for slot in _hand_slots:
		if slot.index != index:
			continue
		_discard_origin = slot.rect
		var col: Array = _hand_cols[slot.col]
		col.remove_at(slot.row)
		if col.is_empty():
			_hand_cols.remove_at(slot.col)
		return


func _on_deal_made(seat: int, tile: int) -> void:
	_deal_flys.append({"seat": seat, "tile": tile, "t0": _time})
	if _deal_flys.size() > 12:
		_deal_flys.pop_front()


func _process(delta: float) -> void:
	_time += delta
	if screen == "opening" and _time - _opening_t >= OPENING_DURATION:
		_begin_game()
	if screen != "table" or game == null or game.result != null or game.confirm != null or (game != null and not game.my_turn):
		if _drag != null or _press != null:
			_drag = null
			_press = null
	if game != null and game.focus != null and game.focus.seq != _focus_seq_seen:
		_focus_seq_seen = game.focus.seq
		_focus_t = _time
		_build_fx()
	if game != null:
		_deal_active = game.dealing
	if _deal_flys.size() > 0:
		var keep: Array = []
		for f in _deal_flys:
			if _time - float(f.t0) < DEAL_CARD_FLY:
				keep.append(f)
		_deal_flys = keep
	queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			_on_pointer_down(event.position)
		else:
			_on_pointer_up(event.position)
		accept_event()
	elif event is InputEventMouseMotion:
		_on_pointer_move(event.position)
		if _press != null or _drag != null:
			accept_event()


func _can_drag_hand() -> bool:
	return (screen == "table" and game != null and game.my_turn and game.result == null
		and not hide_result and game.confirm == null and game.pending_claim == null
		and not game.can_self_hu and not _deal_active and not game.dealing
		and not _show_settings and not _show_rules)


func _hand_slot_at(pos: Vector2) -> Dictionary:
	for i in range(_hand_slots.size() - 1, -1, -1):
		var s: Dictionary = _hand_slots[i]
		var r: Rect2 = s.rect
		if r.grow(4.0).has_point(pos):
			return s
	return {}


func _on_pointer_down(pos: Vector2) -> void:
	_press = null
	if _drag != null:
		return
	if _can_drag_hand():
		var slot := _hand_slot_at(pos)
		if not slot.is_empty():
			_press = {"pos": pos, "slot": slot}
			return
	_handle_tap(pos)


func _on_pointer_move(pos: Vector2) -> void:
	if _drag != null:
		_drag.pos = pos
		queue_redraw()
		return
	if _press != null and pos.distance_to(_press.pos) >= 6.0:
		var slot: Dictionary = _press.slot
		var rect: Rect2 = slot.rect
		_drag = {
			"tile": int(slot.tile),
			"col": int(slot.col),
			"row": int(slot.row),
			"index": int(slot.index),
			"grab": _press.pos - rect.position,
			"pos": pos,
		}
		game.selected_index = -1
		queue_redraw()


func _on_pointer_up(pos: Vector2) -> void:
	if _drag != null:
		_end_drag(pos)
		return
	if _press != null:
		_press = null
		_handle_tap(pos)


func _end_drag(pos: Vector2) -> void:
	if _drag == null:
		return
	var d: Dictionary = _drag
	var tile: int = int(d.tile)
	# 拖到虚线上方：出牌
	if pos.y < DISCARD_LINE_Y:
		_drag = null
		_press = null
		if _can_drag_hand():
			var idx: int = d.index
			if idx >= 0:
				game.selected_index = -1
				game.request_discard(idx)
		queue_redraw()
		return
	if not _can_drag_hand():
		_drag = null
		_press = null
		queue_redraw()
		return
	var target: int = _drop_col_at(pos)
	if target < 0:
		_drag = null
		_press = null
		queue_redraw()
		return
	var from_col: int = int(d.col)
	var from_row: int = int(d.row)
	var src: Array = _hand_cols[from_col]
	var take_at: int = from_row if (from_row >= 0 and from_row < src.size() and int(src[from_row]) == tile) else src.rfind(tile)
	if take_at >= 0:
		src.remove_at(take_at)
	if src.is_empty():
		_hand_cols.remove_at(from_col)
		if target > from_col:
			target -= 1
	_drag = null
	_press = null
	var dst: Array = _hand_cols[target]
	dst.append(tile)
	# 凑成原句后按字序降序排列（与自动分组一致：大字在上）
	var sorted: Array = dst.duplicate()
	sorted.sort()
	sorted.reverse()
	_hand_cols[target] = sorted
	game.selected_index = -1
	queue_redraw()


## 目标列必须能通过放入这张牌凑成一句完整原句（同轮三个不同字）。
func _col_forms_sentence(ci: int, tile: int) -> bool:
	if ci < 0 or ci >= _hand_cols.size():
		return false
	var col: Array = _hand_cols[ci]
	if col.size() >= 4:
		return false
	var base: int = Rules.round_of(tile) * 3
	var others: Array = []
	for k in 3:
		if base + k != tile:
			others.append(base + k)
	if col.has(base) and col.has(base + 1) and col.has(base + 2):
		return false
	return col.has(others[0]) and col.has(others[1])


func _drop_col_at(pos: Vector2) -> int:
	if _drag == null:
		return -1
	var tile: int = int(_drag.tile)
	var from_col: int = int(_drag.col)
	var best: int = -1
	var best_d := 1e9
	for ci in _hand_cols.size():
		if ci == from_col or ci >= _hand_col_rects.size() or not _col_forms_sentence(ci, tile):
			continue
		var r: Rect2 = _hand_col_rects[ci]
		if pos.y < r.position.y - 30.0 or pos.y > r.end.y + 24.0:
			continue
		var dx: float = abs(pos.x - r.get_center().x)
		if dx <= r.size.x * 0.5 + 14.0 and dx < best_d:
			best = ci
			best_d = dx
	return best


func _handle_tap(pos: Vector2) -> void:
	for i in range(_hot.size() - 1, -1, -1):
		var h = _hot[i]
		if h.rect.has_point(pos):
			if h.fn.is_valid():
				h.fn.call()
			return


func _add_hot(rect: Rect2, fn: Callable) -> void:
	_hot.append({"rect": rect, "fn": fn})


func _toast_msg(msg: String) -> void:
	_toast = msg
	_toast_t = _time


func _draw() -> void:
	_hot.clear()
	var in_game := screen == "table"
	var t := clampf((_time - _opening_t) / OPENING_DURATION, 0, 1) if screen == "opening" else 0.0
	draw_scene(0.0 if in_game else 1.0 - smoothstep(0, 1, t))
	if in_game:
		_draw_topbar()
		_draw_tray_and_focus()
		_draw_player(Rules.ME, Rect2(24, 646, 54, 54), Color("a04a2c"))
		_draw_player(Rules.OPP, AVATAR_RECT, Color("435369"))
		_draw_player(Rules.OPP2, AVATAR2_RECT, Color("386858"))
		_draw_seat_melds(Rules.ME)
		_draw_seat_melds(Rules.OPP)
		_draw_seat_melds(Rules.OPP2)
		if _show_counts and not game.dealing and (game.result == null or hide_result):
			_draw_counts()
		_draw_hint()
		_draw_hand()
		_draw_flying_tile()
		_draw_action_fx()
		_draw_drag_fx()
	else:
		_draw_ready(t)
		if screen == "opening":
			return
	_draw_side_buttons()
	if in_game and game.result == null:
		_draw_actions()
	if in_game and _deal_active and game.result == null:
		_draw_deal_cards()
	if game.confirm != null:
		_draw_confirm()
	if _show_settings:
		_draw_settings()
	if _show_rules:
		_draw_rules()
	if in_game and game.result != null:
		if hide_result:
			var r := Rect2(552, 208, 176, 40)
			rrect(r, Color(0.95, 0.78, 0.35, 0.92), 20, Color(1, 1, 1, 0.5), 1)
			txt_c("查看结算", 640, 235, 17, Color("2a1c08"))
			_add_hot(r, func(): hide_result = false)
		else:
			_draw_result()
	if _toast != "" and _time - _toast_t < 2.2:
		var a: float = clamp(1.0 - (_time - _toast_t - 1.6) / 0.6, 0.0, 1.0)
		rrect(Rect2(520, 670, 240, 34), Color(0.05, 0.1, 0.2, 0.85 * a), 17)
		txt_c(_toast, 640, 693, 14, Color(1, 1, 1, a))


func _draw_topbar() -> void:
	rrect(Rect2(503, 12, 274, 36), PANEL, 18, TRIM, 1)
	txt_c("恩施绍胡  ·  练习场    第 %d / %d 局" % [game.game_no, Rules.GAMES_PER_ROOM], 640, 36, 17, C_CREAM)


func _is_draw_focus() -> bool:
	return game.focus != null and str(game.focus.label).ends_with("摸牌")


func _draw_fly_progress() -> float:
	if not _is_draw_focus():
		return 1.0
	return clamp((_time - _focus_t) / DRAW_FLY, 0.0, 1.0)


func _draw_tray_and_focus() -> void:
	var tray := draw_tray(game.wall)
	if game.focus != null and not hide_result:
		if _is_draw_focus() and game.focus.seat != Rules.ME:
			return
		var flying: bool = _is_draw_focus() and _draw_fly_progress() < 1.0
		var hide_for_fx: bool = _fx != null and (_fx.kind == "discard" or (_fx.kind == "claim" and _fx_progress() < 1.0))
		if not flying and not hide_for_fx:
			var age: float = _time - _focus_t
			var s: float = 1.0 + 0.16 * max(0.0, 1.0 - age * 3.5)
			var tw_ := 52.0 * s
			var th_ := 74.0 * s
			var rect := Rect2(640 - tw_ * 0.5, tray.position.y - th_ + 2, tw_, th_)
			draw_tile(rect, game.focus.tile)


func _draw_player(seat: int, av: Rect2, tint: Color) -> void:
	var right := seat == Rules.OPP
	var me := seat == Rules.ME
	var panel := Rect2(av.position.x - (98 if right else 8), av.position.y - 8, 160, 70)
	var active := not game.dealing and game.result == null and (
		(game.my_turn or game.pending_claim != null) if me else
		(game.current_seat == seat and game.pending_claim == null and game.turn_remaining > 0))
	rrect(panel, PANEL, 12, C_GOLD if active else TRIM, 2 if active else 1)
	rrect(av, tint, 8, TRIM, 1)
	var name_text: String = game.names[seat]
	txt_c(name_text.right(1) if seat == Rules.OPP2 else name_text.left(1), av.get_center().x, av.position.y + 39, 34, C_CREAM, BRUSH)
	var x := panel.position.x + (14 if right else 76)
	txt(name_text, x, panel.position.y + 29, 18, C_CREAM)
	if me:
		rrect(Rect2(x + 45, panel.position.y + 10, 23, 23), Color("ac3c26"), 5)
		txt_c("庄", x + 56, panel.position.y + 27, 15, C_CREAM)
	var hu: int = Rules.analyze(game.hands[seat], game.melds[seat]).hu
	txt("胡息", x, panel.position.y + 54, 14, C_CREAM)
	txt_c(str(hu), x + 54, panel.position.y + 55, 20, C_GOLD)
	if active and not game.can_self_hu and game.pending_claim == null and game.turn_remaining > 0:
		var cx := panel.position.x - 32 if right else panel.end.x + 32
		var cy := panel.get_center().y
		draw_circle(Vector2(cx, cy), 22, PANEL)
		txt_c(str(ceili(game.turn_remaining)), cx, cy + 8, 22, C_GOLD)


func _draw_side_buttons() -> void:
	rrect(SETTINGS_RECT, PANEL, 10, TRIM, 1)
	txt_c("设置", SETTINGS_RECT.get_center().x, 36, 16, C_CREAM)
	_add_hot(SETTINGS_RECT, func():
		if not _show_rules:
			_show_settings = not _show_settings)
	if screen != "table" or (game.result != null and not hide_result):
		return
	rrect(COUNTS_TOGGLE, PANEL, 10, TRIM, 1)
	txt_c("隐藏牌表" if _show_counts else "显示牌表", COUNTS_TOGGLE.get_center().x, 36, 16, C_CREAM)
	_add_hot(COUNTS_TOGGLE, func(): _show_counts = not _show_counts)


func _draw_seat_melds(seat: int) -> void:
	var ms: Array = game.melds[seat]
	for mi in ms.size():
		if _fx_hides_meld(seat, mi):
			continue
		var m = ms[mi]
		for i in 3:
			draw_tile(_meld_slot_rect(seat, mi, i), m.tiles[i])


func _count_rect(tile: int) -> Rect2:
	var cell := Vector2(tile % 3, Rules.round_of(tile))
	return Rect2(COUNTS_PANEL.position + Vector2(10, 42) + cell * COUNT_CELL, COUNT_CELL)


func _draw_counts() -> void:
	var counts := game.unseen_counts()
	var p := COUNTS_PANEL.position
	rrect(COUNTS_PANEL, PANEL, 12, TRIM, 1)
	txt("未见牌", p.x + 14, p.y + 28, 18, C_CREAM)
	txt_r("含对手手牌", COUNTS_PANEL.end.x - 14, p.y + 27, 14, Color("b6cfc4"))
	var grid := _count_rect(0).merge(_count_rect(counts.size() - 1))
	draw_rect(Rect2(grid.position - Vector2(0, 2), Vector2(grid.size.x, 1)), TRIM)
	for row in range(1, Rules.ROUNDS, 2):
		draw_rect(Rect2(_count_rect(row * 3).position, Vector2(grid.size.x, COUNT_CELL.y)), Color("f7e3ad0e"))
	for col in [1, 2]:
		draw_rect(Rect2(_count_rect(col).position, Vector2(1, grid.size.y)), Color("ddc99b36"))
	for tile in counts.size():
		var c := _count_rect(tile).get_center()
		var ink := Color("ffac91") if Rules.is_red(tile) else C_CREAM
		var exhausted := counts[tile] == 0
		var muted := Color("90a89e")
		txt_c(Rules.char_of(tile), c.x - 12, c.y + 7, 21, muted if exhausted else ink, BRUSH)
		txt_c(str(counts[tile]), c.x + 14, c.y + 7, 20, muted if exhausted else C_GOLD)


func _draw_hint() -> void:
	if _deal_active or _drag != null:
		return
	var text := game.hint_text()
	if text != "" and game.result == null:
		var w := tw(text, 18) + 36.0
		rrect(Rect2(640 - w * 0.5, 194, w, 32), PANEL, 16, TRIM, 1)
		txt_c(text, 640, 217, 18, C_CREAM)


func _hand_col_count(tile: int) -> int:
	var c := 0
	for col in _hand_cols:
		for t in col:
			if int(t) == tile:
				c += 1
	return c


func _sync_hand_cols() -> void:
	var hand: Array = game.hands[Rules.ME]
	if _hand_cols.is_empty() and hand.size() > 0:
		_hand_cols = Rules.build_hand_columns(hand)
		return
	var wanted: Dictionary = {}
	for t in hand:
		wanted[int(t)] = int(wanted.get(int(t), 0)) + 1
	# 先移除已不在手里的牌（出牌 / 碰吃）
	for ci in range(_hand_cols.size() - 1, -1, -1):
		var col: Array = _hand_cols[ci]
		var ri: int = 0
		while ri < col.size():
			var t: int = int(col[ri])
			var extra: bool = _hand_col_count(t) > int(wanted.get(t, 0))
			if extra:
				col.remove_at(ri)
			else:
				ri += 1
		if col.is_empty():
			_hand_cols.remove_at(ci)
	# 再补入新摸到的牌：优先放进同轮且有空槽的列，否则另起一列
	for t in wanted.keys():
		var want_n: int = int(wanted[t])
		var have_n: int = _hand_col_count(int(t))
		while have_n < want_n:
			_append_tile_to_cols(int(t))
			have_n += 1


func _append_tile_to_cols(tile: int) -> void:
	var r: int = Rules.round_of(tile)
	for col in _hand_cols:
		if col.size() < 4 and Rules.round_of(int(col[col.size() - 1])) == r:
			col.append(tile)
			return
	_hand_cols.append([tile])


func _draw_hand() -> void:
	_fly_target = null
	_deal_targets = {}
	_hand_slots.clear()
	_hand_col_rects.clear()
	var hand: Array = game.hands[Rules.ME]
	if game.dealing:
		_hand_cols = []
	else:
		_sync_hand_cols()
	var cols: Array = Rules.build_hand_columns(hand) if (game.dealing or _hand_cols.is_empty()) else _hand_cols
	if cols.is_empty():
		_hand_cache = {}
		return
	var new_cache: Dictionary = {}
	var next_index: Dictionary = {}
	# 仍在飞行途中的发牌先不在手里显示，落位后再逐张出现
	var deal_skip: Dictionary = {}
	for f in _deal_flys:
		if int(f.seat) == Rules.ME:
			var ft: int = int(f.tile)
			deal_skip[ft] = int(deal_skip.get(ft, 0)) + 1
	var draw_flying: bool = _is_draw_focus() and _draw_fly_progress() < 1.0
	var n: int = cols.size()
	var tile_w := 60.0
	var tile_h := 84.0
	var row_step := 77.0
	var bottom := 680.0
	var top_y: float = bottom - tile_h - 3.0 * row_step
	var avail := 780.0
	var step := 66.0
	if n > 1:
		step = min(66.0, (avail - tile_w) / float(n - 1))
	step = max(step, 34.0)
	var total_w: float = tile_w + step * float(n - 1)
	var x0: float = 640.0 - total_w * 0.5
	x0 = max(x0, 176.0)
	for ci in n:
		var col: Array = cols[ci]
		var k: int = col.size()
		var x: float = x0 + ci * step
		_hand_col_rects.append(Rect2(x, top_y, tile_w, tile_h + 3.0 * row_step))
		for ri in k:
			var tile: int = col[ri]
			var from_bottom: int = k - 1 - ri
			var y: float = bottom - tile_h - from_bottom * row_step
			if not new_cache.has(tile):
				new_cache[tile] = []
			new_cache[tile].append(Rect2(x, y, tile_w, tile_h))

			# 按出现次序逐一匹配手牌下标，跨列的同字牌也各有自己的点击目标。
			var idx := hand.find(tile, next_index.get(tile, 0))
			next_index[tile] = idx + 1
			var sel: bool = idx == game.selected_index and game.my_turn
			if sel:
				y -= 12.0
			if deal_skip.has(tile) and int(deal_skip[tile]) > 0:
				deal_skip[tile] = int(deal_skip[tile]) - 1
				if not _deal_targets.has(tile):
					_deal_targets[tile] = []
				_deal_targets[tile].append(Rect2(x, y, tile_w, tile_h))
				continue
			var drawn := tile == game.drawn_tile and idx == hand.rfind(tile)
			if drawn and draw_flying:
				_fly_target = Rect2(x, y, tile_w, tile_h)
				continue
			_hand_slots.append({"tile": tile, "rect": Rect2(x, y, tile_w, tile_h), "col": ci, "row": ri, "index": idx})
			if _drag != null and int(_drag.col) == ci and int(_drag.row) == ri:
				rrect(Rect2(x, y, tile_w, tile_h), Color(1, 1, 1, 0.06), 9, Color(1, 1, 1, 0.34), 1)
				continue
			draw_tile(Rect2(x, y, tile_w, tile_h), tile, sel, drawn)
			if game.my_turn and not game.can_self_hu:
				_add_hot(Rect2(x, y - 6.0, tile_w, tile_h + 12.0), game.tap_card.bind(idx))
	_hand_cache = new_cache


func _draw_curve_arrow(from: Vector2, to: Vector2, col: Color) -> void:
	var mid := Vector2(from.x + 28.0, (from.y + to.y) * 0.5)
	var pts := PackedVector2Array()
	for i in 13:
		var t: float = float(i) / 12.0
		var a: Vector2 = from.lerp(mid, t)
		var b: Vector2 = mid.lerp(to, t)
		pts.append(a.lerp(b, t))
	draw_polyline(pts, col, 3.0, true)
	var last: Vector2 = pts[pts.size() - 1]
	var prev: Vector2 = pts[pts.size() - 2]
	var dir: Vector2 = (last - prev).normalized()
	var nrm := Vector2(-dir.y, dir.x)
	draw_colored_polygon(PackedVector2Array([last + dir * 5.0, last - dir * 14.0 + nrm * 8.0, last - dir * 14.0 - nrm * 8.0]), col)


func _draw_drag_fx() -> void:
	if _drag == null:
		return
	var pos: Vector2 = _drag.pos
	var above: bool = pos.y < DISCARD_LINE_Y
	# 出牌虚线
	var line_col: Color = Color(1.0, 0.86, 0.45, 0.95) if above else Color(1, 1, 1, 0.82)
	var dx := 244.0
	while dx < 1036.0:
		draw_line(Vector2(dx, DISCARD_LINE_Y), Vector2(min(dx + 9.0, 1036.0), DISCARD_LINE_Y), line_col, 2.0, true)
		dx += 17.0
	var tip: String = "松手出牌" if above else "划出虚线出牌"
	txt_outline_c(tip, 923, DISCARD_LINE_Y - 16.0, 17, line_col if above else C_CREAM, Color(0.03, 0.08, 0.18, 0.88))
	_draw_curve_arrow(Vector2(993, DISCARD_LINE_Y + 68.0), Vector2(993, DISCARD_LINE_Y - 36.0), line_col)
	if not above:
		txt_outline_c("拖到虚线下方：放入能凑成原句的列", 640, DISCARD_LINE_Y + 26.0, 14, Color(1, 1, 1, 0.82), Color(0.03, 0.08, 0.18, 0.82))
		var hover: int = _drop_col_at(pos)
		var tile_id: int = int(_drag.tile)
		var from_col: int = int(_drag.col)
		var any_valid: bool = false
		for ci in _hand_cols.size():
			if ci == from_col or ci >= _hand_col_rects.size() or not _col_forms_sentence(ci, tile_id):
				continue
			any_valid = true
			var rr: Rect2 = _hand_col_rects[ci]
			if ci == hover:
				rrect(rr.grow(4.0), Color(1.0, 0.86, 0.45, 0.2), 12, Color(1.0, 0.86, 0.45, 0.95), 2)
				rrect(Rect2(rr.position.x, rr.position.y, 60.0, 84.0), Color(1.0, 0.86, 0.45, 0.16), 9, Color(1.0, 0.86, 0.45, 0.8), 1)
			else:
				rrect(rr.grow(4.0), Color(1, 1, 1, 0.05), 12, Color(0.75, 0.95, 0.8, 0.5), 1)
		if not any_valid:
			txt_outline_c("当前没有可凑成原句的列", 640, DISCARD_LINE_Y + 58.0, 14, Color(1, 0.85, 0.7, 0.9), Color(0.03, 0.08, 0.18, 0.8))
	# 被拖起的牌
	var tile: int = int(_drag.tile)
	var tw := 60.0 * 1.08
	var th := 84.0 * 1.08
	var grab: Vector2 = _drag.grab
	var center: Vector2 = pos - grab + Vector2(30.0, 42.0)
	var r := Rect2(center - Vector2(tw, th) * 0.5, Vector2(tw, th))
	if above:
		rrect(r.grow(8.0), Color(1.0, 0.85, 0.48, 0.35), 14, C_GOLD, 2)
	draw_tile(r, tile, above, false)


func _draw_actions() -> void:
	if _deal_active or (game.pending_claim == null and not game.can_self_hu):
		return
	var self_draw := game.pending_claim == null
	var options: Array = ["self"] if self_draw else game.pending_claim.options
	var items := options.duplicate()
	items.append("pass")
	var remaining := game.turn_remaining if self_draw else game.claim_remaining
	var duration := SdrGame.TURN_TIME if self_draw else SdrGame.CLAIM_TIME
	var label := {"hu": "胡", "self": "自摸", "peng": "碰", "chi": "吃", "pass": "过"}
	var colors := {"hu": "ae301c", "self": "ae301c", "peng": "145253", "chi": "316444", "pass": "574735"}
	for i in items.size():
		var action: String = items[i]
		var c := Vector2(988 - (items.size() - 1 - i) * 82, 282)
		var accent := action in ["hu", "self"]
		var radius := 38.0 if accent else (30.0 if action == "pass" else 35.0)
		var t := clampf((_time - _action_t - i * 0.024) / 0.19, 0, 1)
		var scale_in := 1.0 + (1.0 - t) * 0.18 - sin(PI * t) * 0.11
		draw_coin(c, radius * scale_in, label[action], Color(colors[action]), accent)
		if action == "pass":
			var ratio := clampf(remaining / duration, 0, 1)
			var ink := C_GOLD if remaining > 3 else Color("ffae84")
			draw_arc(c, 36, -PI * 0.5, -PI * 0.5 + TAU * ratio, 60, ink, 3.0)
			txt_c("%d 秒" % ceili(remaining), c.x, c.y + 61, 16, ink)
		elif action in ["peng", "chi"]:
			var tile: int = game.pending_claim.tile
			var preview := Rules.char_of(tile).repeat(3) if action == "peng" else Rules.round_name(tile)
			txt_c(preview, c.x, c.y + 61, 17, C_CREAM)
		# 动画只改变绘制大小，触控区域和过牌按钮位置始终固定。
		var hit := Rect2(c - Vector2(39, 39), Vector2(78, 78))
		if self_draw:
			_add_hot(hit, game.declare_self_hu if action == "self" else game.skip_self_hu)
		else:
			_add_hot(hit, game.choose_claim.bind(action))


func _start_opening() -> void:
	screen = "opening"
	_opening_t = _time
	_hot.clear()


func _draw_ready(t: float) -> void:
	# 三张题字牌翻面后合到牌墩，翻转时保持卡面与字形同步。
	for i in [0, 2, 1]:
		var direction: int = i - 1
		var p := smoothstep(0.04 * i, 0.92 + 0.04 * i, t)
		var c := Vector2(640 + direction * 157, 256 + abs(direction) * 24)
		c = c.lerp(Vector2(640, 159), p)
		var zoom := lerpf(1.0, 0.19, p)
		var flip := cos(PI * p)
		draw_set_transform(c, direction * 0.19 * (1.0 - p), Vector2(maxf(0.015, absf(flip)), 1) * zoom)
		var rect := Rect2(-80, -112, 160, 224)
		if flip > 0:
			draw_tile(rect, i)
			if i == 2:
				rrect(Rect2(24, 69, 39, 24), C_INK_RED, 3)
				txt_c("恩施", 43, 87, 17, C_CREAM, BRUSH)
		else:
			draw_card_back(rect)
	draw_set_transform(Vector2.ZERO)
	if screen == "opening":
		return
	for x in [424, 765]:
		rrect(Rect2(x, 462, 91, 1), TRIM, 0)
	txt_c("恩施绍胡  ·  三人练习", 640, 470, 22, C_CREAM)
	draw_lacquer_button(START_RECT, "开始对局", 36)
	_add_hot(START_RECT, _start_opening)
	txt_c("玩法说明", 640, 638, 20, C_CREAM)
	rrect(Rect2(598, 648, 84, 1), TRIM, 0)
	_add_hot(RULES_RECT, func():
		_rules_from_settings = false
		_show_rules = true)


func _draw_confirm() -> void:
	_hot.clear()
	var c = game.confirm
	draw_rect(Rect2(0, 0, 1280, 720), Color(0, 0, 0, 0.48))
	rrect(Rect2(370, 210, 540, 286), Color("102a26"), 16, C_GOLD_DEEP, 2)
	rrect(Rect2(370, 210, 540, 54), Color("1c4039"), 16)
	txt_c(c.title, 640, 245, 21, C_CREAM)
	draw_multiline_string(UI, Vector2(406, 300), c.body, HORIZONTAL_ALIGNMENT_LEFT, 468, 15, -1, Color(0.93, 0.9, 0.83))
	var b1 := Rect2(408, 424, 218, 48)
	rrect(b1, Color(1, 1, 1, 0.08), 24, Color(1, 1, 1, 0.35), 1)
	txt_c(c.cancel_label, 517, 454, 16, C_CREAM)
	_add_hot(b1, func(): game.cancel_confirm())
	var b2 := Rect2(654, 424, 218, 48)
	rrect(b2, Color("ffd447"), 24)
	txt_c(c.confirm_label, 763, 454, 17, Color("2a1c08"))
	_add_hot(b2, func(): game.resolve_confirm())


func _row_toggle(label: String, y: float, on: bool, fn: Callable) -> void:
	txt(label, 468, y + 5, 16, C_CREAM)
	var sw := Rect2(770, y - 15, 54, 28)
	rrect(sw, Color("ffd447") if on else Color(1, 1, 1, 0.16), 14)
	draw_circle(Vector2(770 + (40.0 if on else 14.0), y - 1), 10, Color("fbf7ee"))
	_add_hot(Rect2(468, y - 22, 370, 44), fn)


func _draw_settings() -> void:
	_hot.clear()
	draw_rect(Rect2(0, 0, 1280, 720), Color(0, 0, 0, 0.45))
	rrect(Rect2(420, 140, 440, 446), Color("102a26"), 16, C_GOLD_DEEP, 2)
	rrect(Rect2(420, 140, 440, 54), Color("1c4039"), 16)
	txt_c("设置", 640, 175, 21, C_CREAM)
	_row_toggle("振动反馈", 224, _vibrate, func(): _vibrate = not _vibrate)
	_row_toggle("红字角标（色弱友好）", 280, _colorblind, func(): _colorblind = not _colorblind)
	var b1 := Rect2(470, 334, 340, 46)
	rrect(b1, Color(1, 1, 1, 0.08), 23, Color(1, 1, 1, 0.32), 1)
	txt_c("规则速查", 640, 363, 16, C_CREAM)
	_add_hot(b1, func():
		_show_settings = false
		_rules_from_settings = true
		_show_rules = true)
	if screen == "table":
		var b2 := Rect2(470, 392, 340, 46)
		rrect(b2, Color(1, 1, 1, 0.08), 23, Color(1, 1, 1, 0.32), 1)
		txt_c("返回准备界面", 640, 421, 16, C_CREAM)
		_add_hot(b2, func():
			_show_settings = false
			_deal_active = false
			screen = "ready"
			game.stop_to_ready())
	var b3 := Rect2(470, 450 if screen == "table" else 392, 340, 46)
	rrect(b3, Color("ffd447"), 23)
	txt_c("关闭", 640, b3.position.y + 29, 17, Color("2a1c08"))
	_add_hot(b3, func(): _show_settings = false)
	txt_c("上大人 · Godot 版 v1.0", 640, 552, 12, Color(1, 1, 1, 0.4))


func _draw_rules() -> void:
	_hot.clear()
	draw_rect(Rect2(0, 0, 1280, 720), Color(0, 0, 0, 0.5))
	rrect(Rect2(240, 46, 800, 628), Color("102a26"), 16, C_GOLD_DEEP, 2)
	rrect(Rect2(240, 46, 800, 54), Color("1c4039"), 16)
	txt_c("规则速查 · 恩施上大人", 640, 81, 21, C_CREAM)
	var body := "· 牌张：24 字「上大人孔乙己化三千七十士尔小生八九子佳作仁可知礼」各 4 张，共 96 张。\n" \
		+ "· 对局：三人局。本家（庄）持 22 张先出牌，两位闲家各持 21 张；轮流摸一张、打一张。\n" \
		+ "· 胡牌：凑齐 6 组 + 2 口。组 = 原句（同轮三字，如「上大人」）或克（同字三张）；口 = 对子。\n" \
		+ "· 胡息：荤牌（上大人 / 孔乙己 / 化三千）的克 +6 胡、原句 +3 胡；其余组与口不加胡。\n" \
		+ "· 起胡：庄家 12 胡起胡，闲家 11 胡起胡。胡息同时就是结算总分。\n" \
		+ "· 吃碰：可碰任一对手打出的牌（手中有对子），吃只能吃上家阿杰打出的牌（补齐同轮原句）；碰吃后需打出一张，当轮不可胡。\n" \
		+ "· 防误：拆开已成型原句或克、或有吃碰不选而过牌时，会弹窗二次确认。\n" \
		+ "· 操作：按住手牌向上拖过虚线松手即可出牌；拖到虚线下方可把牌放入能凑成原句的列（如把「人」放到有「上大人」中另两张的列，每列最多 4 张）；也可点选后再次点击打出。新摸的牌左上角有红点标记。\n" \
		+ "· 计时：己方出牌 20 秒、吃碰胡确认 15 秒，超时自动处理。"
	draw_multiline_string(UI, Vector2(282, 140), body, HORIZONTAL_ALIGNMENT_LEFT, 716, 15, -1, Color(0.94, 0.91, 0.84))
	var rounds := Rules.ROUND_NAMES
	for i in 8:
		var x := 300.0 + i * 86.0
		var r := Rect2(x, 566, 44, 38)
		rrect(r, Color(1, 1, 1, 0.08), 8, Color(1, 1, 1, 0.22), 1)
		txt_c(rounds[i], x + 22, 591, 17, Color("ffd447"), BRUSH)
		if i < 3:
			txt_c("荤", x + 22, 620, 11, Color("ff9d7a"))
	var b := Rect2(540, 616, 200, 44)
	rrect(b, Color("ffd447"), 22)
	txt_c("知道了", 640, 645, 17, Color("2a1c08"))
	_add_hot(b, func():
		_show_rules = false
		_show_settings = _rules_from_settings)


func _result_columns(seat: int) -> Array:
	var res = game.result
	var out: Array = []
	if not res.draw and seat == res.winner_seat and res.win != null:
		var gs: Array = res.win.groups.duplicate()
		gs.sort_custom(func(a, b): return int(a.tiles[0]) < int(b.tiles[0]))
		for g in gs:
			var tiles: Array = g.tiles.duplicate()
			tiles.sort()
			tiles.reverse()
			var hu := Rules.group_hu(g)
			out.append({"tiles": tiles, "hu": hu})
		var ps: Array = res.win.pairs.duplicate()
		ps.sort_custom(func(a, b): return int(a[0]) < int(b[0]))
		for p in ps:
			out.append({"tiles": [p[0], p[0]], "hu": 0})
	else:
		var cols := Rules.build_hand_columns(game.hands[seat])
		for c in cols:
			out.append({"tiles": c, "hu": -1})
		for m in game.melds[seat]:
			var ts: Array = m.tiles.duplicate()
			ts.sort()
			ts.reverse()
			out.append({"tiles": ts, "hu": -1})
	return out


func _draw_winning_hand(columns: Array) -> void:
	for i in columns.size():
		var col: Dictionary = columns[i]
		var x := 170 + i * 86
		var tiles: Array = col.tiles
		for j in tiles.size():
			draw_tile(Rect2(x - 20, 288 - (tiles.size() - j - 1) * 54, 40, 55), tiles[j])
		var kind := "口" if tiles.size() == 2 else ("克" if tiles[0] == tiles[1] else "原句")
		var label := "%s +%d" % [kind, col.hu] if col.hu > 0 else kind
		txt_c(label, x, 370, 16, C_INK_RED if col.hu else BOOK_MUTED)


func _draw_settlement_hand(seat: int, y: float) -> void:
	txt(game.names[seat], 134, y + 24, 22, BOOK_INK)
	var hu: int = Rules.analyze(game.hands[seat], game.melds[seat]).hu
	txt("%s · %d 胡" % ["庄" if seat == Rules.ME else "闲", hu], 134, y + 50, 15, BOOK_MUTED)
	var x := 226.0
	for col in _result_columns(seat):
		for tile in col.tiles:
			draw_tile(Rect2(x, y + 9, 22, 32), tile)
			x += 23
		x += 5


func _group_label(col: Dictionary) -> String:
	var tile: int = col.tiles[0]
	return Rules.char_of(tile).repeat(3) if col.tiles[1] == tile else Rules.round_name(tile)


func _draw_bill(columns: Array) -> void:
	var res = game.result
	txt("胡息明细", 886, 179, 24, BOOK_INK, BRUSH)
	rrect(Rect2(886, 194, 252, 1), BOOK_LINE, 0)
	if res.draw:
		txt("牌墩已摸完", 886, 246, 20, BOOK_INK)
		txt("无人胡牌，本局不计分", 886, 283, 17, BOOK_MUTED)
	else:
		var y := 230
		for col in columns:
			if col.hu == 0:
				continue
			txt(_group_label(col), 886, y, 20, BOOK_INK)
			txt_r("+%d 胡" % col.hu, 1138, y, 19, C_INK_RED)
			y += 34
		txt("%s起胡线   %d 胡" % ["庄家" if res.winner_seat == Rules.ME else "闲家", res.threshold], 886, 440, 17, BOOK_MUTED)
	rrect(Rect2(886, 461, 252, 1), BOOK_LINE, 0)
	txt("合计", 886, 507, 22, BOOK_INK)
	txt_r("%d 胡" % res.hu, 1138, 508, 32, C_INK_RED, BRUSH)


func _draw_result() -> void:
	_hot.clear()
	var res = game.result
	draw_rect(Rect2(0, 0, 1280, 720), Color("031511bc"))
	var page := Rect2(82, 48, 1116, 624)
	rrect(page.grow(9), Color("392116"), 9, TRIM, 2)
	draw_texture_rect(PAPER, page, false)
	rrect(page.grow(-11), Color.TRANSPARENT, 2, BOOK_LINE, 1)
	rrect(Rect2(108, 135, 1064, 2), BOOK_LINE, 0)
	rrect(Rect2(850, 156, 1, 392), BOOK_LINE, 0)
	rrect(Rect2(108, 569, 1064, 1), BOOK_LINE, 0)
	txt("第 %d / %d 局" % [game.game_no, Rules.GAMES_PER_ROOM], 136, 105, 18, BOOK_MUTED)
	var title := "流局" if res.draw else "%s  %s" % [res.winner_name, "自摸" if res.self_draw else "接胡"]
	txt_c(title, 640, 115, 43, BOOK_INK, BRUSH)
	if not res.draw:
		var won: bool = res.winner_seat == Rules.ME
		var ink := C_INK_RED if won else BOOK_MUTED
		draw_set_transform(Vector2(766, 97), -0.11)
		rrect(Rect2(-20, -20, 40, 40), Color.TRANSPARENT, 4, ink, 2)
		rrect(Rect2(-17, -17, 34, 34), Color.TRANSPARENT, 2, ink, 1)
		txt_c("胜" if won else "负", 0, 10, 28, ink, BRUSH)
		draw_set_transform(Vector2.ZERO)
	txt_r("我的得分", 1040, 105, 18, BOOK_MUTED)
	txt_r("%+d" % res.fan if res.fan else "0", 1140, 111, 34, C_INK_RED if res.fan > 0 else BOOK_INK)
	var cols: Array = [] if res.draw else _result_columns(res.winner_seat)
	if not res.draw:
		_draw_winning_hand(cols)
	_draw_bill(cols)
	var y := 170 if res.draw else 401
	for seat in Rules.SEATS:
		if seat == res.winner_seat:
			continue
		rrect(Rect2(134, y - 14, 678, 1), BOOK_LINE, 0)
		_draw_settlement_hand(seat, y)
		y += 133 if res.draw else 85
	for button in [TABLE_RECT, SHARE_RECT]:
		rrect(button, Color("fffbef82"), 8, BOOK_LINE, 1)
		txt_c("查看牌桌" if button == TABLE_RECT else "分享", button.get_center().x, 628, 20, BOOK_INK)
	_add_hot(TABLE_RECT, func():
		hide_result = true)
	_add_hot(SHARE_RECT, _share_result)
	draw_lacquer_button(NEXT_RECT, "下一局", 30)
	_add_hot(NEXT_RECT, func():
		game.game_no = game.game_no % Rules.GAMES_PER_ROOM + 1
		_begin_game())


func _fx_progress() -> float:
	if _fx == null:
		return 1.0
	var dur: float = DISCARD_FLY if str(_fx.kind) == "discard" else CLAIM_FLY
	return clamp((_time - _focus_t) / dur, 0.0, 1.0)


func _fx_hides_meld(seat: int, mi: int) -> bool:
	if _fx == null or str(_fx.kind) != "claim":
		return false
	return int(_fx.seat) == seat and int(_fx.mi) == mi and _fx_progress() < 1.0


func _meld_slot_rect(seat: int, mi: int, i: int) -> Rect2:
	var x := 16 + mi * 31
	var y := (516 if seat == Rules.ME else 138) + i * 40
	return Rect2(1280 - x - 28 if seat == Rules.OPP else x, y, 28, 38)


func _avatar_rect(seat: int) -> Rect2:
	return AVATAR_RECT if seat == Rules.OPP else AVATAR2_RECT


func _build_fx() -> void:
	_fx = null
	if game.focus == null:
		return
	var label: String = str(game.focus.label)
	var tile: int = int(game.focus.tile)
	var seat: int = int(game.focus.seat) if game.focus.has("seat") else Rules.ME
	if label.ends_with("打出"):
		var from_rect: Rect2
		if seat == Rules.ME:
			var arr: Array = _hand_cache.get(tile, [])
			if _discard_origin.has_area():
				from_rect = _discard_origin
				_discard_origin = Rect2()
			elif arr.size() > 0:
				from_rect = arr[arr.size() - 1]
			else:
				from_rect = Rect2(560, 600, 60, 84)
		else:
			from_rect = _avatar_rect(seat)
		_fx = {"kind": "discard", "tile": tile, "label": label, "seat": seat, "from": from_rect}
	elif label.ends_with("碰") or label.ends_with("吃"):
		var ms: Array = game.melds[seat]
		if ms.is_empty():
			return
		var mi: int = ms.size() - 1
		var tiles: Array = ms[mi].tiles
		var items: Array = []
		var used_claimed: bool = false
		var hand_used: Dictionary = {}
		for i in tiles.size():
			var t: int = int(tiles[i])
			var from_rect2: Rect2
			if not used_claimed and (t == tile or label.ends_with("碰")):
				used_claimed = true
				from_rect2 = CENTER_RECT
			elif seat == Rules.ME:
				var arr2: Array = _hand_cache.get(t, [])
				var cnt: int = int(hand_used.get(t, 0))
				if arr2.size() > cnt:
					from_rect2 = arr2[arr2.size() - 1 - cnt]
				else:
					from_rect2 = Rect2(560, 600, 60, 84)
				hand_used[t] = cnt + 1
			else:
				from_rect2 = _avatar_rect(seat)
			items.append({"tile": t, "from": from_rect2, "to": _meld_slot_rect(seat, mi, i)})
		_fx = {"kind": "claim", "seat": seat, "mi": mi, "items": items}


## 出牌/碰吃动画：出牌飞向画面中央并停留，碰吃时被叫的牌从中央、搭子从手牌/头像飞向新明牌位。
func _draw_action_fx() -> void:
	if _fx == null or game.result != null or hide_result:
		return
	var p := _fx_progress()
	var e: float = p * p * (3.0 - 2.0 * p)
	if str(_fx.kind) == "discard":
		var from_rect: Rect2 = _fx.from
		var tile: int = int(_fx.tile)
		if p < 1.0:
			var sz: Vector2 = from_rect.size.lerp(CENTER_RECT.size, e)
			var c: Vector2 = from_rect.get_center().lerp(CENTER_RECT.get_center(), e) + Vector2(0, -sin(PI * e) * 28.0)
			draw_tile(Rect2(c - sz * 0.5, sz), tile)
		else:
			var since: float = _time - _focus_t - DISCARD_FLY
			var hold: float = clamp(since / 0.14, 0.0, 1.0)
			var s: float = 1.0 + 0.10 * (1.0 - hold)
			var sz2: Vector2 = CENTER_RECT.size * s
			var r := Rect2(CENTER_RECT.get_center() - sz2 * 0.5, sz2)
			rrect(r.grow(6.0), Color(1, 0.85, 0.48, 0.45 * (1.0 - hold)), 14, C_GOLD, 2)
			draw_tile(r, tile)
	else:
		if p >= 1.0:
			return
		var elapsed: float = _time - _focus_t
		var items: Array = _fx.items
		for i in items.size():
			var delay: float = float(i) * 0.055
			var raw: float = (elapsed - delay) / 0.22
			if raw <= 0.0:
				continue
			var ip: float = clamp(raw, 0.0, 1.0)
			var ie: float = ip * ip * (3.0 - 2.0 * ip)
			var it: Dictionary = items[i]
			var to_rect: Rect2 = it.to
			var from_rect2: Rect2 = it.from
			var sz3: Vector2 = from_rect2.size.lerp(to_rect.size, ie)
			var c2: Vector2 = from_rect2.get_center().lerp(to_rect.get_center(), ie) + Vector2(0, -sin(PI * ie) * (16.0 + i * 10.0))
			draw_tile(Rect2(c2 - sz3 * 0.5, sz3), int(it.tile))


## 摸牌飞行：本家从牌堆托盘飞入对应手牌槽位；对手飞向右侧头像区（牌背）。
func _draw_flying_tile() -> void:
	if game.result != null or hide_result:
		return
	var p := _draw_fly_progress()
	if p >= 1.0:
		return
	var e: float = p * p * (3.0 - 2.0 * p)
	var start_c := Vector2(640, 136)
	var seat: int = int(game.focus.seat) if game.focus.has("seat") else Rules.ME
	if seat == Rules.ME:
		if _fly_target == null:
			return
		var end_rect: Rect2 = _fly_target
		var sz: Vector2 = Vector2(52, 74).lerp(end_rect.size, e)
		var c: Vector2 = start_c.lerp(end_rect.get_center(), e) + Vector2(0, -sin(PI * e) * 40.0)
		draw_tile(Rect2(c - sz * 0.5, sz), int(game.focus.tile))
	else:
		var end_rect2 := Rect2(1114, 116, 28, 40) if seat == Rules.OPP else Rect2(126, 60, 26, 36)
		var sz2: Vector2 = Vector2(52, 74).lerp(end_rect2.size, e)
		var c2: Vector2 = start_c.lerp(end_rect2.get_center(), e) + Vector2(0, -sin(PI * e) * 56.0)
		draw_card_back(Rect2(c2 - sz2 * 0.5, sz2))


## 发牌动画：每张真实发出的牌从托盘飞向本家手牌槽位（牌面）或未央区域（牌背），
## 飞行途中不显示在手牌列里，落位后手牌才逐张多起来。
func _draw_deal_cards() -> void:
	var start_pos := Vector2(640, 150)
	for f in _deal_flys:
		var age: float = _time - float(f.t0)
		var p: float = clamp(age / DEAL_CARD_FLY, 0.0, 1.0)
		if p >= 1.0:
			continue
		var e: float = p * p * (3.0 - 2.0 * p)
		var is_me: bool = int(f.seat) == Rules.ME
		var tile: int = int(f.tile)
		var end_c: Vector2
		var end_sz: Vector2
		if is_me:
			var target: Variant = null
			if _deal_targets.has(tile) and _deal_targets[tile].size() > 0:
				var arr: Array = _deal_targets[tile]
				target = arr[arr.size() - 1]
			if target != null:
				end_c = target.get_center()
				end_sz = target.size
			else:
				end_c = Vector2(560, 640)
				end_sz = Vector2(60, 84)
		elif int(f.seat) == Rules.OPP:
			end_c = Vector2(1114, 128)
			end_sz = Vector2(24, 33)
		else:
			end_c = Vector2(152, 108)
			end_sz = Vector2(24, 33)
		var sz: Vector2 = Vector2(34, 48).lerp(end_sz, e)
		var c: Vector2 = start_pos.lerp(end_c, e) + Vector2(0, -sin(PI * e) * 34.0)
		if is_me:
			draw_tile(Rect2(c - sz * 0.5, sz), tile)
		else:
			draw_card_back(Rect2(c - sz * 0.5, sz))


func _begin_game() -> void:
	screen = "table"
	hide_result = false
	_fly_target = null
	_fx = null
	_discard_origin = Rect2()
	_hand_cache = {}
	_hand_cols = []
	_hand_slots.clear()
	_hand_col_rects.clear()
	_drag = null
	_press = null
	_deal_flys.clear()
	game.start()
	_deal_active = game.dealing


func _share_text() -> String:
	var res = game.result
	var text := "上大人对局结算："
	if res.draw:
		text += "流局"
	else:
		text += "%s%s，胡息 %d，我的得分 %+d" % [res.winner_name, "自摸" if res.self_draw else "接胡", res.hu, res.fan]
		for col in _result_columns(res.winner_seat):
			if col.hu > 0:
				text += "\n%s +%d 胡" % [_group_label(col), col.hu]
	for s in Rules.SEATS:
		var hu: int = res.hu if s == res.winner_seat else Rules.analyze(game.hands[s], game.melds[s]).hu
		text += "\n%s 胡息 %d" % [game.names[s], hu]
	return text


func _share_result() -> void:
	DisplayServer.clipboard_set(_share_text())
	_toast_msg("结算已复制到剪贴板")


func _handle_cmdline() -> void:
	var shot := ""
	var demo := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shot="):
			shot = a.substr(7)
		elif a.begins_with("--demo="):
			demo = a.substr(7)
	if demo != "":
		_run_demo(demo, shot)


func _demo_base() -> void:
	screen = "table"
	_deal_active = false
	_fx = null
	_discard_origin = Rect2()
	_hand_cols = []
	_hand_slots.clear()
	_hand_col_rects.clear()
	_drag = null
	_press = null
	_deal_flys.clear()
	game.stop_to_ready()
	game.running = true
	game.result = null
	hide_result = false
	game.hands = [[], [], []]
	game.melds = [[], [], []]
	game.focus = null
	game.pending_claim = null
	game.my_turn = false
	game.can_self_hu = false
	game.drawn_tile = -1
	game.current_seat = Rules.ME
	game.turn_remaining = 0.0
	game.claim_remaining = 0.0
	game.hands[Rules.OPP2] = [0, 0, 1, 2, 4, 5, 6, 7, 8, 9, 11, 12, 13, 14, 16, 17, 19, 20, 21, 22, 23]
	game.river.assign([2, 10, 3, 5, 13, 9, 8, 20, 14, 11, 22, 19, 19, 7])


func _run_demo(demo: String, shot: String) -> void:
	_demo_mode = demo
	await get_tree().process_frame
	if demo == "ready":
		pass
	elif demo == "deal":
		_begin_game()
		await get_tree().create_timer(0.55).timeout
	elif demo == "play":
		screen = "table"
		game.start()
		while game.dealing:
			await get_tree().process_frame
		await get_tree().create_timer(0.4).timeout
	elif demo == "discard":
		_demo_base()
		game.hands[Rules.ME] = [0, 0, 1, 1, 2, 3, 3, 4, 5, 6, 7, 8, 9, 10, 10, 11, 12, 12, 14, 15, 16, 23]
		game.hands[Rules.ME].sort()
		game.hands[Rules.OPP] = [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 19, 20, 22]
		game.wall = 30
		game.current_seat = Rules.ME
		game.turn_remaining = 18.0
		await get_tree().process_frame
		await get_tree().process_frame
		game._play_tile(Rules.ME, 23)
		await get_tree().create_timer(0.05).timeout
	elif demo == "peng":
		_demo_base()
		game.hands[Rules.ME] = [0, 0, 1, 1, 2, 3, 3, 4, 5, 6, 7, 8, 9, 10, 10, 11, 12, 12, 14, 15, 18, 18]
		game.hands[Rules.ME].sort()
		game.hands[Rules.OPP] = [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 19, 20, 22]
		game.melds[Rules.ME] = [{"type": "seq", "tiles": [21, 22, 23]}]
		game.wall = 30
		game.current_seat = Rules.ME
		game.turn_remaining = 18.0
		await get_tree().process_frame
		await get_tree().process_frame
		game.hands[Rules.ME].erase(18)
		game.hands[Rules.ME].erase(18)
		game.melds[Rules.ME].append({"type": "peng", "tiles": [18, 18, 18]})
		game.focus = {"tile": 18, "label": "我 碰", "seat": Rules.ME, "seq": 1}
		await get_tree().create_timer(0.05).timeout
	elif demo == "claim":
		_demo_base()
		game.hands[Rules.ME] = [0, 1, 1, 3, 4, 4, 9, 10, 10, 12, 13, 14, 15, 15, 16, 17, 18, 18]
		game.hands[Rules.ME].sort()
		game.melds[Rules.ME] = [{"type": "seq", "tiles": [6, 7, 8]}]
		game.hands[Rules.OPP] = [0, 1, 2, 3, 3, 5, 5, 6, 9, 11, 12, 13, 16, 18, 19, 20, 22, 23]
		game.hands[Rules.OPP].sort()
		game.melds[Rules.OPP] = [{"type": "peng", "tiles": [21, 21, 21]}]
		game.river.append_array([10, 15])
		game.wall = 17
		game.current_seat = Rules.OPP2
		game.focus = {"tile": 15, "label": "阿杰 打出", "seat": Rules.OPP2, "seq": 1}
		game.pending_claim = {"tile": 15, "from": Rules.OPP2, "options": game.claim_options(15, Rules.OPP2)}
		game.claim_remaining = 11.0
		await get_tree().create_timer(0.3).timeout
	elif demo == "draw":
		_demo_base()
		game.hands[Rules.ME] = [0, 0, 1, 1, 2, 3, 3, 4, 5, 6, 7, 8, 9, 10, 10, 11, 12, 12, 14, 15, 16, 23]
		game.hands[Rules.ME].sort()
		game.hands[Rules.OPP] = [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 19, 20, 22]
		game.wall = 30
		game.current_seat = Rules.ME
		game.my_turn = true
		game.drawn_tile = 23
		game.turn_remaining = 15.0
		game.focus = {"tile": 23, "label": "我 摸牌", "seat": Rules.ME, "seq": 1}
		await get_tree().create_timer(0.12).timeout
	elif demo == "selfhu":
		_demo_base()
		game.hands[Rules.ME] = [0, 0, 0, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 21, 21, 23, 23]
		game.hands[Rules.ME].sort()
		game.hands[Rules.OPP] = [0, 1, 1, 2, 3, 4, 5, 6, 9, 10, 11, 12, 13, 19, 20, 22, 23]
		game.hands[Rules.OPP].sort()
		game.wall = 30
		game.current_seat = Rules.ME
		game.my_turn = true
		game.can_self_hu = true
		game.turn_remaining = 14.0
		game.drawn_tile = 23
		game.focus = {"tile": 23, "label": "我 摸牌", "seat": Rules.ME, "seq": 1}
		await get_tree().create_timer(0.3).timeout
	elif demo == "stalemate":
		_demo_base()
		game.hands[Rules.ME] = [0, 0, 1, 2, 4, 5, 7, 9, 10, 11, 12, 13, 15, 16, 16, 17, 19, 20, 21, 22, 23]
		game.hands[Rules.OPP] = [0, 2, 3, 3, 4, 5, 6, 6, 7, 8, 9, 12, 13, 14, 15, 17, 18, 18, 19, 22, 23]
		game.river.clear()
		for tile in Rules.CHARS.length():
			var copies := 4
			for hand in game.hands:
				copies -= hand.count(tile)
			for i in copies:
				game.river.append(tile)
		game.wall = 0
		game._end_draw()
	elif demo == "result" or demo == "lose":
		_demo_base()
		if demo == "result":
			var wh := [0, 0, 0, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 21, 21, 23, 23]
			game.hands[Rules.ME] = wh
			game.hands[Rules.ME].sort()
			game.hands[Rules.OPP] = [0, 1, 1, 2, 3, 4, 5, 5, 6, 7, 9, 10, 11, 12, 13, 19, 20, 22, 23]
			game.hands[Rules.OPP].sort()
			game.melds[Rules.OPP] = [{"type": "seq", "tiles": [15, 16, 17]}]
			game.wall = 18
			game._end_win(Rules.find_wins(game.hands[Rules.ME], []), Rules.ME, true)
		else:
			var wh2 := [0, 0, 0, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 21, 21, 23, 23]
			game.hands[Rules.OPP] = wh2
			game.hands[Rules.OPP].sort()
			game.hands[Rules.ME] = [0, 0, 1, 2, 3, 4, 4, 5, 7, 9, 10, 11, 12, 14, 15, 15, 18, 18, 19, 20, 21]
			game.hands[Rules.ME].sort()
			game.wall = 20
			game._end_win(Rules.find_wins(game.hands[Rules.OPP], []), Rules.OPP, false)
		await get_tree().create_timer(0.3).timeout
	elif demo == "rules":
		_show_rules = true
	elif demo == "settings":
		_show_settings = true
	elif demo == "confirm":
		screen = "table"
		game.start()
		while game.dealing:
			await get_tree().process_frame
		await get_tree().create_timer(0.3).timeout
		game.confirm = {
			"title": "确认打出「大」？",
			"body": "这张「大」属于已成型原句「上大人」。拆开原句打出可能影响牌型，确定仍要打出？",
			"confirm_label": "仍要打出",
			"cancel_label": "取消，换一张",
			"action": Callable(),
		}
	if shot != "":
		await get_tree().create_timer(0.10 if demo in ["draw", "deal", "discard", "peng"] else 0.45).timeout
		await get_tree().process_frame
		await get_tree().process_frame
		await RenderingServer.frame_post_draw
		var img := get_viewport().get_texture().get_image()
		img.save_png(shot)
		get_tree().quit()
