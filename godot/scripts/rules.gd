class_name Rules
extends RefCounted
## 牌字和座位固定。每桌从 RuleSet 编译自己的牌型表，供判胡、实时统计和 AI 共用。
const DEFAULT := preload("res://rulesets/enshi.tres")
const PatternCatalog := preload("res://scripts/pattern_catalog.gd")

const CHARS := "上大人孔乙己化三千七十士尔小生八九子佳作仁可知礼"
const ROUND_NAMES := ["上大人", "孔乙己", "化三千", "七十士", "尔小生", "八九子", "佳作仁", "可知礼"]
const ROUNDS := 8
const ME := 0
const OPP := 1
const OPP2 := 2
const SEATS := 3

const MELD_PENG := "peng"
const MELD_SEQ := "seq"


var config: RuleSet
var catalogs: Array[PatternCatalog] = []
var scoring: Array[int] = []
var plain: Array[int] = []


static func char_of(tile: int) -> String:
	return CHARS.substr(tile, 1)


static func round_of(tile: int) -> int:
	return tile / 3


static func is_red(tile: int) -> bool:
	return tile % 3 == 0


static func round_name(tile: int) -> String:
	return ROUND_NAMES[round_of(tile)]


func _init(source: RuleSet = DEFAULT) -> void:
	var error := source.validation_error(ROUNDS, SEATS) if source != null else "未指定玩法。"
	if not error.is_empty():
		push_error(error + " 使用内置默认玩法。")
		source = RuleSet.new()
	config = source.duplicate(true)
	for r in ROUNDS:
		if r in config.scoring_rounds:
			scoring.append(r)
		else:
			plain.append(r)
		var base := r * 3
		var atoms := [scored_group(MELD_SEQ, [base, base + 1, base + 2], false)]
		for t in range(base, base + 3):
			atoms.append(scored_group(MELD_PENG, [t, t, t], false))
			atoms.append({"type": "pair", "tiles": [t, t], "hu": 0})
		catalogs.append(PatternCatalog.new(config, atoms))


func threshold(seat: int) -> int:
	return config.dealer_min_hu if seat == ME else config.player_min_hu


## 只有已吃碰的组算明组，接胡补成的克仍按暗克计。结算保留每组分值。
func group_hu(kind: String, tiles: Array, exposed: bool) -> int:
	if round_of(tiles[0]) not in config.scoring_rounds:
		return 0
	if kind == MELD_PENG:
		return config.exposed_triplet_hu if exposed else config.concealed_triplet_hu
	return config.sequence_hu


func scored_group(kind: String, tiles: Array, exposed: bool) -> Dictionary:
	return {"type": kind, "tiles": tiles, "exposed": exposed, "hu": group_hu(kind, tiles, exposed)}


## 对局落牌与策略试算使用同一份明组构造逻辑。
static func meld_from_action(action: Dictionary) -> Dictionary:
	var tiles: Array = action.pair + [action.tile]
	tiles.sort()
	return {"type": MELD_PENG if action.type == "peng" else MELD_SEQ, "tiles": tiles}


func meld_hu(melds: Array) -> int:
	var hu := 0
	for m in melds:
		hu += group_hu(m.type, m.tiles, true)
	return hu


static func round_counts(hand: Array) -> Array[Vector3i]:
	var counts: Array[Vector3i] = []
	counts.resize(ROUNDS)
	for tile: int in hand:
		counts[round_of(tile)][tile % 3] += 1
	return counts


## 明组先占用组数；余下各轮必须精确用完所有牌，枚举拆法并选胡息最高者。
func find_wins(hand: Array, melds: Array, min_hu: int) -> Variant:
	if melds.size() > config.win_groups or hand.size() + 3 * melds.size() != config.win_tile_count():
		return null
	return _solve(round_counts(hand), melds, min_hu)


