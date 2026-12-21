extends TableDraw
## 牌桌主界面：准备/对局/结算，全自绘 UI 与点击命中。

var game: SdrGame
var screen := "ready"
var hide_result := false
var _hot: Array = []
var _show_log := false
var _show_settings := false
var _show_rules := false
var _vibrate := true
var _colorblind := false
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

const DEAL_CARD_FLY := 0.16
const DRAW_FLY := 0.28


func _ready() -> void:
	game = SdrGame.new()
	add_child(game)
	game.changed.connect(_on_changed)
	game.deal_made.connect(_on_deal_made)
	set_process(true)
	_handle_cmdline()


func _on_changed() -> void:
	if game.pending_claim != null and game.claim_seq != _claim_seq_seen:
		_claim_seq_seen = game.claim_seq
		if _vibrate:
			Input.vibrate_handheld(18)
	if game.result != null and game.result_seq != _result_seq_seen:
		_result_seq_seen = game.result_seq
		_deal_active = false
		hide_result = false
		if _vibrate:
			Input.vibrate_handheld(60)
	queue_redraw()


func _on_deal_made(seat: int, tile: int) -> void:
	_deal_flys.append({"seat": seat, "tile": tile, "t0": _time})
	if _deal_flys.size() > 12:
		_deal_flys.pop_front()


func _process(delta: float) -> void:
	_time += delta
	if game != null and game.focus != null and game.focus.seq != _focus_seq_seen:
		_focus_seq_seen = game.focus.seq
		_focus_t = _time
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
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		_handle_tap(event.position)
		accept_event()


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
	draw_scene(_time)
	var in_game: bool = screen == "table"
	_draw_topbar()
	_draw_tray_and_focus(in_game)
	_draw_my_panel(in_game)
	_draw_opp_panel(in_game)
	if in_game:
		_draw_my_melds()
		_draw_opp_melds()
		_draw_my_river()
		_draw_opp_river()
		_draw_hint()
		_draw_hand()
		_draw_flying_tile()
	else:
		_draw_ready()
	_draw_side_buttons()
	if in_game and game.result == null:
		_draw_actions()
	if in_game and _deal_active and game.result == null:
		_draw_deal_cards()
	if _show_log and not _show_settings and not _show_rules:
		_draw_log()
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
	rrect(Rect2(400, 8, 480, 32), Color(0.16, 0.13, 0.2, 0.72), 16, Color(1, 1, 1, 0.2), 1)
	txt_c("房间号: 603331    局数: %d/%d" % [game.game_no, Rules.GAMES_PER_ROOM], 640, 30, 16, C_CREAM)
	for i in 4:
		var bh := 4.0 + i * 3.0
		draw_rect(Rect2(806 + i * 6, 29 - bh, 4, bh), Color(1, 1, 1, 0.75))
	rrect(Rect2(840, 17, 24, 12), Color(1, 1, 1, 0.0), 3, Color(1, 1, 1, 0.75), 1)
	draw_rect(Rect2(843, 20, 14, 6), Color(1, 1, 1, 0.75))
	draw_rect(Rect2(865, 21, 2, 5), Color(1, 1, 1, 0.6))
	txt("练习场 · 恩施绍胡", 16, 27, 12, Color(1, 1, 1, 0.5))


func _is_draw_focus() -> bool:
	return game.focus != null and str(game.focus.label).ends_with("摸牌")


func _draw_fly_progress() -> float:
	if not _is_draw_focus():
		return 1.0
	return clamp((_time - _focus_t) / DRAW_FLY, 0.0, 1.0)


func _draw_tray_and_focus(in_game: bool) -> void:
	var tray := draw_tray(game.wall if in_game else 96)
	if in_game and game.focus != null and not hide_result:
		var flying: bool = _is_draw_focus() and _draw_fly_progress() < 1.0
		if not flying:
			var age: float = _time - _focus_t
			var s: float = 1.0 + 0.16 * max(0.0, 1.0 - age * 3.5)
			var tw_ := 52.0 * s
			var th_ := 74.0 * s
			var rect := Rect2(640 - tw_ * 0.5, tray.position.y - th_ + 2, tw_, th_)
			draw_tile(rect, game.focus.tile)


