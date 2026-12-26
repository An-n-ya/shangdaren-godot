extends TableDraw
## 牌桌主界面：准备/对局/结算，全自绘 UI 与点击命中。

@export var rule_set: RuleSet = Rules.DEFAULT

var game: SdrGame
var screen := "ready"
var hide_result := false
var _hot: Array = []
var _show_counts := true
var _fan_hand := false
var _preferences_path := "user://grip.cfg"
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
var _deal_active := false
var _deal_backs: Array = []
var _incoming: Dictionary = {}
var _opening_hand: Array[int] = []
var _deal_order: Array[int] = []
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
const OPENING_DURATION := 0.88
const TITLE_CARD_SIZE := Vector2(96, 96 * LONG_RATIO)
const DEAL_BACK_FLY := 0.18 / SdrGame.DEAL_SPEED
const DEAL_ALIGN := 0.52
const CLAIM_FLY := 0.34
const CENTER_RECT := Rect2(620.5, 187, 39, 39 * LONG_RATIO)
const HINT_Y := 114.0
const AVATAR_RECT := Rect2(1202, 66, 54, 54)
const AVATAR2_RECT := Rect2(24, 66, 54, 54)
const COUNTS_TOGGLE := Rect2(1092, 10, 100, 40)
const COUNTS_PANEL := Rect2(1046, 356, 218, 325)
const COUNT_CELL := Vector2(66, 34)
const SETTINGS_RECT := Rect2(1200, 10, 64, 40)
const DISCARD_LINE_Y := 300.0
const CARD_SIZE := Vector2(60.0, 60.0 * LONG_RATIO)
const FLAT_GRIP := Rect2(635, 283, 87, 40)
const FAN_GRIP := Rect2(723, 283, 87, 40)
const AI_V1 := Rect2(608, 341, 101, 40)
const AI_V2 := Rect2(709, 341, 101, 40)
const FAN_PIVOT := Vector2(640, 944)
const FAN_RADIUS := 560.0
const FAN_HEIGHT := 237.0
const FAN_BAND := 44.0
const FLAT_OVERLAP := 7.0

var _hand_cols: Array = []
var _drawn_col: Variant = null  # 同字牌可分列，记录新牌实际插入的列。
var _hand_slots: Array = []
var _hand_layout: Array = []
var _press: Variant = null
var _drag: Variant = null
var _release: Variant = null
var _pull_mask := Polygon2D.new()
var _pull_card := TableDraw.new()
var _pull_face: Dictionary = {}


func _load_preferences() -> void:
	var config := ConfigFile.new()
	if not _preferences_path.is_empty() and config.load(_preferences_path) == OK:
		_fan_hand = config.get_value("hand", "fan", false) == true
		if config.get_value("ai", "level", "V2") == "V1":
			game.ai_level = SdrGame.Strategy.Level.V1


func _set_grip(fan: bool) -> void:
	_fan_hand = fan
	_save_preferences()


func _set_strategy(level: SdrGame.Strategy.Level) -> void:
	game.ai_level = level
	_save_preferences()


func _save_preferences() -> void:
	if _preferences_path.is_empty():
		return
	var config := ConfigFile.new()
	config.set_value("hand", "fan", _fan_hand)
	config.set_value("ai", "level", SdrGame.Strategy.Level.keys()[game.ai_level])
	if config.save(_preferences_path) != OK:
		_toast_msg("设置仅本次生效")


func _ready() -> void:
	# 遮罩随原牌列倾斜。固定大小的整张牌从遮罩后滑出，倒印字也随纸面一起移动。
	_pull_mask.clip_children = CanvasItem.CLIP_CHILDREN_ONLY
	_pull_mask.visible = false
	add_child(_pull_mask)
	_pull_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pull_mask.add_child(_pull_card)
	_pull_card.draw.connect(_draw_masked_face)
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	var demo := _argument("--demo=")
	# 录屏用固定牌例依赖六组一对。真实发牌、规则速查等仍读取场景配置。
	var fixture := demo in ["discard", "peng", "claim", "draw", "selfhu", "stalemate", "result", "lose"]
	game = SdrGame.new(RuleSet.new() if fixture else rule_set)
	_load_preferences()
	add_child(game)
	game.changed.connect(_on_changed)
	game.discard_committed.connect(_on_discard_committed)
	game.deal_prepared.connect(_on_deal_prepared)
	game.deal_made.connect(_on_deal_made)
	set_process(true)
	if not demo.is_empty():
		_run_demo(demo, _argument("--shot="))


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


# 同字牌可能已被手动分到不同列。提交出牌动作时移除实际点击的那一张。
func _on_discard_committed(index: int) -> void:
	if _release != null and _release.index == index:
		_release.committed = true
	for slot in _hand_slots:
		if slot.index != index:
			continue
		_discard_origin = slot.rect
		var col: Array = _hand_cols[slot.col]
		col.remove_at(slot.row)
		if col.is_empty():
			_hand_cols.remove_at(slot.col)
		return


## 只在开局排一次完整手牌，每列从下往上插。途中切换握法也保留已发的牌。
func _on_deal_prepared(opening_hand: Array[int]) -> void:
	_opening_hand = opening_hand.duplicate()
	_opening_hand.sort()
	_hand_cols = Rules.build_hand_columns(_opening_hand)
	_deal_order.clear()
	for col in _hand_cols:
		for i in col.size():
			_deal_order.append(col[-1 - i])


func _on_deal_made(seat: int, _tile: int) -> void:
	if seat != Rules.ME:
		_deal_backs.append({"seat": seat, "t0": _time})
		return
	var count: int = game.hands[Rules.ME].size()
	_incoming = {"count": count, "tile": _deal_order[count - 1], "t0": _time}


func _deal_progress() -> float:
	if not game.dealing or _incoming.is_empty():
		return 1.0
	return clampf((_time - _incoming.t0) / maxf(0.001, SdrGame.DEAL_FLIGHT * game.sleep_scale), 0.0, 1.0)


func _process(delta: float) -> void:
	_time += delta
	if _release != null and not _release.committed and game.confirm == null:
		_release = null
	if screen == "opening" and _time - _opening_t >= OPENING_DURATION:
		_begin_game()
	if screen != "table" or game == null or game.result != null or game.confirm != null or (game != null and not game.my_turn):
		if _drag != null or _press != null:
			_drag = null
			_press = null
	if game != null:
		_deal_active = game.dealing
	if not _deal_active:
		_opening_hand.clear()
		_deal_order.clear()
		_incoming.clear()
		_deal_backs.clear()
	else:
		while not _deal_backs.is_empty() and _time - _deal_backs.front().t0 >= DEAL_BACK_FLY * game.sleep_scale:
			_deal_backs.pop_front()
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
		and not _draw_in_flight()
		and not _show_settings and not _show_rules)


func _hand_slot_at(pos: Vector2) -> Dictionary:
	for i in range(_hand_slots.size() - 1, -1, -1):
		var s: Dictionary = _hand_slots[i]
		var frame: Transform2D = _hand_layout[s.col].frame
		var r: Rect2 = s.local_rect
		if r.grow(0.0 if _fan_hand else 4.0).has_point(frame.affine_inverse() * pos):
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
		var rect: Rect2 = slot.pull_rect
		_drag = {
			"tile": int(slot.tile),
			"col": int(slot.col),
			"row": int(slot.row),
			"drawn": slot.drawn,
			"index": int(slot.index),
			"origin": rect,
			"angle": _hand_angle(rect.get_center()),
			"start": _press.pos,
			"pos": pos,
		}
		game.selected_index = -1
		queue_redraw()


