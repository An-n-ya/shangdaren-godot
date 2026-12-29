extends SceneTree
## 使用真实牌桌与引擎，覆盖局内辅助和结算。测试不读写玩家偏好。

const Portraits := preload("res://scripts/portraits.gd")

class SoundRecorder extends "res://scripts/table_sounds.gd":
	var calls := []

	func play(key: String, _pitch := 1.0, _db := 0.0) -> void:
		if enabled:
			calls.append(key)


var failures := 0
var v


func check(ok: bool, label: String) -> void:
	if not ok:
		printerr("  FAIL ", label)
		failures += 1
	else:
		print("  PASS ", label)


func frames(n := 3) -> void:
	for i in n:
		await process_frame


func ids(chars: String) -> Array:
	var tiles := []
	for c in chars:
		tiles.append(Rules.CHARS.find(c))
	return tiles


func fixture(chars: String, exposed: Array = []) -> void:
	v._demo_base()
	v.game.engine.rules = Rules.new(Rules.DEFAULT, 4)
	v.game.river.clear()
	v.game.hands[0] = ids(chars)
	v.game.hands[0].sort()
	v.game.melds[0] = []
	for seq in exposed:
		v.game.melds[0].append({"type": "seq", "tiles": ids(seq)})


func _initialize() -> void:
	v = load("res://scenes/Main.tscn").instantiate()
	v._preferences_path = ""
	v._sounds.free()
	v._sounds = SoundRecorder.new()
	root.add_child(v)
	await frames()
	await preferences()
	await night_and_portraits()
	await claims()
	await gangs()
	await waits()
	await movement()
	await discard_sounds()
	await scoring()
	v.game.stop_to_ready()
	v.screen = "table"
	v._music_enabled = false
	check(v._music.stream_paused, "局内关闭音乐时暂停播放")
	v._music_enabled = true
	v._music.seek(v._music.stream.get_length() - 0.1)
	await create_timer(0.45).timeout
	check(v._music.playing and v._music.get_playback_position() < 1.0, "牌局曲尾自动回到开头")
	v._music.stop()
	v.queue_free()
	await create_timer(0.2).timeout
	print("== 牌桌反馈：", "全部通过" if not failures else "失败 %d 项" % failures, " ==")
	quit(1 if failures else 0)


func preferences() -> void:
	var temp := FileAccess.create_temp(FileAccess.WRITE, "table-test-", "cfg", true)
	var path := temp.get_path_absolute()
	temp.close()
	v._preferences_path = path
	v._handle_tap(v.SETTINGS_RECT.get_center())
	await frames()
	for point in [Vector2(540, 310), Vector2(540, 384), Vector2(380, 310),
			Vector2(540, 332), Vector2(380, 384), Vector2(540, 332)]:
		v._handle_tap(point)
		await frames()
	check(not v._sounds.enabled and not v._assist and v._reduced_motion and v._show_counts, "四项偏好可独立切换")
	check(v._music.playing and not v._music.stream_paused, "关闭纸牌音效不打断背景音乐")
	v._handle_tap(Vector2(920, 236))
	await frames()
	check(v._music.stream_paused, "背景音乐可单独暂停")
	v._handle_tap(Vector2(380, 236))
	await frames()
	check(v._use_roots, "默认以根为单位显示")
	v._handle_tap(v.UNIT_TOGGLE_POS + Vector2(8, 0))
	await frames()
	check(not v._use_roots, "设置开关可切换为按胡显示")
	v._use_roots = true
	v._music_enabled = true
	v._sounds.enabled = true
	v._assist = true
	v._reduced_motion = false
	v._show_counts = false
	v._load_preferences()
	check(not v._sounds.enabled and not v._assist and v._reduced_motion and v._show_counts, "重载保留开关和牌表选择")
	check(v._music.stream_paused, "重载保留背景音乐开关")
	check(not v._use_roots, "重载保留胡/根单位切换")
	v._use_roots = true
	v._music_enabled = true
	DirAccess.remove_absolute(path)
	v._preferences_path = ""
	v._handle_tap(Vector2(874, 560))
	await frames()
	check(not v._show_settings, "关闭设置")
	v._assist = true
	v._reduced_motion = false
	v._show_counts = false
	v._sounds.enabled = true
	var distinct := {}
	for clip in v._sounds._clips.values():
		distinct[clip.data.hex_encode().hash()] = clip.data.size() > 1000
	check(distinct.size() == 4 + v._sounds.LANDINGS.size() and false not in distinct.values(),
		"取牌、发牌、轻点、印章和不同落牌声均有独立的 PCM 片段")


