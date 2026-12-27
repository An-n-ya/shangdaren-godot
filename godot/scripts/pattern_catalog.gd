extends RefCounted
## 一轮三字的全部合法拆解。精确判胡按计数查表，AI 遍历目标，牌桌查已有牌的最高胡息。

class Pattern:
	var target := Vector3i.ZERO
	var groups: Array = []
	var pairs: Array = []
	var hu := 0.0
	var base_hu := 0.0
	var claim_mask := 0


var patterns: Array[Pattern] = []
var exact := {}
var _partial := {}


func _init(config: RuleSet, atoms: Array) -> void:
	_extend(config, atoms, 0, Pattern.new())


# 只按非降序添加基本组合，避免重复枚举同一拆解的排列。允许重复原句和同字多对。
func _extend(config: RuleSet, atoms: Array, first: int, p: Pattern) -> void:
	patterns.append(p)
	if not exact.has(p.target):
		exact[p.target] = []
	exact[p.target].append(p)
	for i in range(first, atoms.size()):
		var atom: Dictionary = atoms[i]
		var pair: bool = atom.type == "pair"
		if pair and p.pairs.size() >= config.win_pairs:
			continue
		if not pair and p.groups.size() >= config.win_groups:
			continue
		var target := p.target
		for tile in atom.tiles:
			target[tile % 3] += 1
		if target[target.max_axis_index()] > config.copies_per_tile:
			continue
		var child := Pattern.new()
		child.target = target
		child.claim_mask = p.claim_mask
		if atom.type != "seq":
			for tile in atom.tiles:
				child.claim_mask |= 1 << (tile % 3)
		child.groups = p.groups
		child.pairs = p.pairs
		if pair:
			child.pairs = p.pairs + [atom.tiles]
		else:
			child.groups = p.groups + [atom]
		child.hu = p.hu + atom.hu
		child.base_hu = p.base_hu + atom.hu - atom.jing_hu
		_extend(config, atoms, i, child)


func best_partial(have: Vector3i) -> Pattern:
	if _partial.has(have):
		return _partial[have]
	var best := patterns[0]
	for p in patterns:
		if p.target.x > have.x or p.target.y > have.y or p.target.z > have.z:
			continue
		if p.base_hu > best.base_hu or (p.base_hu == best.base_hu and p.groups.size() > best.groups.size()) \
				or (p.base_hu == best.base_hu and p.groups.size() == best.groups.size() and p.pairs.size() > best.pairs.size()):
			best = p
	_partial[have] = best
	return best
