extends "res://scripts/round_engine.gd"
## 桌面可选后端。Rust 裁决动作，GDScript 同步牌桌展示数据、事件和胡牌拆解。
const EXT := "res://.sdr/sdr.gdextension"
const ANDROID_EXT := "res://native/android.gdextension"
const TYPES := ["pass", "chi", "peng", "gang", "hu", "self", "gang", "gang", "discard"]
var backend: RefCounted
var _stamp := 0


func _snapshot() -> int:
	return hash([phase, current_seat, hands, melds, river, river_seats, wall_tiles, _dealt])


## 演示牌例可直接改写桌面数组。脱离原牌序后，余下步骤使用可编辑的脚本引擎。
func has_native_state() -> bool:
	if backend != null and _snapshot() != _stamp:
		backend = null
	return backend != null


static func _mask(indices: Array[int]) -> int:
	var mask := 0
	for i in indices:
		mask |= 1 << i
	return mask


static func load_native() -> bool:
	if ClassDB.class_exists("SdrNative"):
		return true
	var path := ANDROID_EXT if OS.has_feature("android") else EXT
	if FileAccess.file_exists(path) and not GDExtensionManager.is_extension_loaded(path):
		GDExtensionManager.load_extension(path)
	return ClassDB.class_exists("SdrNative")


func guest_error() -> String:
	if not load_native():
		return "本机 AI 引擎未加载，请覆盖安装上大人 1.7 正式包"
	var native = ClassDB.instantiate("SdrNative")
	if not native.has_method("supports_guests") or not native.has_method("guest_move"):
		return "本机 AI 引擎版本过旧，请覆盖安装上大人 1.7 正式包"
	if not native.supports_guests(rule_signature()):
		return "当前规则不匹配，凌锋、红绡和松隐仅支持恩施家庭玩法"
	return ""


func rule_signature() -> PackedInt32Array:
	var c := rules.config
	var signature := PackedInt32Array([c.win_groups, c.win_pairs, c.copies_per_tile,
		c.dealer_min_hu * 2, c.player_min_hu * 2, _mask(c.scoring_rounds), _mask(c.jing_rounds),
		int(c.allow_chi), 2 if c.flip_jing else int(c.chi_only_previous), int(c.allow_peng),
		int(c.allow_gang) + 2 * int(c.allow_gang and c.allow_added_gang == c.flip_jing)])
	for hu in [c.sequence_hu, c.concealed_triplet_hu, c.exposed_sequence_hu, c.exposed_triplet_hu,
			c.gang_hu, c.concealed_jing_hu, c.exposed_gang_hu if c.flip_jing else c.exposed_jing_hu]:
		signature.append(roundi(hu * 2))
	# 原生预设只在翻精玩法中允许同句异字。自定义组合交给脚本引擎。
	if c.allow_mixed_pairs != c.flip_jing:
		signature.append(int(c.allow_mixed_pairs))
	return signature


func start(deck: Array = []) -> bool:
	if not super.start(deck):
		return false
	backend = null
	if not load_native():
		return true
	var signature := rule_signature()
	var native = ClassDB.instantiate("SdrNative")
	if native.begin(signature, PackedInt32Array(wall_tiles)):
		backend = native
		_stamp = _snapshot()
	return true


func _action(seat: int, code: int) -> Dictionary:
	return decode_action(seat, code, phase, melds)


static func decode_action(seat: int, code: int, current_phase: int, groups: Array) -> Dictionary:
	if code < 0 or code >= TYPES.size() * 24:
		return {}
	var k := code / 24
	var t := code % 24
	var a := {"type": TYPES[k], "seat": seat}
	if k == 5 or (k == 0 and current_phase == Phase.TURN):
		return a
	a.tile = t
	match k:
		1:
			var base := t / 3 * 3
			a.pair = [base, base + 1, base + 2]
			a.pair.erase(t)
		2: a.pair = [t, t]
		3: a.mode = "open"
		6: a.mode = "concealed"
		7:
			a.mode = "added"
			for i in groups[seat].size():
				if groups[seat][i].type == "peng" and groups[seat][i].tiles[0] == t:
					a.index = i
	return a


func legal_actions(seat: int, committed: Array = []) -> Array:
	if not has_native_state():
		return super.legal_actions(seat, committed)
	var result_actions := []
	for code in backend.options(seat):
		var a := _action(seat, code)
		if phase != Phase.CLAIM or a.type == "pass" or not committed.any(func(b): return _beats(b, a)):
			result_actions.append(a)
	return result_actions


func step(actions: Array = []) -> Dictionary:
	if not has_native_state():
		return super.step(actions)
	var indices := PackedInt32Array()
	for a in actions:
		if not a is Dictionary or not a.get("seat") is int or a.seat < 0 or a.seat >= Rules.SEATS:
			return {}
		var i := legal_actions(a.seat).find(a)
		if i < 0:
			return {}
		indices.append_array(PackedInt32Array([a.seat, i]))
	var before := phase
	var state: PackedInt32Array = backend.advance(indices)
	if state.is_empty():
		return {}
	_record_step(before, actions)
	var event := _present_step(state, actions)
	_stamp = _snapshot()
	return event


func _present_step(state: PackedInt32Array, actions: Array) -> Dictionary:
	var before := phase
	phase = state[0]
	current_seat = state[1]
	if phase == Phase.FINISHED:
		var event := _finish(state[3], before == Phase.TURN)
		assert(result.hu * 2 == state[4])
		return event
	if before == Phase.DEAL:
		var seat := _dealt % Rules.SEATS
		_dealt += 1
		return {"kind": "deal", "seat": seat, "tile": _draw(seat)}
	if before == Phase.DRAW:
		return {"kind": "draw", "seat": current_seat, "tile": _draw(current_seat)}
	var chosen: Dictionary = actions[state[2]]
	match chosen.type:
		"pass": return {"kind": "pass"}
		"discard":
			hands[current_seat].erase(chosen.tile)
			river.append(chosen.tile)
			river_seats.append(current_seat)
			return {"kind": "discard", "seat": current_seat, "tile": chosen.tile}
	if before == Phase.CLAIM:
		river.pop_back()
		river_seats.pop_back()
	return _meld(chosen)
