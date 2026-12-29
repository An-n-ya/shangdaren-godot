extends RefCounted
## 牌局编码：v1 为终局快照，v2 为完整对局回放（初始牌序 + 决策指令流）。
## 低位在前。保存实际规则参数而非资源路径，避免更新预设后改变旧战绩。
const VERSION := 1
const REPLAY_VERSION := 2
const Phase := preload("res://scripts/round_engine.gd").Phase
const CLAIM_TYPES := ["pass", "chi", "peng", "gang", "hu"]
const CLAIM_CODES := {"pass": 0, "chi": 1, "peng": 2, "gang": 3, "hu": 4}
const TURN_PASS := 24
const TURN_SELF := 25
const TURN_ADDED_GANG := 26
const TURN_CONCEALED_GANG := 27
const FLAGS := ["allow_mixed_pairs", "flip_jing", "allow_chi", "chi_only_previous",
	"allow_peng", "allow_gang", "allow_added_gang"]
const SCORES := ["sequence_hu", "exposed_sequence_hu", "concealed_triplet_hu", "exposed_triplet_hu",
	"gang_hu", "exposed_gang_hu", "exposed_jing_hu", "concealed_jing_hu"]


class Bits:
	var data := PackedByteArray()
	var cursor := 0
	var valid := true

	func put(value: int, width: int) -> void:
		if value < 0 or value >= 1 << width:
			valid = false
			return
		for i in width:
			if cursor % 8 == 0:
				data.append(0)
			data[cursor >> 3] |= ((value >> i) & 1) << (cursor % 8)
			cursor += 1

	func take(width: int) -> int:
		if cursor + width > data.size() * 8:
			valid = false
			return 0
		var value := 0
		for i in width:
			value |= ((data[cursor >> 3] >> (cursor % 8)) & 1) << i
			cursor += 1
		return value

	func tile() -> int:
		var t := take(5)
		if t >= Rules.CHARS.length():
			valid = false
		return t


static func _write_rules(b: Bits, cfg: RuleSet) -> void:
	for key in FLAGS:
		b.put(int(cfg.get(key)), 1)
	for key in ["win_groups", "win_pairs", "copies_per_tile"]:
		b.put(cfg.get(key), 4)
	for key in ["games_per_room", "dealer_min_hu", "player_min_hu"]:
		b.put(cfg.get(key), 8)
	for key in SCORES:
		b.put(roundi(cfg.get(key) * 2), 8)
	for rounds in [cfg.scoring_rounds, cfg.jing_rounds]:
		for r in Rules.ROUNDS:
			b.put(int(r in rounds), 1)


static func _read_rules(b: Bits) -> RuleSet:
	var cfg := RuleSet.new()
	for key in FLAGS:
		cfg.set(key, bool(b.take(1)))
	for key in ["win_groups", "win_pairs", "copies_per_tile"]:
		cfg.set(key, b.take(4))
	for key in ["games_per_room", "dealer_min_hu", "player_min_hu"]:
		cfg.set(key, b.take(8))
	for key in SCORES:
		cfg.set(key, b.take(8) * 0.5)
	for rounds in [cfg.scoring_rounds, cfg.jing_rounds]:
		rounds.clear()
		for r in Rules.ROUNDS:
			if b.take(1):
				rounds.append(r)
	return cfg


static func is_replay(bytes: PackedByteArray) -> bool:
	return not bytes.is_empty() and bytes[0] == REPLAY_VERSION


static func encode(game: SdrGame) -> PackedByteArray:
	if game.engine.phase == Phase.FINISHED and not game.engine.initial_deck.is_empty():
		var replay := encode_replay(game)
		if not replay.is_empty():
			return replay
	return encode_snapshot(game)


static func encode_replay(game: SdrGame) -> PackedByteArray:
	var engine := game.engine
	if engine.phase != Phase.FINISHED or engine.initial_deck.is_empty():
		return PackedByteArray()
	var b := Bits.new()
	b.put(REPLAY_VERSION, 8)
	_write_rules(b, game.rules.config)
	b.put(game.game_no, 8)
	for seat in Rules.SEATS:
		var label: PackedByteArray = game.names[seat].to_utf8_buffer()
		b.put(label.size(), 8)
		for byte in label:
			b.put(byte, 8)
	for tile in engine.initial_deck:
		b.put(tile, 5)
	for entry in engine.action_log:
		if entry.phase == Phase.CLAIM:
			var r0: int = CLAIM_CODES.get(entry.actions[0].type, -1)
			var r1: int = CLAIM_CODES.get(entry.actions[1].type, -1)
			if r0 < 0 or r1 < 0:
				return PackedByteArray()
			if r0 == 0 and r1 == 0:
				b.put(0, 1)
			else:
				b.put(1, 1)
				b.put(r0 * 5 + r1, 5)
		else:
			var a: Dictionary = entry.actions[0]
			match a.type:
				"discard":
					b.put(a.tile, 5)
				"pass":
					b.put(TURN_PASS, 5)
				"self":
					b.put(TURN_SELF, 5)
				"gang":
					b.put(TURN_ADDED_GANG if a.get("mode") == "added" else TURN_CONCEALED_GANG, 5)
					b.put(a.tile, 5)
				_:
					return PackedByteArray()
	return b.data if b.valid else PackedByteArray()


