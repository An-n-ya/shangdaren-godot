extends TableDraw
## 牌桌主界面：准备/房间/匹配/对局/结算，全自绘 UI 与点击命中。

@export var rule_set: RuleSet = Rules.DEFAULT

const Portraits := preload("res://scripts/portraits.gd")
var _portraits := Portraits.new()
const Profile := preload("res://scripts/player_profile.gd")
const RoundSnapshot := preload("res://scripts/round_snapshot.gd")
const RoundReplay := preload("res://scripts/round_replay.gd")
var _live_game: SdrGame
var _replay: RoundReplay
var _replay_timer := 0.0
var _replay_scrubbing := false
var _previous_screen := ""
var _replay_time := ""
var _round_snapshot := PackedByteArray()
var _profile: Profile
var _profile_page := preload("res://scripts/profile_page.gd").new()
var _scene_time := 0.0
var game: SdrGame
var screen := "ready"
var hide_result := false
var _hot: Array = []
var _show_counts := false
var _assist := true
var _reduced_motion := false
var _use_roots := true
var _hints := preload("res://scripts/table_hints.gd").new()
var _sounds := preload("res://scripts/table_sounds.gd").new()
var _music := AudioStreamPlayer.new()
var _music_enabled := true:
	set(value):
		_music_enabled = value
		if _music.is_inside_tree():
			if value and not _music.playing:
				_music.play()
			_music.stream_paused = not value

var _hover_index := -1
var _hover_action := ""
var _action_press := ""
var _action_hits := {}
var _match_tile := -1
var _claim_marks := {}
var _hover_weights := {}
var _selected_seen := -1
var _selected_at := 0.0
var _returning: Variant = null
var _score_start := 0.0
var _score_columns := []
var _scored := 0
var _sealed := false
var _review := false
var _winning_tile := -1
const Grip := preload("res://scripts/hand_grip.gd")
var _grip := Grip.new()
var _editing_grip := false
var _saved_grip := Vector3i.ZERO
var _grip_slider := -1
var _preferences_path := "user://grip.cfg"
enum SettingsTab { GAME, DISPLAY, AUDIO, AI }
const SETTINGS_TABS := ["牌局设置", "显示与手牌", "声音与振动", "智能对局"]
var _settings_tab := SettingsTab.GAME
var _show_settings := false
const RulesGuide := preload("res://scripts/rules_guide.gd")
var _rules_page := RulesGuide.Page.WIN
var _show_rules := false
var _vibrate := true
var _rules_from_settings := false
const Room := preload("res://scripts/room.gd")
const RoomDraw := preload("res://scripts/room_draw.gd")
var _net := preload("res://scripts/online.gd").new()
var _digits := ""
var _saved_room := ""
var _dealer := 0
var _online_round := 0
var _room: Room
var _matcher: Room.LocalMatcher
var _arrivals := [-1.0, -1.0, -1.0]
var _match_t := 0.0
var _opening_t := 0.0
var _action_t := 0.0
var _self_available := false
var _time := 0.0
var _focus_seq_seen := -1
var _focus_t := -99.0
var _result_seq_seen := 0
var _claim_seq_seen := 0
var _updates := preload("res://scripts/update_status.gd").new()
var _update_acknowledged := false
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
const TABLE_RECT := Rect2(134, 596, 112, 50)
const REPLAY_RECT := Rect2(256, 596, 78, 50)
const SHARE_RECT := Rect2(344, 596, 78, 50)
const NEXT_RECT := Rect2(898, 591, 244, 60)
const START_RECT := Rect2(484, 508, 312, 78)
const RULES_RECT := Rect2(1060, 10, 124, 42)
const FRIENDS_RECT := Rect2(484, 601, 312, 68)
const CREATE_DURATION := 0.94
const ROOM_CAMERA := 0.43
const MATCH_HOLD := 0.80
const OPENING_DURATION := 0.74
const DEAL_BACK_FLY := 0.18 / SdrGame.DEAL_SPEED
const DEAL_ALIGN := 0.52
const DISCARD_PULL := 0.43
const CLAIM_FLY := 0.39
const CENTER_RECT := Rect2(620.5, 187, 39, 39 * LONG_RATIO)
const HINT_Y := 136.0
const AVATAR_RECT := Rect2(1191, 57, 72, 72)
const AVATAR2_RECT := Rect2(17, 57, 72, 72)
const SELF_RECT := Rect2(19, 641, 64, 64)
const COUNTS_TOGGLE := Rect2(1200, 596, 58, 84)
const COUNTS_PANEL := Rect2(1046, 356, 218, 325)
const COUNT_CELL := Vector2(66, 34)
const REVIEW_RECT := Rect2(432, 596, 124, 50)
const RETURN_TIME := 0.18
const SETTINGS_RECT := Rect2(1200, 10, 64, 40)
const DISCARD_LINE_Y := 300.0
const CARD_SIZE := Vector2(60.0, 60.0 * LONG_RATIO)
const REPLAY_BAR := Rect2(206, 658, 814, 46)
const REPLAY_TRACK := Rect2(230, 677, 676, 8)
const REPLAY_CONTROLS := Rect2(1036, 494, 228, 210)
const REPLAY_BACK := Rect2(20, 12, 118, 38)
const REPLAY_VIEW := Rect2(1078, 12, 182, 38)
const REPLAY_HAND_LIFT := 24.0
const UNIT_TOGGLE_RECT := Rect2(512, 204, 450, 64)
const FACE_PREVIEWS := [Rect2(512, 204, 218, 180), Rect2(744, 204, 218, 180)]
const GRIP_BUTTON := Rect2(512, 448, 450, 46)
const UPDATE_CHECK_RECT := Rect2(848, 132, 114, 38)
const GRIP_CANCEL := Rect2(300, 53, 90, 44)
const GRIP_RESET := Rect2(748, 53, 114, 44)
const GRIP_DONE := Rect2(876, 53, 100, 44)
const GRIP_TRACK := Rect2(510, 139, 348, 0)
const GRIP_ROWS := [["手牌弧度", "平直", "弯曲"], ["列内紧凑度", "宽松", "紧凑"], ["列间覆盖度", "分开", "重叠"]]
const SAMPLE_HAND := [[0, 1, 2], [3, 4, 5], [6, 7, 8], [9, 9, 9, 9], [12, 13, 14], [15, 16], [18, 20]]
const Guests := preload("res://scripts/guests.gd")
var _guest_slot := 0
var _guest_error := ""
var _lineup := [0, 1, 0]
var _coach := 0
var _suggestion := ""
var _suggested_tile := -1
var _coach_key := []
var _choosing_model := false

var _hand_cols: Array = []
var _hand_slots: Array = []
var _hand_layout: Array = []
var _press: Variant = null
var _drag: Variant = null
var _release: Variant = null
var _night := preload("res://scripts/river_night.gd").new()
var _enter := 0.0
var _desk := preload("res://scripts/desk_3d.gd").new()


func _load_preferences() -> void:
	if game.policy.available():
		game.ai_level = SdrGame.Strategy.Level.V3
		_coach = 2
	var config := ConfigFile.new()
	if not _preferences_path.is_empty() and config.load(_preferences_path) == OK:
		_show_counts = config.get_value("table", "counts", false)
		_assist = config.get_value("table", "assist", true)
		_reduced_motion = config.get_value("table", "reduce", false)
		_use_roots = config.get_value("table", "roots", true)
		_sounds.enabled = config.get_value("table", "sound", true)
		_music_enabled = config.get_value("table", "music", _sounds.enabled)
		_vibrate = config.get_value("table", "vibrate", true)
		_colorblind = config.get_value("table", "marks", false)
		_set_classic_faces(config.get_value("table", "classic_faces", false) == true)
		_grip.load_config(config)
		var level: String = config.get_value("ai", "level", SdrGame.Strategy.Level.keys()[game.ai_level])
		if level in SdrGame.Strategy.Level:
			game.ai_level = SdrGame.Strategy.Level[level]
		_coach = clampi(config.get_value("ai", "coach", _coach), 0, 2)
	if not game.policy.available() and game.ai_level == SdrGame.Strategy.Level.V3:
		game.ai_level = SdrGame.Strategy.Level.V2
	_guest_error = game.engine.guest_error()
	var first := 5 if _guest_error.is_empty() else int(game.ai_level)
	if config.has_section_key("ai", "level"):
		first = game.ai_level
	var second := 3 if _guest_error.is_empty() and first != 3 else (1 if first != 1 else 0)
	_lineup = [0, int(config.get_value("ai", "right", first)), int(config.get_value("ai", "left", second))]
	for slot in [1, 2]:
		if not _can_invite(_lineup[slot]):
			_lineup[slot] = 1
	if _lineup[1] == _lineup[2]:
		_lineup[2] = 0 if _lineup[1] == 1 else 1


func _can_invite(id: int) -> bool:
	if id < 0 or id >= Guests.NAMES.size():
		return false
	if id == 2:
		return game.policy.available()
	return id < 3 or _guest_error.is_empty()


func _open_guests(slot: int) -> void:
	if screen != "online" and not _guest_error.is_empty():
		_guest_error = game.engine.guest_error()
		if _guest_error.is_empty() and not game.policy.available():
			game.policy.setup(game.engine)
	_guest_slot = slot
	_hot.clear()


func _close_guests() -> void:
	_guest_slot = 0
	_hot.clear()


func _invite(id: int) -> void:
	if screen == "online":
		_net.send({"op": "bot", "bot": id})
	elif not _can_invite(id):
		_toast_msg(_guest_error if id >= 3 else "未央的模型不可用，请检查设置中的模型")
		return
	else:
		var other := 3 - _guest_slot
		if _lineup[other] == id:
			_lineup[other] = _lineup[_guest_slot]
		_lineup[_guest_slot] = id
		_save_preferences()
	_close_guests()


func _bot_id() -> int:
	return clampi(int(_net.state.get("bot", 1)), 0, Guests.NAMES.size() - 1)


func _set_classic_faces(enabled: bool) -> void:
	_classic_faces = enabled
	_desk.set_classic_faces(enabled)
	queue_redraw()


func _save_preferences() -> void:
	if _preferences_path.is_empty():
		return
	var config := ConfigFile.new()
	config.set_value("table", "counts", _show_counts)
	config.set_value("table", "assist", _assist)
	config.set_value("table", "reduce", _reduced_motion)
	config.set_value("table", "roots", _use_roots)
	config.set_value("table", "sound", _sounds.enabled)
	config.set_value("table", "music", _music_enabled)
	config.set_value("table", "vibrate", _vibrate)
	config.set_value("table", "marks", _colorblind)
	config.set_value("table", "classic_faces", _classic_faces)
	_grip.save_config(config)
	config.set_value("ai", "right", _lineup[1])
	config.set_value("ai", "left", _lineup[2])
	config.set_value("ai", "coach", _coach)
	config.set_value("ai", "level", SdrGame.Strategy.Level.keys()[game.ai_level])
	if config.save(_preferences_path) != OK:
		_toast_msg("设置仅本次生效")


func _ready() -> void:
	add_child(_desk)
	_desk.scenery.add_child(_night)
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	var demo := _argument("--demo=")
	# 录屏用固定牌例依赖六组一对。真实发牌、规则速查等仍读取场景配置。
	var fixture := demo in ["discard", "peng", "claim", "draw", "selfhu", "stalemate", "result", "lose"]
	game = SdrGame.new(preload("res://rulesets/classic.tres") if fixture else rule_set)
	_profile = Profile.new() if demo.is_empty() and not _preferences_path.is_empty() else Profile.new("")
	_profile_page.hide()
	add_child(_profile_page)
	_profile_page.saved.connect(_apply_profile)
	_profile_page.replay_requested.connect(_open_replay)
	_apply_profile()
	_load_preferences()
	_music.stream = preload("res://assets/audio/qingjiang.wav")
	_music.volume_db = -23.0
	add_child(_music)
	if _music_enabled:
		_music.play()
	add_child(_sounds)
	add_child(game)
	_saved_room = _net.saved()
	_net.snapshot.connect(_sync_online)
	_net.notice.connect(_toast_msg)
	_net.ended.connect(_online_ended)
	game.turn_choice.connect(func(a: Dictionary): _net.choose(game, a))
	game.claim_made.connect(func(kind: String): _net.choose(game, {"type": kind}))
	game.round_event.connect(_on_round_event)
	mouse_exited.connect(_clear_hover)
	game.changed.connect(_on_changed)
	game.discard_committed.connect(_on_discard_committed)
	game.deal_prepared.connect(_on_deal_prepared)
	game.deal_made.connect(_on_deal_made)
	set_process(true)
	set_meta("table_ready", true)
	_updates.watch(get_parent(), func(revision: int): _toast_msg("更新成功，当前版本 %d" % revision))
	if not demo.is_empty():
		_run_demo(demo, _argument("--shot="))


func _clear_hover() -> void:
	_hover_index = -1
	_hover_action = ""


func _clear_interaction() -> void:
	_clear_hover()
	_action_hits.clear()
	_action_press = ""
	_hover_weights.clear()
	_claim_marks.clear()
	_match_tile = -1
	_returning = null
	_hints.reset()


func _apply_profile() -> void:
	game.names[Rules.ME] = _profile.nickname
	if _room != null:
		_room.seats[Rules.ME].name = _profile.nickname
	_portraits.selected = _profile.avatar
	_portraits.set_photo(_profile.photo)


func _view_seat() -> int:
	if _replay != null and _replay.perspective >= 0:
		return _replay.perspective
	return Rules.ME


func _logical_seat(visual: int) -> int:
	return (visual + _view_seat()) % Rules.SEATS


func _visual_seat(logical: int) -> int:
	return (logical - _view_seat() + Rules.SEATS) % Rules.SEATS


func _open_replay(index: int) -> void:
	if screen not in ["ready", "room"] or _live_game != null:
		return
	var row: Dictionary = _profile.history.at(index)
	var blob: Variant = row.get("snapshot")
	if not blob is PackedByteArray or blob.is_empty():
		_profile_page._message = "无法还原这局牌面"
		return
	var replay_ctrl: RoundReplay = null
	var replay_game: SdrGame = null
	if RoundSnapshot.is_replay(blob):
		replay_ctrl = RoundReplay.from_bytes(blob)
		if replay_ctrl == null or replay_ctrl.final_result.fan != row.delta:
			_profile_page._message = "无法还原这局回放"
			return
		replay_game = replay_ctrl.create_game()
	else:
		replay_game = RoundSnapshot.decode(blob)
		if replay_game == null or replay_game.result.fan != row.delta:
			if replay_game != null:
				replay_game.free()
			_profile_page._message = "无法还原这局牌面"
			return
	_enter_replay(replay_ctrl, replay_game, row.time)


func _replay_round() -> void:
	var replay: RoundReplay
	if _net.state.is_empty():
		replay = RoundReplay.from_bytes(_round_snapshot)
	elif _net.state.has("replay"):
		replay = RoundReplay.from_online(_net.state.replay, game, _dealer)
	if replay == null or replay.final_result.fan != game.result.fan or replay.final_result.winner_seat != game.result.winner_seat:
		_toast_msg("无法还原这局回放")
		return
	_enter_replay(replay, replay.create_game(), "")
	_replay_toggle_play()


func _enter_replay(replay_ctrl: RoundReplay, replay_game: SdrGame, recorded_at: String) -> void:
	_previous_screen = screen
	_live_game = game
	_replay = replay_ctrl
	_replay_timer = 0.0
	_replay_scrubbing = false
	game = replay_game
	add_child(game)
	game.set_process(false)
	_replay_time = recorded_at
	_profile_page.hide()
	_hot.clear()
	_clear_interaction()
	_hand_cols.clear()
	_fx = null
	_focus_seq_seen = 0
	screen = "table"
	if _replay != null:
		hide_result = true
	else:
		hide_result = false
		_start_score()
		_skip_score()


func _close_replay() -> void:
	game.queue_free()
	game = _live_game
	_live_game = null
	_replay = null
	_replay_timer = 0.0
	_replay_scrubbing = false
	screen = _previous_screen
	_fx = null
	_focus_seq_seen = game.focus.seq if game.focus != null else -1
	_review = false
	hide_result = false
	_hot.clear()
	_hand_cols.clear()
	_hand_slots.clear()
	if screen == "table":
		_start_score()
		_skip_score()
	else:
		_profile_page.show()


func _replay_seek(target: int, animate := false) -> void:
	if _replay == null:
		return
	var was_step := _replay.step_index
	_replay.seek(target, game, animate)
	_replay_timer = 0.0
	if not animate:
		_fx = null
		_focus_seq_seen = game.focus.seq if game.focus != null else _replay._focus_seq
		_hand_cols.clear()
	if _replay.step_index == _replay.total_steps() and game.result != null:
		if was_step != _replay.total_steps():
			_start_score()
			_skip_score()
	else:
		hide_result = true
	queue_redraw()