func _draw_my_panel(in_game: bool) -> void:
	var av := Rect2(24, 556, 76, 76)
	rrect(av, Color("f2e8d4"), 10, C_GOLD_DEEP, 2)
	hgrad(Rect2(30, 562, 64, 64), Color("e8a05e"), Color("c06a3a"))
	txt_c("洋", 72, 612, 40, Color(1, 1, 1, 0.92), BRUSH)
	draw_circle(Vector2(100, 560), 12, Color("d9542b"))
	draw_circle(Vector2(100, 560), 12, Color(0, 0, 0, 0))
	txt_c("庄", 100, 565, 12, Color(1, 1, 1))
	# 回合计时盒
	if in_game and not _deal_active and (game.my_turn or game.can_self_hu or game.pending_claim != null):
		var rem: float = game.turn_remaining
		if game.pending_claim != null:
			rem = game.claim_remaining
		var box := Rect2(24, 500, 60, 46)
		rrect(box, Color(0.08, 0.11, 0.18, 0.72), 8, Color(1, 1, 1, 0.18), 1)
		if rem > 0.0:
			txt_c(str(int(ceil(rem))), 54, 533, 26, Color("ffd447"))
	txt("宏狐定制-洋洋", 24, 652, 14, C_CREAM)
	rrect(Rect2(24, 660, 54, 22), Color("239ec2"), 11)
	hgrad(Rect2(30, 662, 42, 8), Color(1, 1, 1, 0.28), Color(1, 1, 1, 0.0))
	txt("胡息", 31, 676, 13, Color(1, 1, 1))
	var hu := 0
	if in_game:
		hu = Rules.analyze(game.hands[Rules.ME], game.melds[Rules.ME]).hu
	txt_outline_c(str(hu), 108, 677, 20, C_GOLD, Color(0.15, 0.1, 0.05, 0.85))


func _draw_opp_panel(in_game: bool) -> void:
	var av := Rect2(1160, 52, 60, 60)
	rrect(av, Color("f2e8d4"), 9, C_GOLD_DEEP, 2)
	hgrad(Rect2(1164, 56, 52, 52), Color("8f9ec9"), Color("566391"))
	txt_c("未", 1190, 96, 32, Color(1, 1, 1, 0.92), BRUSH)
	if in_game and game.current_seat == Rules.OPP and game.result == null and game.turn_remaining > 0.0:
		var box := Rect2(1094, 60, 56, 46)
		rrect(box, Color(0.08, 0.11, 0.18, 0.72), 8, Color(1, 1, 1, 0.18), 1)
		txt_c(str(int(ceil(game.turn_remaining))), 1122, 93, 26, Color("ffd447"))
	txt_r("Beautiful In White 未央", 1252, 140, 13, C_CREAM)
	txt_r("ID: 402585", 1252, 155, 10, Color(1, 1, 1, 0.45))
	rrect(Rect2(1180, 162, 54, 22), Color("239ec2"), 11)
	hgrad(Rect2(1186, 164, 42, 8), Color(1, 1, 1, 0.28), Color(1, 1, 1, 0.0))
	txt("胡息", 1187, 178, 13, Color(1, 1, 1))
	var hu := 0
	if in_game:
		hu = Rules.analyze(game.hands[Rules.OPP], game.melds[Rules.OPP]).hu
	txt_r(str(hu), 1254, 180, 20, C_GOLD)


func _draw_side_buttons() -> void:
	var g := Vector2(1238, 30)
	glossy_circle(g, 16, Color(0.75, 0.82, 0.94, 0.85), Color(0.42, 0.5, 0.68, 0.9))
	txt_c("设", g.x, g.y + 6, 15, Color("162238"))
	_add_hot(Rect2(g.x - 20, g.y - 20, 40, 40), func():
		if not _show_rules:
			_show_settings = not _show_settings)
	var c := Vector2(1238, 196)
	glossy_circle(c, 17, Color(0.85, 0.93, 0.98, 0.9), Color(0.55, 0.68, 0.86, 0.92))
	for i in 3:
		draw_circle(Vector2(c.x - 7 + i * 7, c.y), 2.6, Color("1f3350"))
	_add_hot(Rect2(c.x - 21, c.y - 21, 42, 42), func():
		if not _show_settings and not _show_rules and game.result == null:
			_show_log = not _show_log)