func _on_pointer_up(pos: Vector2) -> void:
	if _drag != null:
		_end_drag(pos)
		return
	if _press != null:
		var pressed: Dictionary = _press
		_press = null
		if _fan_hand:
			if _can_drag_hand() and pos.distance_to(pressed.pos) < 6.0:
				game.tap_card(pressed.slot.index)
		else:
			_handle_tap(pos)


## 牌尾藏在下一张牌或手掌后。边界取自原牌位，不跟着被抽出的牌走。
func _pull_pose(origin: Rect2, angle: float, travel: float, side: float = 0.0, size: Vector2 = CARD_SIZE) -> Dictionary:
	var down := Vector2.DOWN.rotated(angle)
	var edge := origin.get_center() + down * (origin.size.y * 0.5)
	var exposed := origin.size.y + travel
	var turn := clampf(atan2(side, exposed), -0.18, 0.18)
	var center := edge + Vector2.DOWN.rotated(angle + turn) * (size.y * 0.5 - exposed)
	return {"center": center, "size": size, "angle": angle + turn,
		"lift": smoothstep(0.0, 100.0, travel), "edge": edge, "normal": down}


func _drag_pose(d: Dictionary, pos: Vector2) -> Dictionary:
	var origin: Rect2 = d.origin
	var delta: Vector2 = pos - d.start
	var local := delta.rotated(-d.angle)
	var exit := CARD_SIZE.y - origin.size.y + 16.0
	# 向上拖时保留抓取点。横向理牌或从最上排划出时，补足离开牌叠所需的行程。
	var sideways := smoothstep(12.0, 128.0, absf(local.x))
	var crossing := 1.0 - smoothstep(DISCARD_LINE_Y, d.start.y, pos.y)
	var extra := maxf(0.0, exit - (d.start.y - DISCARD_LINE_Y) * cos(d.angle))
	var travel := maxf(-local.y + crossing * extra, maxf(sideways, crossing) * exit)
	var pose := _pull_pose(origin, d.angle, travel, local.x)
	# 牌尾在叠内时绕遮挡边缘转动，滑出后才完全跟随横向移动。
	var loose := smoothstep(exit * 0.35, exit, travel)
	var grab: Vector2 = (d.start - origin.get_center()).rotated(-d.angle)
	grab.y -= (CARD_SIZE.y - origin.size.y) * 0.5
	var finger: Vector2 = d.start + Vector2(local.x, -travel).rotated(d.angle)
	# 横拖抽出后，牌可随手指重新落到目标列上方。
	finger = finger.lerp(pos, smoothstep(128.0, 290.0, absf(local.x)))
	pose.angle = lerp_angle(pose.angle, clampf(delta.x / 1800.0, -0.10, 0.10), loose)
	pose.center = pose.center.lerp(finger - grab.rotated(pose.angle), loose)
	if travel >= exit:
		var bounds := Transform2D(pose.angle, Vector2.ZERO) * Rect2(-CARD_SIZE * 0.5, CARD_SIZE)
		var margin := bounds.size * 0.5 + Vector2(5, 6)
		pose.center = pose.center.clamp(margin, Vector2(1280, 720) - margin)
		pose.lift = 1.0
		pose.erase("edge")
	return pose


func _draw_masked_face() -> void:
	var pose: Dictionary = _pull_face.pose
	_pull_card._colorblind = _colorblind
	_pull_card.draw_long_card(pose.center, pose.size, pose.angle, _pull_face.tile, pose.lift,
		false, false, pose.get("fan", false), pose.get("band", 0.0))


func _draw_moving_card(pose: Dictionary, tile: int, selected: bool = false) -> void:
	if not pose.has("edge"):
		draw_long_card(pose.center, pose.size, pose.angle, tile, pose.lift, selected,
			false, pose.get("fan", false), pose.get("band", 0.0))
		return
	if _show_rules or _show_settings or game.confirm != null:
		return
	var normal: Vector2 = pose.normal
	var edge: Vector2 = pose.edge
	var side := normal.orthogonal() * 360.0
	var back: Vector2 = edge - normal * (pose.size.y + 48.0)
	_pull_mask.polygon = PackedVector2Array([edge - side, edge + side, back + side, back - side])
	_pull_face = {"pose": pose, "tile": tile}
	_pull_mask.visible = true
	_pull_card.queue_redraw()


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
				_release = {"index": idx, "tile": tile, "pose": _drag_pose(d, pos), "committed": false}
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
	dst.insert(dst.bsearch(tile), tile)
	if d.drawn:
		_drawn_col = dst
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
		if ci == from_col or ci >= _hand_layout.size() or not _col_forms_sentence(ci, tile):
			continue
		var frame: Transform2D = _hand_layout[ci].frame
		var local := frame.affine_inverse() * pos
		var r: Rect2 = _hand_layout[ci].area
		if local.y < r.position.y - 30.0 or local.y > r.end.y + 24.0:
			continue
		var dx: float = abs(local.x - r.get_center().x)
		if dx <= r.size.x * 0.5 + 14.0 and dx < best_d:
			best = ci
			best_d = dx
	return best


func _handle_tap(pos: Vector2) -> void:
	if _fan_hand and _can_drag_hand():
		var slot := _hand_slot_at(pos)
		if not slot.is_empty():
			game.tap_card(slot.index)
			return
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
	_pull_mask.visible = false
	_hot.clear()
	var in_game := screen == "table"
	var t := clampf((_time - _opening_t) / OPENING_DURATION, 0, 1) if screen == "opening" else 0.0
	draw_scene(0.0 if in_game else 1.0 - smoothstep(0.16, 0.94, t))
	if in_game:
		# 用上一帧的手牌位置创建动画，再更新这帧的手牌布局。
		if game.focus != null and game.focus.seq != _focus_seq_seen:
			_focus_seq_seen = game.focus.seq
			_focus_t = _time
			_build_fx()
		_draw_table_panels()
		draw_tray(game.wall)
		_draw_seat_melds(Rules.ME)
		_draw_seat_melds(Rules.OPP)
		_draw_seat_melds(Rules.OPP2)
		if _show_counts and not game.dealing and (game.result == null or hide_result):
			_draw_counts()
		_draw_hint()
		_draw_hand()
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


func _draw_table_panels(enter := 1.0) -> void:
	var remaining := 1.0 - enter
	draw_set_transform(Vector2.UP * 52 * remaining)
	rrect(Rect2(503, 12, 274, 36), PANEL, 18, TRIM, 1)
	txt_c("绍胡  ·  练习场    第 %d / %d 局" % [game.game_no, game.rules.config.games_per_room], 640, 36, 17, C_CREAM)
	draw_set_transform(Vector2.DOWN * 86 * remaining)
	_draw_player(Rules.ME, Rect2(24, 646, 54, 54), Color("a04a2c"))
	draw_set_transform(Vector2.RIGHT * 190 * remaining)
	_draw_player(Rules.OPP, AVATAR_RECT, Color("435369"))
	draw_set_transform(Vector2.LEFT * 190 * remaining)
	_draw_player(Rules.OPP2, AVATAR2_RECT, Color("386858"))
	draw_set_transform(Vector2.ZERO)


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
	var shown: Array = game.hands[seat]
	if me and game.dealing:
		shown = _deal_order.slice(0, shown.size())
	var hu: float = game.rules.analyze(shown, game.melds[seat]).hu
	txt("胡息", x, panel.position.y + 54, 14, C_CREAM)
	txt_c(_hu_text(hu), x + 54, panel.position.y + 55, 20, C_GOLD)
	if active and not game.can_self_hu and game.pending_claim == null and game.turn_remaining > 0:
		var cx := panel.position.x - 32 if right else panel.end.x + 32
		var cy := panel.get_center().y
		draw_circle(Vector2(cx, cy), 22, PANEL)
		txt_c(str(ceili(game.turn_remaining)), cx, cy + 8, 22, C_GOLD)


