class_name Rules
extends RefCounted
## 上大人牌型规则：24 字、8 轮、每字 4 张共 96 张。
## 胡牌 = 6 组（原句或克）+ 2 口；荤牌为前三轮，荤克 +6 胡、荤原句 +3 胡。

const CHARS := "上大人孔乙己化三千七十士尔小生八九子佳作仁可知礼"
const ROUND_NAMES := ["上大人", "孔乙己", "化三千", "七十士", "尔小生", "八九子", "佳作仁", "可知礼"]
const ROUNDS := 8
const GAMES_PER_ROOM := 6
const ME := 0
const OPP := 1
const OPP2 := 2
const SEATS := 3

const MELD_PENG := "peng"
const MELD_SEQ := "seq"


static func char_of(tile: int) -> String:
	return CHARS.substr(tile, 1)


static func round_of(tile: int) -> int:
	return tile / 3


static func is_red(tile: int) -> bool:
	return tile % 3 == 0


static func round_name(tile: int) -> String:
	return ROUND_NAMES[round_of(tile)]


## 当前手牌的八轮成型进度与胡数。
static func analyze(hand: Array, melds: Array) -> Dictionary:
	var counts := []
	counts.resize(24)
	counts.fill(0)
	for t in hand:
		counts[t] += 1
	var state := [0, 0, 0, 0, 0, 0, 0, 0]
	var hu := 0
	for m in melds:
		var r: int = int(m.tiles[0]) / 3
		state[r] = 2
		if r < 3:
			hu += 6 if m.type == MELD_PENG else 3
	for r in ROUNDS:
		if state[r] == 2:
			continue
		if counts[r * 3] > 0 and counts[r * 3 + 1] > 0 and counts[r * 3 + 2] > 0:
			counts[r * 3] -= 1
			counts[r * 3 + 1] -= 1
			counts[r * 3 + 2] -= 1
			state[r] = 2
			if r < 3:
				hu += 3
	for i in 24:
		while counts[i] >= 3:
			counts[i] -= 3
			var r: int = i / 3
			state[r] = 2
			if r < 3:
				hu += 6
	for i in 24:
		var r: int = i / 3
		if counts[i] >= 2 and state[r] == 0:
			state[r] = 1
	var done := 0
	for s in state:
		if s == 2:
			done += 1
	return {"hu": hu, "rounds": state, "done": done}


## 手牌是否构成胡牌牌型；返回最优胡数的一组拆解，否则 null。
static func find_wins(hand: Array, melds: Array) -> Variant:
	var counts := []
	counts.resize(24)
	counts.fill(0)
	for t in hand:
		counts[t] += 1
	var need: int = 6 - melds.size()
	if need < 0:
		return null
	var best := [null]
	var cur: Array = []
	_rec_find(counts, melds, cur, need, best)
	return best[0]


static func _rec_find(counts: Array, melds: Array, cur: Array, need: int, best: Array) -> void:
	if cur.size() == need:
		_eval_win(counts, melds, cur, best)
		return
	var i := 0
	while i < 24 and counts[i] == 0:
		i += 1
	if i == 24:
		return
	if i % 3 == 0 and counts[i + 1] > 0 and counts[i + 2] > 0:
		counts[i] -= 1
		counts[i + 1] -= 1
		counts[i + 2] -= 1
		cur.append({"type": MELD_SEQ, "tiles": [i, i + 1, i + 2]})
		_rec_find(counts, melds, cur, need, best)
		cur.pop_back()
		counts[i] += 1
		counts[i + 1] += 1
		counts[i + 2] += 1
	if counts[i] >= 3:
		counts[i] -= 3
		cur.append({"type": MELD_PENG, "tiles": [i, i, i]})
		_rec_find(counts, melds, cur, need, best)
		cur.pop_back()
		counts[i] += 3


## 结算拆牌与牌局引擎共用同一计分规则。
static func group_hu(group: Dictionary) -> int:
	if round_of(group.tiles[0]) >= 3:
		return 0
	return 6 if group.type == MELD_PENG else 3


static func _eval_win(counts: Array, melds: Array, cur: Array, best: Array) -> void:
	var pairs := 0
	var total := 0
	for c in counts:
		if c % 2 != 0:
			return
		pairs += c / 2
		total += c
	if total != 4 or pairs != 2:
		return
	var groups: Array = []
	for m in melds:
		groups.append({"type": m.type, "tiles": m.tiles.duplicate()})
	for g in cur:
		groups.append({"type": g.type, "tiles": g.tiles.duplicate()})
	var hu := 0
	for g in groups:
		hu += group_hu(g)
	if best[0] == null or hu > best[0].hu:
		var prs: Array = []
		for i in 24:
			for k in counts[i] / 2:
				prs.append([i, i])
		best[0] = {"groups": groups, "pairs": prs, "hu": hu}


## 手牌竖排列分组：同轮小搭子合并（最多 4 张一列），成句/刻子各自成列，列内按字序降序（上→下）。
## 返回 Array[Array[int]]，每列从上到下；空手返回 []。
static func build_hand_columns(hand: Array) -> Array:
	var counts := []
	counts.resize(24)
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
