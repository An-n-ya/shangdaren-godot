extends RefCounted
## 终局快照 v1，低位在前。牌值 5 位，弃牌另加 2 位座次，整组吃碰杠只占 7 位。
## 保存实际规则参数而非资源路径，避免更新预设后改变旧战绩。
const VERSION := 1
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


static func encode(game: SdrGame) -> PackedByteArray:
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


static func decode(bytes: PackedByteArray) -> SdrGame:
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