func _draw_side_buttons() -> void:
	rrect(SETTINGS_RECT, PANEL, 10, TRIM, 1)
	txt_c("设置", SETTINGS_RECT.get_center().x, 36, 16, C_CREAM)
	if screen == "opening":
		return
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
			draw_card_head(_meld_slot_rect(seat, mi, i), m.tiles[i])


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
		if _fx != null and _fx.kind == "discard" and game.pending_claim == null:
			return
		var w := tw(text, 18) + 36.0
		rrect(Rect2(640 - w * 0.5, HINT_Y, w, 32), PANEL, 16, TRIM, 1)
		txt_c(text, 640, HINT_Y + 23, 18, C_CREAM)


func _hand_col_count(tile: int) -> int:
	var c := 0
	for col in _hand_cols:
		for t in col:
			if int(t) == tile:
				c += 1
	return c


func _sync_hand_cols() -> void:
	var hand: Array = game.hands[Rules.ME]
	if game.drawn_tile < 0:
		_drawn_col = null
	if _hand_cols.is_empty() and hand.size() > 0:
		_hand_cols = Rules.build_hand_columns(hand)
		# 直接载入已有手牌的演示场景没有增量摸牌事件。
		if game.drawn_tile >= 0:
			for col in _hand_cols:
				if col.has(game.drawn_tile):
					_drawn_col = col
					break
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
	# 补入新牌，保留玩家已经理好的分组。
	for t in wanted.keys():
		var want_n: int = int(wanted[t])
		var have_n: int = _hand_col_count(int(t))
		while have_n < want_n:
			var dst := _insert_tile_into_cols(int(t))
			if t == game.drawn_tile:
				_drawn_col = dst
			have_n += 1


## 同字优先，其次同轮。二分插入点取第一个相同字的上方。
func _insert_tile_into_cols(tile: int) -> Array:
	var dst: Array = []
	var new_col := _hand_cols.size()
	for ci in _hand_cols.size():
		var col: Array = _hand_cols[ci]
		if Rules.round_of(col[0]) != Rules.round_of(tile):
			continue
		if col.size() >= 4:
			if col.has(tile):
				new_col = ci + 1
			continue
		if col.has(tile):
			dst = col
			break
		if dst.is_empty():
			dst = col
	if dst.is_empty():
		_hand_cols.insert(new_col, dst)
	dst.insert(dst.bsearch(tile), tile)
	return dst


# 每列共用一个局部坐标系。扇形绕屏幕下方的握点展开，平铺沿用原来的牌位。
func _column_layout(ci: int, n: int) -> Dictionary:
	var offset := ci - (n - 1) * 0.5
	if _fan_hand:
		var step := minf(0.18, 1.2 / maxi(1, n - 1))
		var angle := offset * step
		var width := minf(98.0, FAN_RADIUS * step + 2.0)
		var top := FAN_PIVOT + Vector2.UP.rotated(angle) * FAN_RADIUS
		return {"frame": Transform2D(angle, top), "area": Rect2(-width * 0.5, 0, width, FAN_HEIGHT)}
	var spacing := minf(66.0, 720.0 / maxi(1, n - 1))
	return {"frame": Transform2D.IDENTITY, "area": Rect2(610 + offset * spacing, 365, 60, 315)}


func _hand_rect(area: Rect2, row: int, rows: int, selected_row: int) -> Rect2:
	if not _fan_hand:
		var y := area.end.y - 84.0 - (rows - 1 - row) * (84.0 - FLAT_OVERLAP)
		return Rect2(area.position.x, y - (12.0 if selected_row == row else 0.0), 60, 84)
	# 抬牌时把它上方的牌一同让开，避免盖住相邻的字。
	var top := row * FAN_BAND - (12.0 if row <= selected_row else 0.0)
	var bottom := (row + 1) * FAN_BAND if row < rows - 1 else FAN_HEIGHT
	if row < selected_row:
		bottom -= 12.0
	return Rect2(area.position.x, top, area.size.x, bottom - top)


func _draw_hand() -> void:
	_hand_slots.clear()
	_hand_layout.clear()
	var hand: Array = _opening_hand if game.dealing else game.hands[Rules.ME]
	if not game.dealing:
		_sync_hand_cols()
	var cols := _hand_cols
	if cols.is_empty():
		_hand_cache = {}
		return
	var new_cache: Dictionary = {}
	var next_index: Dictionary = {}
	var deal := _deal_progress()
	var draw_flying := _draw_in_flight()
	var draw_index := -1
	if draw_flying and _drawn_col != null:
		# 引擎手牌按字序存放，同字牌通过列顺序区分。找出本次插入的那一个下标。
		draw_index = hand.find(game.drawn_tile)
		for col in cols:
			if is_same(col, _drawn_col):
				break
			draw_index += col.count(game.drawn_tile)
	var column_start := 0
	var spacing := 1.0
	if _fx != null and _fx.kind == "discard" and _fx.seat == Rules.ME and _fx.fan == _fan_hand:
		spacing = smoothstep(0.30, 0.74, _fx_progress())
	elif draw_flying and _fx.fan == _fan_hand:
		# 飞到牌列之前，已有的手牌平滑让出插入位置。
		spacing = smoothstep(0.0, DEAL_ALIGN, _fx_progress())
	for ci in cols.size():
		var col: Array = cols[ci]
		var layout := _column_layout(ci, cols.size())
		var frame: Transform2D = layout.frame
		_hand_layout.append(layout)
		var indices: Array[int] = []
		var selected_row := -1
		# 两种握法共用从上到下的行号，选中、拖拽和出牌均使用同一顺序。
		var drawn_row := col.find(game.drawn_tile) if is_same(col, _drawn_col) else -1
		for ri in col.size():
			var tile: int = col[ri]
			var idx := hand.find(tile, next_index.get(tile, 0))
			next_index[tile] = idx + 1
			indices.append(idx)
			if idx == game.selected_index and game.my_turn:
				selected_row = ri
		var pile: Array[Dictionary] = []
		var show_body := spacing < 1.0
		for row in col.size():
			var order := column_start + col.size() - row
			if game.dealing and order > game.hands[Rules.ME].size():
				continue
			var tile: int = col[row]
			var idx := indices[row]
			var local := _hand_rect(layout.area, row, col.size(), selected_row)
			var pose := frame
			var incoming := draw_flying and row == drawn_row
			var old_idx := idx - int(draw_flying and idx > draw_index)
			if not incoming and spacing < 1.0 and _fx.before.has(old_idx):
				var old: Dictionary = _fx.before[old_idx]
				var old_rect: Rect2 = old.local_rect
				pose = old.pose.interpolate_with(frame, spacing)
				local = Rect2(old_rect.position.lerp(local.position, spacing), old_rect.size.lerp(local.size, spacing))
			var rect := Rect2(pose * local.get_center() - local.size * 0.5, local.size)
			if not new_cache.has(tile):
				new_cache[tile] = []
			new_cache[tile].append(rect)
			# 平铺时下一张会压住本张的下沿，抽牌露出的部分到下一张的上沿为止。
			var pull_rect := rect
			if not _fan_hand and row + 1 < col.size():
				var next := _hand_rect(layout.area, row + 1, col.size(), selected_row)
				pull_rect.size.y = minf(rect.size.y, next.position.y - local.position.y)
			var slot := {"tile": tile, "rect": rect, "pull_rect": pull_rect,
				"local_rect": local, "col": ci, "row": row, "index": idx,
				"pose": pose, "selected": row == selected_row, "drawn": row == drawn_row}
			_hand_slots.append(slot)
			if incoming:
				# 飞行中只绘制一张长牌，落位后才画入牌叠并显示红点。
				_fx.target = slot
				show_body = true
				continue
			if deal < 1.0 and order == _incoming.count:
				_incoming.target = slot
				show_body = true
				continue
			if (_drag != null and _drag.index == idx) or (_release != null and _release.index == idx):
				show_body = true
				continue
			pile.append(slot)
			if not _fan_hand and game.my_turn and not game.can_self_hu and not draw_flying:
				_add_hot(local.grow_individual(0, 6, 0, 6), game.tap_card.bind(idx))
		_draw_hand_column(pile, layout.area.end.y, show_body)
		column_start += col.size()
	_hand_cache = new_cache