static func encode_snapshot(game: SdrGame) -> PackedByteArray:
	var b := Bits.new()
	b.put(VERSION, 8)
	_write_rules(b, game.rules.config)
	b.put(game.game_no, 8)
	b.put(game.current_seat, 2)
	b.put(game.rules.jing_tile + 1, 5)
	b.put(game.result.winner_seat + 1, 2)
	b.put(int(game.result.self_draw), 1)
	var drawn := -1
	if game.result.self_draw and game.focus != null and game.focus.kind == "draw":
		drawn = game.focus.tile
	b.put(drawn + 1, 5)
	for seat in Rules.SEATS:
		var label: PackedByteArray = game.names[seat].to_utf8_buffer()
		b.put(label.size(), 8)
		for byte in label:
			b.put(byte, 8)
		b.put(game.hands[seat].size(), 6)
		for tile in game.hands[seat]:
			b.put(tile, 5)
		b.put(game.melds[seat].size(), 4)
		for m in game.melds[seat]:
			var kind := 0 if m.type == Rules.MELD_SEQ else 1
			if m.type == Rules.MELD_GANG:
				kind = 2 if m.exposed else 3
			b.put(kind, 2)
			b.put(m.tiles[0], 5)
	b.put(game.river.size(), 8)
	for i in game.river.size():
		b.put(game.river[i], 5)
		b.put(game.engine.river_seats[i] if i < game.engine.river_seats.size() else i % Rules.SEATS, 2)
	b.put(game.wall, 8)
	for tile in game.wall_tiles:
		b.put(tile, 5)
	return b.data if b.valid else PackedByteArray()


static func _find_claim_action(options: Array, kind: String) -> Dictionary:
	for a in options:
		if a.type == kind:
			return a
	return {}


static func _find_turn_action(options: Array, code: int, tile := -1) -> Dictionary:
	if code < Rules.CHARS.length():
		for a in options:
			if a.type == "discard" and a.tile == code:
				return a
	elif code == TURN_PASS:
		for a in options:
			if a.type == "pass":
				return a
	elif code == TURN_SELF:
		for a in options:
			if a.type == "self":
				return a
	elif code == TURN_ADDED_GANG or code == TURN_CONCEALED_GANG:
		var mode := "added" if code == TURN_ADDED_GANG else "concealed"
		for a in options:
			if a.type == "gang" and a.get("mode") == mode and a.tile == tile:
				return a
	return {}


static func parse_replay(bytes: PackedByteArray) -> Dictionary:
	var b := Bits.new()
	b.data = bytes
	if b.take(8) != REPLAY_VERSION:
		return {}
	var cfg := _read_rules(b)
	var number := b.take(8)
	if not b.valid or cfg.copies_per_tile > 8 or not cfg.validation_error(Rules.ROUNDS, Rules.SEATS).is_empty() \
			or number < 1 or number > cfg.games_per_room:
		return {}
	var names := []
	for seat in Rules.SEATS:
		var label := PackedByteArray()
		for i in b.take(8):
			label.append(b.take(8))
		names.append(label.get_string_from_utf8())
	var deck: Array[int] = []
	var deck_size := Rules.CHARS.length() * cfg.copies_per_tile
	for i in deck_size:
		deck.append(b.tile())
	if not b.valid:
		return {}
	var engine := preload("res://scripts/round_engine.gd").new(Rules.new(cfg))
	if not engine.start(deck):
		return {}
	var actions_list := []
	while engine.phase != Phase.FINISHED:
		if engine.phase in [Phase.DEAL, Phase.DRAW]:
			if engine.step().is_empty():
				return {}
			continue
		if engine.phase == Phase.CLAIM:
			var seats := engine.actors()
			var flag := b.take(1)
			var r0 := 0
			var r1 := 0
			if flag == 1:
				var combo := b.take(5)
				if combo < 1 or combo >= 25:
					return {}
				r0 = combo / 5
				r1 = combo % 5
			if not b.valid:
				return {}
			var a0 := _find_claim_action(engine.legal_actions(seats[0]), CLAIM_TYPES[r0])
			var a1 := _find_claim_action(engine.legal_actions(seats[1]), CLAIM_TYPES[r1])
			if a0.is_empty() or a1.is_empty():
				return {}
			var batch := [a0, a1]
			if engine.step(batch).is_empty():
				return {}
			actions_list.append(batch)
		else:
			var seat := engine.current_seat
			var code := b.take(5)
			var tile := b.tile() if code in [TURN_ADDED_GANG, TURN_CONCEALED_GANG] else -1
			if not b.valid:
				return {}
			var chosen := _find_turn_action(engine.legal_actions(seat), code, tile)
			if chosen.is_empty():
				return {}
			var batch := [chosen]
			if engine.step(batch).is_empty():
				return {}
			actions_list.append(batch)
	var rem := b.cursor % 8
	if rem != 0 and b.take(8 - rem) != 0:
		return {}
	if not b.valid or (b.cursor + 7) >> 3 != bytes.size():
		return {}
	return {"config": cfg, "game_no": number, "names": names, "deck": deck, "actions": actions_list}


