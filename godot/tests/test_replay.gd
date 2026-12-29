extends SceneTree

const Snapshot := preload("res://scripts/round_snapshot.gd")
const Replay := preload("res://scripts/round_replay.gd")
const Profile := preload("res://scripts/player_profile.gd")
const RoundEngine := preload("res://scripts/round_engine.gd")
const CONFIGS := [Rules.DEFAULT, preload("res://rulesets/classic.tres"), preload("res://rulesets/legacy.tres")]


func _simulate_round(cfg: RuleSet, game_no: int) -> Dictionary:
	var game := SdrGame.new(cfg, true)
	game.game_no = game_no
	game.names = ["云舟", "未央", "阿杰"]
	var eng := game.engine
	assert(eng.start())
	while eng.phase == RoundEngine.Phase.DEAL:
		assert(not eng.step().is_empty())
	var expected_states := [{
		"hands": eng.hands.duplicate(true),
		"melds": eng.melds.duplicate(true),
		"river": eng.river.duplicate(),
		"river_seats": eng.river_seats.duplicate(),
		"wall_tiles": eng.wall_tiles.duplicate(),
		"current_seat": eng.current_seat,
		"phase": eng.phase,
	}]
	while eng.result == null:
		var before_phase := eng.phase
		var choices := []
		for seat in eng.actors():
			var actions := eng.legal_actions(seat)
			var choice: Dictionary = actions.pick_random()
			for a in actions:
				if a.type in ["self", "hu", "gang", "peng", "chi"]:
					choice = a
					break
			choices.append(choice)
		# 故意打乱 CLAIM 动作提交顺序，验证引擎按座位号规范化记录。
		if before_phase == RoundEngine.Phase.CLAIM and choices.size() == 2:
			choices.reverse()
		var ev := eng.step(choices)
		assert(not ev.is_empty())
		game._present(ev)
		if ev.kind == "pass" and before_phase == RoundEngine.Phase.CLAIM:
			continue
		expected_states.append({
			"hands": eng.hands.duplicate(true),
			"melds": eng.melds.duplicate(true),
			"river": eng.river.duplicate(),
			"river_seats": eng.river_seats.duplicate(),
			"wall_tiles": eng.wall_tiles.duplicate(),
			"current_seat": eng.current_seat,
			"phase": eng.phase,
		})
	return {"game": game, "states": expected_states}


func _check_state(game: SdrGame, expected: Dictionary) -> void:
	assert(game.hands == expected.hands)
	assert(game.melds == expected.melds)
	assert(game.river == expected.river)
	assert(game.engine.river_seats == expected.river_seats)
	assert(game.wall_tiles == expected.wall_tiles)
	assert(game.current_seat == expected.current_seat)
	assert(game.engine.phase == expected.phase)


func _check_online(game: SdrGame, states: Array, dealer: int) -> void:
	var decisions := []
	for entry in game.engine.action_log:
		var codes := []
		for action in entry.actions:
			var kind := SdrGame.NativeRound.TYPES.find(action.type)
			if action.type == "gang":
				kind = {"open": 3, "concealed": 6, "added": 7}[action.mode]
			codes.append(kind * 24 + action.get("tile", 0))
		decisions.append(codes)
	var payload := {"deck": game.engine.initial_deck, "decisions": decisions}
	var replay: Replay = Replay.from_online(JSON.parse_string(JSON.stringify(payload)), game, dealer)
	assert(replay != null and replay.total_steps() == states.size() - 1)
	var rg := replay.create_game()
	for i in states.size():
		var ev := replay.seek(i, rg)
		var state: Dictionary = states[i]
		assert(rg.current_seat == (state.current_seat + dealer) % Rules.SEATS)
		for seat in Rules.SEATS:
			var local := (seat + dealer) % Rules.SEATS
			assert(rg.hands[local] == state.hands[seat] and rg.melds[local] == state.melds[seat])
		if ev.kind == "draw":
			assert(ev.seat == rg.current_seat and ev.text.begins_with(rg.names[ev.seat]))
		elif ev.kind == "discard":
			assert(ev.seat == rg.engine.river_seats.back() and ev.tile == rg.river.back())
	if not game.result.draw:
		assert(rg.result.winner_seat == (game.result.winner_seat + dealer) % Rules.SEATS)
		assert(rg.result.winner_name == rg.names[rg.result.winner_seat])
		assert(rg.result.fan == (rg.result.hu if rg.result.winner_seat == Rules.ME else -rg.result.hu))
	rg.free()