func night_and_portraits() -> void:
	var start: float = v._scene_time
	await frames()
	check(v._scene_time > start and v._night.swing(1) > 0 and v._night.swing(3) < 0, "夜景持续更新，灯笼往复摆动")
	v._reduced_motion = true
	var frozen: float = v._scene_time
	await frames()
	var sky: ShaderMaterial = v._night._painting.material
	check(v._scene_time == frozen and is_equal_approx(sky.get_shader_parameter("seconds"), frozen),
		"减少动画同时停止灯笼、月光、薄雾和水面")
	v._reduced_motion = false
	await frames()
	check(sky.get_shader_parameter("seconds") > frozen, "恢复动画后夜景从暂停处继续")
	for opening in [0.0, 0.5, 1.0]:
		var frame: Rect2 = v._night.landscape(opening)
		check(frame.encloses(Rect2(0, 0, 1280, lerpf(280, 390, opening))), "开场进度 %.1f 远景覆盖桌沿" % opening)
	var rows := {"洋洋": 2, "未央": 1, "阿杰": 0}
	for seat in Rules.SEATS:
		var valid := true
		for mood in Portraits.Mood.size():
			for uv in v._portraits._uv[seat][mood]:
				if Vector2i(uv * 3) != Vector2i(mood, rows[v.game.names[seat]]):
					valid = false
		check(valid, "%s 三种表情均取自对应图格" % v.game.names[seat])
		check(Portraits.mood_for(seat, true, {"draw": true}) == Portraits.Mood.IDLE, "流局恢复闲坐")
		var result := {"draw": false, "winner_seat": seat}
		check(Portraits.mood_for(seat, false, result) == Portraits.Mood.WIN
			and Portraits.mood_for((seat + 1) % 3, true, result) == Portraits.Mood.IDLE, "仅赢家庆祝")
	v._demo_base()
	v.game.engine.current_seat = Rules.OPP2
	check(v._seat_active(Rules.OPP2) and not v._seat_active(Rules.ME), "对手回合显示对应角色专注")
	v.game._await_claim(15, Rules.OPP2, ["peng"])
	check(not v._seat_active(Rules.OPP2) and v._seat_active(Rules.ME), "等待吃碰决定时专注转给玩家")


func claims() -> void:
	for values in [Vector3i.ZERO, Vector3i(60, 80, 90)]:
		v._grip.values = values
		fixture("上大孔乙七十尔小生八八九子佳作寿", ["化三千"])
		var before: Array = v.game.hands[0].duplicate()
		var options := SdrGame.claim_options(v.game.engine.claim_actions(0, 15, 2))
		v.game._await_claim(15, 2, options)
		await frames()
		var data: Dictionary = v._hints.claims(v.game)
		check(data.peng.hu == 10 and data.peng.delta == 2 and not data.has("chi"),
			"碰牌预览按整体重新计分，不显示吃")
		var peng: Vector2 = v._action_hits.peng.get_center()
		check(not v._action_hits.has("chi"), "有搭子也不显示吃牌按钮")
		v._on_pointer_move(peng)
		await frames()
		check(marked_tiles() == [15, 15], "悬停碰只亮两个八")
		v._on_pointer_down(peng)
		await frames()
		check(marked_tiles() == [15, 15] and v.game.pending_claim != null, "按住碰预览两个八")
		v._on_pointer_up(Vector2(80, 290))
		check(v.game.pending_claim != null and v.game.hands[0] == before and v.game.melds[0].size() == 1,
			"滑出取消，试算不改变真实牌局")
		v._on_pointer_down(peng)
		v._on_pointer_up(peng)
		await frames()
		check(v.game.pending_claim == null and v._claim_marks.is_empty(), "松开同一按钮即执行并清空预览")
	fixture("八八八九子")
	v.game._await_claim(15, 1, ["peng"])
	await frames()
	v._on_pointer_move(v._action_hits.peng.get_center())
	await frames()
	check(v._claim_marks.keys() == [0, 1] and not v._hints.claims(v.game).has("chi"), "三同字只选两张，非上家不显示吃")
	v.game.claim_remaining = 0
	await frames()
	check(v._claim_marks.is_empty() and v._hover_action == "", "响应超时不残留高亮")


