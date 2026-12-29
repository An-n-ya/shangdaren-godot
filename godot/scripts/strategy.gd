extends RefCounted
## 只接收本座手牌、明组、未见张数和起胡线。弃牌从暗手转入牌河，未见数不变。
enum Level { V1, V2, V3, V4, V6_RACE, V6_BALANCE }
const UNREACHABLE := 2147483647
var rules: Rules


func _init(table_rules: Rules) -> void:
	rules = table_rules


# DP 键为 (组数, 对子数, 胡数)，值为 (最少缺牌张数, 缺字位图)。
# 同一状态的最短拆法全部保留进张并集，重复听同一个字只算一次。
func _record(table: Dictionary, key: Vector3i, cost: int, mask: int) -> void:
	var prev: Vector2i = table.get(key, Vector2i(UNREACHABLE, 0))
	if cost < prev.x:
		table[key] = Vector2i(cost, mask)
	elif cost == prev.x:
		table[key] = Vector2i(cost, prev.y | mask)


func _round_options(r: int, counts: Array[Vector3i], unseen: Array) -> Dictionary:
	var base := r * 3
	var have := counts[r]
	var available := Vector3i(unseen[base], unseen[base + 1], unseen[base + 2])
	var table := {}
	for pattern in rules.catalogs[r].patterns:
		var target: Vector3i = pattern.target
		var missing := (target - have).max(Vector3i.ZERO)
		if missing.x > available.x or missing.y > available.y or missing.z > available.z:
			continue
		var mask := int(missing.x > 0) | (int(missing.y > 0) << 1) | (int(missing.z > 0) << 2)
		var key := Vector3i(pattern.groups.size(), pattern.pairs.size(), roundi(pattern.hu * 2.0))
		_record(table, key, missing.x + missing.y + missing.z, mask << base)
	return table


func _merge(left: Dictionary, right: Dictionary, need: int) -> Dictionary:
	var result := {}
	for a: Vector3i in left:
		var x: Vector2i = left[a]
		for b: Vector3i in right:
			var key := a + b
			if key.x > need or key.y > rules.config.win_pairs:
				continue
			var y: Vector2i = right[b]
			_record(result, key, x.x + y.x, x.y | y.y)
	return result


func _combine(rounds: Array, indices: Array[int], need: int, skip := -1) -> Dictionary:
	var table := {Vector3i.ZERO: Vector2i.ZERO}
	for r in indices:
		if r != skip:
			table = _merge(table, rounds[r], need)
	return table


# 两半牌轮都可计分；以组数、对子数索引右半，精确匹配含半胡的总分。
# DP 分值键以半胡为单位存整数，避免将 1.5 截断。
func _evaluate(left: Dictionary, right: Dictionary, need: int, fixed_hu: int,
		threshold: int, unseen: Array) -> Dictionary:
	var missing := UNREACHABLE
	var by_hu := {}
	var right_index := {}
	for key: Vector3i in right:
		var shape := Vector2i(key.x, key.y)
		if not right_index.has(shape):
			right_index[shape] = []
		right_index[shape].append(key)
	for key: Vector3i in left:
		var rest := Vector2i(need - key.x, rules.config.win_pairs - key.y)
		for other: Vector3i in right_index.get(rest, []):
			var hu := fixed_hu + key.z + other.z
			if hu < threshold:
				continue
			var a: Vector2i = left[key]
			var b: Vector2i = right[other]
			var cost := a.x + b.x
			if cost < missing:
				missing = cost
				by_hu.clear()
			if cost == missing:
				by_hu[hu] = int(by_hu.get(hu, 0)) | a.y | b.y

	var effective := {}
	var ukeire := 0
	var weighted_hu := 0
	var total := 0
	for t in unseen.size():
		var n: int = unseen[t]
		total += n
		if n == 0:
			continue
		var best_hu := -1
		for hu: int in by_hu:
			if by_hu[hu] & (1 << t):
				best_hu = maxi(best_hu, hu)
		if best_hu >= 0:
			effective[t] = best_hu / 2.0
			ukeire += n
			weighted_hu += n * best_hu
	# 听牌时为下一张自摸的期望胡数。未听时以降向听后最短路径的最高胡数估值。
	return {"shanten": missing - 1 if missing < UNREACHABLE else UNREACHABLE,
		"effective": effective, "ukeire": ukeire, "expected_hu": float(weighted_hu) / (2.0 * maxi(1, total))}


func _better(a: Dictionary, b: Dictionary, level: Level) -> bool:
	if b.is_empty():
		return true
	if a.shanten != b.shanten:
		return a.shanten < b.shanten
	if level == Level.V2 and a.expected_hu != b.expected_hu:
		return a.expected_hu > b.expected_hu
	return a.ukeire > b.ukeire


## discard=false 评估过牌后的原手牌，true 枚举所有不同的弃牌并选择最优者。
func search(hand: Array, melds: Array, unseen: Array, threshold: int,
		level := Level.V2, discard := true, allowed: Array = []) -> Dictionary:
	var counts := Rules.round_counts(hand)
	var need := rules.config.win_groups - melds.size()
	var fixed_hu := roundi(rules.meld_hu(melds) * 2.0)
	var threshold_units := threshold * 2
	var rounds := []
	for r in Rules.ROUNDS:
		rounds.append(_round_options(r, counts, unseen))
	var first: Array[int] = [0, 1, 2, 3]
	var second: Array[int] = [4, 5, 6, 7]
	var left := _combine(rounds, first, need)
	var right := _combine(rounds, second, need)
	if not discard:
		return _evaluate(left, right, need, fixed_hu, threshold_units, unseen)

	# 一次弃牌只改变一轮，同轮各候选共用其余轮的结果。
	var best := {}
	for r in Rules.ROUNDS:
		var in_left := r in first
		var indices := first if in_left else second
		var other := {}
		for t in range(3 * r, 3 * r + 3):
			if counts[r][t % 3] == 0 or (not allowed.is_empty() and t not in allowed):
				continue
			if other.is_empty():
				other = _combine(rounds, indices, need, r)
			counts[r][t % 3] -= 1
			var changed := _merge(other, _round_options(r, counts, unseen), need)
			counts[r][t % 3] += 1
			var score := _evaluate(changed if in_left else left, right if in_left else changed,
					need, fixed_hu, threshold_units, unseen)
			if _better(score, best, level):
				best = score
				best.tile = t
	return best


## 只在引擎提供的动作中选择。杠后等补摸，与过牌或弃牌后的状态比较，未见数不变。
func decide(view: Dictionary, level := Level.V2) -> Dictionary:
	var flipped: int = view.get("jing_tile", rules.jing_tile)
	if flipped != rules.jing_tile:
		rules = Rules.new(rules.config, flipped)
	var options: Array = view.get("actions", [])
	if options.is_empty():
		return {}
	if options.size() == 1:
		return options[0]
	var discards := {}
	var choice := {}
	for action in options:
		match action.type:
			"self", "hu":
				return action
			"discard":
				discards[action.tile] = action
			"pass":
				choice = action
	var discard := not discards.is_empty()
	var best := search(view.hand, view.melds, view.unseen, view.threshold, level, discard, discards.keys())
	if discard:
		choice = discards[best.tile]
	for action in options:
		if action.type not in ["chi", "peng", "gang"]:
			continue
		var remaining: Array = view.hand.duplicate()
		var groups: Array = view.melds.duplicate()
		Rules.apply_meld(action, remaining, groups)
		var score := search(remaining, groups, view.unseen, view.threshold, level, action.type != "gang")
		if not score.is_empty() and _better(score, best, level):
			best = score
			choice = action
	return choice