func _initialize() -> void:
	seed(20261230)
	var sample_replay_bytes := PackedByteArray()
	var sample_v1_bytes := PackedByteArray()
	var sample_result := {}
	var sample_names := []

	# 1. 验证 60 局全规则回放编码、逐帧状态一致、检查点随机跳转及旧版 v1 兼容。
	for i in 60:
		var sim := _simulate_round(CONFIGS[i % CONFIGS.size()], 1 + i % 6)
		var game: SdrGame = sim.game
		var states: Array = sim.states
		if game.rules.config == Rules.DEFAULT:
			_check_online(game, states, (i / CONFIGS.size()) % Rules.SEATS)
		var v2 := Snapshot.encode(game)
		assert(Snapshot.is_replay(v2))
		var v1 := Snapshot.encode_snapshot(game)
		assert(not Snapshot.is_replay(v1))
		assert(Snapshot.decode(v2.slice(0, -1)) == null)
		assert(Replay.from_bytes(v1) == null)

		var replay: Replay = Replay.from_bytes(v2)
		assert(replay != null)
		assert(replay.total_steps() == states.size() - 1)
		assert(replay.final_result == game.result)

		var rg: SdrGame = replay.create_game()
		_check_state(rg, states[0])
		# 逐单步前进校验每一步盘面。
		for s in range(1, states.size()):
			assert(replay.step_next(rg, false))
			assert(replay.step_index == s)
			_check_state(rg, states[s])
		assert(not replay.step_next(rg, false))
		assert(rg.result == game.result)

		# 随机跳转（前跳、后退、跨检查点、首尾边界）。
		for target in [0, states.size() - 1, states.size() / 2, 1, 9, 10, 11, 20, 23, 0]:
			var clamped := clampi(target, 0, states.size() - 1)
			replay.seek(target, rg, false)
			assert(replay.step_index == clamped)
			_check_state(rg, states[clamped])

		# 单步后退。
		replay.seek(mini(15, states.size() - 1), rg, false)
		var cur: int = replay.step_index
		if cur > 0:
			assert(replay.step_prev(rg))
			assert(replay.step_index == cur - 1)
			_check_state(rg, states[cur - 1])

		# 验证旧版 v1 终局快照仍可正常解码。
		var v1_game := Snapshot.decode(v1)
		assert(v1_game != null and v1_game.result == game.result and v1_game.hands == game.hands)
		v1_game.free()

		if sample_replay_bytes.is_empty() and states.size() >= 25:
			sample_replay_bytes = v2
			sample_v1_bytes = v1
			sample_result = game.result.duplicate(true)
			sample_names = game.names.duplicate()

		rg.free()
		game.free()

	assert(not sample_replay_bytes.is_empty())
	await _check_ui(sample_replay_bytes, sample_v1_bytes, sample_result, sample_names)
	print("完整对局回放编码、检查点跳转、倍速播放、进度条拖动、视角切换及旧快照兼容测试通过")
	quit()