func _replay_step_next(animate := true) -> void:
	if _replay == null or _replay.step_index >= _replay.total_steps():
		return
	_replay.step_next(game, animate)
	_replay_timer = 0.0
	if not animate:
		_fx = null
		_focus_seq_seen = game.focus.seq if game.focus != null else _replay._focus_seq
		_hand_cols.clear()
	if _replay.step_index == _replay.total_steps() and game.result != null:
		_start_score()
		_skip_score()
	queue_redraw()


func _replay_step_prev() -> void:
	if _replay == null or _replay.step_index <= 0:
		return
	_replay.step_prev(game)
	_replay_timer = 0.0
	_fx = null
	_focus_seq_seen = game.focus.seq if game.focus != null else _replay._focus_seq
	_hand_cols.clear()
	hide_result = true
	queue_redraw()


func _replay_toggle_play() -> void:
	if _replay == null:
		return
	if _replay.step_index >= _replay.total_steps():
		_replay_seek(0, false)
	_replay.playing = not _replay.playing
	_replay_timer = 0.0
	hide_result = true
	queue_redraw()


func _replay_jump_end() -> void:
	if _replay == null:
		return
	_replay.playing = false
	_replay_seek(_replay.total_steps(), false)
	_start_score()
	_skip_score()
	hide_result = false
	queue_redraw()


func _replay_cycle_perspective() -> void:
	if _replay == null:
		return
	_replay.cycle_perspective()
	_fx = null
	_hand_cols.clear()
	_hand_slots.clear()
	queue_redraw()


func _replay_scrub_to(x: float) -> void:
	if _replay == null or _replay.total_steps() <= 0:
		return
	var ratio := clampf((x - REPLAY_TRACK.position.x) / REPLAY_TRACK.size.x, 0.0, 1.0)
	var target := roundi(ratio * _replay.total_steps())
	if target != _replay.step_index:
		_replay_seek(target, false)


func _on_round_event(event: Dictionary) -> void:
	if event.kind == "finished" and _net.state.is_empty():
		var snapshot := RoundSnapshot.encode(game)
		_round_snapshot = snapshot
		if not _profile.record(game.result, game.names, snapshot):
			_toast_msg("本局记录未能保存到本机")
		elif snapshot.is_empty():
			_toast_msg("已记录积分，未能保存盘面")
	_clear_interaction()
	# 本家牌数或牌位可能已变化，不能继续使用旧的拖拽下标。
	if event.kind == "finished" or event.get("seat", -1) == Rules.ME:
		_drag = null
		_press = null
	match event.kind:
		"deal":
			if event.seat == Rules.ME:
				_sounds.play("brush", 1.0, -4)
		"draw":
			if event.seat == Rules.ME:
				_sounds.play("pull")
		"chi", "peng", "gang":
			_sounds.play("pull", 0.85)


func _on_changed() -> void:
	if game.selected_index != _selected_seen:
		_selected_seen = game.selected_index
		if _selected_seen >= 0:
			_selected_at = _time
			_sounds.play("tap", 0.92, -5)
	if not game.running and game.result == null:
		_clear_interaction()
	var turn_options := game.can_self_hu or not game.turn_gangs.is_empty()
	if game.pending_claim == null and not turn_options:
		_hover_action = ""
		_action_press = ""
		_action_hits.clear()
		_claim_marks.clear()
	if turn_options and not _self_available:
		_action_t = _time
	_self_available = turn_options
	if game.pending_claim != null and game.claim_seq != _claim_seq_seen:
		_claim_seq_seen = game.claim_seq
		_action_t = _time
		if _vibrate:
			Input.vibrate_handheld(18)
	if game.result != null and game.result_seq != _result_seq_seen:
		_result_seq_seen = game.result_seq
		_guest_slot = 0
		if _editing_grip:
			_finish_grip(false)
		_start_score()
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
		_remove_from_hand(slot)
		return


func _remove_from_hand(slot: Dictionary) -> void:
	if slot.drawn:
		return
	var col: Array = _hand_cols[slot.col]
	col.remove_at(slot.row)
	if col.is_empty():
		_hand_cols.remove_at(slot.col)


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
		_deal_backs.append({"seat": seat, "t0": _time, "level": game.wall + 1})
		return
	var count: int = game.hands[Rules.ME].size()
	_incoming = {"count": count, "tile": _deal_order[count - 1], "t0": _time, "level": game.wall + 1}


func _deal_progress() -> float:
	if _reduced_motion or not game.dealing or _incoming.is_empty():
		return 1.0
	return clampf((_time - _incoming.t0) / maxf(0.001, SdrGame.DEAL_FLIGHT * game.sleep_scale), 0.0, 1.0)


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_RESUMED:
		_updates.on_foreground()


func _process(delta: float) -> void:
	_time += delta
	_net.poll()
	if not _net.state.is_empty() and game.running:
		game.turn_remaining = maxf(0, game.turn_remaining - delta)
		game.claim_remaining = maxf(0, game.claim_remaining - delta)
	if not _reduced_motion:
		_scene_time += delta
	if _drag != null:
		_drag.tilt *= exp(-delta * 17.0)
		if absf(_drag.tilt) < 0.003:
			_drag.tilt = 0.0
	if _returning != null and _time - _returning.t0 >= RETURN_TIME:
		_returning = null
	if game != null and screen == "table":
		_tick_feedback(delta)
		if _replay != null and _replay.playing and hide_result:
			_replay_timer += delta
			var interval := _replay.step_interval()
			if _replay_timer >= interval:
				_replay_timer -= interval
				_replay_step_next(not _reduced_motion)
	if _release != null and not _release.committed:
		_release = null
	if screen != "table" and screen != "ready":
		_tick_room(delta)
	if not _can_drag_hand():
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


func _tick_feedback(delta: float) -> void:
	if game.result != null:
		_tick_score()
		return
	if _fx != null:
		var progress := _fx_progress()
		var heard: int = _fx.get("heard", 0)
		if _fx.kind == "claim":
			if _reduced_motion:
				heard = maxi(heard, _fx.items.size() - 1)
			while heard < _fx.items.size() and progress >= (0.22 + heard * 0.055) / CLAIM_FLY:
				_sounds.play("tap", 0.9 + heard * 0.07)
				heard += 1
		elif heard == 0 and progress >= 0.90:
			_sounds.play("land" if _fx.kind == "discard" else "tap")
			heard = 1
		_fx.heard = heard
	if _reduced_motion:
		_hover_weights.clear()
		return
	for slot in _hand_slots:
		var active: bool = (_hover_index == slot.index or _claim_marks.has(slot.index)) and _drag == null
		var value := move_toward(float(_hover_weights.get(slot.index, 0.0)), float(active), delta / 0.08)
		if value > 0.0:
			_hover_weights[slot.index] = value
		else:
			_hover_weights.erase(slot.index)


func _update_hover(pos: Vector2) -> void:
	if screen != "table" or game.result != null or game.dealing or _show_settings or _show_rules:
		_clear_hover()
		return
	_hover_action = ""
	for action in _action_hits:
		if _action_hits[action].has_point(pos):
			_hover_action = action
			break
	var slot := _hand_slot_at(pos) if _hover_action.is_empty() and not _draw_in_flight() else {}
	_hover_index = slot.get("index", -1)


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			_on_pointer_down(event.position)
		else:
			_on_pointer_up(event.position)
		accept_event()
	elif event is InputEventMouseMotion:
		_on_pointer_move(event.position)
		if _press != null or _drag != null or _grip_slider >= 0 or _replay_scrubbing:
			accept_event()
	elif event is InputEventKey and event.pressed and not event.echo and _replay != null and screen == "table" and hide_result:
		match event.keycode:
			KEY_SPACE:
				_replay_toggle_play()
				accept_event()
			KEY_LEFT:
				_replay_step_prev()
				accept_event()
			KEY_RIGHT:
				_replay.playing = false
				_replay_step_next(not _reduced_motion)
				accept_event()
			KEY_HOME:
				_replay.playing = false
				_replay_seek(0, false)
				accept_event()
			KEY_END:
				_replay_jump_end()
				accept_event()


## 理牌只是本地展示，等待吃碰胡或对手出牌时也可以进行。
func _can_drag_hand() -> bool:
	return ((_net.state.is_empty() or (_net.connected and not _net.closing))
		and screen == "table" and game != null and _live_game == null and game.running and game.result == null
		and not hide_result and not _deal_active and not game.dealing
		and not _draw_in_flight()
		and not (_fx != null and _fx.kind == "discard" and _fx.join_index >= 0 and _fx_progress() < 1.0)
		and not _show_settings and not _show_rules)


func _can_discard_hand() -> bool:
	return _can_drag_hand() and game.my_turn and game.pending_claim == null and not game.can_self_hu


func _hand_slot_at(pos: Vector2) -> Dictionary:
	var best: Dictionary = {}
	var best_layer := -1
	for s: Dictionary in _hand_slots:
		var frame: Transform2D = s.pose
		var r: Rect2 = s.hit_rect
		if r.has_point(frame.affine_inverse() * pos) and s.layer >= best_layer:
			best = s
			best_layer = s.layer
	return best


func _on_pointer_down(pos: Vector2) -> void:
	if _editing_grip:
		for i in GRIP_ROWS.size():
			if _grip_track(i).grow(25.0).has_point(pos):
				_grip_slider = i
				_slide_grip(pos.x)
				return
		_handle_tap(pos)
		return
	if _replay != null and screen == "table" and hide_result:
		if REPLAY_TRACK.grow_individual(10, 12, 10, 12).has_point(pos):
			_replay.playing = false
			_replay_scrubbing = true
			_replay_scrub_to(pos.x)
			return
		_handle_tap(pos)
		return
	_press = null
	_returning = null
	_update_hover(pos)
	# 鼠标悬停或触屏按住都可以看预览，松开在原按钮上才执行。
	_action_press = _hover_action
	if not _action_press.is_empty():
		return
	if _drag != null:
		return
	if _can_drag_hand():
		var slot := _hand_slot_at(pos)
		if not slot.is_empty():
			_press = {"pos": pos, "slot": slot, "discard": _can_discard_hand()}
			return
	_handle_tap(pos)


func _on_pointer_move(pos: Vector2) -> void:
	if _grip_slider >= 0:
		_slide_grip(pos.x)
		return
	if _replay_scrubbing:
		_replay_scrub_to(pos.x)
		return
	if _drag == null:
		_update_hover(pos)
	if _drag != null:
		_update_drag(pos)
		queue_redraw()
		return
	if _press != null and _can_drag_hand() and pos.distance_to(_press.pos) >= 6.0:
		var slot: Dictionary = _press.slot
		var rect: Rect2 = slot.pull_rect
		_drag = {
			"tile": int(slot.tile),
			"col": int(slot.col),
			"row": int(slot.row),
			"drawn": slot.drawn,
			"discard": _press.discard,
			"index": int(slot.index),
			"origin": rect, "layer": slot.layer,
			"angle": slot.pose.get_rotation(),
			"start": _press.pos,
			"pos": _press.pos, "tilt": 0.0, "motion_t": _time,
		}
		_clear_hover()
		_hover_weights.clear()
		_update_drag(pos)
		game.selected_index = -1
		queue_redraw()


func _update_drag(pos: Vector2) -> void:
	var dt := maxf(_time - _drag.motion_t, 1.0 / 90)
	var speed: float = (pos.x - _drag.pos.x) / dt
	if not _reduced_motion:
		_drag.tilt = lerpf(_drag.tilt, clampf(speed * 0.00008, -0.14, 0.14), 0.72)
	if _vibrate and _drag.discard and _can_discard_hand() and pos.y < DISCARD_LINE_Y and _drag.pos.y >= DISCARD_LINE_Y:
		Input.vibrate_handheld(9)
	_drag.motion_t = _time
	_drag.pos = pos


func _on_pointer_up(pos: Vector2) -> void:
	if _grip_slider >= 0:
		_slide_grip(pos.x)
		_grip_slider = -1
		return
	if _replay_scrubbing:
		_replay_scrub_to(pos.x)
		_replay_scrubbing = false
		return
	if not _action_press.is_empty():
		var action := _action_press
		_action_press = ""
		_update_hover(pos)
		if action == _hover_action:
			_handle_tap(pos)
		_clear_hover()
		return
	if _drag != null:
		_end_drag(pos)
		return
	if _press != null:
		var pressed: Dictionary = _press
		_press = null
		if not pressed.discard or not _can_discard_hand():
			return
		if pos.distance_to(pressed.pos) < 6.0:
			game.tap_card(pressed.slot.index)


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
	if d.get("drawn", false):
		# 新牌已完整露出，抓住哪里就从哪里拖，不经过牌叠的遮挡线。
		var tilt: float = d.tilt
		var center: Vector2 = pos + (origin.get_center() - d.start).rotated(tilt)
		var margin := (Transform2D(tilt, Vector2.ZERO) * Rect2(-CARD_SIZE * 0.5, CARD_SIZE)).size * 0.5
		return {"center": center.clamp(margin, Vector2(1280, 720) - margin),
			"size": CARD_SIZE, "angle": tilt, "lift": 1.0}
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
	# 回到原列直抽时消除上次横向移动残留的转角，抓取点不随帧率漂移。
	pose.angle = lerp_angle(pose.angle, d.get("tilt", 0.0) * smoothstep(0, 16, absf(local.x)), loose)
	pose.center = pose.center.lerp(finger - grab.rotated(pose.angle), loose)
	if travel >= exit:
		var bounds := Transform2D(pose.angle, Vector2.ZERO) * Rect2(-CARD_SIZE * 0.5, CARD_SIZE)
		var margin := bounds.size * 0.5 + Vector2(5, 6)
		pose.center = pose.center.clamp(margin, Vector2(1280, 720) - margin)
		pose.lift = 1.0
		pose.erase("edge")
	return pose


func _draw_moving_card(pose: Dictionary, source: Dictionary, selected: bool = false) -> void:
	var layer := Grip.FRONT
	if pose.has("edge"):
		layer = source.layer
	_desk.card(source.tile, _desk.hand_pose(pose.center, pose.angle, layer), 2 if selected else 0, false, false)


func _end_drag(pos: Vector2) -> void:
	if _drag == null:
		return
	var d: Dictionary = _drag
	var tile: int = int(d.tile)
	# 拖到虚线上方：出牌
	if pos.y < DISCARD_LINE_Y and d.discard and _can_discard_hand():
		_drag = null
		_press = null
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
	var target: int = _drop_col_at(pos) if pos.y >= DISCARD_LINE_Y else -1
	if target < 0:
		if not _reduced_motion and pos.distance_to(d.start) > 6.0:
			_returning = {"drag": d, "from": pos, "t0": _time}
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
	_sounds.play("tap", 0.95, -3.0)
	game.selected_index = -1
	queue_redraw()


## 同字可合并为对子、克或四张；不同字仍须能凑成完整原句。
func _col_accepts_tile(ci: int, tile: int) -> bool:
	if ci < 0 or ci >= _hand_cols.size():
		return false
	var col: Array = _hand_cols[ci]
	if col.is_empty() or col.size() >= 4:
		return false
	if col.count(tile) == col.size():
		return true
	var base: int = Rules.round_of(tile) * 3
	var others: Array = []
	for k in 3:
		if base + k != tile:
			others.append(base + k)
	if col.has(base) and col.has(base + 1) and col.has(base + 2):
		return false
	return col.has(others[0]) and col.has(others[1])


