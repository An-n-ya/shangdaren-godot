extends RefCounted
## One socket per device. A new connection replaces the old session on the server.
signal snapshot(data: Dictionary)
signal notice(text: String)
signal ended

const URL := "wss://annya.cn/shangdaren/v1"
const SAVE := "user://online.cfg"
var url := URL
var file := SAVE
var socket: WebSocketPeer
var state := {}
var hello := {}
var connected := false
var closing := false
var _sent := false
var _retry := 0
var _last := 0
var _ping := 0
var _attempt := 0
var _step := -1
var _options := []


func saved() -> String:
	var cfg := ConfigFile.new()
	if cfg.load(file) == OK:
		return cfg.get_value("guest", "room", "")
	return ""


func _save(room: String) -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("guest", "key", hello.key)
	cfg.set_value("guest", "room", room)
	if cfg.save(file) != OK:
		notice.emit("无法保存身份，重启后可能无法重连")


func enter(op: String, nickname: String, room := "") -> void:
	var cfg := ConfigFile.new()
	cfg.load(file)
	var key: String = cfg.get_value("guest", "key", "")
	if key.length() != 64:
		key = Crypto.new().generate_random_bytes(32).hex_encode()
	hello = {"op": op, "key": key, "name": nickname, "room": room}
	_save(saved())
	_attempt = 0
	_connect_now()


func _connect_now() -> void:
	_sent = false
	_attempt += 1
	_last = Time.get_ticks_msec()
	socket = WebSocketPeer.new()
	if socket.connect_to_url(url) != OK:
		_lost()


func send(msg: Dictionary) -> void:
	if socket == null or socket.send_text(JSON.stringify(msg)) != OK:
		_lost()


func leave(delegate := false) -> void:
	if connected:
		closing = true
		_last = Time.get_ticks_msec()
		send({"op": "delegate" if delegate else "leave"})
	else:
		_end(false)


func _end(clear: bool) -> void:
	if clear:
		_save("")
	if socket != null:
		socket.close()
	socket = null
	connected = false
	closing = false
	state = {}
	hello = {}
	_step = -1
	_options.clear()
	ended.emit()


func _lost() -> void:
	if closing or (state.is_empty() and _attempt >= 3):
		_end(false)
		notice.emit("网络不可用，请稍后重试")
		return
	connected = false
	socket = null
	_retry = Time.get_ticks_msec() + mini(5000, 800 * _attempt)


func poll() -> void:
	if hello.is_empty():
		return
	var now := Time.get_ticks_msec()
	if socket == null:
		if now >= _retry:
			_connect_now()
		return
	socket.poll()
	if socket.get_ready_state() == WebSocketPeer.STATE_OPEN and not _sent:
		_sent = true
		_ping = now
		send(hello)
	while socket != null and socket.get_available_packet_count() > 0:
		var msg = JSON.parse_string(socket.get_packet().get_string_from_utf8())
		if not msg is Dictionary:
			continue
		_last = now
		if msg.get("exit", false):
			var failed_switch: bool = msg.has("error") and hello.op in ["create", "join"]
			_end(not msg.get("keep", false) and not failed_switch)
			if msg.has("error"):
				notice.emit(msg.error)
			return
		if msg.has("error"):
			notice.emit(msg.error)
			_step = -1
		if msg.has("room") and not closing:
			if not connected:
				_save(msg.room)
				_step = -1
			connected = true
			_attempt = 0
			hello.op = "resume"
			hello.room = msg.room
			state = msg
			snapshot.emit(msg)
	if socket == null:
		return
	if socket.get_ready_state() == WebSocketPeer.STATE_CLOSED or now - _last > (3000 if closing else 14000):
		_lost()
	elif connected and now - _ping > 5000:
		_ping = now
		send({"op": "ping"})


func ready() -> void:
	if connected and not closing:
		send({"op": "ready", "round": int(state.round), "ready": not state.players[0].ready})


func choose(game: SdrGame, choice: Dictionary) -> void:
	if not connected or closing:
		return
	for entry in _options:
		var a := game.engine._action(0, int(entry[2]))
		if a.type != choice.type or (choice.has("tile") and a.tile != choice.tile):
			continue
		send({"op": "play", "step": _step, "code": int(entry[2])})
		_options = []
		game.pending_claim = null
		game.turn_gangs.clear()
		game.my_turn = false
		game.can_self_hu = false
		game.changed.emit()
		return


func apply(game: SdrGame, data: Dictionary) -> void:
	var g: Dictionary = data.game
	if _step == int(data.step) and _options == g.actions:
		return
	var advance := _step != int(data.step)
	_step = int(data.step)
	_options = g.actions
	var e := game.engine
	e.backend = null
	e.rules = Rules.new(Rules.DEFAULT, int(g.jing))
	e.phase = int(g.phase)
	e.current_seat = int(g.seat)
	e.wall_tiles.resize(int(g.wall))
	e.river.clear()
	e.river_seats.clear()
	for pair in g.river:
		e.river_seats.append(int(pair[0]))
		e.river.append(int(pair[1]))
	for s in 3:
		e.hands[s] = []
		for t in g.hands[s].tiles:
			e.hands[s].append(int(t))
		e.melds[s] = []
		for m in g.hands[s].melds:
			var action := e._action(s, int(m[0]) * 24 + int(m[1]))
			Rules.apply_meld(action, [], e.melds[s])
	game.game_no = (int(data.round) - 1) % game.rules.config.games_per_room + 1
	game.turn_remaining = 0.0
	game._turn_ticking = false
	game._claim_ticking = false
	game.pending_claim = null
	game.turn_gangs.clear()
	game.my_turn = false
	game.can_self_hu = false
	game.selected_index = -1
	if g.result != null:
		if game.result == null:
			var winner := -1 if g.result.winner == null else int(g.result.winner)
			var finished := e._finish(winner, g.result.self)
			assert(e.result.hu * 2 == g.result.hu)
			game._present(finished)
		return
	game.running = true
	if advance and g.event != null:
		var ev: Array = g.event
		var seat := int(ev[1])
		var tile := int(ev[2])
		var event := {"kind": "draw", "seat": seat, "tile": tile}
		if ev[0] is not String:
			event = e._action(seat, int(ev[0]) * 24 + tile)
			event.kind = event.type
		game._present(event)
		game._turn_ticking = false
	if not _options.is_empty():
		var choices := []
		for entry in _options:
			choices.append(e._action(0, int(entry[2])))
		if e.phase == SdrGame.Phase.CLAIM:
			var opts := SdrGame.claim_options(choices)
			if not opts.is_empty():
				game.claim_seq += 1
				game.pending_claim = {"tile": e.river.back(), "from": e.current_seat, "options": opts}
				game.claim_remaining = g.seconds
		else:
			game.my_turn = true
			game.turn_remaining = g.seconds
			for a in choices:
				if a.type == "self":
					game.can_self_hu = true
				elif a.type == "gang":
					game.turn_gangs["gang_%s_%d" % [a.mode, a.tile]] = a
	game.changed.emit()