## 按实际留在手里的牌从后往前画。抽走一张后，底下的牌身一直露到下一张的牌头。
func _draw_hand_column(pile: Array[Dictionary], bottom: float, show_body: bool) -> void:
	for i in pile.size():
		var slot := pile[i]
		var face: Rect2 = slot.local_rect
		var pose: Transform2D = slot.pose
		if show_body:
			var end_y := bottom
			if i + 1 < pile.size():
				# 平铺留出圆角下的重叠量，避免两张之间透出桌布。
				end_y = pile[i + 1].local_rect.position.y + (0.0 if _fan_hand else FLAT_OVERLAP)
			face.size.y = maxf(face.size.y, minf(CARD_SIZE.y, end_y - face.position.y))
		slot.face_rect = face
		draw_long_card(pose * face.get_center(), face.size, pose.get_rotation(), slot.tile,
			0.0, slot.selected, slot.drawn, _fan_hand, slot.local_rect.size.y)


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
			if ci == from_col or ci >= _hand_layout.size() or not _col_forms_sentence(ci, tile_id):
				continue
			any_valid = true
			var rr: Rect2 = _hand_layout[ci].area
			var frame: Transform2D = _hand_layout[ci].frame
			draw_set_transform(frame.origin, frame.get_rotation())
			if ci == hover:
				rrect(rr.grow(4.0), Color(1.0, 0.86, 0.45, 0.2), 12, Color(1.0, 0.86, 0.45, 0.95), 2)
				rrect(Rect2(rr.position.x, rr.position.y, rr.size.x, FAN_BAND if _fan_hand else 84.0), Color(1.0, 0.86, 0.45, 0.16), 9, Color(1.0, 0.86, 0.45, 0.8), 1)
			else:
				rrect(rr.grow(4.0), Color(1, 1, 1, 0.05), 12, Color(0.75, 0.95, 0.8, 0.5), 1)
			draw_set_transform(Vector2.ZERO)
		if not any_valid:
			txt_outline_c("当前没有可凑成原句的列", 640, DISCARD_LINE_Y + 58.0, 14, Color(1, 0.85, 0.7, 0.9), Color(0.03, 0.08, 0.18, 0.8))
	var pose := _drag_pose(_drag, pos)
	_draw_moving_card(pose, _drag.tile, above)


func _draw_actions() -> void:
	if _deal_active or _draw_in_flight() or (game.pending_claim == null and not game.can_self_hu):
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


## 三张牌围绕同一个握点扇开。收齐后一起沿弧线送到牌墙，全程保持长牌比例。
func _title_card_pose(i: int, t: float) -> Transform2D:
	var side := i - 1
	var delay := 0.05 if side > 0 else 0.0
	var open := smoothstep(0.0, 0.12, t) * (1.0 - smoothstep(0.12, 0.32, t))
	var close := smoothstep(0.10 + delay, 0.44 + delay, t)
	var spread := side * (0.35 + 0.032 * open) * (1.0 - close)
	var grip := Vector2(0, 250)
	var offset := grip - grip.rotated(spread)
	# 合拢后保留微小的纸边，三张牌仍有层次。
	offset += Vector2(side * 2, absi(side) * 3) * close
	var travel := smoothstep(0.43, 0.94, t)
	var lift := smoothstep(0.12, 0.45, t) * (1.0 - travel)
	var center := Vector2(640, 228 - 5 * open + 14 * lift).lerp(TRAY_RECT.get_center(), travel)
	center += Vector2(-46, 12) * sin(PI * travel)
	var angle := PI * 0.5 * travel - 0.08 * lift
	var zoom := lerpf(1.0 + 0.025 * lift, (TRAY_RECT.size.x - 8) / TITLE_CARD_SIZE.y, travel)
	var stack := Transform2D(angle, Vector2.ONE * zoom, 0.0, center)
	return stack * Transform2D(spread, offset)


func _draw_title_card(i: int, t: float) -> void:
	var frame := _title_card_pose(i, t)
	var face := Rect2(-TITLE_CARD_SIZE * 0.5, TITLE_CARD_SIZE)
	var lift := smoothstep(0.09, 0.46, t) * (1.0 - smoothstep(0.54, 0.92, t))
	draw_set_transform_matrix(frame)
	var paper := StyleBoxFlat.new()
	paper.bg_color = Color("d5b57f")
	paper.set_corner_radius_all(5)
	paper.shadow_color = Color("180f0959")
	paper.shadow_size = roundi(9 + 8 * lift)
	paper.shadow_offset = Vector2(2, 5 + 7 * lift)
	draw_style_box(paper, face)
	rrect(face.grow(-1), Color("fff4d8"), 4)
	# 从同一幅账纸山水依次裁出三段，展开时形成连景。
	var region := Rect2(1140 + i * 210, 32, 210, 852)
	draw_texture_rect_region(PAPER, face.grow(-3), region)
	var brass := Color("af7b38bc")
	rrect(face.grow(-6), Color.TRANSPARENT, 2, brass, 1)
	for side in [-1, 1]:
		draw_line(Vector2(side * 8, -146), Vector2(side * 25, -146), brass, 1.0, true)
	draw_set_transform_matrix(frame.translated_local(Vector2(0, -146)).rotated_local(PI * 0.25))
	rrect(Rect2(-3, -3, 6, 6), brass, 1)
	draw_set_transform_matrix(frame)
	txt_c(Rules.char_of(i), 0, -26, 78, LONG_INKS[i].darkened(0.18), BRUSH)
	draw_set_transform(Vector2.ZERO)