func gangs() -> void:
	for values in [Vector3i.ZERO, Vector3i(60, 80, 90)]:
		v._grip.values = values
		fixture("孔孔孔化化化七十士尔小生八九子上大人寿")
		v.game.engine.river_seats.clear()
		v.game.engine.current_seat = 2
		v.game.hands[2] = [3]
		v.game.engine.wall_tiles = [23]
		v.game._present(v.game.engine.step([{"type": "discard", "seat": 2, "tile": 3}]))
		v.game._run_game(v.game._run_id)
		await frames()
		check(v._action_hits.has("gang") and "可抛、碰" in v.game.hint_text(), "接杠和碰可同时选择")
		var point: Vector2 = v._action_hits.gang.get_center()
		v._on_pointer_down(point)
		await frames()
		check(marked_tiles() == [3, 3, 3] and v._hints.claims(v.game).gang.delta == 2,
			"杠预览只亮三张孔，扣除暗克后净增两胡")
		v._on_pointer_up(point)
		await frames()
		check(v._fx.kind == "claim" and v._fx.items.size() == 4
			and v._fx.items.filter(func(item): return item.from == v.CENTER_RECT).size() == 1,
			"杠从牌河取一张，从手中取三张")
		for i in 180:
			if v.game.can_self_hu:
				break
			await process_frame
		check(v.game.can_self_hu and v.game.drawn_tile == 23 and v.game.wall == 0
			and v._desk._used == 21, "杠后补摸寿可自摸，显示全部 21 张")
		v.game.declare_self_hu()
		await frames()
		v._skip_score()
		check(v._score_total() == 14 and "孔孔孔孔 +1.5 根" in v._share_text(), "明抛按一组 1.5 根（6 胡）计算")

	fixture("孔孔孔孔化化化化七")
	v.game.engine.wall_tiles = [23]
	v.game._run_game(v.game._run_id)
	await frames()
	check(v.game.turn_gangs.size() == 2 and v._can_discard_hand(), "两个暗杠可任选或直接弃牌")
	var second: Vector2 = v._action_hits[v.game.turn_gangs.keys()[1]].get_center()
	v._on_pointer_down(second)
	v._on_pointer_up(second)
	await frames()
	check(v.game.melds[0][0].tiles == [6, 6, 6, 6] and v._fx.items.size() == 4
		and v._fx.items.all(func(item): return item.from != v.CENTER_RECT), "暗杠选中第二组，四张都从手中飞出")

	fixture("孔化")
	v.game.melds[0] = [{"type": "peng", "tiles": [3, 3, 3]}, {"type": "seq", "tiles": [9, 10, 11]}]
	v.game.engine.wall_tiles = [23]
	v.game._run_game(v.game._run_id)
	await frames()
	check(v.game.turn_gangs.is_empty() and v._can_discard_hand(), "碰过的牌摸到第四张也不显示补抛")


func marked_tiles() -> Array:
	var result := []
	for index in v._claim_marks:
		result.append(v.game.hands[0][index])
	return result