func _draw_my_melds() -> void:
	var ms: Array = game.melds[Rules.ME]
	for mi in ms.size():
		var m = ms[mi]
		var x := 24.0 + mi * 40.0
		for ri in 3:
			draw_tile(Rect2(x, 356 + ri * 44, 35, 46), m.tiles[ri])


func _draw_opp_melds() -> void:
	var ms: Array = game.melds[Rules.OPP]
	for mi in ms.size():
		var m = ms[mi]
		var y := 200.0 + mi * 50.0
		for ci in 3:
			var rect := Rect2(1254 - (3 - ci) * 38, y, 36, 47)
			draw_tile(rect, m.tiles[ci])


func _river_slice(arr: Array, cap: int) -> Array:
	if arr.size() > cap:
		return arr.slice(arr.size() - cap)
	return arr


func _draw_my_river() -> void:
	var arr := _river_slice(game.rivers[Rules.ME], 20)
	for i in arr.size():
		var col := i / 4
		var row := i % 4
		draw_tile(Rect2(8 + col * 26, 172 + row * 36, 24, 34), arr[i])


func _draw_opp_river() -> void:
	var arr := _river_slice(game.rivers[Rules.OPP], 25)
	for i in arr.size():
		var row := i / 5
		var col := i % 5
		draw_tile(Rect2(1256 - (5 - col) * 26, 366 + row * 36, 24, 34), arr[i])


func _draw_hint() -> void:
	if _deal_active:
		return
	var text := game.hint_text()
	if text != "" and game.result == null:
		txt_outline_c(text, 640, 346, 16, C_CREAM, Color(0.03, 0.08, 0.18, 0.85))


func _draw_log() -> void:
	var r := Rect2(900, 224, 348, 320)
	rrect(r, Color(0.05, 0.11, 0.24, 0.9), 12, Color(1, 1, 1, 0.22), 1)
	txt("对局记录", 918, 252, 16, C_GOLD)
	var evs: Array = game.events
	var start: int = max(0, evs.size() - 11)
	var y := 278.0
	for i in range(start, evs.size()):
		txt(evs[i], 918, y, 13, C_CREAM)
		y += 22.0
	txt_r("点击右侧气泡收起", 1232, 532, 11, Color(1, 1, 1, 0.45))


func _draw_hand() -> void:
	_fly_target = null
	_deal_targets = {}
	var hand: Array = game.hands[Rules.ME]
	var cols := Rules.build_hand_columns(hand)
	if cols.is_empty():
		return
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
	var avail := 780.0
	var step := 66.0
	if n > 1:
		step = min(66.0, (avail - tile_w) / float(n - 1))
	step = max(step, 34.0)
	var total_w: float = tile_w + step * float(n - 1)
	var x0: float = 618.0 - total_w * 0.5
	x0 = max(x0, 176.0)
	for ci in n:
		var col: Array = cols[ci]
		var k: int = col.size()
		var x: float = x0 + ci * step
		for ri in k:
			var tile: int = col[ri]
			var from_bottom: int = k - 1 - ri
			var y: float = bottom - tile_h - from_bottom * row_step
			var idx: int = hand.find(tile)
			var sel: bool = idx == game.selected_index and game.my_turn
			if sel:
				y -= 12.0
			if deal_skip.has(tile) and int(deal_skip[tile]) > 0:
				deal_skip[tile] = int(deal_skip[tile]) - 1
				if not _deal_targets.has(tile):
					_deal_targets[tile] = []
				_deal_targets[tile].append(Rect2(x, y, tile_w, tile_h))
				continue
			var drawn: bool = false
			if tile == game.drawn_tile:
				drawn = ri == col.rfind(tile)
			if drawn and draw_flying:
				_fly_target = Rect2(x, y, tile_w, tile_h)
				continue
			draw_tile(Rect2(x, y, tile_w, tile_h), tile, sel, drawn)
			_add_hot(Rect2(x, y - 6.0, tile_w, tile_h + 12.0), func(): game.tap_card(idx))