func _draw_ready(t: float) -> void:
	if t > 0.62:
		_draw_table_panels(smoothstep(0.62, 1.0, t))
	for i in [0, 2, 1]:
		_draw_title_card(i, t)
	if t > 0.86:
		draw_tray(Rules.CHARS.length() * game.rules.config.copies_per_tile, smoothstep(0.86, 0.99, t))
	var fade := smoothstep(0.0, 0.26, t)
	if fade < 1.0:
		var dy := 24.0 * fade
		var tint := Color(1, 1, 1, 1.0 - fade)
		for x in [456, 748]:
			rrect(Rect2(x, 464 + dy, 76, 1), TRIM * tint, 0)
		txt_c("绍胡  ·  三人练习", 640, 472 + dy, 22, C_CREAM * tint)
		draw_lacquer_button(Rect2(START_RECT.position + Vector2.DOWN * dy, START_RECT.size),
			"开始对局", 36, tint.a)
		txt_c("玩法说明", 640, 638 + dy, 20, C_CREAM * tint)
		rrect(Rect2(598, 648 + dy, 84, 1), TRIM * tint, 0)
	if screen == "opening":
		_draw_side_buttons()
		return
	_add_hot(START_RECT, _start_opening)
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


func _setting_choice(button: Rect2, label: String, active: bool, fn: Callable) -> void:
	if active:
		rrect(button, C_GOLD, 10)
	txt_c(label, button.get_center().x, button.get_center().y + 6, 17, C_INK_BLACK if active else C_CREAM)
	_add_hot(button, fn)


func _draw_settings() -> void:
	_hot.clear()
	draw_rect(Rect2(0, 0, 1280, 720), Color(0, 0, 0, 0.45))
	var panel_height := 524 if screen == "table" else 466
	rrect(Rect2(420, 100, 440, panel_height), Color("102a26"), 16, C_GOLD_DEEP, 2)
	rrect(Rect2(420, 100, 440, 54), Color("1c4039"), 16)
	txt_c("设置", 640, 135, 21, C_CREAM)
	_row_toggle("振动反馈", 183, _vibrate, func(): _vibrate = not _vibrate)
	_row_toggle("红字角标（色弱友好）", 238, _colorblind, func(): _colorblind = not _colorblind)
	txt("握牌方式", 468, 308, 16, C_CREAM)
	rrect(FLAT_GRIP.merge(FAN_GRIP).grow(3), Color("091f1d"), 12, TRIM, 1)
	_setting_choice(FLAT_GRIP, "平铺", not _fan_hand, _set_grip.bind(false))
	_setting_choice(FAN_GRIP, "扇形", _fan_hand, _set_grip.bind(true))
	txt("对手策略", 468, 366, 16, C_CREAM)
	rrect(AI_V1.merge(AI_V2).grow(3), Color("091f1d"), 12, TRIM, 1)
	var v1 := SdrGame.Strategy.Level.V1
	var v2 := SdrGame.Strategy.Level.V2
	_setting_choice(AI_V1, "V1 进张", game.ai_level == v1, _set_strategy.bind(v1))
	_setting_choice(AI_V2, "V2 收益", game.ai_level == v2, _set_strategy.bind(v2))
	var b1 := Rect2(470, 392, 340, 46)
	rrect(b1, Color(1, 1, 1, 0.08), 23, Color(1, 1, 1, 0.32), 1)
	txt_c("规则速查", 640, 421, 16, C_CREAM)
	_add_hot(b1, func():
		_show_settings = false
		_rules_from_settings = true
		_show_rules = true)
	if screen == "table":
		var b2 := Rect2(470, 450, 340, 46)
		rrect(b2, Color(1, 1, 1, 0.08), 23, Color(1, 1, 1, 0.32), 1)
		txt_c("返回准备界面", 640, 479, 16, C_CREAM)
		_add_hot(b2, func():
			_show_settings = false
			_deal_active = false
			screen = "ready"
			game.stop_to_ready())
	var b3 := Rect2(470, 508 if screen == "table" else 450, 340, 46)
	rrect(b3, Color("ffd447"), 23)
	txt_c("关闭", 640, b3.position.y + 29, 17, Color("2a1c08"))
	_add_hot(b3, func(): _show_settings = false)
	txt_c("上大人 · Godot 版 v1.0", 640, panel_height + 72, 12, Color(1, 1, 1, 0.4))


func _hu_text(hu: float) -> String:
	return str(int(hu)) if hu == int(hu) else "%.1f" % hu


func _signed_hu_text(hu: float) -> String:
	return ("+" if hu > 0 else "") + _hu_text(hu)


func _rules_text() -> String:
	var cfg := game.rules.config
	var n := cfg.win_tile_count()
	var chi := "只能吃上家" if cfg.chi_only_previous else "可吃任一家"
	var peng := "可碰任一家" if cfg.allow_peng else "不可碰"
	var lines := PackedStringArray([
		"牌张：%d 字「%s」各 %d 张，共 %d 张。" % [Rules.CHARS.length(), Rules.CHARS, cfg.copies_per_tile, Rules.CHARS.length() * cfg.copies_per_tile],
		"对局：庄家持 %d 张先出牌，两位闲家各持 %d 张。轮流摸一张、打一张。" % [n, n - 1],
		"胡牌：%d 组原句或克，加 %d 个对子。原句为同轮三字，克为同字三张。吃碰也算组。" % [cfg.win_groups, cfg.win_pairs],
		"胡息：暗句 %s，明句 %s，暗克 %s，明克 %s。" % [_hu_text(cfg.sequence_hu), _hu_text(cfg.exposed_sequence_hu), _hu_text(cfg.concealed_triplet_hu), _hu_text(cfg.exposed_triplet_hu)],
		"精牌：%s 每张明 %s 胡、暗 %s 胡，与句克分相加。" % ["、".join(cfg.jing_rounds.map(func(r): return Rules.ROUND_NAMES[r])), _hu_text(cfg.exposed_jing_hu), _hu_text(cfg.concealed_jing_hu)] if not cfg.jing_rounds.is_empty() else "仅标记的荤轮计句克分；对子不计胡。",
		"起胡：庄家至少 %d 胡，闲家至少 %d 胡。胡息即结算总分。" % [game.threshold(Rules.ME), game.threshold(Rules.OPP)],
		"吃碰：%s，%s。胡优先于碰，碰优先于吃。吃碰后出一张，当轮不可胡。" % [chi if cfg.allow_chi else "不可吃", peng],
		"防误：有吃碰不选而过牌时，会弹窗二次确认。",
		"出牌：按住手牌拖过虚线松手，或点选后再次点击。新摸的牌左上角有红点。",
		"理牌：在虚线下方把牌拖到可凑成原句的列，每列最多 4 张。",
		"计时：出牌 %d 秒，吃碰胡确认 %d 秒，超时自动处理。" % [SdrGame.TURN_TIME, SdrGame.CLAIM_TIME],
	])
	return "· " + "\n· ".join(lines)