func waits() -> void:
	for low in [false, true]:
		var hand := "上大人尔小生八子佳寿寿" if low else "上大人孔乙己七七七尔小生八子佳寿寿"
		fixture(hand, ["化三千", "孔乙己", "七十士"] if low else ["化三千"])
		v.game.river.assign([16, 16])
		v.game.my_turn = true
		await frames()
		var slot: Dictionary = v._hand_slots.filter(func(s): return s.tile == 18)[0]
		v._on_pointer_move(slot.rect.get_center())
		await frames()
		check(v._match_tile == 18, "悬停命中佳")
		var report: Dictionary = v._hints.waits(v.game, 18)
		if low:
			check(report.live.size() == 1 and report.live[0].tile == 23 and report.live[0].hu == 12
				and report.short[0].hu == 8, "三明句来九不足 12 胡，来寿成克可胡")
		else:
			check(report.live.size() == 2 and report.live[0] == {"tile": 16, "hu": 12.0, "count": 2, "self_only": true}
				and "九（自摸） ×2" in v._turn_hint() and "寿 ×2" in v._turn_hint(), "拟打佳后听九或寿，未见数含对手暗手")
		var hint: String = v._turn_hint()
		v.game.hands[1] = [16, 16]
		v._hints.reset()
		check(v._turn_hint() == hint, "对手暗牌变化不影响提示")
		v.game.river.append_array([16, 16, 23, 23])
		v._hints.reset()
		check("全部见过" in v._turn_hint() and v._hints.waits(v.game, 18).live.is_empty(), "九和寿全部见过后不提示活听")
		v._assist = false
		await frames()
		check(v._match_tile == -1 and v._turn_hint() == v.game.hint_text(), "关闭辅助不再标记或试算选牌")
		v._assist = true
	fixture("上大人尔小生八九子寿寿", ["化三千", "孔乙己", "七十士"])
	v.game.my_turn = true
	await frames()
	check("牌型已齐" in v._turn_hint() and "还差 1 根" in v._turn_hint(), "摸到九仍未达门槛时以根提示差额")
	v._use_roots = false
	check("牌型已齐" in v._turn_hint() and "还差 4 胡" in v._turn_hint(), "切换按胡后以胡提示差额")
	v._use_roots = true


func movement() -> void:
	fixture("上大孔乙七十尔小生八八九子佳作寿", ["化三千"])
	v.game.my_turn = true
	await frames()
	var src: Vector2 = v._hand_slots[0].rect.get_center()
	v._on_pointer_move(src)
	await frames(8)
	check(v._hover_weights.get(0, 0.0) > 0, "悬停抬边")
	v._on_pointer_down(src)
	var dest := src + Vector2(195, -15)
	v._on_pointer_move(dest)
	var tilt: float = v._drag.tilt
	await frames(8)
	check(tilt > 0 and absf(v._drag.tilt) < tilt, "右拖时牌尾滞后，停手时回正")
	v._on_pointer_up(dest)
	check(v._returning != null, "无效落点触发回落")
	await create_timer(v.RETURN_TIME + 0.05).timeout
	check(v._returning == null and v.game.river.is_empty(), "回落完成且不出牌")


func discard_sounds() -> void:
	for drag in [false, true]:
		fixture("上大人孔乙")
		v.game._run_game(v.game._run_id)
		await frames()
		var src: Vector2 = v._hand_slots[0].rect.get_center()
		var dest := Vector2(640, 230)
		if not drag:
			v._handle_tap(src)
			await frames()
		v._sounds.calls.clear()
		v._on_pointer_down(src)
		if drag:
			v._on_pointer_move(dest)
		v._on_pointer_up(dest if drag else src)
		await frames()
		var action := "拖拽" if drag else "点选"
		check(v._fx.kind == "discard" and v._sounds.calls.is_empty(), action + "出牌途中没有摩擦声")
		v._focus_t = v._time - SdrGame.DISCARD_FLIGHT
		await frames()
		check(v._sounds.calls == ["land"], action + "出牌只在落桌时响一次")


func scoring() -> void:
	for reduce in [false, true]:
		v._reduced_motion = reduce
		fixture("上大人孔乙己七七七尔小生八九子寿寿", ["化三千"])
		v.game.focus = {"kind": "draw", "tile": 16, "seat": 0, "seq": 348}
		v.game._present(v.game.engine.step([{"seat": 0, "type": "self"}]))
		await frames()
		check(v._winning_tile == 16 and v._score_columns.filter(func(c): return c.has("winning")).size() == 1,
			"自摸九只强调一张暗手牌")
		if not reduce:
			check(not v._sealed and v._score_total() == 0, "展开时从零计分")
			for i in 7:
				v._score_start = v._time - v.SCORE_START - i * v.SCORE_STEP - 0.01
				v._tick_score()
				check(v._scored == i + 1 and v._score_total() == [4, 8, 8, 12, 12, 12, 12][i],
					"计分第 %d 列，零胡明句和对子也保留" % (i + 1))
			v._score_start = v._time - v._seal_time() - 0.01
			v._tick_score()
		check(v._sealed and v._score_total() == v.game.result.hu, "正常计分和减少动画都以正确总分结束")