func _draw_actions() -> void:
	if _deal_active:
		return
	if game.pending_claim != null:
		var opts: Array = game.pending_claim.options
		var items: Array = []
		for o in ["hu", "peng", "chi"]:
			if o in opts:
				items.append(o)
		items.append("pass")
		var cx := 690.0
		var cy := 292.0
		var gap := 86.0
		for it in items:
			var label := "过"
			var ctop := Color("a9bfdc")
			var cbot := Color("6a84ab")
			var rad := 34.0
			if it == "hu":
				label = "胡"
				ctop = Color("f0a24c")
				cbot = Color("c9491f")
				rad = 38.0
			elif it == "peng":
				label = "碰"
				ctop = Color("5fd08e")
				cbot = Color("1f8a52")
			elif it == "chi":
				label = "吃"
				ctop = Color("5fd08e")
				cbot = Color("1f8a52")
			if it == "pass":
				rad = 28.0
				var center0 := Vector2(cx, cy)
				var prog: float = clamp(game.claim_remaining / SdrGame.CLAIM_TIME, 0.0, 1.0)
				draw_arc(center0, rad + 7.0, -PI * 0.5, -PI * 0.5 + TAU * prog, 40, C_GOLD, 4.0)
			var center := Vector2(cx, cy)
			glossy_circle(center, rad, ctop, cbot)
			txt_c(label, cx, cy + 9, 24, Color(1, 1, 1))
			var choice: String = it
			_add_hot(Rect2(cx - rad, cy - rad, rad * 2, rad * 2), func(): game.choose_claim(choice))
			cx += gap
	elif game.can_self_hu:
		var center := Vector2(700, 292)
		var s: float = 1.0 + 0.04 * sin(_time * 5.0)
		glossy_circle(center, 44.0 * s, Color("ff7a5c"), Color("c02b1f"))
		txt_c("自摸", center.x, center.y + 10, 26, Color(1, 1, 1))
		_add_hot(Rect2(center.x - 46, center.y - 46, 92, 92), func(): game.declare_self_hu())
		var pc := Vector2(800, 292)
		glossy_circle(pc, 32, Color("8fbfee"), Color("3f6a9e"))
		txt_c("过", pc.x, pc.y + 8, 20, Color(1, 1, 1))
		_add_hot(Rect2(pc.x - 34, pc.y - 34, 68, 68), func(): game.skip_self_hu())


func _draw_ready() -> void:
	txt("恩施字牌 · 上大人", 150, 424, 16, Color(1, 1, 1, 0.75))
	var pulse := 0.86 + 0.14 * sin(_time * 3.0)
	draw_string_outline(BRUSH, Vector2(146, 512), "准备", HORIZONTAL_ALIGNMENT_LEFT, -1, 60, 8, Color(0.32, 0.07, 0.04, 0.92))
	draw_string_outline(BRUSH, Vector2(146, 512), "准备", HORIZONTAL_ALIGNMENT_LEFT, -1, 60, 5, Color(0.32, 0.07, 0.04, 0.92))
	draw_string(BRUSH, Vector2(146, 512), "准备", HORIZONTAL_ALIGNMENT_LEFT, -1, 60, Color(1.0, 0.83, 0.28, pulse))
	txt("点击「准备」开始牌局", 156, 544, 14, C_CREAM)
	_add_hot(Rect2(128, 440, 250, 116), func(): _begin_game())
	rrect(Rect2(1040, 604, 216, 84), Color(0.05, 0.11, 0.24, 0.55), 12, Color(1, 1, 1, 0.14), 1)
	txt("两人对局 · 人机练习", 1056, 632, 13, C_CREAM)
	txt("庄 22 张 / 闲 21 张", 1056, 654, 12, C_MUTED)
	txt("胡牌 = 6 组 + 2 口，胡息即总分", 1056, 674, 12, C_MUTED)