func _draw_rules() -> void:
	_hot.clear()
	draw_rect(Rect2(0, 0, 1280, 720), Color(0, 0, 0, 0.5))
	rrect(Rect2(240, 46, 800, 628), Color("102a26"), 16, C_GOLD_DEEP, 2)
	rrect(Rect2(240, 46, 800, 54), Color("1c4039"), 16)
	txt_c("规则速查 · 上大人", 640, 81, 21, C_CREAM)
	var body := _rules_text()
	draw_multiline_string(UI, Vector2(282, 140), body, HORIZONTAL_ALIGNMENT_LEFT, 716, 15, -1, Color(0.94, 0.91, 0.84))
	var rounds := Rules.ROUND_NAMES
	for i in rounds.size():
		var x := 300.0 + i * 86.0
		var r := Rect2(x, 544, 44, 38)
		rrect(r, Color(1, 1, 1, 0.08), 8, Color(1, 1, 1, 0.22), 1)
		txt_c(rounds[i], x + 22, 569, 17, Color("ffd447"), BRUSH)
		if i in game.rules.config.jing_rounds:
			txt_c("精", x + 22, 598, 11, Color("ff9d7a"))
		elif game.rules.config.jing_rounds.is_empty() and i in game.rules.config.scoring_rounds:
			txt_c("荤", x + 22, 598, 11, Color("ff9d7a"))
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
			out.append({"tiles": tiles, "hu": g.hu, "exposed": g.exposed})
		for pair in res.win.pairs:
			out.append({"tiles": pair, "hu": game.rules.jing_hu(pair, false), "exposed": false})
	else:
		var cols := Rules.build_hand_columns(game.hands[seat])
		for c in cols:
			out.append({"tiles": c, "hu": -1})
		for m in game.melds[seat]:
			var ts: Array = m.tiles.duplicate()
			ts.sort()
			out.append({"tiles": ts, "hu": -1})
	return out


func _draw_winning_hand(columns: Array) -> void:
	var spacing := minf(110.0, 600.0 / maxi(1, columns.size() - 1))
	for i in columns.size():
		var col: Dictionary = columns[i]
		var x := 473 + (i - (columns.size() - 1) * 0.5) * spacing
		var tiles: Array = col.tiles
		for j in tiles.size():
			draw_card_head(Rect2(x - 20, 288 - (tiles.size() - j - 1) * 54, 40, 55), tiles[j])
		var kind := "对子" if tiles.size() == 2 else ("明句" if col.exposed else "暗句")
		if tiles.size() == 3 and tiles[0] == tiles[1]:
			kind = "明克" if col.exposed else "暗克"
		var label := "%s +%s" % [kind, _hu_text(col.hu)] if col.hu > 0 else kind
		txt_c(label, x, 370, 16, C_INK_RED if col.hu else BOOK_MUTED)


func _draw_settlement_hand(seat: int, y: float) -> void:
	txt(game.names[seat], 134, y + 24, 22, BOOK_INK)
	var hu: float = game.rules.analyze(game.hands[seat], game.melds[seat]).hu
	txt("%s · %s 胡" % ["庄" if seat == Rules.ME else "闲", _hu_text(hu)], 134, y + 50, 15, BOOK_MUTED)
	var x := 226.0
	for col in _result_columns(seat):
		for tile in col.tiles:
			draw_card_head(Rect2(x, y + 9, 22, 32), tile)
			x += 23
		x += 5


func _group_label(col: Dictionary) -> String:
	var tile: int = col.tiles[0]
	return Rules.char_of(tile).repeat(col.tiles.size()) if col.tiles[1] == tile else Rules.round_name(tile)


func _draw_bill(columns: Array) -> void:
	var res = game.result
	txt("胡息明细", 886, 179, 24, BOOK_INK, BRUSH)
	rrect(Rect2(886, 194, 252, 1), BOOK_LINE, 0)
	if res.draw:
		txt("牌墩已摸完", 886, 246, 20, BOOK_INK)
		txt("无人胡牌，本局不计分", 886, 283, 17, BOOK_MUTED)
	else:
		var y := 230.0
		var step := minf(34.0, 200.0 / maxi(1, columns.size()))
		for col in columns:
			if col.hu == 0:
				continue
			txt(_group_label(col), 886, y, 20, BOOK_INK)
			txt_r("+%s 胡" % _hu_text(col.hu), 1138, y, 19, C_INK_RED)
			y += step
		txt("%s起胡线   %d 胡" % ["庄家" if res.winner_seat == Rules.ME else "闲家", res.threshold], 886, 440, 17, BOOK_MUTED)
	rrect(Rect2(886, 461, 252, 1), BOOK_LINE, 0)
	txt("合计", 886, 507, 22, BOOK_INK)
	txt_r("%s 胡" % _hu_text(res.hu), 1138, 508, 32, C_INK_RED, BRUSH)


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
	txt("第 %d / %d 局" % [game.game_no, game.rules.config.games_per_room], 136, 105, 18, BOOK_MUTED)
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
	txt_r(_signed_hu_text(res.fan), 1140, 111, 34, C_INK_RED if res.fan > 0 else BOOK_INK)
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
		game.game_no = game.game_no % game.rules.config.games_per_room + 1
		_begin_game())


func _fx_progress() -> float:
	if _fx == null:
		return 1.0
	var dur := CLAIM_FLY
	if _fx.kind == "draw":
		dur = maxf(0.001, SdrGame.DRAW_FLIGHT * game.sleep_scale)
	elif _fx.kind == "discard":
		dur = SdrGame.DISCARD_FLIGHT if _fx.seat == Rules.ME else SdrGame.AI_DISCARD_FLIGHT
		if _fx.release != null:
			dur = 0.28
	return clamp((_time - _focus_t) / dur, 0.0, 1.0)


func _draw_in_flight() -> bool:
	return _fx != null and _fx.kind == "draw" and _fx_progress() < 1.0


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


func _hand_angle(center: Vector2) -> float:
	return Vector2.UP.angle_to(center - FAN_PIVOT) if _fan_hand else 0.0


func _build_fx() -> void:
	_fx = null
	if game.focus == null:
		return
	var kind: String = game.focus.kind
	var tile: int = int(game.focus.tile)
	var seat: int = int(game.focus.seat) if game.focus.has("seat") else Rules.ME
	# 只有本家摸牌播放从牌墙入手的动画，对手摸牌保持静默。
	if kind == "draw" and seat == Rules.ME:
		var before := {}
		for slot in _hand_slots:
			before[slot.index] = slot
		_fx = {"kind": "draw", "tile": tile, "seat": seat, "fan": _fan_hand, "before": before}
	elif kind == "discard":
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
		var angle := _hand_angle(from_rect.get_center()) if seat == Rules.ME else 0.0
		var before := {}
		if seat == Rules.ME:
			# 手牌数组删除一张后，其后的下标前移；同字牌仍对应各自的位置。
			var removed := -1
			for slot in _hand_slots:
				if slot.rect == from_rect:
					removed = slot.index
					from_rect = slot.pull_rect
					break
			if removed >= 0:
				for slot in _hand_slots:
					if slot.index != removed:
						var idx: int = slot.index - int(slot.index > removed)
						before[idx] = slot
		var release: Variant = null
		if seat == Rules.ME and _release != null and _release.committed:
			release = _release.pose
		_release = null
		_fx = {"kind": "discard", "tile": tile, "seat": seat, "from": from_rect,
			"angle": angle, "fan": _fan_hand, "before": before, "release": release}
	elif kind in ["peng", "chi"]:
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
			if not used_claimed and t == tile:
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
			var angle := _hand_angle(from_rect2.get_center()) if seat == Rules.ME and from_rect2 != CENTER_RECT else 0.0
			items.append({"tile": t, "from": from_rect2, "to": _meld_slot_rect(seat, mi, i), "angle": angle})
		_fx = {"kind": "claim", "seat": seat, "mi": mi, "items": items}