func _drop_col_at(pos: Vector2) -> int:
	if _drag == null or _drag.drawn:
		return -1
	var tile: int = int(_drag.tile)
	var from_col: int = int(_drag.col)
	# 两个可落点相叠时，优先落到实际触到的前景列，再尝试附近的合法列。
	var touched: int = _hand_slot_at(pos).get("col", -1)
	if touched >= 0 and touched != from_col and _col_accepts_tile(touched, tile):
		return touched
	var best: int = -1
	var best_d := 1e9
	for ci in _hand_cols.size():
		if ci == from_col or ci >= _hand_layout.size() or not _col_accepts_tile(ci, tile):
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
	if not _net.state.is_empty() and (not _net.connected or _net.closing):
		if not _net.closing and Rect2(450, 309, 380, 80).has_point(pos):
			_net.leave()
		return
	if screen == "table" and game.result != null and not hide_result and not _sealed:
		_skip_score()
		return
	if _can_discard_hand():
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
	_hot.clear()
	_action_hits.clear()
	var in_game := screen == "table"
	for slot in [1, 2]:
		var id: int = Guests.NAMES.find(game.names[slot]) if in_game else _lineup[slot]
		if not _net.state.is_empty():
			id = _bot_id() if _net.state.players[slot] == null else -1
		_portraits.faces[slot] = Guests.face(id) if id >= 0 else slot
	# 封面到房间先把题字牌落到牌堆。匹配结束后相机从同一机位继续俯向桌面。
	var age := _time - _opening_t
	var create := 0.0 if screen == "ready" else 1.0
	var opening := 1.0 if in_game else 0.0
	if screen in ["creating", "leaving"]:
		create = clampf(age / CREATE_DURATION, 0, 1)
		if screen == "leaving":
			create = 1.0 - create
	elif screen in ["opening", "returning"]:
		opening = clampf(age / OPENING_DURATION, 0, 1)
		if screen == "returning":
			opening = 1.0 - opening
	var camera := ROOM_CAMERA * smoothstep(0.0, 1.0, create)
	_enter = _desk.frame_table(lerpf(camera, 1.0, smoothstep(0.0, 1.0, opening)))
	_night.update_scene(1.0 - _enter, _scene_time)
	_desk.begin_frame(_colorblind, game.rules.jing_mask() if in_game else 0, _scene_time)
	_desk.show_deck(game.wall if in_game else _full_deck(), create < 1.0 and not _editing_grip, create, _scene_time)
	if in_game:
		var visual_seats := game.engine.river_seats
		if _replay != null and _view_seat() != Rules.ME:
			visual_seats = []
			for s in game.engine.river_seats:
				visual_seats.append(_visual_seat(s))
		_desk.sync_river(game.river, visual_seats, game.game_no)
		# 用上一帧的手牌位置创建动画，再更新这帧的手牌布局。
		if game.focus != null and game.focus.seq != _focus_seq_seen:
			_focus_seq_seen = game.focus.seq
			_focus_t = _time
			_build_fx()
		_update_coach()
		_prepare_marks()
		_draw_table_panels()
		_draw_river()
		_draw_seat_melds(Rules.ME)
		_draw_seat_melds(Rules.OPP)
		_draw_seat_melds(Rules.OPP2)
		if _show_counts and _replay == null and not game.dealing and (game.result == null or hide_result):
			_draw_counts()
		_draw_hint()
		_draw_hand()
		_draw_action_fx()
		_draw_drag_fx()
		if _returning != null:
			var d: Dictionary = _returning.drag
			var p := clampf((_time - _returning.t0) / RETURN_TIME, 0, 1)
			var easing := 1.0 - exp(-6.0 * p) * cos(5.3 * p)
			var pos: Vector2 = _returning.from.lerp(d.start, easing)
			_draw_moving_card(_drag_pose(d, pos), d)
		if _replay != null and hide_result:
			if _replay.perspective == RoundReplay.GOD_VIEW:
				_draw_replay_opponent_hands()
			_draw_replay_bar()
	elif _editing_grip:
		_draw_grip_sample()
	elif create < 1.0:
		_draw_ready(create)
	if not in_game and not _editing_grip and _room != null and create > 0.60:
		_draw_room(smoothstep(0.60, 1.0, create), opening)
	if screen in ["friends", "joining", "connecting", "online"]:
		_draw_online()
	elif not _editing_grip and _live_game == null:
		_draw_side_buttons()
	if in_game and game.result == null and not _show_rules and not _show_settings:
		_draw_actions()
	if in_game and _deal_active and game.result == null and not _reduced_motion:
		_draw_deal_cards()
	_desk.end_frame()
	if _editing_grip:
		_draw_grip_editor()
	elif _show_settings:
		_draw_settings()
	if _show_rules:
		_draw_rules()
	if in_game and game.result != null and not _editing_grip:
		if hide_result:
			if _replay == null:
				var r := Rect2(552, 208, 176, 40) if _live_game == null else Rect2(1066, 8, 176, 40)
				rrect(r, Color(0.95, 0.78, 0.35, 0.92), 20, Color(1, 1, 1, 0.5), 1)
				txt_c("查看结算", r.get_center().x, r.position.y + 27, 17, Color("2a1c08"))
				_add_hot(r, func(): hide_result = false)
		else:
			_draw_result()
	if _guest_slot > 0:
		Guests.draw(self, _guest_slot, _bot_id() if screen == "online" else _lineup[_guest_slot], screen == "online")
	if _updates.pending and not _update_acknowledged and not (_show_settings or _show_rules or _editing_grip or _guest_slot > 0):
		_draw_update_notice()
	if not _net.state.is_empty() and (not _net.connected or _net.closing):
		_hot.clear()
		draw_rect(Rect2(0, 0, 1280, 720), Color("031821bb"))
		_online_button(Rect2(450, 309, 380, 80), "正在离开…" if _net.closing else "正在重连 · 点此返回首页", _net.leave)
	if _toast != "" and _time - _toast_t < 2.2:
		var a: float = clamp(1.0 - (_time - _toast_t - 1.6) / 0.6, 0.0, 1.0)
		var width := maxf(240, tw(_toast, 18) + 44)
		rrect(Rect2(640 - width / 2, 666, width, 42), Color(0.05, 0.1, 0.2, 0.9 * a), 21)
		txt_c(_toast, 640, 694, 18, Color(1, 1, 1, a))


func _draw_update_notice() -> void:
	if screen == "table":
		# 不拦截出牌手势，不盖住中间的牌堆和精字。
		if game.result == null:
			rrect(Rect2(838, 12, 344, 42), PANEL, 10, TRIM, 1)
			txt_c("更新已下载，牌局结束后请重启游戏", 1010, 40, 18, C_GOLD)
		return
	if screen not in ["ready", "room"]:
		return
	var bar := Rect2(332, 8, 616, 54)
	rrect(bar, Color("102a26fa"), 14, C_GOLD_DEEP, 1)
	txt("更新已下载", 354, 42, 20, C_GOLD)
	txt("请完全退出游戏，再打开以启用新版", 474, 42, 19, C_CREAM)
	var done := Rect2(836, 15, 100, 40)
	rrect(done, C_GOLD, 20)
	txt_c("知道了", 886, 41, 18, C_INK_BLACK)
	_add_hot(done, func(): _update_acknowledged = true)


func _draw_table_panels(enter := 1.0, portraits := true) -> void:
	var remaining := 1.0 - enter
	draw_set_transform(Vector2.UP * 80 * remaining)
	draw_tray(game.wall if screen == "table" else _full_deck(), game.game_no, game.rules.config.games_per_room, game.rules.jing_tile if screen == "table" else -1)
	draw_set_transform(Vector2.DOWN * 86 * remaining)
	_draw_player(_logical_seat(Rules.ME), SELF_RECT, portraits)
	draw_set_transform(Vector2.RIGHT * 190 * remaining)
	_draw_player(_logical_seat(Rules.OPP), AVATAR_RECT, portraits)
	draw_set_transform(Vector2.LEFT * 190 * remaining)
	_draw_player(_logical_seat(Rules.OPP2), AVATAR2_RECT, portraits)
	draw_set_transform(Vector2.ZERO)


func _seat_active(seat: int) -> bool:
	if _replay != null:
		return game.result == null and game.current_seat == seat
	if game.dealing or game.result != null or not game.running:
		return false
	if seat == Rules.ME:
		return game.my_turn or game.pending_claim != null
	if game.pending_claim != null or game.current_seat != seat:
		return false
	return game.engine.phase in [SdrGame.Phase.TURN, SdrGame.Phase.DISCARD_ONLY]


func _draw_player(seat: int, av: Rect2, portrait: bool) -> void:
	var visual := _visual_seat(seat)
	var right := visual == Rules.OPP
	var bottom := visual == Rules.ME
	var dealer := seat == _dealer
	var center := av.get_center()
	var panel := Rect2(center.x - (130 if right else 22), center.y - 29, 152, 58)
	var active := _seat_active(seat)
	var mood := Portraits.mood_for(seat, active, game.result)
	var pulse := 0.0
	if active and not _reduced_motion:
		pulse = 0.5 + 0.5 * sin(_scene_time * 3.4)
	rrect(panel, Color("0a2226ed"), 13, C_GOLD if active else TRIM, 1)
	if portrait:
		_portraits.draw(self, seat, center, av.size.x * 0.5, mood, pulse)
	var x := panel.position.x + (16 if right else 68)
	txt(game.names[seat], x, panel.position.y + 24, 14 if game.names[seat].length() == 4 else 18, C_CREAM)
	if dealer:
		var badge_x := x + (64 if right else 59)
		rrect(Rect2(badge_x, panel.position.y + 5, 22, 22), Color("ac3c26"), 4)
		txt_c("庄", badge_x + 11, panel.position.y + 22, 15, C_CREAM)
	var show_hu := bottom or (_replay != null and _replay.perspective == RoundReplay.GOD_VIEW)
	if show_hu:
		var shown: Array = game.hands[seat]
		if game.dealing and seat == Rules.ME:
			shown = _deal_order.slice(0, shown.size())
		var hu: float = game.rules.analyze(shown, game.melds[seat]).hu
		txt("%s / %s %s" % [_score_text(hu), _score_text(game.threshold(posmod(seat - _dealer, Rules.SEATS))), _unit_name()], x, panel.position.y + 47, 15, C_GOLD)
	elif _replay == null and not _net.state.is_empty():
		var player = _net.state.players[seat]
		var status := "人机" if player == null else ("托管" if player.auto else ("重连中" if player.away else "明组 %d" % game.melds[seat].size()))
		txt(status, x, panel.position.y + 47, 15, C_GOLD)
	elif _replay != null:
		txt("%d 张 · 明 %d" % [game.hands[seat].size(), game.melds[seat].size()], x, panel.position.y + 47, 14, Color("ced9c2"))
	else:
		var style := ""
		if not game.seat_levels.is_empty() and seat != Rules.ME:
			style = Guests.STYLES[game.seat_levels[seat]] + " · "
		txt(style + "明组 %d" % game.melds[seat].size(), x, panel.position.y + 47, 14, Color("ced9c2"))
	if active and not game.can_self_hu and game.pending_claim == null and game.turn_remaining > 0:
		var cx := panel.position.x - 32 if right else panel.end.x + 32
		var cy := panel.get_center().y
		draw_circle(Vector2(cx, cy), 22, PANEL)
		txt_c(str(ceili(game.turn_remaining)), cx, cy + 8, 22, C_GOLD)


func _draw_side_buttons() -> void:
	rrect(SETTINGS_RECT, PANEL, 10, TRIM, 1)
	txt_c("设置", SETTINGS_RECT.get_center().x, 36, 16, C_CREAM)
	if screen not in ["ready", "room", "table"]:
		return
	_add_hot(SETTINGS_RECT, func():
		if not _show_rules:
			_clear_hover()
			_settings_tab = SettingsTab.GAME
			_show_settings = true)
	if screen != "table" or (game.result != null and not hide_result):
		return
	if game.dealing:
		return
	var toggle := _counts_button()
	rrect(toggle, PANEL, 9, TRIM, 1)
	if _show_counts:
		txt_c("收起", toggle.get_center().x, toggle.position.y + 24, 15, C_CREAM)
	else:
		txt_c("牌", toggle.get_center().x, toggle.position.y + 35, 24, C_CREAM, BRUSH)
		txt_c("表", toggle.get_center().x, toggle.position.y + 63, 24, C_CREAM, BRUSH)
	_add_hot(toggle, func():
		_show_counts = not _show_counts
		_save_preferences())


func _counts_button() -> Rect2:
	return Rect2(1200, 311, 64, 38) if _show_counts else COUNTS_TOGGLE


func _prepare_marks() -> void:
	_match_tile = -1
	_claim_marks.clear()
	if not _assist or game.result != null or game.dealing or _show_settings or _show_rules:
		return
	if game.pending_claim != null or not game.turn_gangs.is_empty():
		var preview: Dictionary = _hints.claims(game).get(_hover_action, {})
		if not preview.is_empty():
			var needed: Array = preview.cost.duplicate()
			# 与移除手牌、取动画起点的先后次序一致，三张同字碰出时只亮两张。
			for slot in _hand_slots:
				if slot.tile in needed:
					_claim_marks[slot.index] = true
					needed.erase(slot.tile)
			return
	if _drag != null:
		_match_tile = _drag.tile
	else:
		var index := _hover_index if _hover_index >= 0 else game.selected_index
		if index >= 0 and index < game.hands[Rules.ME].size():
			_match_tile = game.hands[Rules.ME][index]


func _draw_river() -> void:
	var last := game.river.size() - 1
	var discarding: bool = _fx != null and _fx.kind == "discard" and game.result == null
	for i in game.river.size():
		if i == last and discarding and _fx_progress() < 1.0:
			continue
		var tile := game.river[i]
		var accent := 2 if tile == _match_tile else 0
		if i == last and discarding:
			accent = 3
		_desk.card(tile, _desk.river_pose(i), accent)


func _draw_seat_melds(seat: int) -> void:
	var visual := _visual_seat(seat)
	var ms: Array = game.melds[seat]
	for mi in ms.size():
		var m = ms[mi]
		var visible_count: int = _fx.first if _fx_hides_meld(seat, mi) else m.tiles.size()
		for i in visible_count:
			_desk.card(m.tiles[i], _desk.meld_pose(visual, mi, i), 2 if m.tiles[i] == _match_tile else 0)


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
		var is_jing := game.rules.is_jing(tile)
		if tile == _match_tile:
			rrect(_count_rect(tile).grow(-1), Color("98662393"), 5, C_GOLD, 1)
		elif is_jing:
			rrect(_count_rect(tile).grow(-1), Color("c69c5228"), 5, Color("d8b26a78"), 1)
		var c := _count_rect(tile).get_center()
		var ink := Color("ffac91") if Rules.is_red(tile) else C_CREAM
		var exhausted := counts[tile] == 0
		var muted := Color("90a89e")
		txt_c(Rules.char_of(tile), c.x - 12, c.y + 7, 21, muted if exhausted else (C_GOLD if is_jing else ink), BRUSH)
		txt_c(str(counts[tile]), c.x + 14, c.y + 7, 20, muted if exhausted else C_GOLD)


func _wait_text(discard: int) -> String:
	var report := _hints.waits(game, discard)
	var live: Array = report.live
	if not live.is_empty():
		var words := PackedStringArray()
		for item in live:
			words.append("%s%s ×%d" % [Rules.char_of(item.tile), "（自摸）" if item.get("self_only", false) else "", item.count])
		if live.size() == 1:
			var mode := "自摸听" if live[0].get("self_only", false) else "听"
			return "%s「%s」　·　未见 %d 张" % [mode, Rules.char_of(live[0].tile), live[0].count]
		return "听牌　·　未见 " + "　".join(words)
	if not report.short.is_empty():
		var best: Dictionary = report.short[0]
		for item in report.short:
			if item.hu > best.hu:
				best = item
		return "来「%s」仅 %s，还差 %s" % [Rules.char_of(best.tile), _qty_text(best.hu),
			_qty_text(game.threshold(Rules.ME) - best.hu)]
	if not report.spent.is_empty():
		return "可补齐的牌已全部见过"
	return ""


func _turn_hint() -> String:
	if not _assist or game.pending_claim != null or game.can_self_hu or not game.turn_gangs.is_empty():
		return game.hint_text()
	var hand: Array = game.hands[Rules.ME]
	var melds: Array = game.melds[Rules.ME]
	var limit := game.threshold(Rules.ME)
	if game.my_turn:
		if _match_tile >= 0:
			var wait := _wait_text(_match_tile)
			if not wait.is_empty():
				return "打「%s」　%s" % [Rules.char_of(_match_tile), wait]
		var shape = _hints.shape(game)
		if shape != null and shape.hu < limit:
			return "牌型已齐　·　%s，还差 %s" % [_qty_text(shape.hu), _qty_text(limit - shape.hu)]
		if game.rules.analyze(hand, melds).hu >= limit and shape == null:
			return "%s已够　·　牌型未齐" % ("根数" if _use_roots else "胡息")
		return "请出牌"
	return _wait_text(-1)