func _draw_confirm() -> void:
	var c = game.confirm
	draw_rect(Rect2(0, 0, 1280, 720), Color(0, 0, 0, 0.48))
	rrect(Rect2(370, 210, 540, 286), Color("102a55"), 16, C_GOLD_DEEP, 2)
	rrect(Rect2(370, 210, 540, 54), Color("173768"), 16)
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
	draw_rect(Rect2(0, 0, 1280, 720), Color(0, 0, 0, 0.45))
	rrect(Rect2(420, 140, 440, 446), Color("102a55"), 16, C_GOLD_DEEP, 2)
	rrect(Rect2(420, 140, 440, 54), Color("173768"), 16)
	txt_c("设置", 640, 175, 21, C_CREAM)
	_row_toggle("振动反馈", 224, _vibrate, func(): _vibrate = not _vibrate)
	_row_toggle("红字角标（色弱友好）", 280, _colorblind, func(): _colorblind = not _colorblind)
	var b1 := Rect2(470, 334, 340, 46)
	rrect(b1, Color(1, 1, 1, 0.08), 23, Color(1, 1, 1, 0.32), 1)
	txt_c("规则速查", 640, 363, 16, C_CREAM)
	_add_hot(b1, func():
		_show_settings = false
		_show_rules = true)
	var b2 := Rect2(470, 392, 340, 46)
	rrect(b2, Color(1, 1, 1, 0.08), 23, Color(1, 1, 1, 0.32), 1)
	txt_c("返回准备界面", 640, 421, 16, C_CREAM)
	_add_hot(b2, func():
		_show_settings = false
		_show_log = false
		_deal_active = false
		screen = "ready"
		game.stop_to_ready())
	var b3 := Rect2(470, 450, 340, 46)
	rrect(b3, Color("ffd447"), 23)
	txt_c("关闭", 640, 479, 17, Color("2a1c08"))
	_add_hot(b3, func(): _show_settings = false)
	txt_c("上大人 · Godot 版 v1.0", 640, 552, 12, Color(1, 1, 1, 0.4))


func _draw_rules() -> void:
	draw_rect(Rect2(0, 0, 1280, 720), Color(0, 0, 0, 0.5))
	rrect(Rect2(240, 46, 800, 628), Color("102a55"), 16, C_GOLD_DEEP, 2)
	rrect(Rect2(240, 46, 800, 54), Color("173768"), 16)
	txt_c("规则速查 · 恩施上大人", 640, 81, 21, C_CREAM)
	var body := "· 牌张：24 字「上大人孔乙己化三千七十士尔小生八九子佳作仁可知礼」各 4 张，共 96 张。\n" \
		+ "· 对局：两人局。本家（庄）持 22 张先出牌，闲家持 21 张；轮流摸一张、打一张。\n" \
		+ "· 胡牌：凑齐 6 组 + 2 口。组 = 原句（同轮三字，如「上大人」）或克（同字三张）；口 = 对子。\n" \
		+ "· 胡息：荤牌（上大人 / 孔乙己 / 化三千）的克 +6 胡、原句 +3 胡；其余组与口不加胡。\n" \
		+ "· 起胡：庄家 12 胡起胡，闲家 11 胡起胡。胡息同时就是结算总分。\n" \
		+ "· 吃碰：对手打出的牌可以吃（补齐同轮原句）或碰（手中有对子）；碰吃后需打出一张，当轮不可胡。\n" \
		+ "· 防误：拆开已成型原句或克、或有吃碰不选而过牌时，会弹窗二次确认。\n" \
		+ "· 操作：点选一张手牌会抬起，再点一次打出；新摸的牌左上角有红点标记。\n" \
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
		_show_settings = true)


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
			var r: int = int(tiles[0]) / 3
			var hu := 0
			if r < 3:
				hu = 6 if g.type == Rules.MELD_PENG else 3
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