## 点选出牌与手动拖牌走同一条抽牌轨迹，整张牌离手后才等比缩小。
func _discard_pose(origin: Rect2, angle: float, seat: int, p: float) -> Dictionary:
	var own := seat == Rules.ME
	var start := origin.get_center()
	var size := Vector2(28, 28 * LONG_RATIO)
	if own:
		var exit := CARD_SIZE.y - origin.size.y + 16.0
		var pose := _pull_pose(origin, angle, exit * smoothstep(0.0, 0.43, p))
		if p < 0.43:
			return pose
		start = pose.center
		size = CARD_SIZE
	var fly := smoothstep(0.43 if own else 0.0, 1.0, p)
	var lift := (1.0 if own else smoothstep(0.0, 0.4, p)) * (1.0 - smoothstep(0.68, 1.0, p))
	var center := start.lerp(CENTER_RECT.get_center(), fly)
	var arc := sin(PI * fly)
	center.y -= arc * (clampf((start.y - 285) * 0.26, 0, 42) if own else 16)
	var tilt := clampf((640 - origin.get_center().x) / 320.0, -1, 1)
	var rotation := angle * (1.0 - fly) + tilt * arc * (0.23 if own else 0.45)
	return {"center": center, "size": size.lerp(CENTER_RECT.size, fly), "angle": rotation, "lift": lift}


## 拖拽已完成抽牌，松手后从当前姿态直接落到桌心，不回手里重播。
func _release_pose(start: Dictionary, p: float) -> Dictionary:
	var t := smoothstep(0.0, 1.0, p)
	var center: Vector2 = start.center.lerp(CENTER_RECT.get_center(), t)
	center.y -= 12.0 * sin(PI * t)
	return {"center": center, "size": start.size.lerp(CENTER_RECT.size, t),
		"angle": start.angle * (1.0 - t), "lift": start.lift * (1.0 - t)}


func _draw_action_fx() -> void:
	if _fx == null or game.result != null or hide_result:
		return
	var p := _fx_progress()
	if _fx.kind == "draw":
		if p < 1.0 and _fx.has("target"):
			var slot: Dictionary = _fx.target
			_draw_moving_card(_deal_pose(slot.pull_rect, slot.pose.get_rotation(), p), _fx.tile)
	elif _fx.kind == "discard":
		var pose := _release_pose(_fx.release, p) if _fx.release != null else _discard_pose(_fx.from, _fx.angle, _fx.seat, p)
		_draw_moving_card(pose, _fx.tile)
	else:
		if p >= 1.0:
			return
		var elapsed: float = _time - _focus_t
		var items: Array = _fx.items
		for i in items.size():
			var delay: float = float(i) * 0.055
			var raw: float = (elapsed - delay) / 0.22
			var ip: float = clamp(raw, 0.0, 1.0)
			var ie: float = ip * ip * (3.0 - 2.0 * ip)
			var it: Dictionary = items[i]
			var to_rect: Rect2 = it.to
			var from_rect2: Rect2 = it.from
			var sz3: Vector2 = from_rect2.size.lerp(to_rect.size, ie)
			var c2: Vector2 = from_rect2.get_center().lerp(to_rect.get_center(), ie) + Vector2(0, -sin(PI * ie) * (16.0 + i * 10.0))
			draw_long_card(c2, sz3, it.angle * (1.0 - ie), it.tile, sin(PI * ie) * 0.4)


## 前半程从牌墙飞到牌列上方，后半程沿抽牌的反方向滑入，遮挡线和牌长保持不变。
func _deal_pose(target: Rect2, angle: float, p: float) -> Dictionary:
	var size := Vector2(target.size.x, target.size.x * LONG_RATIO)
	var approach := smoothstep(0.0, DEAL_ALIGN, p)
	var insert := smoothstep(DEAL_ALIGN - 0.06, 1.0, p)
	var travel := (size.y - target.size.y + 16.0) * (1.0 - insert)
	var pose := _pull_pose(target, angle, travel, 0.0, size)
	var scale_factor := lerpf(26.0 / size.x, 1.0, approach)
	pose.fan = _fan_hand
	pose.band = target.size.y * scale_factor
	pose.lift = 1.0 - insert
	if approach < 1.0:
		var start := TRAY_RECT.get_center()
		pose.center = start.lerp(pose.center, approach)
		pose.size = size * scale_factor
		pose.angle = lerp_angle(clampf((start.x - target.get_center().x) / 680.0, -0.4, 0.4), angle, approach)
		pose.erase("edge")
	return pose


func _draw_deal_cards() -> void:
	# 对手的牌只画红背，沿飞行方向转向各自的座位。
	for f in _deal_backs:
		var end := Vector2(1114, 128) if f.seat == Rules.OPP else Vector2(152, 108)
		var e := smoothstep(0.0, maxf(0.001, DEAL_BACK_FLY * game.sleep_scale), _time - f.t0)
		var center := TRAY_RECT.get_center().lerp(end, e) + Vector2.UP * (20.0 * sin(PI * e))
		var size := Vector2(1, LONG_RATIO) * lerpf(21, 14, e)
		draw_set_transform(center, signf(end.x - 640) * (0.65 + 0.80 * e))
		draw_card_back(Rect2(-size * 0.5, size))
		draw_set_transform(Vector2.ZERO)
	var p := _deal_progress()
	if p < 1.0 and _incoming.has("target"):
		var slot: Dictionary = _incoming.target
		var pose := _deal_pose(slot.pull_rect, slot.pose.get_rotation(), p)
		_draw_moving_card(pose, _incoming.tile)


func _begin_game() -> void:
	_release = null
	screen = "table"
	hide_result = false
	_fx = null
	_discard_origin = Rect2()
	_hand_cache = {}
	_hand_cols = []
	_hand_slots.clear()
	_hand_layout.clear()
	_drag = null
	_press = null
	_deal_backs.clear()
	game.start()
	_deal_active = game.dealing


func _share_text() -> String:
	var res = game.result
	var text := "上大人对局结算："
	if res.draw:
		text += "流局"
	else:
		text += "%s%s，胡息 %s，我的得分 %s" % [res.winner_name, "自摸" if res.self_draw else "接胡", _hu_text(res.hu), _signed_hu_text(res.fan)]
		for col in _result_columns(res.winner_seat):
			if col.hu > 0:
				text += "\n%s +%s 胡" % [_group_label(col), _hu_text(col.hu)]
	for s in Rules.SEATS:
		var hu: float = res.hu if s == res.winner_seat else game.rules.analyze(game.hands[s], game.melds[s]).hu
		text += "\n%s 胡息 %s" % [game.names[s], _hu_text(hu)]
	return text


func _share_result() -> void:
	DisplayServer.clipboard_set(_share_text())
	_toast_msg("结算已复制到剪贴板")


func _argument(prefix: String) -> String:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with(prefix):
			return arg.trim_prefix(prefix)
	return ""


func _demo_base() -> void:
	_release = null
	screen = "table"
	_deal_active = false
	_fx = null
	_discard_origin = Rect2()
	_hand_cols = []
	_hand_slots.clear()
	_hand_layout.clear()
	_drag = null
	_press = null
	_deal_backs.clear()
	game.stop_to_ready()
	game.running = true
	game.result = null
	hide_result = false
	game.engine.phase = SdrGame.Phase.TURN
	game.focus = null
	game.pending_claim = null
	game.my_turn = false
	game.can_self_hu = false
	game.drawn_tile = -1
	game.engine.current_seat = Rules.ME
	game.turn_remaining = 0.0
	game.claim_remaining = 0.0
	game.hands[Rules.OPP2] = [1, 2, 4, 5, 6, 7, 8, 9, 11, 12, 14, 16, 17, 18, 19, 20, 20, 21, 22]
	game.river.assign([2, 10, 3, 5, 13, 9, 8, 20, 14, 11, 22, 19, 19, 7])