func _check_ui(v2: PackedByteArray, v1: PackedByteArray, res: Dictionary, names: Array) -> void:
	var profile := Profile.new("")
	assert(profile.record(res, names, v1))
	assert(profile.record(res, names, v2))

	var view = load("res://scenes/Main.tscn").instantiate()
	view._preferences_path = ""
	root.add_child(view)
	await process_frame
	await process_frame
	view._profile = profile
	var page = view._profile_page
	page.open(profile)

	# 点开第 0 行（最新的 v2 完整回放）。
	var tap := InputEventMouseButton.new()
	tap.button_index = MOUSE_BUTTON_LEFT
	tap.pressed = true
	tap.position = Vector2(900, 360)
	page._gui_input(tap)
	await process_frame
	await process_frame

	assert(view._replay != null and view.screen == "table" and view.hide_result)
	assert(view._replay.step_index == 0 and view._replay.perspective == Replay.GOD_VIEW)
	var total: int = view._replay.total_steps()

	# 单步前进与后退。
	view._replay_step_next(false)
	await process_frame
	assert(view._replay.step_index == 1)
	view._replay_step_prev()
	await process_frame
	assert(view._replay.step_index == 0)

	# 倍速切换与自动播放。
	assert(view._replay.speed() == 1.0)
	view._replay.cycle_speed()
	assert(view._replay.speed() == 2.0)
	view._replay.cycle_speed()
	assert(view._replay.speed() == 4.0)
	view._replay_toggle_play()
	assert(view._replay.playing)
	# 4x 速度每步 0.25s，推进 0.8s 应前进多步。
	for _k in 8:
		view._process(0.1)
	assert(view._replay.step_index >= 2)
	view._replay_toggle_play()
	assert(not view._replay.playing)

	# 拖动进度条到中段。
	var mid_x: float = view.REPLAY_TRACK.position.x + view.REPLAY_TRACK.size.x * 0.5
	var track_y: float = view.REPLAY_TRACK.get_center().y
	view._on_pointer_down(Vector2(mid_x, track_y))
	assert(view._replay_scrubbing)
	var target_mid := roundi(0.5 * total)
	assert(view._replay.step_index == target_mid)
	var q3_x: float = view.REPLAY_TRACK.position.x + view.REPLAY_TRACK.size.x * 0.75
	view._on_pointer_move(Vector2(q3_x, track_y))
	assert(view._replay.step_index == roundi(0.75 * total))
	view._on_pointer_up(Vector2(q3_x, track_y))
	assert(not view._replay_scrubbing)

	# 切换视角：上帝 -> 座位0 -> 座位1 -> 座位2 -> 上帝。
	for expected_p: int in [0, 1, 2, Replay.GOD_VIEW]:
		view._replay_cycle_perspective()
		await process_frame
		assert(view._replay.perspective == expected_p)
		var expected_bottom: int = 0 if expected_p == Replay.GOD_VIEW else expected_p
		assert(view._view_seat() == expected_bottom)

	# 跳到结局并切回回放、再关闭回放返回记录页。
	view._replay_jump_end()
	await process_frame
	assert(not view.hide_result and view.game.result != null)
	view._handle_tap(view.TABLE_RECT.get_center())
	await process_frame
	assert(view.hide_result)
	view._close_replay()
	await process_frame
	assert(view._replay == null and view._live_game == null and page.visible)

	# 点开第 1 行（旧版 v1 终局快照），应直接进入结算且无 _replay。
	tap.position = Vector2(900, 360 + 46)
	page._gui_input(tap)
	await process_frame
	await process_frame
	assert(view._replay == null and view._live_game != null and not view.hide_result and view._sealed)
	view._close_replay()
	await process_frame

	# 从本局结算直接播放，退出后仍可操作原局，积分只记一次。
	page.hide()
	view.screen = "table"
	view._reduced_motion = false
	var live: SdrGame = view.game
	var sim: SdrGame = _simulate_round(Rules.DEFAULT, 1).game
	live.engine = sim.engine
	sim.free()
	live._present({"kind": "finished"})
	view._skip_score()
	await process_frame
	await process_frame
	var points := profile.points
	view._handle_tap(view.REPLAY_RECT.get_center())
	assert(view._live_game == live and view._replay.playing and view.hide_result)
	view._replay_toggle_play()
	var seen := {}
	for i in range(1, view._replay.total_steps()):
		var ev: Dictionary = view._replay.events[i]
		var kind: String = ev.kind
		if kind in ["chi", "peng", "gang"]:
			kind = "claim"
		elif kind == "draw" and ev.seat != Rules.ME:
			kind = "opponent_draw"
		if kind in seen or kind == "pass":
			continue
		view._replay_seek(i - 1)
		await process_frame
		await process_frame
		view._replay_step_next()
		await process_frame
		await process_frame
		assert(view._fx.kind == ("draw" if kind == "opponent_draw" else kind))
		var used: int = view._desk._used
		view._draw_action_fx()
		assert(view._desk._used > used)
		seen[kind] = true
	assert(seen.has_all(["discard", "draw", "opponent_draw", "claim"]))
	view._handle_tap(view.REPLAY_BACK.get_center())
	await process_frame
	assert(view.game == live and view._sealed and not view.hide_result and not page.visible)
	assert(profile.points == points and view._fx == null)

	view._music.stop()
	view.queue_free()
	await create_timer(0.3).timeout