func _draw_hint() -> void:
	if _editing_grip:
		return
	if _replay != null:
		if not hide_result:
			return
		var ev := _replay.current_event()
		var line: String = ev.get("text", "")
		if not line.is_empty():
			var w := tw(line, 19) + 44.0
			var y := 78.0
			rrect(Rect2(640 - w * 0.5, y, w, 36), PANEL, 12, C_GOLD if ev.get("key", false) else TRIM, 1)
			txt_c(line, 640, y + 25, 19, C_GOLD if ev.get("key", false) else C_CREAM)
		return
	if _deal_active or _drag != null or game.result != null or _draw_in_flight():
		return
	var response := game.pending_claim != null or game.can_self_hu or not game.turn_gangs.is_empty()
	if _fx != null and _fx.kind == "discard" and not response and _fx_progress() < 1.0:
		return
	var line := _turn_hint()
	if game.pending_claim != null:
		line = "%s 打出「%s」" % [game.names[game.pending_claim.from], Rules.char_of(game.pending_claim.tile)]
	if response and _assist and not _hover_action.is_empty():
		var estimate: Dictionary = _hints.claims(game).get(_hover_action, {})
		if not estimate.is_empty():
			var verb: String = {"chi": "吃", "peng": "碰"}.get(_hover_action, _gang_name())
			line += "　·　%s后 %s" % [verb, _qty_text(estimate.hu)]
	if not _suggestion.is_empty() and _hover_action.is_empty():
		if response:
			line += "　·　" + _suggestion
		elif _match_tile < 0 or line == "请出牌" or line.is_empty():
			line = _suggestion
	var size := 19
	while size > 13 and tw(line, size) > 735:
		size -= 1
	if not line.is_empty():
		var w := tw(line, size) + 40.0
		var y := 83.0
		rrect(Rect2(640 - w * 0.5, y, w, 36), PANEL, 12, TRIM, 1)
		txt_c(line, 640, y + 25, size, C_GOLD if "听" in line or "差" in line else C_CREAM)
	if _match_tile >= 0:
		var count: int = game.unseen_counts()[_match_tile]
		var content := "%s　未见 %d 张" % [Rules.char_of(_match_tile), count]
		var x := 640.0
		var y := 308.0
		var index := _hover_index if _hover_index >= 0 else game.selected_index
		for slot in _hand_slots:
			if slot.index == index:
				x = clampf(slot.rect.get_center().x, 326, 954)
				break
		# 靠近当前列，但避开左右相邻牌头。桌心有来牌时给按钮留出空间。
		if not response and game.my_turn:
			y = 550.0
			for slot in _hand_slots:
				var bounds: Rect2 = slot.pose * slot.local_rect
				if bounds.end.x >= x - 80 and bounds.position.x <= x + 80:
					y = minf(y, bounds.position.y - 53.0)
		if response or (_fx != null and _fx.kind == "discard"):
			x = minf(x, 524)
		rrect(Rect2(x - 74, y, 148, 34), PANEL, 10, TRIM, 1)
		txt_c(content, x, y + 23, 16, C_CREAM)


func _hand_col_count(tile: int) -> int:
	var c := 0
	for col in _hand_cols:
		for t in col:
			if int(t) == tile:
				c += 1
	return c


func _sync_hand_cols(draw_index: int) -> void:
	# 引擎仍持有整手牌。留出最后一张同字牌，其他牌按原列顺序分配下标。
	var hand: Array = game.hands[_view_seat()]
	if _hand_cols.is_empty():
		if draw_index >= 0:
			hand = hand.duplicate()
			hand.remove_at(draw_index)
		_hand_cols = Rules.build_hand_columns(hand)
		return
	var wanted: Dictionary = {}
	for i in hand.size():
		if i != draw_index:
			var tile: int = hand[i]
			wanted[tile] = int(wanted.get(tile, 0)) + 1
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
			_insert_tile_into_cols(int(t))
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


func _column_layout(ci: int, n: int) -> Dictionary:
	var limit := REPLAY_CONTROLS.position.x if _replay != null else (COUNTS_PANEL.position.x if _show_counts else COUNTS_TOGGLE.position.x)
	var layout := _grip.column(ci, n, limit - 12.0)
	if _replay != null:
		layout.frame.origin.y -= REPLAY_HAND_LIFT
	return layout


func _selection_lift() -> float:
	return 12.0 if _reduced_motion else 12.0 * smoothstep(0.0, 0.13, _time - _selected_at)


func _draw_hand() -> void:
	_hand_slots.clear()
	_hand_layout.clear()
	var seat := _view_seat()
	var hand: Array = _opening_hand if game.dealing else game.hands[seat]
	var show_drawn := game.drawn_tile
	if _replay != null:
		var ev := _replay.current_event()
		show_drawn = ev.tile if ev.get("kind") == "draw" and ev.get("seat") == seat else -1
	var draw_index := hand.rfind(show_drawn) if not game.dealing and show_drawn >= 0 else -1
	if not game.dealing:
		_sync_hand_cols(draw_index)
	var cols := _hand_cols
	var new_cache: Dictionary = {}
	var next_index: Dictionary = {}
	var deal := _deal_progress()
	var column_start := 0
	var spacing := 1.0
	var lift := _selection_lift()
	var joining := -1
	if _fx != null and _fx.kind == "discard" and _fx.seat == seat:
		if not _editing_grip:
			spacing = smoothstep(0.30, 0.74, _fx_progress())
		if _fx_progress() < 1.0:
			joining = _fx.join_index
	elif _fx != null and _fx.kind == "claim" and _fx.seat == seat and not _editing_grip:
		# 让飞出的牌先离开手牌，再用剩余的吃碰杠动画时间收拢。
		spacing = smoothstep(0.30, 1.0, _fx_progress())
	for ci in cols.size():
		var col: Array = cols[ci]
		var layout := _column_layout(ci, cols.size())
		var frame: Transform2D = layout.frame
		_hand_layout.append(layout)
		var indices: Array[int] = []
		var selected_row := -1
		# 从上到下分配同字牌下标，选中、拖拽和出牌使用同一顺序。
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
			var local := _grip.head(layout.area, row, col.size(), selected_row, lift)
			var pose := frame
			if idx != joining and spacing < 1.0 and _fx.before.has(idx):
				var old: Dictionary = _fx.before[idx]
				var old_rect: Rect2 = old.local_rect
				pose = old.pose.interpolate_with(frame, spacing)
				local = Rect2(old_rect.position.lerp(local.position, spacing), old_rect.size.lerp(local.size, spacing))
			var rect := Rect2(pose * local.get_center() - local.size * 0.5, local.size)
			if not new_cache.has(tile):
				new_cache[tile] = []
			new_cache[tile].append(rect)
			# 局部坐标裁到下一张牌的上沿，再沿本列方向换算抽牌起点。
			var hit_rect := local
			var pull_rect := rect
			if row + 1 < col.size():
				var next := _grip.head(layout.area, row + 1, col.size(), selected_row, lift)
				hit_rect.end.y = next.position.y
				pull_rect = Rect2(pose * hit_rect.get_center() - hit_rect.size * 0.5, hit_rect.size)
			else:
				hit_rect.size.y = CARD_SIZE.y
			var slot := {"tile": tile, "rect": rect, "pull_rect": pull_rect, "hit_rect": hit_rect,
				"local_rect": local, "col": ci, "row": row, "index": idx,
				"layer": (cols.size() - 1 - ci) * Grip.ROWS + row,
				"pose": pose, "selected": row == selected_row, "drawn": false}
			_hand_slots.append(slot)
			if idx == joining:
				_fx.target = slot
				show_body = true
				continue
			if deal < 1.0 and order == _incoming.count:
				_incoming.target = slot
				show_body = true
				continue
			if (_drag != null and _drag.index == idx) or (_release != null and _release.index == idx) \
					or (_returning != null and _returning.drag.index == idx):
				show_body = true
				continue
			pile.append(slot)
		_draw_hand_column(pile, layout.area.end.y, show_body)
		column_start += col.size()
	if draw_index >= 0:
		var drawn := _draw_loose_card(draw_index, show_drawn)
		if not new_cache.has(show_drawn):
			new_cache[show_drawn] = []
		new_cache[show_drawn].append(drawn.rect)
	_hand_cache = new_cache


## 右侧独立牌位只参与点击和出牌，不作为手动理牌的来源或目标。
func _draw_loose_card(index: int, tile := -1) -> Dictionary:
	if tile < 0:
		tile = game.drawn_tile
	var right := 640.0
	if not _hand_layout.is_empty():
		var last: Dictionary = _hand_layout.back()
		var bounds: Rect2 = last.frame * last.area
		right = bounds.end.x
	var selected := game.selected_index == index and game.my_turn
	var lift := _selection_lift() if selected else 0.0
	var loose_y := (414.0 - REPLAY_HAND_LIFT if _replay != null else 414.0) - lift
	var rect := Rect2(Vector2(right + Grip.DRAW_GAP, loose_y), CARD_SIZE)
	var slot := {"tile": tile, "rect": rect, "local_rect": rect, "pull_rect": rect,
		"hit_rect": rect, "col": -1, "row": 0, "index": index, "pose": Transform2D.IDENTITY,
		"layer": 0, "selected": selected, "drawn": true}
	_hand_slots.append(slot)
	if _draw_in_flight():
		_fx.target = slot
	elif not ((_drag != null and _drag.index == index) or (_returning != null and _returning.drag.index == index)):
		_draw_hand_column([slot], rect.end.y, false)
	return slot


## 按实际留在手里的牌从后往前画。抽走一张后，底下的牌身一直露到下一张的牌头。
func _draw_hand_column(pile: Array[Dictionary], bottom: float, show_body: bool) -> void:
	for i in pile.size():
		var slot := pile[i]
		var face: Rect2 = slot.local_rect
		var pose: Transform2D = slot.pose
		if show_body:
			var end_y := bottom
			if i + 1 < pile.size():
				end_y = pile[i + 1].local_rect.position.y
			face.size.y = maxf(face.size.y, minf(CARD_SIZE.y, end_y - face.position.y))
		slot.face_rect = face
		var hover: float = _hover_weights.get(slot.index, 0.0)
		var pressed: bool = _press != null and _press.slot.index == slot.index and _drag == null
		var offset := 2.0 if pressed and not _reduced_motion else -4.0 * hover
		if slot.selected:
			offset = 0.0
		pose = pose.translated_local(Vector2(0, offset))
		var marked: bool = _claim_marks.has(slot.index) or _match_tile == slot.tile or slot.tile == _suggested_tile
		var related: bool = _assist and _match_tile >= 0 and Rules.round_of(slot.tile) == Rules.round_of(_match_tile)
		var accent := 3 if slot.selected else (2 if marked else (1 if related else 0))
		var rect := Rect2(pose * face.get_center() - face.size * 0.5, face.size)
		_desk.card(slot.tile, _desk.in_hand(rect, slot.layer, pose.get_rotation()), accent, slot.drawn)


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
	var can_discard: bool = _drag.discard and _can_discard_hand()
	var above: bool = can_discard and pos.y < DISCARD_LINE_Y
	# 出牌虚线
	var line_col: Color = Color(1.0, 0.86, 0.45, 0.95) if above else Color(1, 1, 1, 0.82)
	var dx := 244.0
	while dx < 1036.0:
		draw_line(Vector2(dx, DISCARD_LINE_Y), Vector2(min(dx + 9.0, 1036.0), DISCARD_LINE_Y), line_col, 2.0, true)
		dx += 17.0
	var tip: String = ("松手出牌" if above else "划出虚线出牌") if can_discard else "当前仅可理牌"
	txt_outline_c(tip, 923 if can_discard else 360, DISCARD_LINE_Y - 16.0, 17, line_col if above else C_CREAM, Color(0.03, 0.08, 0.18, 0.88))
	if can_discard:
		_draw_curve_arrow(Vector2(993, DISCARD_LINE_Y + 68.0), Vector2(993, DISCARD_LINE_Y - 36.0), line_col)
	if pos.y >= DISCARD_LINE_Y and not _drag.drawn:
		txt_outline_c("拖到虚线下方：合并同字或凑成原句", 640, DISCARD_LINE_Y + 26.0, 14, Color(1, 1, 1, 0.82), Color(0.03, 0.08, 0.18, 0.82))
		var hover: int = _drop_col_at(pos)
		var tile_id: int = int(_drag.tile)
		var from_col: int = int(_drag.col)
		var any_valid: bool = false
		for ci in _hand_cols.size():
			if ci == from_col or ci >= _hand_layout.size() or not _col_accepts_tile(ci, tile_id):
				continue
			any_valid = true
			var rr: Rect2 = _hand_layout[ci].area
			var frame: Transform2D = _hand_layout[ci].frame
			draw_set_transform(frame.origin, frame.get_rotation())
			if ci == hover:
				rrect(rr.grow(4.0), Color(1.0, 0.86, 0.45, 0.2), 12, Color(1.0, 0.86, 0.45, 0.95), 2)
				rrect(Rect2(rr.position.x, rr.position.y, rr.size.x, _grip.pitch()), Color(1.0, 0.86, 0.45, 0.16), 9, Color(1.0, 0.86, 0.45, 0.8), 1)
			else:
				rrect(rr.grow(4.0), Color(1, 1, 1, 0.05), 12, Color(0.75, 0.95, 0.8, 0.5), 1)
			draw_set_transform(Vector2.ZERO)
		if not any_valid:
			txt_outline_c("当前没有可合并的列", 640, DISCARD_LINE_Y + 58.0, 14, Color(1, 0.85, 0.7, 0.9), Color(0.03, 0.08, 0.18, 0.8))
	var pose := _drag_pose(_drag, pos)
	_draw_moving_card(pose, _drag, above)


func _draw_actions() -> void:
	if _deal_active or _draw_in_flight():
		return
	var self_draw := game.pending_claim == null
	var items: Array = game.turn_gangs.keys() if self_draw else game.pending_claim.options.duplicate()
	if game.can_self_hu:
		items.push_front("self")
	if not self_draw or game.can_self_hu:
		items.append("pass")
	if items.is_empty():
		return
	var remaining := game.turn_remaining if self_draw else game.claim_remaining
	var duration := SdrGame.TURN_TIME if self_draw else SdrGame.CLAIM_TIME
	if not _net.state.is_empty():
		duration = 60.0 if self_draw else 30.0
	var label := {"hu": "胡", "self": "自摸", "gang": _gang_name(), "peng": "碰", "chi": "吃", "pass": "过"}
	var colors := {"hu": "ae301c", "self": "ae301c", "gang": "854724", "peng": "145253", "chi": "316444", "pass": "574735"}
	for i in items.size():
		var action: String = items[i]
		var gang: Dictionary = game.turn_gangs.get(action, {})
		var kind := "gang" if not gang.is_empty() else action
		var anchor := Vector2(1154, 284)
		if game.melds[Rules.OPP].size() > 2:
			# 右家明牌向下延伸时避开手牌和右下方的未见牌表。
			anchor = Vector2(992, 284)
		var c := anchor - Vector2((items.size() - 1 - i) * 82, 0)
		var accent := action in ["hu", "self"]
		var radius := 38.0 if accent else (30.0 if action == "pass" else 35.0)
		var t := clampf((_time - _action_t - i * 0.024) / 0.19, 0, 1)
		var scale_in := 1.0 + (1.0 - t) * 0.18 - sin(PI * t) * 0.11
		var hover := _hover_action == action
		if hover:
			draw_circle(c, radius + 6, Color("ffd87742"))
		draw_coin(c, radius * (1.0 if _reduced_motion else scale_in), label[kind], Color(colors[kind]), accent or hover)
		if action == "pass":
			var ratio := clampf(remaining / duration, 0, 1)
			var ink := C_GOLD if remaining > 3 else Color("ffae84")
			draw_arc(c, 36, -PI * 0.5, -PI * 0.5 + TAU * ratio, 60, ink, 3.0)
			txt_c("%d 秒" % ceili(remaining), c.x, c.y + 61, 16, ink)
		elif kind in ["peng", "chi", "gang"]:
			var tile: int = gang.tile if self_draw else game.pending_claim.tile
			var preview := Rules.round_name(tile) if kind == "chi" else Rules.char_of(tile).repeat(3)
			if kind == "gang":
				var prefix := "暗" + _gang_name() if gang.get("mode") == "concealed" else "补杠"
				preview = prefix + Rules.char_of(tile) if self_draw else Rules.char_of(tile).repeat(4)
			txt_c(preview, c.x, c.y + 61, 17, C_CREAM)
			if _assist:
				var estimate: Dictionary = _hints.claims(game).get(action, {})
				if not estimate.is_empty():
					var delta_color := C_GOLD if estimate.delta >= 0 else Color("ffbe9c")
					txt_c(_signed_qty_text(estimate.delta), c.x, c.y - 51, 17, delta_color)
		# 动画只改变绘制大小，触控区域和过牌按钮位置始终固定。
		var hit := Rect2(c - Vector2(39, 39), Vector2(78, 78))
		_action_hits[action] = hit
		if not gang.is_empty():
			_add_hot(hit, game.declare_gang.bind(gang))
		elif self_draw:
			_add_hot(hit, game.declare_self_hu if action == "self" else game.skip_self_hu)
		else:
			_add_hot(hit, game.choose_claim.bind(action))