func _run_demo(demo: String, shot: String) -> void:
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
		game.hands[Rules.ME] = [0, 0, 1, 2, 3, 3, 4, 5, 6, 8, 9, 10, 12, 14, 15, 16, 17, 18, 21, 23]
		game.hands[Rules.ME].sort()
		game.hands[Rules.OPP] = [0, 1, 2, 3, 4, 5, 6, 7, 9, 10, 11, 13, 15, 16, 17, 18, 21, 22, 23]
		game.wall_tiles.resize(24)
		game.engine.current_seat = Rules.ME
		game.turn_remaining = 18.0
		await get_tree().process_frame
		await get_tree().process_frame
		game._present(game.engine.step([{"type": "discard", "seat": Rules.ME, "tile": 23}]))
		await get_tree().create_timer(0.15).timeout
	elif demo == "peng":
		_demo_base()
		game.hands[Rules.ME] = [0, 0, 1, 2, 3, 3, 4, 5, 6, 8, 10, 12, 14, 15, 18, 18]
		game.hands[Rules.ME].sort()
		game.hands[Rules.OPP] = [0, 1, 2, 3, 4, 5, 6, 7, 9, 10, 11, 12, 13, 15, 16, 17, 21, 22, 23]
		game.melds[Rules.ME] = [{"type": "seq", "tiles": [21, 22, 23]}]
		game.wall_tiles.resize(24)
		game.engine.current_seat = Rules.ME
		game.turn_remaining = 18.0
		await get_tree().process_frame
		await get_tree().process_frame
		game.hands[Rules.ME].erase(18)
		game.hands[Rules.ME].erase(18)
		game.melds[Rules.ME].append({"type": "peng", "tiles": [18, 18, 18]})
		game.focus = {"tile": 18, "kind": "peng", "seat": Rules.ME, "seq": 1}
		await get_tree().create_timer(0.05).timeout
	elif demo == "claim":
		_demo_base()
		game.hands[Rules.ME] = [0, 1, 3, 4, 9, 10, 12, 13, 14, 15, 15, 16, 17, 18, 19, 23]
		game.hands[Rules.ME].sort()
		game.melds[Rules.ME] = [{"type": "seq", "tiles": [6, 7, 8]}]
		game.hands[Rules.OPP] = [0, 1, 2, 3, 5, 6, 9, 11, 12, 14, 16, 17, 18, 20, 22, 23]
		game.hands[Rules.OPP].sort()
		game.melds[Rules.OPP] = [{"type": "peng", "tiles": [21, 21, 21]}]
		game.river.append_array([10, 15])
		game.wall_tiles.resize(23)
		game.engine.current_seat = Rules.OPP2
		game.focus = {"tile": 15, "kind": "discard", "seat": Rules.OPP2, "seq": 1}
		game.engine.phase = SdrGame.Phase.CLAIM
		game.pending_claim = {"tile": 15, "from": Rules.OPP2, "options": SdrGame.claim_options(game.engine.legal_actions(Rules.ME))}
		game.claim_remaining = 11.0
		await get_tree().create_timer(0.3).timeout
	elif demo == "draw":
		_demo_base()
		game.hands[Rules.ME] = [0, 0, 1, 2, 3, 3, 4, 5, 6, 8, 9, 10, 12, 14, 15, 16, 17, 18, 21, 23]
		game.hands[Rules.ME].sort()
		game.hands[Rules.OPP] = [0, 1, 2, 3, 4, 5, 6, 7, 9, 10, 11, 13, 15, 16, 17, 18, 21, 22, 23]
		game.wall_tiles.resize(24)
		game.engine.current_seat = Rules.ME
		game.my_turn = true
		game.drawn_tile = 23
		game.turn_remaining = 15.0
		game.focus = {"tile": 23, "kind": "draw", "seat": Rules.ME, "seq": 1}
		await get_tree().create_timer(0.12).timeout
	elif demo == "selfhu":
		_demo_base()
		game.hands[Rules.ME] = [0, 0, 0, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 23, 23]
		game.hands[Rules.ME].sort()
		game.hands[Rules.OPP] = [0, 1, 1, 2, 3, 4, 5, 6, 9, 10, 11, 12, 13, 15, 17, 18, 20, 22, 23]
		game.hands[Rules.OPP].sort()
		game.wall_tiles.resize(24)
		game.engine.current_seat = Rules.ME
		game.my_turn = true
		game.can_self_hu = true
		game.turn_remaining = 14.0
		game.drawn_tile = 23
		game.focus = {"tile": 23, "kind": "draw", "seat": Rules.ME, "seq": 1}
		await get_tree().create_timer(0.3).timeout
	elif demo == "stalemate":
		_demo_base()
		game.hands[Rules.ME] = [0, 0, 1, 2, 4, 5, 7, 9, 10, 11, 12, 13, 15, 16, 17, 18, 19, 21, 23]
		game.hands[Rules.OPP] = [0, 2, 3, 3, 4, 5, 6, 6, 7, 8, 9, 12, 13, 14, 15, 17, 18, 21, 23]
		game.river.clear()
		for tile in Rules.CHARS.length():
			var copies := game.rules.config.copies_per_tile
			for hand in game.hands:
				copies -= hand.count(tile)
			for i in copies:
				game.river.append(tile)
		game.wall_tiles.resize(0)
		game.engine.phase = SdrGame.Phase.DRAW
		game._present(game.engine.step())
	elif demo == "result" or demo == "lose":
		_demo_base()
		if demo == "result":
			var wh := [0, 0, 0, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 23, 23]
			game.hands[Rules.ME] = wh
			game.hands[Rules.ME].sort()
			game.hands[Rules.OPP] = [0, 1, 1, 2, 3, 4, 6, 7, 10, 12, 13, 18, 20, 21, 22, 23]
			game.hands[Rules.OPP].sort()
			game.melds[Rules.OPP] = [{"type": "seq", "tiles": [15, 16, 17]}]
			game.wall_tiles.resize(24)
			game._present(game.engine.step([{"type": "self", "seat": Rules.ME}]))
		else:
			var wh2 := [0, 0, 0, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 23, 23]
			game.hands[Rules.OPP] = wh2.slice(0, -1)
			game.river.append(wh2.back())
			game.hands[Rules.ME] = [0, 1, 2, 3, 4, 5, 7, 9, 10, 11, 12, 14, 15, 16, 17, 18, 20, 21, 23]
			game.hands[Rules.ME].sort()
			game.wall_tiles.resize(24)
			game.engine.phase = SdrGame.Phase.CLAIM
			game._present(game.engine.step([{"type": "hu", "seat": Rules.OPP, "tile": wh2.back()},
				{"type": "pass", "seat": Rules.OPP2, "tile": wh2.back()}]))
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
			"title": "确认过牌？",
			"body": "你有「大」可吃成原句，有口不抵，确定要过牌吗？",
			"confirm_label": "仍要过",
			"cancel_label": "重新选择",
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