static func decode(bytes: PackedByteArray) -> SdrGame:
	if bytes.is_empty():
		return null
	if bytes[0] == REPLAY_VERSION:
		return _decode_replay(bytes)
	return _decode_snapshot(bytes)


static func _decode_replay(bytes: PackedByteArray) -> SdrGame:
	var parsed := parse_replay(bytes)
	if parsed.is_empty():
		return null
	var game := SdrGame.new(parsed.config, true)
	game.game_no = parsed.game_no
	game.names = parsed.names.duplicate()
	var engine := game.engine
	if not engine.start(parsed.deck):
		game.free()
		return null
	var action_idx := 0
	var last_draw := {}
	while engine.phase != Phase.FINISHED:
		var event: Dictionary
		if engine.phase in [Phase.DEAL, Phase.DRAW]:
			event = engine.step()
		else:
			event = engine.step(parsed.actions[action_idx])
			action_idx += 1
		if event.is_empty():
			game.free()
			return null
		if event.kind == "draw":
			last_draw = event
	game.result = engine.result.duplicate(true)
	game.result.winner_name = "" if game.result.draw else game.names[game.result.winner_seat]
	if game.result.self_draw and not last_draw.is_empty() and last_draw.seat == game.result.winner_seat:
		game.focus = {"kind": "draw", "seat": last_draw.seat, "tile": last_draw.tile, "seq": 0}
		if last_draw.seat == Rules.ME:
			game.drawn_tile = last_draw.tile
	return game


static func _decode_snapshot(bytes: PackedByteArray) -> SdrGame:
	var b := Bits.new()
	b.data = bytes
	if b.take(8) != VERSION:
		return null
	var cfg := _read_rules(b)
	var number := b.take(8)
	var current := b.take(2)
	var jing := b.take(5) - 1
	var winner := b.take(2) - 1
	var self_draw := bool(b.take(1))
	var drawn := b.take(5) - 1
	if not b.valid or cfg.copies_per_tile > 8 or not cfg.validation_error(Rules.ROUNDS, Rules.SEATS).is_empty() \
			or number < 1 or number > cfg.games_per_room or current >= Rules.SEATS \
			or jing >= Rules.CHARS.length() or drawn >= Rules.CHARS.length():
		return null
	var game := SdrGame.new(cfg, true)
	game.game_no = number
	var engine := game.engine
	engine.current_seat = current
	if cfg.flip_jing:
		engine.rules = Rules.new(cfg, jing)
	for seat in Rules.SEATS:
		var label := PackedByteArray()
		for i in b.take(8):
			label.append(b.take(8))
		game.names[seat] = label.get_string_from_utf8()
		for i in b.take(6):
			engine.hands[seat].append(b.tile())
		for i in b.take(4):
			var kind := b.take(2)
			var t := b.tile()
			match kind:
				0:
					if t % 3 != 0:
						b.valid = false
					engine.melds[seat].append({"type": Rules.MELD_SEQ, "tiles": [t, t + 1, t + 2]})
				1:
					engine.melds[seat].append({"type": Rules.MELD_PENG, "tiles": [t, t, t]})
				_:
					engine.melds[seat].append({"type": Rules.MELD_GANG, "tiles": [t, t, t, t], "exposed": kind == 2})
	for i in b.take(8):
		engine.river.append(b.tile())
		var seat := b.take(2)
		if seat >= Rules.SEATS:
			b.valid = false
		engine.river_seats.append(seat)
	for i in b.take(8):
		engine.wall_tiles.append(b.tile())
	if not b.valid or (b.cursor + 7) >> 3 != bytes.size():
		game.free()
		return null
	# 复用当局规则拆牌，不保存重复的胡牌字典，也不发送 finished 事件。
	if winner >= 0 and ((not self_draw and engine.river.is_empty()) \
			or engine.win_for(winner, -1 if self_draw else engine.river.back()) == null):
		game.free()
		return null
	engine._finish(winner, self_draw)
	game.result = engine.result.duplicate(true)
	game.result.winner_name = "" if winner < 0 else game.names[winner]
	if drawn >= 0:
		game.focus = {"kind": "draw", "seat": winner, "tile": drawn, "seq": 0}
		if winner == Rules.ME:
			game.drawn_tile = drawn
	return game