func _create_room() -> void:
	if screen != "ready":
		return
	_room = Room.new()
	_room.seats[Rules.ME].name = _profile.nickname
	_hot.clear()
	_opening_t = _time
	screen = "room" if _reduced_motion else "creating"
	_sounds.play("pull", 0.84, -2)


func _leave_room() -> void:
	if screen != "room":
		return
	_hot.clear()
	_opening_t = _time
	screen = "ready" if _reduced_motion else "leaving"
	if _reduced_motion:
		_room = null


func _start_match() -> void:
	if screen != "room":
		return
	_hot.clear()
	game.seat_levels = _lineup.duplicate()
	print("SDR local seats ", Guests.NAMES[_lineup[2]], " / ", Guests.NAMES[_lineup[1]])
	for slot in [1, 2]:
		_room.bot_names[slot] = Guests.NAMES[_lineup[slot]]
	_matcher = Room.LocalMatcher.new(_room.begin_match())
	_match_t = _time
	screen = "matching"
	_sounds.play("tap", 0.94, -4)


func _cancel_match() -> void:
	if screen != "matching":
		return
	_hot.clear()
	_matcher = null
	_room.reset_match()
	screen = "room"
	_sounds.play("tap", 0.92, -6)


func _tick_room(delta: float) -> void:
	var elapsed := _time - _opening_t
	match screen:
		"creating", "leaving":
			var landing := CREATE_DURATION * _desk.LAND_AT
			if screen == "creating" and elapsed >= landing and elapsed - delta < landing:
				_sounds.play("land", 0.94, -3)
			if elapsed >= CREATE_DURATION:
				screen = "room" if screen == "creating" else "ready"
				if screen == "ready":
					_room = null
		"matching":
			_matcher.advance(_room, delta)
			for seat in Rules.SEATS:
				if _room.seats[seat] != null and _arrivals[seat] < _match_t:
					_arrivals[seat] = _time
					if seat != Rules.ME:
						_sounds.play("land_soft", 1.0, -6)
			if _room.count() == Rules.SEATS:
				_hot.clear()
				_matcher = null
				screen = "matched"
				_opening_t = _time
		"matched":
			if elapsed >= MATCH_HOLD:
				_start_opening()
		"opening":
			if elapsed >= OPENING_DURATION:
				_begin_game()
		"returning":
			if elapsed >= OPENING_DURATION:
				screen = "room"


func _start_opening() -> void:
	_hot.clear()
	if _room != null:
		for seat in Rules.SEATS:
			game.names[seat] = _room.seats[seat].name
			game.ids[seat] = _room.seats[seat].id
	game.game_no = 1
	if _reduced_motion:
		_begin_game()
		return
	screen = "opening"
	_opening_t = _time
	_sounds.play("pull", 0.84, -4)


func _return_to_room() -> void:
	if not _net.state.is_empty():
		_net.leave(game.running)
		return
	_show_settings = false
	_deal_active = false
	_hot.clear()
	_clear_interaction()
	hide_result = false
	_fx = null
	_toast = ""
	game.stop_to_ready()
	if _room == null:
		_room = Room.new()
		_room.seats[Rules.ME].name = _profile.nickname
	_room.reset_match()
	_opening_t = _time
	screen = "room" if _reduced_motion else "returning"


func _full_deck() -> int:
	return Rules.CHARS.length() * game.rules.config.copies_per_tile


func _draw_ready(t: float) -> void:
	var fade := smoothstep(0.0, 0.26, t)
	if fade < 1.0:
		vgrad(Rect2(0, 420, 1280, 300), Color("04152100"), Color(0.01, 0.06, 0.09, 0.57 * (1.0 - fade)))
		var dy := 24.0 * fade
		var tint := Color(1, 1, 1, 1.0 - fade)
		for x in [456, 748]:
			rrect(Rect2(x, 464 + dy, 76, 1), TRIM * tint, 0)
		txt_c("清江茶室  ·  绍胡", 640, 472 + dy, 22, C_CREAM * tint)
		draw_lacquer_button(Rect2(START_RECT.position + Vector2.DOWN * dy, START_RECT.size),
			"单机练习", 36, tint.a)
		rrect(FRIENDS_RECT, Color("103c38f5") * tint, 16, C_GOLD * tint, 2)
		txt_c("好友对局" if _saved_room.is_empty() else "好友对局 · 继续", 640, 645, 29, C_CREAM * tint)
		rrect(RULES_RECT, PANEL * tint, 10, TRIM * tint, 1)
		txt_c("玩法说明", RULES_RECT.get_center().x, 37, 17, C_CREAM * tint)
	if screen == "ready":
		var badge := Rect2(24, 22, 226, 74)
		rrect(badge, PANEL, 37, TRIM, 1)
		_portraits.draw(self, Rules.ME, Vector2(62, 59), 31, Portraits.Mood.IDLE)
		txt(_profile.nickname, 108, 54, 21, C_CREAM)
		txt("积分  " + _num_text(_profile.points), 108, 80, 16, C_GOLD)
		txt_r("档案", 230, 53, 15, C_GOLD)
		_add_hot(badge, _profile_page.open.bind(_profile))
		_add_hot(START_RECT, _create_room)
		_add_hot(FRIENDS_RECT, _friends)
		_add_hot(RULES_RECT, _open_rules)


func _open_rules() -> void:
	_rules_from_settings = _show_settings
	_show_settings = false
	_rules_page = RulesGuide.Page.WIN
	_show_rules = true


func _draw_room(reveal: float, opening: float) -> void:
	var returning := screen == "returning"
	var travel := smoothstep(0.05, 0.84, opening) if not returning else 0.0
	var alpha := reveal * (1.0 - smoothstep(0.0, 0.46, opening))
	var waiting := screen == "matching"
	var matched := screen in ["matched", "opening"]
	var dy := 18.0 * (1.0 - alpha)
	var tint := Color(1, 1, 1, alpha)
	vgrad(Rect2(0, 0, 1280, 310), Color("041426bc") * tint, Color("04142600"))
	vgrad(Rect2(0, 370, 1280, 350), Color("04152100"), Color("031920ad") * tint)
	var detail := "三人绍胡   ·   %d 局   ·   庄 %s   闲 %s" % [
		game.rules.config.games_per_room, _qty_text(game.threshold(Rules.ME)), _qty_text(game.threshold(Rules.OPP))]
	var title := "清江茶室"
	if waiting or matched:
		title = "匹配成功" if matched else "正在匹配"
		detail = "已入座   %d / %d" % [_room.count(), Rules.SEATS]
	RoomDraw.header(self, title, detail, alpha, -dy)
	if not waiting and not matched:
		RoomDraw.controls(self, alpha)
		draw_lacquer_button(Rect2(START_RECT.position + Vector2.DOWN * dy, START_RECT.size),
			"开始匹配", 36, alpha)
		txt_c("点左右头像，挑选同桌牌友", 640, 631 + dy, 19, C_CREAM * tint)
		if screen == "room":
			_add_hot(Rect2(RoomDraw.CENTERS[Rules.ME] - Vector2(90, 78), Vector2(180, 208)), _profile_page.open.bind(_profile))
			_add_hot(RoomDraw.BACK, _leave_room)
			_add_hot(RoomDraw.RULES, _open_rules)
			_add_hot(START_RECT, _start_match)
	elif waiting:
		var appear := 1.0 if _reduced_motion else smoothstep(0.0, 0.18, _time - _match_t)
		RoomDraw.cancel(self, appear)
		_add_hot(RoomDraw.CANCEL, _cancel_match)
	if opening > 0.60 and not returning:
		_draw_table_panels(smoothstep(0.60, 1.0, opening), false)
	for seat in Rules.SEATS:
		var member := _room.seats[seat]
		if screen == "room" and seat != Rules.ME and member == null:
			var id: int = _lineup[seat]
			member = Room.Member.new(Room.IDS[seat], Guests.NAMES[id], true)
			var home: Vector2 = RoomDraw.CENTERS[seat]
			_online_button(Rect2(home.x - 104, 461, 208, 48), Guests.STYLES[id] + "  ·  换人", _open_guests.bind(seat))
			_add_hot(Rect2(home - Vector2(108, 90), Vector2(216, 230)), _open_guests.bind(seat))
		var arrival := 0.0 if member == null else 1.0
		if screen != "room" and member != null and member.bot and not _reduced_motion:
			arrival = smoothstep(0.0, 0.28, _time - _arrivals[seat])
		RoomDraw.seat(self, _portraits, seat, member, _avatar_rect(seat),
			alpha if returning else reveal, travel, arrival, waiting, _scene_time)
	if returning:
		draw_rect(Rect2(0, 0, 1280, 720), Color(0.02, 0.08, 0.11, 0.58 * opening))


func _row_toggle(label: String, bounds: Rect2, on: bool, fn: Callable, detail := "") -> void:
	var y := bounds.get_center().y
	txt(label, bounds.position.x + 16, y + 7, 19, C_CREAM)
	if not detail.is_empty():
		txt_r(detail, bounds.end.x - 86, y + 6, 16, Color("b6cfc4"))
	var sw := Rect2(bounds.end.x - 64, y - 14, 48, 28)
	rrect(sw, C_GOLD if on else Color(1, 1, 1, 0.16), 14)
	draw_circle(sw.get_center() + Vector2(10 if on else -10, 0), 10, BOOK_INK if on else C_CREAM)
	_add_hot(bounds, func():
		fn.call()
		_save_preferences())


func _setting_choice(button: Rect2, label: String, active: bool, fn: Callable) -> void:
	if active:
		rrect(button, C_GOLD, 10)
	txt_c(label, button.get_center().x, button.get_center().y + 6, 17, C_INK_BLACK if active else C_CREAM)
	_add_hot(button, fn)


func _open_grip() -> void:
	_saved_grip = _grip.values
	_editing_grip = true
	# 本地对局调整握法时，不消耗玩家的出牌或响应倒计时。
	game.set_process(false)
	_hot.clear()


func _finish_grip(apply: bool) -> void:
	_editing_grip = false
	_grip_slider = -1
	game.set_process(true)
	if apply:
		_save_preferences()
		_show_settings = false
	else:
		_grip.values = _saved_grip
	_hot.clear()


func _grip_track(i: int) -> Rect2:
	return Rect2(GRIP_TRACK.position + Vector2(0, 63 * i), GRIP_TRACK.size)


func _slide_grip(x: float) -> void:
	var t := clampf((x - GRIP_TRACK.position.x) / GRIP_TRACK.size.x, 0, 1)
	_grip.values[_grip_slider] = roundi(100.0 * t)
	queue_redraw()


func _draw_grip_sample() -> void:
	# 封面和房间共用实际牌桌的投影，不向牌局或手动分组写入示例牌。
	for ci in SAMPLE_HAND.size():
		var layout := _column_layout(ci, SAMPLE_HAND.size())
		var frame: Transform2D = layout.frame
		var col: Array = SAMPLE_HAND[ci]
		for row in col.size():
			var local := _grip.head(layout.area, row, col.size(), -1, 0)
			var rect := Rect2(frame * local.get_center() - local.size * 0.5, local.size)
			var world := _desk.in_hand(rect, (SAMPLE_HAND.size() - 1 - ci) * Grip.ROWS + row, frame.get_rotation())
			_desk.card(col[row], world)


func _draw_grip_editor() -> void:
	_hot.clear()
	vgrad(Rect2(0, 0, 1280, 370), Color("031513dc"), Color("03151300"))
	var panel := Rect2(282, 36, 716, 274)
	rrect(panel.grow(5), Color("04161266"), 22)
	rrect(panel, Color("102a26"), 18, TRIM, 2)
	draw_line(Vector2(310, 109), Vector2(970, 109), Color("c6a26352"), 1)
	txt_c("手牌握法", 640, 84, 25, C_CREAM, BRUSH)
	_setting_choice(GRIP_CANCEL, "取消", false, _finish_grip.bind(false))
	_setting_choice(GRIP_RESET, "恢复默认", false, func(): _grip.values = Vector3i.ZERO)
	_setting_choice(GRIP_DONE, "完成", true, _finish_grip.bind(true))
	for i in GRIP_ROWS.size():
		var track := _grip_track(i)
		var y := track.position.y
		var value: int = _grip.values[i]
		var thumb := track.position.lerp(track.end, value / 100.0)
		var active := i == _grip_slider
		txt(GRIP_ROWS[i][0], 318, y + 7, 20, C_GOLD if active else C_CREAM)
		txt_r(GRIP_ROWS[i][1], 480, y + 6, 16, Color("b6cfc4"))
		txt(GRIP_ROWS[i][2], 888, y + 6, 16, Color("b6cfc4"))
		txt_r(str(value), 968, y + 7, 19, C_GOLD)
		rrect(track.grow(3), Color("42625b"), 3)
		if value > 0:
			rrect(Rect2(track.position, thumb - track.position).grow(3), C_GOLD_DEEP, 3)
		for tick in 5:
			draw_circle(track.position.lerp(track.end, tick * 0.25), 2, Color("fcf3d488"))
		if active:
			draw_circle(thumb, 21, Color("ffe08a30"))
		draw_circle(thumb + Vector2.DOWN * 2, 14, Color("081d19"))
		draw_circle(thumb, 14 if active else 12, C_GOLD)
		draw_circle(thumb, 5, Color("8a5724"))


func _choose_coach(mode: int) -> void:
	if mode != 0 and not game.policy.available():
		_toast_msg("需使用匹配当前规则的模型")
		return
	_coach = mode
	_save_preferences()


func _action_text(a: Dictionary) -> String:
	if a.is_empty():
		return ""
	var label: String = {"discard":"打", "chi":"吃", "peng":"碰", "gang":_gang_name(), "hu":"胡", "pass":"过", "self":"自摸"}[a.type]
	return label + ("「%s」" % Rules.char_of(a.tile) if a.has("tile") and a.type != "pass" else "")


func _update_coach() -> void:
	if _coach == 0 or not game.policy.available() or game.result != null or game.dealing or not game.running \
			or (not game.my_turn and game.pending_claim == null) or not game.engine.has_native_state():
		_suggestion = ""
		_suggested_tile = -1
		_coach_key.clear()
		return
	var key := [game.game_no, game._focus_seq, game.claim_seq, game.engine.phase, _coach]
	if key == _coach_key:
		return
	_coach_key = key
	var a := game.strategy_action(0, SdrGame.Strategy.Level.V3)
	if a.is_empty() or not game.policy.available():
		return
	_suggested_tile = a.tile if a.type == "discard" else -1
	_suggestion = "未央  " + _action_text(a)
	if _coach == 2:
		var b := game.strategy_action(0, SdrGame.Strategy.Level.V2)
		_suggestion += "　│　砚书  " + _action_text(b)


func _apply_model(path: String) -> void:
	if not game.policy.replace(path):
		_toast_msg("文件无效或规则不匹配，已保留原模型")
		return
	if game.engine.has_native_state():
		game.policy.attach(game.engine)
	_coach_key.clear()
	_toast_msg("未央已换用新模型" if game.policy.custom else "未央已恢复内置模型")


func _picked_model(ok: bool, paths: PackedStringArray, _filter: int) -> void:
	_choosing_model = false
	game.set_process(true)
	if ok and not paths.is_empty():
		_apply_model(paths[0])


func _import_model() -> void:
	if _choosing_model:
		return
	_choosing_model = true
	game.set_process(false)
	var error := DisplayServer.file_dialog_show("选择 .sdr 模型", "", "", false,
		DisplayServer.FILE_DIALOG_MODE_OPEN_FILE, PackedStringArray(["*.*;SDR 模型"]), _picked_model)
	if error != OK:
		_picked_model(false, PackedStringArray(), 0)
		_toast_msg("设备不支持系统文件选择器")


func _select_settings_tab(tab: int) -> void:
	_settings_tab = tab
	_hot.clear()