func _draw_result_row(seat: int, y: float) -> void:
	var res = game.result
	var is_winner: bool = not res.draw and seat == res.winner_seat
	rrect(Rect2(20, y, 1240, 168), Color(1, 1, 1, 0.055), 14, Color(1, 1, 1, 0.1), 1)
	var lab := "本家" if seat == Rules.ME else "闲家"
	draw_string(BRUSH, Vector2(34, y + 52), lab.substr(0, 1), HORIZONTAL_ALIGNMENT_LEFT, -1, 26, C_GOLD)
	draw_string(BRUSH, Vector2(34, y + 84), lab.substr(1, 1), HORIZONTAL_ALIGNMENT_LEFT, -1, 26, C_GOLD)
	var av := Rect2(88, y + 18, 62, 62)
	rrect(av, Color("f2e8d4"), 10, C_GOLD_DEEP, 2)
	var c0: Color = Color("e8a05e") if seat == Rules.ME else Color("8f9ec9")
	var c1: Color = Color("c06a3a") if seat == Rules.ME else Color("566391")
	hgrad(Rect2(92, y + 22, 54, 54), c0, c1)
	txt_c("洋" if seat == Rules.ME else "未", 119, y + 63, 32, Color(1, 1, 1, 0.92), BRUSH)
	txt(game.names[seat], 166, y + 44, 18, C_CREAM)
	txt("ID: " + game.ids[seat], 166, y + 66, 12, C_MUTED)
	if is_winner:
		var badge := "自摸" if res.self_draw else "接胡"
		rrect(Rect2(166, y + 78, 54, 24), Color("e08a2e"), 12)
		txt_c(badge, 193, y + 96, 13, Color(1, 1, 1))
	# 牌列
	var cols := _result_columns(seat)
	var tw_ := 30.0
	var th_ := 42.0
	var row_step := 34.0
	var x := 300.0
	var base_y := y + 146.0
	for c in cols:
		var tiles: Array = c.tiles
		var k: int = tiles.size()
		for ri in k:
			var from_bottom: int = k - 1 - ri
			draw_tile(Rect2(x, base_y - th_ - from_bottom * row_step, tw_, th_), tiles[ri])
		if c.hu >= 0:
			txt_c("+%d" % c.hu if c.hu > 0 else "0", x + tw_ * 0.5, y + 163, 13, C_GOLD if c.hu > 0 else C_MUTED)
		x += tw_ + 7.0
	# 右侧统计
	var hu_show: int = res.hu if is_winner else Rules.analyze(game.hands[seat], game.melds[seat]).hu
	var mingtang: int = res.win.groups.size() if is_winner and res.win != null else 0
	var fan: int = 0
	if not res.draw:
		fan = res.fan if seat == Rules.ME else -res.fan
		if seat != res.winner_seat:
			fan = -abs(fan)
	txt("胡息", 930, y + 42, 16, C_MUTED)
	txt_r(str(hu_show), 1230, y + 44, 20, C_CREAM)
	txt("名堂", 930, y + 76, 16, C_MUTED)
	txt_r(str(mingtang), 1230, y + 78, 20, C_CREAM)
	txt("总分", 930, y + 114, 16, C_MUTED)
	var fan_color := C_GOLD if fan > 0 else (Color("ff8b78") if fan < 0 else C_CREAM)
	txt_r(("%+d" % fan) if fan != 0 else "0", 1230, y + 118, 26, fan_color)


func _draw_result() -> void:
	var res = game.result
	draw_rect(Rect2(0, 0, 1280, 720), Color(0.03, 0.13, 0.34, 0.95))
	vgrad(Rect2(0, 0, 1280, 120), Color(0.10, 0.25, 0.55, 1.0), Color(0.03, 0.13, 0.34, 0.9))
	var title := "流局"
	var tc := Color("cfe2ff")
	if not res.draw:
		if res.winner_seat == Rules.ME:
			title = "胜利"
			tc = Color("ffd447")
		else:
			title = "失败"
			tc = Color("b9c6dd")
	# 绶带
	draw_colored_polygon(PackedVector2Array([Vector2(540, 28), Vector2(575, 28), Vector2(575, 72), Vector2(540, 72), Vector2(556, 50)]), Color("8e2a1c"))
	draw_colored_polygon(PackedVector2Array([Vector2(740, 28), Vector2(705, 28), Vector2(705, 72), Vector2(740, 72), Vector2(724, 50)]), Color("8e2a1c"))
	rrect(Rect2(560, 10, 160, 64), Color("c9472a") if not res.draw else Color("3d5b8c"), 10, C_GOLD, 3)
	txt_outline_c(title, 640, 60, 42, tc, Color(0.3, 0.08, 0.04, 0.9), BRUSH)
	_draw_result_row(Rules.ME, 68)
	_draw_result_row(Rules.OPP, 244)
	var b1 := Rect2(470, 602, 190, 50)
	glossy_rrect(b1, Color("4ec07c"), Color("24804c"), 12)
	txt_c("查看牌桌", 565, 634, 18, Color(1, 1, 1))
	_add_hot(b1, func():
		hide_result = true
		_show_log = false)
	var b2 := Rect2(686, 602, 150, 50)
	glossy_rrect(b2, Color("f2b14c"), Color("c77e1e"), 12)
	txt_c("分享", 761, 634, 18, Color(1, 1, 1))
	_add_hot(b2, func(): _share_result())
	var b3 := Rect2(862, 602, 190, 50)
	glossy_rrect(b3, Color("4aa8ee"), Color("1f6cb4"), 12)
	txt_c("下一局", 957, 634, 18, Color(1, 1, 1))
	_add_hot(b3, func():
		game.game_no = game.game_no % Rules.GAMES_PER_ROOM + 1
		_begin_game())


