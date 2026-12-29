extends SceneTree
## Run against a local server by default. Pass -- wss://... to check a deployment.
var views := []
var stop_at := 0


func _initialize() -> void:
	stop_at = Time.get_ticks_msec() + 180000
	var args := OS.get_cmdline_user_args()
	var count := 3 if args.size() > 1 and args[1] == "3" else 2
	for i in count:
		var v = load("res://scenes/Main.tscn").instantiate()
		v._preferences_path = ""
		v._music_enabled = false
		v._net.file = "user://test_online_%d_%d.cfg" % [OS.get_process_id(), i]
		v._net.url = args[0] if args.size() else "ws://127.0.0.1:17846/shangdaren/v1"
		v._net.notice.connect(func(t): print("notice ", t))
		root.add_child(v)
		views.append(v)
	await process_frame
	await process_frame
	var host = views[0]
	var guest = views[1]
	for v in views:
		v._handle_tap(v.FRIENDS_RECT.get_center())
		assert(v.screen == "friends")
	await process_frame
	await process_frame
	host._handle_tap(Vector2(640, 285))
	await _until(func(): return host.screen == "online")
	print("Created room")
	guest._handle_tap(Vector2(640, 395))
	await process_frame
	await process_frame
	for number in host._net.state.room:
		guest._keypad(number)
	guest._keypad("加入")
	await _until(func(): return guest.screen == "online")
	assert(guest._dealer == 2)
	if count == 2:
		await process_frame
		await process_frame
		host._handle_tap(Vector2(630, 640))
		await process_frame
		await process_frame
		assert(host._guest_slot == 1)
		host._handle_tap(host.Guests.card(4).get_center())
		await _until(func(): return int(guest._net.state.bot) == 4 and int(host._net.state.bot) == 4)
		assert(host.game.names[2] == "红绡" and guest.game.names[1] == "红绡")
		print("PASS host selected V6 Race, both perspectives agree")
	if count == 3:
		var third = views[2]
		third._digits = host._net.state.room
		third._enter_online("join")
		await _until(func(): return third.screen == "online")
		assert(third._dealer == 1)
		third._net.ready()
		await _until(func(): return host._net.state.players[2] != null and host._net.state.players[2].ready)
	guest._net.ready()
	await _until(func(): return host._net.state.players[1] != null and host._net.state.players[1].ready)
	host._net.ready()
	await _until(func(): return guest.screen == "table" and host.screen == "table")
	print("Both seated")
	assert(views.all(func(v): return not v._net.state.has("replay")))
	assert(host.game.hands[0].size() == 20 and guest.game.hands[0].size() == 19)
	host._net.socket.close()
	await _until(func(): return not host._net.connected)
	await _until(func(): return host._net.connected)
	print("Resumed")
	var room_id: String = host._net.state.room
	var step_before := int(host._net.state.step)
	host._show_settings = true
	await process_frame
	await process_frame
	host._handle_tap(Vector2(380, 560))
	await _until(func(): return host.screen == "ready" and guest._net.state.players[2].auto)
	assert(host._net.saved() == room_id)
	await _until(func(): return guest._net.state.step > step_before)
	host._handle_tap(host.FRIENDS_RECT.get_center())
	await process_frame
	await process_frame
	host._handle_tap(Vector2(640, 500))
	await _until(func(): return host.screen == "table" and not guest._net.state.players[2].away)
	assert(host._net.state.room == room_id and host._net.state.host == 0)
	assert(host._net.state.step > step_before)
	print("PASS delegated seat restored")
	while views.any(func(v): return v.game.result == null):
		for v in views:
			var g = v.game
			if g.pending_claim != null:
				g.choose_claim(g.pending_claim.options[0])
			elif g.can_self_hu:
				g.declare_self_hu()
			elif not g.turn_gangs.is_empty():
				g.declare_gang(g.turn_gangs.values()[0])
			elif g.my_turn:
				g.request_discard(0)
		await create_timer(0.15).timeout
	print("Finished ", host.game.result.hu, " / ", guest.game.result.hu)
	assert(host.game.result.hu == guest.game.result.hu)
	await create_timer(2).timeout
	for v in views:
		assert(v._net.state.has("replay"))
		v._skip_score()
	await process_frame
	await process_frame
	for v in views:
		var live = v.game
		v._handle_tap(v.REPLAY_RECT.get_center())
		assert(v._replay != null and v._replay.playing)
		assert(v.game.hands[v._dealer].size() == 20)
		v._replay_jump_end()
		assert(v.game.hands == live.hands and v.game.melds == live.melds)
		assert(v.game.river == live.river and v.game.engine.river_seats == live.engine.river_seats)
		assert(v.game.result.winner_seat == live.result.winner_seat and v.game.result.fan == live.result.fan)
		v._close_replay()
		assert(v.game == live and v._sealed)
	print("PASS replay for all seats")
	guest._replay_round()
	guest._replay_toggle_play()
	if count == 3:
		views[2]._net.ready()
		await _until(func(): return host._net.state.players[2].ready)
	guest._net.ready()
	await _until(func(): return host._net.state.players[1] != null and host._net.state.players[1].ready)
	assert(guest._replay != null and guest.game.result == null)
	host._net.ready()
	await _until(func(): return views.all(func(v): return v._online_round == 2))
	assert(guest._replay == null and guest.game.running and not guest._net.state.has("replay"))
	for v in views:
		v._net.leave()
	await _until(func(): return views.all(func(v): return v.screen == "ready"))
	for v in views:
		assert(v._net.saved().is_empty())
		DirAccess.remove_absolute(v._net.file)
		v.queue_free()
	views.clear()
	await process_frame
	await process_frame
	print("PASS online")
	quit()


func _process(_delta: float) -> bool:
	if stop_at and Time.get_ticks_msec() > stop_at:
		printerr("Timeout")
		quit(1)
	return false


func _until(condition: Callable) -> void:
	while not condition.call():
		await process_frame