func _solve(counts: Array[Vector3i], melds: Array, min_hu: int) -> Variant:
	var choices := []
	for r in ROUNDS:
		if counts[r] == Vector3i.ZERO:
			continue
		var options: Array = catalogs[r].exact.get(counts[r], [])
		if options.is_empty():
			return null
		choices.append(options)
	var groups := []
	var fixed_hu := 0
	var used := counts.duplicate()
	for m in melds:
		for t: int in m.tiles:
			used[round_of(t)][t % 3] += 1
			if used[round_of(t)][t % 3] > config.copies_per_tile:
				return null
		var group := scored_group(m.type, m.tiles, true)
		groups.append(group)
		fixed_hu += group.hu
	var best := {}
	_search(choices, 0, groups, [], fixed_hu, best)
	if best.is_empty() or best.hu < min_hu:
		return null
	# 拆解交给 UI 前解除对预计算表和手牌明组的引用。
	return best.duplicate(true)


func _search(choices: Array, index: int, groups: Array, pairs: Array, hu: int, best: Dictionary) -> void:
	if index == choices.size():
		if groups.size() == config.win_groups and pairs.size() == config.win_pairs and hu > best.get("hu", -1):
			best.assign({"groups": groups, "pairs": pairs, "hu": hu})
		return
	for p in choices[index]:
		if groups.size() + p.groups.size() > config.win_groups or pairs.size() + p.pairs.size() > config.win_pairs:
			continue
		_search(choices, index + 1, groups + p.groups, pairs + p.pairs, hu + p.hu, best)


## 成型时按完整拆解显示。未成型时每轮取现有牌能组成的最高胡息，不受起胡线影响。
func analyze(hand: Array, melds: Array) -> Dictionary:
	var counts := round_counts(hand)
	var state := []
	state.resize(ROUNDS)
	state.fill(0)
	if hand.size() + 3 * melds.size() == config.win_tile_count():
		var full = _solve(counts, melds, 0)
		if full != null:
			for pair in full.pairs:
				state[round_of(pair[0])] = 1
			for g in full.groups:
				state[round_of(g.tiles[0])] = 2
			return {"hu": full.hu, "rounds": state, "done": state.count(2)}
	var hu := meld_hu(melds)
	for m in melds:
		state[round_of(m.tiles[0])] = 2
	for r in ROUNDS:
		var p := catalogs[r].best_partial(counts[r])
		hu += p.hu
		if not p.groups.is_empty():
			state[r] = 2
		elif state[r] == 0 and not p.pairs.is_empty():
			state[r] = 1
	return {"hu": hu, "rounds": state, "done": state.count(2)}


## 手牌竖排列分组：同轮小搭子合并（最多 4 张一列），成句/刻子各自成列，列内按字序降序（上→下）。
## 返回 Array[Array[int]]，每列从上到下；空手返回 []。
static func build_hand_columns(hand: Array) -> Array:
	var counts := []
	counts.resize(CHARS.length())
	counts.fill(0)
	for t in hand:
		counts[t] += 1
	var keyed: Array = []  # [{key, col:[...]}]
	for r in ROUNDS:
		var a: int = r * 3
		# 三张以上的同字各自成列
		for k in 3:
			var t: int = a + k
			while counts[t] >= 3:
				var n: int = min(counts[t], 4)
				counts[t] -= n
				var col: Array = []
				for _i in n:
					col.append(t)
				keyed.append({"key": t, "col": col})
		# 同轮 1~2 张的小搭子按字序整堆合并，合并后不超过 4 张
		var group: Array = []
		for k in 3:
			var t2: int = a + k
			var c: int = counts[t2]
			if c <= 0:
				continue
			if group.is_empty() or group.size() + c <= 4:
				for _j in c:
					group.append(t2)
				counts[t2] = 0
			else:
				var g1: Array = group.duplicate()
				g1.sort()
				g1.reverse()
				keyed.append({"key": g1[g1.size() - 1], "col": g1})
				group = []
				for _j in c:
					group.append(t2)
				counts[t2] = 0
		if group.size() > 0:
			group.sort()
			group.reverse()
			keyed.append({"key": group[group.size() - 1], "col": group})
	keyed.sort_custom(func(x, y): return x.key < y.key)
	var out: Array = []
	for item in keyed:
		out.append(item.col)
	return out