## 摸牌飞行：本家从牌堆托盘飞入对应手牌槽位；对手飞向右侧头像区（牌背）。
func _draw_flying_tile() -> void:
	if game.result != null or hide_result:
		return
	var p := _draw_fly_progress()
	if p >= 1.0:
		return
	var e: float = p * p * (3.0 - 2.0 * p)
	var start_c := Vector2(640, 136)
	var is_me: bool = str(game.focus.label).begins_with("我")
	if is_me:
		if _fly_target == null:
			return
		var end_rect: Rect2 = _fly_target
		var sz: Vector2 = Vector2(52, 74).lerp(end_rect.size, e)
		var c: Vector2 = start_c.lerp(end_rect.get_center(), e) + Vector2(0, -sin(PI * e) * 40.0)
		draw_tile(Rect2(c - sz * 0.5, sz), int(game.focus.tile))
	else:
		var end_rect2 := Rect2(1114, 116, 28, 40)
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
		else:
			end_c = Vector2(1114, 128)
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
	_show_log = false
	_fly_target = null
	_deal_flys.clear()
	game.start()
	_deal_active = game.dealing


func glossy_rrect(rect: Rect2, top: Color, bottom: Color, radius: int) -> void:
	rrect(Rect2(rect.position + Vector2(0, 3), rect.size), Color(0, 0, 0, 0.3), radius)
	rrect(rect, bottom.darkened(0.12), radius)
	rrect(rect.grow(-2.0), top, radius - 2)
	var hl := Rect2(rect.position + Vector2(radius * 0.6, 3), Vector2(rect.size.x - radius * 1.2, rect.size.y * 0.4))
	rrect(hl, Color(1, 1, 1, 0.16), radius - 3)


