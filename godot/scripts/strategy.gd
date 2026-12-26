extends RefCounted
## 只接收本座手牌、明组、未见张数和起胡线。弃牌从暗手转入牌河，未见数不变。
enum Level { V1, V2 }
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
		var key := Vector3i(pattern.groups.size(), pattern.pairs.size(), pattern.hu)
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


# 荤轮决定胡数，素轮只需按剩余组数、对子数查表。
# 距离相同时，分别记录摸到每个有效字后仍能达到的最高胡数。
func _evaluate(red: Dictionary, plain: Dictionary, need: int, fixed_hu: int,
		threshold: int, unseen: Array) -> Dictionary:
	var missing := UNREACHABLE
	var by_hu := {}
	for key: Vector3i in red:
		var hu := fixed_hu + key.z
		if hu < threshold:
			continue
		var rest := Vector3i(need - key.x, rules.config.win_pairs - key.y, 0)
		if not plain.has(rest):
			continue
		var a: Vector2i = red[key]
		var b: Vector2i = plain[rest]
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
			effective[t] = best_hu
			ukeire += n
			weighted_hu += n * best_hu
	# 听牌时为下一张自摸的期望胡数。未听时以降向听后最短路径的最高胡数估值。
	return {"shanten": missing - 1 if missing < UNREACHABLE else UNREACHABLE,
		"effective": effective, "ukeire": ukeire, "expected_hu": float(weighted_hu) / maxi(1, total)}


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
	var fixed_hu := rules.meld_hu(melds)
	var rounds := []
	for r in Rules.ROUNDS:
		rounds.append(_round_options(r, counts, unseen))
	var red := _combine(rounds, rules.scoring, need)
	var plain := _combine(rounds, rules.plain, need)
	if not discard:
		return _evaluate(red, plain, need, fixed_hu, threshold, unseen)

	# 一次弃牌只改变一轮，同轮各候选共用其余轮的结果。
	var best := {}
	for r in Rules.ROUNDS:
		var scoring := r in rules.scoring
		var indices := rules.scoring if scoring else rules.plain
		var other := {}
		for t in range(3 * r, 3 * r + 3):
			if counts[r][t % 3] == 0 or (not allowed.is_empty() and t not in allowed):
				continue
			if other.is_empty():
				other = _combine(rounds, indices, need, r)
			counts[r][t % 3] -= 1
			var changed := _merge(other, _round_options(r, counts, unseen), need)
			counts[r][t % 3] += 1
			var score := _evaluate(changed if scoring else red, plain if scoring else changed,
					need, fixed_hu, threshold, unseen)
			if _better(score, best, level):
				best = score
				best.tile = t
	return best


## 只在引擎提供的动作中选择。模拟吃碰时两张手牌转为明牌，未见数不变。
func decide(view: Dictionary, level := Level.V2) -> Dictionary:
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
	if not discards.is_empty():
		var plan := search(view.hand, view.melds, view.unseen, view.threshold, level, true, discards.keys())
		return discards[plan.tile]

	var best := search(view.hand, view.melds, view.unseen, view.threshold, level, false)
	for action in options:
		if action.type == "pass":
			continue
		var remaining: Array = view.hand.duplicate()
		for t in action.pair:
			remaining.erase(t)
		var score := search(remaining, view.melds + [Rules.meld_from_action(action)],
				view.unseen, view.threshold, level)
		if not score.is_empty() and _better(score, best, level):
			best = score
			choice = action
	return choice