func _draw_settings() -> void:
	_hot.clear()
	draw_rect(Rect2(0, 0, 1280, 720), Color(0, 0, 0, 0.45))
	rrect(Rect2(280, 110, 720, 500), Color("102a26"), 18, C_GOLD_DEEP, 2)
	txt("设置", 320, 161, 26, C_CREAM)
	txt_r(_updates.version_label(), 832, 158, 17, Color("b6cfc4"))
	rrect(UPDATE_CHECK_RECT, Color("1c4039"), 10, TRIM, 1)
	txt_c("检查中…" if _updates.checking else "检查更新", UPDATE_CHECK_RECT.get_center().x, 157, 16, C_GOLD if _updates.checking else C_CREAM)
	_add_hot(UPDATE_CHECK_RECT, func():
		_updates.check_now(true)
		queue_redraw())
	draw_line(Vector2(308, 184), Vector2(972, 184), TRIM)
	draw_line(Vector2(480, 204), Vector2(480, 492), TRIM)
	for i in SETTINGS_TABS.size():
		var tab := Rect2(304, 208 + i * 74, 152, 56)
		_setting_choice(tab, SETTINGS_TABS[i], i == _settings_tab, _select_settings_tab.bind(i))
	match _settings_tab:
		SettingsTab.GAME:
			_row_toggle("以根计分", UNIT_TOGGLE_RECT, _use_roots, func(): _use_roots = not _use_roots,
				"1 根 = 4 胡 · 当前按%s显示" % _unit_name())
			_row_toggle("牌局辅助", Rect2(512, 278, 450, 64), _assist, func(): _assist = not _assist)
			_row_toggle("展开牌表", Rect2(512, 352, 450, 64), _show_counts, func(): _show_counts = not _show_counts)
			_settings_link(Rect2(512, 429, 450, 58), "规则速查", "查看玩法", _open_rules)
		SettingsTab.DISPLAY:
			_face_preview(FACE_PREVIEWS[0], false)
			_face_preview(FACE_PREVIEWS[1], true)
			_row_toggle("色弱角标", Rect2(512, 388, 218, 56), _colorblind, func(): _colorblind = not _colorblind)
			_row_toggle("减少动画", Rect2(744, 388, 218, 56), _reduced_motion, func(): _reduced_motion = not _reduced_motion)
			_settings_link(GRIP_BUTTON, "手牌握法", "调整与预览", _open_grip)
		SettingsTab.AUDIO:
			_row_toggle("背景音乐", Rect2(512, 204, 450, 64), _music_enabled, func(): _music_enabled = not _music_enabled)
			_row_toggle("纸牌音效", Rect2(512, 300, 450, 64), _sounds.enabled, func():
				_sounds.enabled = not _sounds.enabled
				_sounds.play("tap"))
			_row_toggle("振动反馈", Rect2(512, 396, 450, 64), _vibrate, func(): _vibrate = not _vibrate)
		SettingsTab.AI:
			_draw_ai_settings()
	draw_line(Vector2(308, 512), Vector2(972, 512), TRIM)
	if screen == "table":
		var back := Rect2(308, 534, 144, 52)
		rrect(back, Color(1, 1, 1, 0.06), 26, TRIM, 1)
		_setting_choice(back, "返回房间" if _net.state.is_empty() else "离开并托管", false, _return_to_room)
	if _updates.pending:
		txt("新版 %d 已下载" % _updates.pending, 490, 554, 18, C_GOLD)
		txt("完全退出游戏再打开即可生效", 490, 580, 17, C_CREAM)
	elif not _updates.feedback.is_empty():
		txt(_updates.feedback, 490, 567, 17, C_GOLD if "新版" in _updates.feedback else Color("b6cfc4"))
	var close := Rect2(786, 534, 176, 52)
	rrect(close, C_GOLD, 26)
	txt_c("关闭", 874, 567, 19, C_INK_BLACK)
	_add_hot(close, func(): _show_settings = false)


func _face_preview(rect: Rect2, classic: bool) -> void:
	var active := classic == _classic_faces
	var atlas: Texture2D = _desk.CLASSIC_ATLAS if classic else _desk.ATLAS
	var felt: Texture2D = _desk.MAPS.Baize
	rrect(rect, Color("1c4039"), 12, C_GOLD if active else TRIM, 3 if active else 1)
	var field := Rect2(rect.position + Vector2(5, 5), Vector2(rect.size.x - 10, 126))
	draw_texture_rect_region(felt, field, Rect2(170, 650, 520, 315))
	for i in 3:
		var card := Rect2(field.position + Vector2(8 + 66 * i, 9), Vector2(60, 106))
		draw_face_sample(card, atlas, 3 + i)
	var label := "行书清韵" if classic else "木刻拙趣"
	txt_c(label, rect.get_center().x, rect.end.y - 17, 19, C_GOLD if active else C_CREAM)
	if active:
		var center := rect.end - Vector2(23, 25)
		draw_circle(center, 10, C_GOLD)
		draw_polyline(PackedVector2Array([center + Vector2(-5, 0), center + Vector2(-1, 4),
			center + Vector2(5, -4)]), C_INK_BLACK, 2, true)
	_add_hot(rect, func():
		if classic != _classic_faces:
			_set_classic_faces(classic)
			_save_preferences())


func _settings_link(rect: Rect2, label: String, action: String, fn: Callable) -> void:
	rrect(rect, Color("1c4039"), 12, TRIM, 1)
	var y := rect.get_center().y
	txt(label, rect.position.x + 16, y + 7, 19, C_CREAM)
	txt_r(action, rect.end.x - 38, y + 6, 16, C_GOLD)
	var tip := Vector2(rect.end.x - 16, y)
	draw_polyline(PackedVector2Array([tip + Vector2(-6, -6), tip, tip + Vector2(-6, 6)]), C_GOLD, 2, true)
	_add_hot(rect, fn)


func _draw_ai_settings() -> void:
	txt("单机牌友", 528, 243, 19, C_CREAM)
	for slot in [2, 1]:
		var id: int = _lineup[slot]
		var r := Rect2(625 + (2 - slot) * 165, 207, 157, 58)
		rrect(r, Color("19443c"), 12, TRIM, 1)
		_portraits.draw(self, slot, r.position + Vector2(29, 29), 20, Portraits.Mood.IDLE, 0, 1, Guests.face(id))
		txt(("左 · " if slot == 2 else "右 · ") + Guests.NAMES[id], r.position.x + 60, 243, 18, C_CREAM)
		_add_hot(r, _open_guests.bind(slot))
	if screen == "table" and _net.state.is_empty():
		txt("更换牌友后，返回房间重新匹配生效", 528, 287, 15, C_GOLD)
	txt("出牌提示", 528, 325, 19, C_CREAM)
	rrect(Rect2(625, 293, 324, 50), Color("091f1d"), 12, TRIM, 1)
	for i in 3:
		_setting_choice(Rect2(628 + i * 106, 296, 106, 44), ["关闭", "未央提示", "两人对比"][i], _coach == i, _choose_coach.bind(i))
	draw_line(Vector2(528, 368), Vector2(946, 368), TRIM)
	txt("未央与提示", 528, 407, 19, C_CREAM)
	var source := "导入" if game.policy.custom else "内置"
	var label := source + "模型" if game.policy.available() else "模型不兼容，改用砚书"
	txt_r(label, 946, 407, 16, C_GOLD)
	rrect(Rect2(528, 428, 418, 52), Color("1c4039"), 12, TRIM, 1)
	draw_line(Vector2(737, 438), Vector2(737, 470), TRIM)
	_setting_choice(Rect2(528, 428, 209, 52), "导入模型", false, _import_model)
	_setting_choice(Rect2(737, 428, 209, 52), "用内置模型", false, _apply_model.bind(game.policy.builtin_path))


func _num_text(v: float) -> String:
	var r := snappedf(v, 0.001)
	if is_equal_approx(r, roundf(r)):
		return str(roundi(r))
	var s := "%.3f" % r
	while s.ends_with("0"):
		s = s.left(-1)
	return s


func _unit_name() -> String:
	return "根" if _use_roots else "胡"


func _unit_value(hu: float) -> float:
	return hu * 0.25 if _use_roots else hu


func _hu_text(hu: float) -> String:
	return _num_text(hu)


func _signed_hu_text(hu: float) -> String:
	return ("+" if hu > 0 else "") + _hu_text(hu)


func _score_text(hu: float) -> String:
	return _num_text(_unit_value(hu))


func _signed_score_text(hu: float) -> String:
	var v := _unit_value(hu)
	return ("+" if v > 0 else "") + _num_text(v)


func _qty_text(hu: float) -> String:
	return "%s %s" % [_score_text(hu), _unit_name()]


func _signed_qty_text(hu: float) -> String:
	return "%s %s" % [_signed_score_text(hu), _unit_name()]


func _gang_name() -> String:
	return "抛" if game.rules.config.flip_jing else "杠"


func _draw_rules() -> void:
	_hot.clear()
	RulesGuide.draw(self, _rules_page, _select_rules_page, _close_rules)


func _select_rules_page(page: int) -> void:
	_rules_page = page


func _close_rules() -> void:
	_show_rules = false
	_show_settings = _rules_from_settings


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


const SCORE_START := 0.66
const SCORE_STEP := 0.105
const SEAL_DELAY := 0.20


func _start_score() -> void:
	var res = game.result
	_score_start = _time
	_review = false
	_scored = 0
	_sealed = res.draw
	_score_columns = [] if res.draw else _result_columns(res.winner_seat)
	_winning_tile = -1
	if not res.draw:
		if not res.self_draw and not game.river.is_empty():
			_winning_tile = game.river.back()
		elif game.focus != null and game.focus.kind == "draw" and game.focus.seat == res.winner_seat:
			_winning_tile = game.focus.tile
		# 胡牌可同时出现在多个组里。只标一张暗手里的牌，绝不标到已亮出的明组。
		for col in _score_columns:
			if not res.self_draw and game.rules.config.flip_jing and col.tiles.size() == 3 and col.tiles[0] != col.tiles[1]:
				continue
			if not col.exposed and _winning_tile in col.tiles:
				col.winning = col.tiles.find(_winning_tile)
				break
	if _reduced_motion and _live_game == null:
		_skip_score()
		if not res.draw:
			_sounds.play("seal")


func _skip_score() -> void:
	_scored = _score_columns.size()
	_sealed = true
	_score_start = _time - 10.0
	queue_redraw()


func _seal_time() -> float:
	return SCORE_START + (_score_columns.size() - 1) * SCORE_STEP + SEAL_DELAY


func _tick_score() -> void:
	if _sealed:
		return
	var elapsed := _time - _score_start
	var steps := clampi(1 + floori((elapsed - SCORE_START) / SCORE_STEP), 0, _score_columns.size())
	if steps > _scored:
		_scored = steps
		_sounds.play("tap", 0.86 + 0.055 * _scored, -3.0)
	if elapsed >= _seal_time():
		_sealed = true
		_sounds.play("seal")


func _score_total() -> float:
	var total := 0.0
	for i in _scored:
		total += _score_columns[i].hu
	return total


func _draw_winning_hand() -> void:
	var n := _score_columns.size()
	var spacing := minf(143.0, 1000.0 / maxi(1, n))
	var width := minf(74.0, spacing * 0.7)
	var elapsed := _time - _score_start
	for i in n:
		var col: Dictionary = _score_columns[i]
		var settled := i < _scored
		var offset := (i - (n - 1) * 0.5) * spacing
		var unfold := smoothstep(0.08, 0.48, elapsed)
		var x := 640.0 + offset * lerpf(0.80, 1.0, unfold)
		var hit := clampf((elapsed - SCORE_START - i * SCORE_STEP) / 0.22, 0.0, 1.0)
		var lift := 10 * sin(PI * hit)
		var tiles: Array = col.tiles
		for j in tiles.size():
			var winning: bool = j == col.get("winning", -1)
			var y := 374.0 - (tiles.size() - j - 1) * (54.0 if tiles.size() == 4 else 80.0) * unfold - lift
			# 四张叠放时，前三张只露出 54 像素，字印需落在可见范围内。
			var height := 54.0 if not _classic_faces and tiles.size() == 4 and j < 3 else 84.0
			draw_long_card(Vector2(x, y + (height - 84.0) * 0.5), Vector2(width, height), 0.0,
				tiles[j], lift / 32, winning, false, game.rules.is_jing(tiles[j]))
		var kind := "明句" if col.exposed else "暗句"
		if tiles.size() == 2:
			kind = "对子" if tiles[0] == tiles[1] else "同句异字"
		if tiles.size() == 4:
			kind = ("明" if col.exposed else "暗") + _gang_name()
		elif tiles.size() == 3 and tiles[0] == tiles[1]:
			kind = "明克" if col.exposed else "暗克"
		txt_c(kind, x, 450, 17, BOOK_MUTED)
		if settled:
			txt_c(_signed_score_text(col.hu), x, 491 - lift, 32, C_INK_RED if col.hu else BOOK_MUTED, BRUSH)
	if _sealed:
		var jing := 0.0
		for col in _score_columns:
			jing += game.rules.jing_hu(col.tiles, col.exposed)
		var detail := "牌组 %s　·　精牌 %s" % [_qty_text(game.result.hu - jing), _qty_text(jing)]
		if game.rules.config.flip_jing:
			var alt := "折 %s 胡" % _hu_text(game.result.hu) if _use_roots else "折 %s 根" % _hu_text(game.result.roots)
			detail = "%s　·　单张 %s　·　牌组 %s" % [alt, _qty_text(jing), _qty_text(game.result.hu - jing)]
		if _winning_tile >= 0:
			detail = "胡「%s」　　" % Rules.char_of(_winning_tile) + detail
		txt_c(detail, 640, 540, 19, BOOK_MUTED)


func _draw_settlement_hand(seat: int, y: float) -> void:
	var mood := Portraits.mood_for(seat, false, game.result)
	_portraits.draw(self, seat, Vector2(173, y + 39), 39, mood)
	txt(game.names[seat], 232, y + 24, 21, BOOK_INK)
	var hu: float = game.result.hu if seat == game.result.winner_seat else game.rules.analyze(game.hands[seat], game.melds[seat]).hu
	txt("%s · %s" % ["庄" if seat == _dealer else "闲", _qty_text(hu)], 232, y + 53, 15, BOOK_MUTED)
	var x := 327.0
	var cols := _result_columns(seat)
	var tile_count := 0
	for col in cols:
		tile_count += col.tiles.size()
	var step := minf(23.0, (820.0 - x - 5.0 * cols.size()) / maxi(1, tile_count))
	for col in cols:
		for tile in col.tiles:
			draw_card_head(Rect2(x, y + 20, step - 1, (step - 1) * 1.45), tile, game.rules.is_jing(tile))
			x += step
		x += 5


func _group_label(col: Dictionary) -> String:
	var tile: int = col.tiles[0]
	return Rules.char_of(tile).repeat(col.tiles.size()) if col.tiles[1] == tile else Rules.round_name(tile)


func _draw_bill(columns: Array) -> void:
	var res = game.result
	txt("根数明细" if _use_roots else "胡息明细", 886, 179, 24, BOOK_INK, BRUSH)
	rrect(Rect2(886, 194, 252, 1), BOOK_LINE, 0)
	if res.draw:
		txt("牌墩已摸完", 886, 246, 20, BOOK_INK)
		txt("无人胡牌，本局不计分", 886, 283, 17, BOOK_MUTED)
	else:
		var y := 230.0
		var step := minf(32.0, 191.0 / maxi(1, columns.size()))
		for col in columns:
			txt(_group_label(col), 886, y, 20, BOOK_INK)
			txt_r(_signed_qty_text(col.hu), 1138, y, 19, C_INK_RED)
			y += step
		txt("%s起胡线   %s" % ["庄家" if res.winner_seat == _dealer else "闲家", _qty_text(res.threshold)], 886, 440, 17, BOOK_MUTED)
	rrect(Rect2(886, 461, 252, 1), BOOK_LINE, 0)
	txt("合计", 886, 507, 22, BOOK_INK)
	txt_r(_qty_text(res.hu), 1138, 508, 32, C_INK_RED, BRUSH)