func _share_result() -> void:
	var res = game.result
	var text := "上大人对局结算："
	if res.draw:
		text += "流局"
	else:
		text += "%s %s胡牌，胡息 %d，总分 %s%d" % [res.winner_name, "自摸" if res.self_draw else "接胡", res.hu, "+" if res.winner_seat == Rules.ME else "-", res.hu]
	for s in 2:
		text += "\n%s 胡息 %d" % [game.names[s], Rules.analyze(game.hands[s], game.melds[s]).hu]
	DisplayServer.clipboard_set(text)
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
	_deal_flys.clear()
	game.stop_to_ready()
	game.running = true
	game.result = null
	hide_result = false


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
	elif demo == "claim":
		_demo_base()
		game.hands[Rules.ME] = [0, 0, 1, 1, 3, 4, 4, 9, 10, 10, 12, 13, 14, 15, 15, 16, 17, 18, 18]
		game.hands[Rules.ME].sort()
		game.melds[Rules.ME] = [{"type": "seq", "tiles": [6, 7, 8]}]
		game.hands[Rules.OPP] = [0, 1, 2, 3, 3, 5, 5, 9, 11, 12, 13, 19, 20, 22, 23]
		game.hands[Rules.OPP].sort()
		game.melds[Rules.OPP] = [{"type": "peng", "tiles": [21, 21, 21]}]
		game.rivers[Rules.ME] = [2, 5, 8, 11, 19]
		game.rivers[Rules.OPP] = [10, 13, 20, 22, 7, 17]
		game.wall = 41
		game.current_seat = Rules.OPP
		game.focus = {"tile": 15, "label": "未央 打出", "seq": 1}
		game.pending_claim = {"tile": 15, "from": Rules.OPP, "options": ["peng", "chi"]}
		game.claim_remaining = 11.0
		game.events = ["牌局开始，庄家洋洋先出牌", "未央 碰「可」", "未央 打出「八」"]
		await get_tree().create_timer(0.3).timeout
	elif demo == "draw":
		_demo_base()
		game.hands[Rules.ME] = [0, 0, 1, 1, 2, 3, 3, 4, 5, 6, 7, 8, 9, 10, 10, 11, 12, 12, 14, 15, 16, 23]
		game.hands[Rules.ME].sort()
		game.hands[Rules.OPP] = [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 19, 20, 22]
		game.rivers[Rules.ME] = [2, 5, 8, 11, 19]
		game.rivers[Rules.OPP] = [10, 13, 20, 22, 7]
		game.wall = 30
		game.current_seat = Rules.ME
		game.my_turn = true
		game.drawn_tile = 23
		game.turn_remaining = 15.0
		game.events = ["牌局开始，庄家洋洋先出牌", "我 摸牌「礼」"]
		game.focus = {"tile": 23, "label": "我 摸牌", "seq": 1}
		await get_tree().create_timer(0.12).timeout
	elif demo == "selfhu":
		_demo_base()
		game.hands[Rules.ME] = [0, 0, 0, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 21, 21, 23, 23]
		game.hands[Rules.ME].sort()
		game.hands[Rules.OPP] = [0, 1, 1, 2, 3, 4, 5, 6, 9, 10, 11, 12, 13, 19, 20, 22, 23]
		game.hands[Rules.OPP].sort()
		game.rivers[Rules.ME] = [2, 5, 8, 11, 19]
		game.rivers[Rules.OPP] = [10, 13, 20, 22, 7]
		game.wall = 30
		game.current_seat = Rules.ME
		game.my_turn = true
		game.can_self_hu = true
		game.turn_remaining = 14.0
		game.drawn_tile = 23
		game.focus = {"tile": 23, "label": "我 摸牌", "seq": 1}
		await get_tree().create_timer(0.3).timeout
	elif demo == "result" or demo == "lose":
		_demo_base()
		if demo == "result":
			var wh := [0, 0, 0, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 21, 21, 23, 23]
			game.hands[Rules.ME] = wh
			game.hands[Rules.ME].sort()
			game.hands[Rules.OPP] = [0, 1, 1, 2, 3, 4, 5, 5, 6, 7, 9, 10, 11, 12, 13, 19, 20, 22, 23]
			game.hands[Rules.OPP].sort()
			game.melds[Rules.OPP] = [{"type": "seq", "tiles": [15, 16, 17]}]
			game.rivers[Rules.ME] = [2, 5, 8, 11, 19]
			game.rivers[Rules.OPP] = [10, 13, 20, 22, 7, 17]
			game.wall = 18
			game.events = ["牌局开始，庄家洋洋先出牌", "我 摸牌「礼」"]
			game._end_win(Rules.find_wins(game.hands[Rules.ME], []), Rules.ME, true)
		else:
			var wh2 := [0, 0, 0, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 21, 21, 23, 23]
			game.hands[Rules.OPP] = wh2
			game.hands[Rules.OPP].sort()
			game.hands[Rules.ME] = [0, 0, 1, 2, 3, 4, 4, 5, 7, 9, 10, 11, 12, 14, 15, 15, 18, 18, 19, 20, 21]
			game.hands[Rules.ME].sort()
			game.rivers[Rules.ME] = [2, 5, 8, 11, 19]
			game.rivers[Rules.OPP] = [10, 13, 20, 22, 7, 17]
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
		await get_tree().create_timer(0.10 if demo == "draw" or demo == "deal" else 0.45).timeout
		await get_tree().process_frame
		await get_tree().process_frame
		await RenderingServer.frame_post_draw
		var img := get_viewport().get_texture().get_image()
		img.save_png(shot)
		get_tree().quit()
