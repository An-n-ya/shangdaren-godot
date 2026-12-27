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
const MELD_GANG := "gang"
const MELD_SEQ := "seq"


var config: RuleSet
var catalogs: Array[PatternCatalog] = []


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
		var base := r * 3
		var atoms := [scored_group(MELD_SEQ, [base, base + 1, base + 2], false)]
		for t in range(base, base + 3):
			atoms.append(scored_group(MELD_PENG, [t, t, t], false))
			var jing := jing_hu([t, t], false)
			atoms.append({"type": "pair", "tiles": [t, t], "hu": jing, "jing_hu": jing})
		catalogs.append(PatternCatalog.new(config, atoms))


func threshold(seat: int) -> int:
	return config.dealer_min_hu if seat == ME else config.player_min_hu


## 精牌按张计分，与句/克基础分叠加；散牌和对子同样有精牌分。
func jing_hu(tiles: Array, exposed: bool) -> float:
	var hu := 0.0
	for tile in tiles:
		if round_of(tile) in config.jing_rounds:
			hu += config.exposed_jing_hu if exposed else config.concealed_jing_hu
	return hu


## 杠统一计基础分，明暗只影响精牌分。接胡补成的组沿用暗组计分。
func group_hu(kind: String, tiles: Array, exposed: bool) -> float:
	var hu := jing_hu(tiles, exposed)
	if round_of(tiles[0]) in config.scoring_rounds:
		if kind == MELD_GANG:
			hu += config.gang_hu
		elif kind == MELD_PENG:
			hu += config.exposed_triplet_hu if exposed else config.concealed_triplet_hu
		else:
			hu += config.exposed_sequence_hu if exposed else config.sequence_hu
	return hu


func scored_group(kind: String, tiles: Array, exposed: bool) -> Dictionary:
	return {"type": kind, "tiles": tiles, "exposed": exposed, "hu": group_hu(kind, tiles, exposed), "jing_hu": jing_hu(tiles, exposed)}


## 接杠取手中三张，暗杠取四张，补杠仅取一张。
static func meld_cost(action: Dictionary) -> Array:
	if action.type != MELD_GANG:
		return action.pair
	var t: int = action.tile
	match action.mode:
		"added": return [t]
		"concealed": return [t, t, t, t]
		_: return [t, t, t]


## 引擎、策略和牌桌预览共用同一落牌逻辑。补杠原位替换明克，不重复占组或计分。
static func apply_meld(action: Dictionary, hand: Array, melds: Array) -> void:
	var cost := meld_cost(action)
	for tile in cost:
		hand.erase(tile)
	var t: int = action.tile
	if action.type == MELD_GANG:
		var gang := {"type": MELD_GANG, "tiles": [t, t, t, t], "exposed": action.mode != "concealed"}
		if action.mode == "added":
			melds[action.index] = gang
		else:
			melds.append(gang)
	else:
		var tiles := cost + [t]
		tiles.sort()
		melds.append({"type": MELD_PENG if action.type == "peng" else MELD_SEQ, "tiles": tiles})


func meld_hu(melds: Array) -> float:
	var hu := 0.0
	for m in melds:
		hu += group_hu(m.type, m.tiles, m.get("exposed", true))
	return hu


static func round_counts(hand: Array) -> Array[Vector3i]:
	var counts: Array[Vector3i] = []
	counts.resize(ROUNDS)
	for tile: int in hand:
		counts[round_of(tile)][tile % 3] += 1
	return counts


## 每个已宣告的杠也只占一组，第四张由补摸平衡；余下各轮必须精确用完所有牌，枚举拆法并选胡息最高者。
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
	var fixed_hu := 0.0
	var used := counts.duplicate()
	for m in melds:
		for t: int in m.tiles:
			used[round_of(t)][t % 3] += 1
			if used[round_of(t)][t % 3] > config.copies_per_tile:
				return null
		var group := scored_group(m.type, m.tiles, m.get("exposed", true))
		groups.append(group)
		fixed_hu += group.hu
	var best := {}
	_search(choices, 0, groups, [], fixed_hu, best)
	if best.is_empty() or best.hu < min_hu:
		return null
	# 拆解交给 UI 前解除对预计算表和手牌明组的引用。
	return best.duplicate(true)


func _search(choices: Array, index: int, groups: Array, pairs: Array, hu: float, best: Dictionary) -> void:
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
		# 暗手全部精牌统一计分；局部最优拆解只贡献额外的句克基础分。
		hu += p.base_hu
		if r in config.jing_rounds:
			hu += (counts[r].x + counts[r].y + counts[r].z) * config.concealed_jing_hu
		if not p.groups.is_empty():
			state[r] = 2
		elif state[r] == 0 and not p.pairs.is_empty():
			state[r] = 1
	return {"hu": hu, "rounds": state, "done": state.count(2)}


## 手牌竖排列分组：同轮小搭子合并（最多 4 张一列），列内从上到下按原句字序排列。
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
			if group.size() + c > 4:
				keyed.append({"key": group[0], "col": group})
				group = []
			for _j in c:
				group.append(t2)
		if group.size() > 0:
			keyed.append({"key": group[0], "col": group})
	keyed.sort_custom(func(x, y): return x.key < y.key)
	var out: Array = []
	for item in keyed:
		out.append(item.col)
	return out