func _draw_result() -> void:
	_hot.clear()
	var res = game.result
	draw_rect(Rect2(0, 0, 1280, 720), Color("031511bc"))
	var page := Rect2(82, 48, 1116, 624)
	rrect(page.grow(9), Color("392116"), 9, TRIM, 2)
	draw_texture_rect(PAPER, page, false)
	rrect(page.grow(-11), Color.TRANSPARENT, 2, BOOK_LINE, 1)
	rrect(Rect2(108, 135, 1064, 2), BOOK_LINE, 0)
	rrect(Rect2(108, 569, 1064, 1), BOOK_LINE, 0)
	txt("第 %d / %d 局" % [game.game_no, game.rules.config.games_per_room], 136, 105, 18, BOOK_MUTED)
	var title := "流局" if res.draw else "%s  %s" % [res.winner_name, "自摸" if res.self_draw else "接胡"]
	if not res.draw:
		var pose := Portraits.Mood.WIN if _sealed else Portraits.Mood.THINK
		_portraits.draw(self, res.winner_seat, Vector2(491, 96), 31, pose)
	txt_c(title, 634, 110, 31 if title.length() > 6 else 39, BOOK_INK, BRUSH)
	if _sealed and not res.draw:
		var won: bool = res.winner_seat == Rules.ME
		var ink := C_INK_RED if won else BOOK_MUTED
		var scale_in := 1.0 + 0.58 * (1.0 - smoothstep(0, 0.13, _time - _score_start - _seal_time()))
		draw_set_transform(Vector2(766, 97), -0.11, Vector2.ONE * scale_in)
		rrect(Rect2(-20, -20, 40, 40), Color.TRANSPARENT, 4, ink, 2)
		rrect(Rect2(-17, -17, 34, 34), Color.TRANSPARENT, 2, ink, 1)
		txt_c("胜" if won else "负", 0, 10, 28, ink, BRUSH)
		draw_set_transform(Vector2.ZERO)
	if res.draw or _review:
		rrect(Rect2(850, 156, 1, 392), BOOK_LINE, 0)
		_draw_bill(_score_columns)
		for seat in Rules.SEATS:
			var y := 182 + seat * 128
			rrect(Rect2(134, y - 14, 678, 1), BOOK_LINE, 0)
			_draw_settlement_hand(seat, y)
	else:
		_draw_winning_hand()
	txt_r("起胡 %s" % _score_text(res.threshold), 1014, 105, 17, BOOK_MUTED)
	txt_r(_qty_text(_score_total()), 1150, 112, 36, C_INK_RED, BRUSH)
	if not _sealed:
		txt_c("轻点跳过", 640, 628, 18, BOOK_MUTED)
		return
	txt_r("本局  " + _signed_qty_text(res.fan), 874, 616, 18, C_INK_RED if res.fan > 0 else BOOK_INK)
	if _live_game != null and _previous_screen != "table":
		txt_r("积分  " + _signed_hu_text(res.fan), 874, 642, 17, BOOK_MUTED)
		txt("历史对局", 578, 615, 16, BOOK_MUTED)
		txt(_replay_time, 578, 641, 16, BOOK_MUTED)
	elif not _net.state.is_empty():
		txt_r("好友局 · 不计入单机积分", 874, 642, 15, BOOK_MUTED)
	else:
		txt_r("积分 %s  共 %s" % [_signed_hu_text(res.fan), _num_text(_profile.points)], 874, 642, 15, BOOK_MUTED)
	var back := Rect2(575, 596, 124, 50)
	var buttons := [TABLE_RECT, SHARE_RECT]
	var labels := ["回放对局" if _replay != null else "查看牌桌", "分享"]
	if _live_game == null:
		var can_replay := RoundSnapshot.is_replay(_round_snapshot) if _net.state.is_empty() else _net.state.has("replay")
		if can_replay:
			buttons.append(REPLAY_RECT)
			labels.append("回放")
			_add_hot(REPLAY_RECT, _replay_round)
		buttons.append(back)
		labels.append("返回房间" if _net.state.is_empty() else "离开房间")
		_add_hot(back, _return_to_room)
	if not res.draw:
		buttons.append(REVIEW_RECT)
		labels.append("返回结算" if _review else "复盘")
		_add_hot(REVIEW_RECT, func(): _review = not _review)
	for i in buttons.size():
		var button: Rect2 = buttons[i]
		rrect(button, Color("fffbef82"), 8, BOOK_LINE, 1)
		txt_c(labels[i], button.get_center().x, 628, 20, BOOK_INK)
	_add_hot(TABLE_RECT, func():
		hide_result = true)
	_add_hot(SHARE_RECT, _share_result)
	if _live_game != null:
		draw_lacquer_button(NEXT_RECT, "返回结算" if _previous_screen == "table" else "返回记录", 30)
		_add_hot(NEXT_RECT, _close_replay)
		return
	if not _net.state.is_empty():
		var label := _ready_label()
		if int(_net.state.host) == 0:
			var waiting := 0
			for p in _net.state.players.slice(1):
				if p != null and (not p.ready or p.away):
					waiting += 1
			if waiting:
				label = "等 %d 人准备" % waiting
		draw_lacquer_button(NEXT_RECT, label, 25)
		_add_hot(NEXT_RECT, _net.ready)
		return
	draw_lacquer_button(NEXT_RECT, "下一局", 30)
	_add_hot(NEXT_RECT, func():
		game.game_no = game.game_no % game.rules.config.games_per_room + 1
		_begin_game())


func _fx_progress() -> float:
	if _reduced_motion or _fx == null:
		return 1.0
	var dur := CLAIM_FLY
	if _fx.kind == "draw":
		dur = maxf(0.001, SdrGame.DRAW_FLIGHT * game.sleep_scale)
	elif _fx.kind == "discard":
		dur = SdrGame.DISCARD_FLIGHT if _fx.seat == _view_seat() else SdrGame.AI_DISCARD_FLIGHT
		if _fx.release != null:
			dur = 0.28
	if _replay != null:
		dur /= _replay.speed()
	return clamp((_time - _focus_t) / dur, 0.0, 1.0)


func _draw_in_flight() -> bool:
	return _fx != null and _fx.kind == "draw" and _fx.seat == _view_seat() and _fx_progress() < 1.0


func _fx_hides_meld(seat: int, mi: int) -> bool:
	if _fx == null or str(_fx.kind) != "claim":
		return false
	return int(_fx.seat) == seat and int(_fx.mi) == mi and _fx_progress() < 1.0


func _meld_slot_rect(seat: int, mi: int, i: int) -> Rect2:
	var x := 16 + mi * 31
	var y := (516 if seat == Rules.ME else 138) + i * 40
	if seat == Rules.ME and i == 3:
		y = 476
	return Rect2(1280 - x - 28 if seat == Rules.OPP else x, y, 28, 38)


func _avatar_rect(seat: int) -> Rect2:
	var visual := _visual_seat(seat)
	if visual == Rules.ME:
		return SELF_RECT
	return AVATAR_RECT if visual == Rules.OPP else AVATAR2_RECT


func _build_fx() -> void:
	_fx = null
	if game.focus == null:
		return
	var kind: String = game.focus.kind
	var tile: int = int(game.focus.tile)
	var seat: int = int(game.focus.seat) if game.focus.has("seat") else Rules.ME
	var bottom := _view_seat()
	if kind == "draw" and (seat == bottom or _replay != null):
		_fx = {"kind": "draw", "tile": tile, "seat": seat}
	elif kind == "discard":
		var from_rect: Rect2
		var layer := 0
		var automatic := not _discard_origin.has_area()
		if seat == bottom:
			var arr: Array = _hand_cache.get(tile, [])
			if _discard_origin.has_area():
				from_rect = _discard_origin
				_discard_origin = Rect2()
			elif arr.size() > 0:
				# 超时托管或回放没有点击下标，同字时优先打出右侧新牌。
				from_rect = arr.back()
			else:
				from_rect = Rect2(560, 600, 60, 84)
		else:
			from_rect = _avatar_rect(seat)
		var angle := 0.0
		var before := {}
		var kept: Dictionary = {}
		var loose_discard := false
		if seat == bottom:
			# 手牌数组删除一张后，其后的下标前移；同字牌仍对应各自的位置。
			var removed := -1
			for slot in _hand_slots:
				if slot.rect == from_rect:
					if automatic:
						_remove_from_hand(slot)
					removed = slot.index
					loose_discard = slot.drawn
					layer = slot.layer
					angle = slot.pose.get_rotation()
					from_rect = slot.pull_rect
					break
			if removed >= 0:
				for slot in _hand_slots:
					if slot.index != removed:
						var idx: int = slot.index - int(slot.index > removed)
						before[idx] = slot
						if slot.drawn:
							kept = slot
		var release: Variant = null
		if seat == bottom and _release != null and _release.committed:
			release = _release.pose
		elif loose_discard:
			release = {"center": from_rect.get_center(), "size": CARD_SIZE, "angle": 0.0, "lift": 1.0}
		_release = null
		_fx = {"kind": "discard", "tile": tile, "seat": seat, "from": from_rect,
			"angle": angle, "layer": layer, "before": before, "release": release,
			"join_index": -1}
		if not kept.is_empty():
			_join_drawn_card(kept)
	elif kind in ["peng", "chi", "gang"]:
		var ms: Array = game.melds[seat]
		if ms.is_empty():
			return
		var mi: int = game.focus.get("index", ms.size() - 1)
		var tiles: Array = ms[mi].tiles
		var items: Array = []
		# 补杠时原来的三张留在原位，只有第四张飞入。
		var first := 3 if game.focus.get("mode") == "added" else 0
		var take_river: bool = game.focus.get("mode", "open") == "open"
		var hand_used: Dictionary = {}
		for i in range(first, tiles.size()):
			var t: int = int(tiles[i])
			var from_rect2: Rect2
			if take_river and t == tile:
				take_river = false
				from_rect2 = CENTER_RECT
			elif seat == bottom:
				var arr2: Array = _hand_cache.get(t, [])
				var cnt: int = int(hand_used.get(t, 0))
				if arr2.size() > cnt:
					from_rect2 = arr2[cnt]
				else:
					from_rect2 = Rect2(560, 600, 60, 84)
				hand_used[t] = cnt + 1
			else:
				from_rect2 = _avatar_rect(seat)
			var origin := Transform3D.IDENTITY
			if seat == bottom and from_rect2 != CENTER_RECT:
				origin = _desk.in_hand(from_rect2)
				for slot in _hand_slots:
					if slot.rect == from_rect2:
						origin = _desk.in_hand(from_rect2, slot.layer, slot.pose.get_rotation())
						break
			items.append({"tile": t, "from": from_rect2, "origin": origin})
		var before := _claim_hand_origins(hand_used) if seat == bottom else {}
		_fx = {"kind": "claim", "seat": seat, "mi": mi, "first": first, "items": items, "before": before}


## 与飞牌取起点的顺序一致，跳过已飞出的同字牌，按新手牌下标记录其余牌的旧位置。
func _claim_hand_origins(used: Dictionary) -> Dictionary:
	var before := {}
	var next_index := {}
	var removed: Array[Dictionary] = []
	var hand: Array = game.hands[_view_seat()]
	for slot in _hand_slots:
		var tile: int = slot.tile
		if used.get(tile, 0) > 0:
			used[tile] -= 1
			removed.append(slot)
			continue
		var idx := hand.find(tile, next_index.get(tile, 0))
		if idx >= 0:
			before[idx] = slot
			next_index[tile] = idx + 1
	# 同字牌可能分在不同列。倒序移除实际飞出的牌，避免其余牌换列。
	removed.reverse()
	for slot in removed:
		_remove_from_hand(slot)
	return before


## 出牌后才为新牌找位置。若插到同字牌之前，原有同字牌各自沿用自己的动画起点。
func _join_drawn_card(kept: Dictionary) -> void:
	var tile: int = kept.tile
	var dst := _insert_tile_into_cols(tile)
	var hand: Array = game.hands[_view_seat()]
	var index: int = hand.find(tile)
	for col in _hand_cols:
		if is_same(col, dst):
			break
		index += col.count(tile)
	for i in range(hand.rfind(tile), index, -1):
		_fx.before[i] = _fx.before[i - 1]
	_fx.before[index] = kept
	_fx.join_index = index


## 先沿本列的倾角抽出，离开牌叠后由 3D 牌桌接续飞向牌河。
func _discard_pose(origin: Rect2, angle: float, p: float) -> Dictionary:
	var exit := CARD_SIZE.y - origin.size.y + 16.0
	return _pull_pose(origin, angle, exit * smoothstep(0.0, DISCARD_PULL, p))


func _opponent_origin(seat: int) -> Transform3D:
	var side := 1 if _visual_seat(seat) == Rules.OPP else -1
	return Transform3D(Basis(Vector3.UP, side * 1.96), Vector3(side * 4.15, .83, -2.0))


func _insert_card(slot: Dictionary, tile: int, p: float, start: Transform3D) -> void:
	var pose := _deal_pose(slot.pull_rect, slot.pose.get_rotation(), maxf(DEAL_ALIGN, p))
	var target := _desk.hand_pose(pose.center, pose.angle, slot.layer)
	if p < DEAL_ALIGN:
		_desk.fly(tile, start, target, smoothstep(0, DEAL_ALIGN, p))
	else:
		_desk.card(tile, target, 0, false, false)


func _action_3d(p: float) -> void:
	if p >= 1.0:
		return
	var bottom := _view_seat()
	match _fx.kind:
		"discard":
			if game.river.is_empty():
				return
			var origin: Transform3D
			var start := 0.0
			if _fx.seat != bottom:
				origin = _opponent_origin(_fx.seat)
			elif _fx.release != null:
				origin = _desk.hand_pose(_fx.release.center, _fx.release.angle, Grip.FRONT)
			else:
				start = DISCARD_PULL
				var pull := _discard_pose(_fx.from, _fx.angle, p)
				if p < start:
					_draw_moving_card(pull, _fx)
					return
				origin = _desk.hand_pose(pull.center, _fx.angle, _fx.layer)
			_desk.fly(_fx.tile, origin, _desk.river_pose(-1), smoothstep(start, 1, p), .28)
		"claim":
			var visual := _visual_seat(_fx.seat)
			for i in _fx.items.size():
				var item: Dictionary = _fx.items[i]
				var origin: Transform3D
				if item.from == CENTER_RECT:
					origin = _desk.claimed
				elif _fx.seat == bottom:
					origin = item.origin
				else:
					origin = _opponent_origin(_fx.seat)
				var u := smoothstep(0, .22, p * CLAIM_FLY - i * .055)
				_desk.fly(item.tile, origin, _desk.meld_pose(visual, _fx.mi, _fx.first + i), u)


func _draw_replay_opponent_hands() -> void:
	var ev := _replay.current_event()
	for visual in [Rules.OPP2, Rules.OPP]:
		var seat := _logical_seat(visual)
		var hand: Array = game.hands[seat]
		var box := Rect2(190, 62, 260, 78) if visual == Rules.OPP2 else Rect2(830, 62, 260, 78)
		rrect(box, Color("0a2226d8"), 10, TRIM, 1)
		if hand.is_empty():
			txt_c("无手牌", box.get_center().x, box.get_center().y + 6, 15, Color("b6cfc4"))
			continue
		var drawn_idx := -1
		if ev.get("kind") == "draw" and ev.get("seat") == seat:
			drawn_idx = hand.rfind(ev.tile)
		var per_row := maxi(1, ceili(hand.size() / 2.0))
		var step := minf(22.5, (box.size.x - 14.0) / per_row)
		var card_w := minf(21.0, step - 1.0)
		var card_h := 31.0
		for i in hand.size():
			var row := i / per_row
			var col := i % per_row
			var rx := box.position.x + 8.0 + col * step
			var ry := box.position.y + 6.0 + row * (card_h + 4.0)
			var cr := Rect2(rx, ry, card_w, card_h)
			if i == drawn_idx:
				if _fx != null and _fx.kind == "draw" and _fx.seat == seat and _fx_progress() < 1.0:
					continue
				rrect(cr.grow(2.0), Color.TRANSPARENT, 3, C_GOLD, 2)
			draw_card_head(cr, hand[i], game.rules.is_jing(hand[i]))


func _draw_replay_pill(rect: Rect2, label: String, active := false, enabled := true) -> void:
	var bg := C_GOLD if active else (Color("18423b") if enabled else Color("0d2320"))
	var border := C_GOLD if active else (TRIM if enabled else Color("60726b44"))
	var ink := C_INK_BLACK if active else (C_CREAM if enabled else Color("779088"))
	rrect(rect, bg, 10, border, 1)
	txt_c(label, rect.get_center().x, rect.get_center().y + 6, 16, ink)


func _draw_replay_bar() -> void:
	# 顶部左右：返回战绩 与 视角切换
	_draw_replay_pill(REPLAY_BACK, "返回结算" if _previous_screen == "table" else "返回战绩")
	_add_hot(REPLAY_BACK, _close_replay)
	_draw_replay_pill(REPLAY_VIEW, "视角 · " + _replay.perspective_label(), _replay.perspective != RoundReplay.GOD_VIEW)
	_add_hot(REPLAY_VIEW, _replay_cycle_perspective)

	# 底部独立进度条（与右下角按钮区分离，避免误触）
	rrect(REPLAY_BAR, Color("0d2522ee"), 14, TRIM, 1)
	var total := _replay.total_steps()
	var ratio := float(_replay.step_index) / float(maxi(1, total))
	var thumb_x := lerpf(REPLAY_TRACK.position.x, REPLAY_TRACK.end.x, ratio)
	var track_y := REPLAY_TRACK.get_center().y
	rrect(REPLAY_TRACK, Color("294842"), 4)
	if ratio > 0.0:
		rrect(Rect2(REPLAY_TRACK.position.x, REPLAY_TRACK.position.y, thumb_x - REPLAY_TRACK.position.x, REPLAY_TRACK.size.y), C_GOLD_DEEP, 4)
	for i in range(1, _replay.events.size()):
		if _replay.events[i].get("key", false):
			var kx := lerpf(REPLAY_TRACK.position.x, REPLAY_TRACK.end.x, float(i) / float(maxi(1, total)))
			draw_circle(Vector2(kx, track_y), 2.5, Color("fff0b8b0"))
	draw_circle(Vector2(thumb_x, track_y), 11 if _replay_scrubbing else 9, C_GOLD)
	draw_circle(Vector2(thumb_x, track_y), 3.5, Color("5a3812"))
	txt_r("%d / %d 步" % [_replay.step_index, total], REPLAY_BAR.end.x - 16, track_y + 6, 15, C_GOLD)

	# 右下角控制面板：2×3 大按钮，方便拇指操作
	rrect(REPLAY_CONTROLS, Color("0d2522ee"), 14, TRIM, 1)
	var pad := 12.0
	var gap := 10.0
	var bw := (REPLAY_CONTROLS.size.x - pad * 2.0 - gap) * 0.5
	var bh := 54.0
	var x0 := REPLAY_CONTROLS.position.x + pad
	var x1 := x0 + bw + gap
	var y0 := REPLAY_CONTROLS.position.y + pad
	var y1 := y0 + bh + gap
	var y2 := y1 + bh + gap
	var b_play := Rect2(x0, y0, bw, bh)
	var b_speed := Rect2(x1, y0, bw, bh)
	var b_prev := Rect2(x0, y1, bw, bh)
	var b_next := Rect2(x1, y1, bw, bh)
	var b_start := Rect2(x0, y2, bw, bh)
	var b_end := Rect2(x1, y2, bw, bh)
	var at_start := _replay.step_index <= 0
	var at_end := _replay.step_index >= total
	_draw_replay_pill(b_play, "暂停" if _replay.playing else ("重播" if at_end else "播放"), _replay.playing)
	_draw_replay_pill(b_speed, _replay.speed_label())
	_draw_replay_pill(b_prev, "上一步", false, not at_start)
	_draw_replay_pill(b_next, "下一步", false, not at_end)
	_draw_replay_pill(b_start, "初始", false, not at_start)
	_draw_replay_pill(b_end, "查看结算" if at_end else "结局", at_end)
	_add_hot(b_play, _replay_toggle_play)
	_add_hot(b_speed, func():
		# 换速时保持当前步骤和飞牌的相对进度，避免减速后已落桌的牌再次飞起。
		var old_speed := _replay.speed()
		var speed_ratio := old_speed / _replay.cycle_speed()
		_replay_timer *= speed_ratio
		_focus_t = _time - (_time - _focus_t) * speed_ratio
		queue_redraw())
	if not at_start:
		_add_hot(b_prev, _replay_step_prev)
		_add_hot(b_start, func():
			_replay.playing = false
			_replay_seek(0, false))
	if not at_end:
		_add_hot(b_next, func():
			_replay.playing = false
			_replay_step_next(not _reduced_motion))
	_add_hot(b_end, _replay_jump_end)


func _draw_action_fx() -> void:
	if _fx == null or game.result != null:
		return
	var p := _fx_progress()
	if _fx.kind == "draw":
		if p >= 1.0:
			return
		var target: Transform3D
		var tile: int = _fx.tile
		if _fx.seat != _view_seat():
			target = _opponent_origin(_fx.seat)
			if _replay.perspective != RoundReplay.GOD_VIEW:
				target.basis *= Basis(Vector3.FORWARD, PI)
				tile = 0
		elif _fx.has("target"):
			target = _desk.hand_pose(_fx.target.rect.get_center())
		else:
			return
		_desk.fly(tile, _desk.deck_pose(game.wall + 1), target, smoothstep(0, 1, p))
		return
	if _fx.kind == "discard" and p < 1.0 and _fx.has("target"):
		# 等打出的牌离开手牌，再从右侧飞到空位上方，复用开局的插入动作。
		var start := _desk.hand_pose(_fx.before[_fx.join_index].rect.get_center())
		_insert_card(_fx.target, _fx.target.tile, clampf((p - 0.22) / 0.78, 0, 1), start)
	_action_3d(p)


## 飞行结束后沿抽牌的反方向滑入，遮挡线和牌长保持不变。
func _deal_pose(target: Rect2, angle: float, p: float) -> Dictionary:
	var size := Vector2(target.size.x, target.size.x * LONG_RATIO)
	var insert := smoothstep(DEAL_ALIGN - 0.06, 1.0, p)
	var travel := (size.y - target.size.y + 16.0) * (1.0 - insert)
	var pose := _pull_pose(target, angle, travel, 0.0, size)
	pose.lift = 1.0 - insert
	return pose


func _draw_deal_cards() -> void:
	# 一帧可能发出多张牌，离堆后各自保留出发时的高度。
	for f in _deal_backs:
		var e := smoothstep(0.0, maxf(0.001, DEAL_BACK_FLY * game.sleep_scale), _time - f.t0)
		var target := _opponent_origin(f.seat)
		target.basis *= Basis(Vector3.FORWARD, PI)
		_desk.fly(0, _desk.deck_pose(f.level), target, e)
	var p := _deal_progress()
	if p < 1.0 and _incoming.has("target"):
		_insert_card(_incoming.target, _incoming.tile, p, _desk.deck_pose(_incoming.level))


func _begin_game() -> void:
	_round_snapshot = PackedByteArray()
	_hot.clear()
	_clear_interaction()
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
	if _net.state.is_empty():
		game.start()
	_deal_active = game.dealing


func _share_text() -> String:
	var res = game.result
	var text := "上大人对局结算："
	if res.draw:
		text += "流局"
	else:
		if _use_roots:
			text += "%s%s，共 %s，我的得分 %s" % [res.winner_name, "自摸" if res.self_draw else "接胡", _qty_text(res.hu), _signed_qty_text(res.fan)]
			if game.rules.config.flip_jing:
				text += "，折 %s 胡" % _hu_text(res.hu)
				if res.jing_tile >= 0:
					text += "，翻精「%s」" % Rules.char_of(res.jing_tile)
		else:
			text += "%s%s，胡息 %s，我的得分 %s" % [res.winner_name, "自摸" if res.self_draw else "接胡", _hu_text(res.hu), _signed_hu_text(res.fan)]
			if game.rules.config.flip_jing:
				text += "，折 %s 根" % _hu_text(res.roots)
				if res.jing_tile >= 0:
					text += "，翻精「%s」" % Rules.char_of(res.jing_tile)
		for col in _result_columns(res.winner_seat):
			if col.hu > 0:
				text += "\n%s %s" % [_group_label(col), _signed_qty_text(col.hu)]
	for s in Rules.SEATS:
		var hu: float = res.hu if s == res.winner_seat else game.rules.analyze(game.hands[s], game.melds[s]).hu
		text += "\n%s %s" % [game.names[s], _qty_text(hu) if _use_roots else ("胡息 " + _hu_text(hu))]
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
	_round_snapshot = PackedByteArray()
	_clear_interaction()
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
	game.engine.river_seats.assign([0, 1, 2, 0, 1, 2, 0, 1, 2, 0, 1, 2, 0, 1])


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
	elif demo == "desk":
		_demo_base()
		_grip.values = Vector3i.ZERO
		game.hands[Rules.ME] = [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 9, 12, 13, 14, 18, 21, 23]
		game.melds[Rules.ME] = [{"type": "peng", "tiles": [16, 16, 16]}]
		game.melds[Rules.OPP] = [{"type": "seq", "tiles": [18, 19, 20]}, {"type": "peng", "tiles": [6, 6, 6]}]
		game.melds[Rules.OPP2] = [{"type": "seq", "tiles": [21, 22, 23]}]
		game.my_turn = true
		game.turn_remaining = 18
		game.wall_tiles.resize(24)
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
		game.engine.river_seats.append_array([1, 2])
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
		# 结算会逐张保存剩余牌堆，演示牌例也需要有效的牌号。
		game.wall_tiles.assign(range(Rules.CHARS.length()))
		if demo == "result":
			var wh := [0, 0, 0, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 23, 23]
			game.hands[Rules.ME] = wh
			game.hands[Rules.ME].sort()
			game.hands[Rules.OPP] = [0, 1, 1, 2, 3, 4, 6, 7, 10, 12, 13, 18, 20, 21, 22, 23]
			game.hands[Rules.OPP].sort()
			game.melds[Rules.OPP] = [{"type": "seq", "tiles": [15, 16, 17]}]
			game._present(game.engine.step([{"type": "self", "seat": Rules.ME}]))
		else:
			var wh2 := [0, 0, 0, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 23, 23]
			game.hands[Rules.OPP] = wh2.slice(0, -1)
			game.river.append(wh2.back())
			game.hands[Rules.ME] = [0, 1, 2, 3, 4, 5, 7, 9, 10, 11, 12, 14, 15, 16, 17, 18, 20, 21, 23]
			game.hands[Rules.ME].sort()
			game.engine.phase = SdrGame.Phase.CLAIM
			game._present(game.engine.step([{"type": "hu", "seat": Rules.OPP, "tile": wh2.back()},
				{"type": "pass", "seat": Rules.OPP2, "tile": wh2.back()}]))
		await get_tree().create_timer(0.3).timeout
	elif demo == "rules":
		_open_rules()
		_select_rules_page(clampi(_argument("--page=").to_int(), 0, RulesGuide.TABS.size() - 1))
	elif demo == "settings":
		_show_settings = true
	if shot != "":
		if game.result != null:
			_skip_score()
		await get_tree().create_timer(0.10 if demo in ["draw", "deal", "discard", "peng"] else 0.45).timeout
		await get_tree().process_frame
		await get_tree().process_frame
		await RenderingServer.frame_post_draw
		var img := get_viewport().get_texture().get_image()
		img.save_png(shot)
		get_tree().quit()


func _friends() -> void:
	_hot.clear()
	_digits = ""
	screen = "friends"


func _enter_online(op: String) -> void:
	if op == "join" and _digits.length() != 6:
		_toast_msg("请输入六位房间号")
		return
	_hot.clear()
	screen = "connecting"
	_net.enter(op, _profile.nickname, _saved_room if op == "resume" else _digits)


func _online_ended() -> void:
	_close_guests()
	if _replay != null:
		_close_replay()
	_saved_room = _net.saved()
	_online_round = 0
	_dealer = 0
	_show_settings = false
	_show_rules = false
	hide_result = false
	_fx = null
	_hot.clear()
	_clear_interaction()
	game.stop_to_ready()
	game.names = Room.NAMES.duplicate()
	_apply_profile()
	screen = "ready"


func _sync_online(data: Dictionary) -> void:
	if _replay != null:
		# 同局的准备、心跳和重连快照不能覆盖回放。下一局开局时自动回桌。
		if _online_round == int(data.round) and data.has("game"):
			return
		_close_replay()
	_dealer = int(data.dealer)
	for s in 3:
		var p = data.players[s]
		game.names[s] = _online_name(s) if p != null else Guests.NAMES[_bot_id()]
	if _guest_slot and (data.has("game") or int(data.host) != 0 or not data.players.has(null)):
		_close_guests()
	if not data.has("game"):
		screen = "online"
		return
	if _online_round != int(data.round):
		_online_round = int(data.round)
		game.stop_to_ready()
		_begin_game()
	_net.apply(game, data)


func _online_name(seat: int) -> String:
	var people: Array = _net.state.players
	var nickname: String = people[seat].name
	for other in 3:
		if other != seat and ((people[other] != null and people[other].name == nickname) or (people[other] == null and Guests.NAMES[_bot_id()] == nickname)):
			return nickname.left(3) + str(posmod(seat - _dealer, 3) + 1)
	return nickname


func _ready_label() -> String:
	var d := _net.state
	if int(d.host) == 0:
		return "开始游戏" if int(d.round) == 0 else "开始下一局"
	if d.players[0].ready:
		return "取消准备"
	return "准备" if int(d.round) == 0 else "准备下一局"


func _online_button(r: Rect2, label: String, fn: Callable) -> void:
	rrect(r, Color("103833fa"), 13, TRIM, 1)
	txt_c(label, r.get_center().x, r.get_center().y + 9, 24, C_CREAM)
	_add_hot(r, fn)


func _keypad(key: String) -> void:
	if key == "删除":
		_digits = _digits.left(maxi(0, _digits.length() - 1))
	elif key == "加入":
		_enter_online("join")
	elif _digits.length() < 6:
		_digits += key


func _draw_online() -> void:
	draw_rect(Rect2(0, 0, 1280, 720), Color("041e24a6"))
	var back := Rect2(32, 26, 164, 58)
	if screen == "connecting":
		RoomDraw.header(self, "清江茶室", "正在连接牌桌…", 1, 0)
		_online_button(back, "取消", _net.leave)
	elif screen == "friends":
		RoomDraw.header(self, "好友对局", "恩施绍胡  ·  两人加人机，或三位好友同桌", 1, 0)
		_online_button(back, "返回", func(): screen = "ready")
		var make := Rect2(462, 245, 356, 82)
		draw_lacquer_button(make, "创建房间", 34)
		_add_hot(make, _enter_online.bind("create"))
		_online_button(Rect2(462, 357, 356, 78), "输入房间号", func(): screen = "joining")
		if not _saved_room.is_empty():
			_online_button(Rect2(462, 462, 356, 74), "返回上次房间  " + _saved_room, _enter_online.bind("resume"))
			txt_c("进入其他房间后，将放弃上次的座位", 640, 596, 19, C_CREAM)
		else:
			txt_c("点击首页头像可修改昵称", 640, 612, 19, C_CREAM)
	elif screen == "joining":
		_online_button(back, "返回", _friends)
		RoomDraw.header(self, "加入房间", "请输入好友的六位房间号", 1, 0)
		for i in 6:
			var x := 440 + 80 * i
			rrect(Rect2(x - 33, 188, 66, 76), PANEL, 10, TRIM, 1)
			if i < _digits.length():
				txt_c(_digits[i], x, 239, 38, C_GOLD)
		var keys := ["1","2","3","4","5","6","7","8","9","删除","0","加入"]
		for i in keys.size():
			var key: String = keys[i]
			var r := Rect2(406 + i % 3 * 160, 300 + floori(i / 3.0) * 90, 148, 76)
			if key == "加入":
				draw_lacquer_button(r, key, 26)
				_add_hot(r, _keypad.bind(key))
			else:
				_online_button(r, key, _keypad.bind(key))
	else:
		var d := _net.state
		_online_button(back, "离开房间", _net.leave)
		RoomDraw.header(self, "好友茶桌", "房间号", 1, 0)
		txt_c(d.room, 640, 208, 46, C_GOLD)
		_online_button(Rect2(770, 155, 110, 54), "复制", func():
			DisplayServer.clipboard_set(d.room)
			_toast_msg("房间号已复制"))
		for s in 3:
			var p = d.players[s]
			var member = Room.Member.new(str(s), _online_name(s)) if p != null else null
			RoomDraw.seat(self, _portraits, s, member, _avatar_rect(s), 1, 0, 0 if p == null else 1, false, _scene_time, int(d.host))
			if p != null:
				var status := "房主" if s == int(d.host) else ("已准备" if p.ready else "待准备")
				txt_c("正在重连" if p.away else status, RoomDraw.CENTERS[s].x, 483, 20, C_GOLD)
		draw_lacquer_button(START_RECT, _ready_label(), 32)
		_add_hot(START_RECT, _net.ready)
		if d.players.has(null) and d.has("bot"):
			var id := _bot_id()
			var r := Rect2(429, 605, 422, 68)
			rrect(r, Color("103833fa"), 18, TRIM, 1)
			_portraits.draw(self, 1, Vector2(472, 639), 24, Portraits.Mood.IDLE, 0, 1, Guests.face(id))
			txt("两人补位  ·  %s  %s" % [Guests.NAMES[id], Guests.STYLES[id]], 516, 647, 20, C_CREAM)
			if int(d.host) == 0:
				txt_r("换人", 825, 647, 21, C_GOLD)
				_add_hot(r, _open_guests.bind(1))
		else:
			txt_c("好友准备后由房主开局", 640, 636, 20, C_CREAM)
