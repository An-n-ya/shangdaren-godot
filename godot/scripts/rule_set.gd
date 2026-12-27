class_name RuleSet
extends Resource
## 三人上大人的玩法参数。一桌使用一份快照，重建牌桌时应用新配置。

@export_group("牌型")
@export_range(1, 8, 1, "or_greater") var win_groups := 6
@export_range(0, 4, 1, "or_greater") var win_pairs := 1
@export var allow_mixed_pairs := false
@export_range(1, 8) var copies_per_tile := 4
@export_range(1, 99, 1, "or_greater") var games_per_room := 6

@export_group("起胡")
@export_range(0, 99, 1, "or_greater") var dealer_min_hu := 12
@export_range(0, 99, 1, "or_greater") var player_min_hu := 12

@export_group("计分")
## 轮号从 0 起，依次为上大人、孔乙己、化三千、七十士、尔小生、八九子、佳作仁、福禄寿。
## 句、克、杠基础分适用的轮号；精牌加分独立于基础分。
@export var scoring_rounds: Array[int] = [0, 1, 2, 3, 4, 5, 6, 7]
@export_range(0.0, 99.0, 0.5, "or_greater") var sequence_hu := 1.5
@export_range(0.0, 99.0, 0.5, "or_greater") var exposed_sequence_hu := 0.0
@export_range(0.0, 99.0, 0.5, "or_greater") var concealed_triplet_hu := 3.0
@export_range(0.0, 99.0, 0.5, "or_greater") var exposed_triplet_hu := 2.0
@export_range(0.0, 99.0, 0.5, "or_greater") var gang_hu := 4.0
@export_range(0.0, 99.0, 0.5, "or_greater") var exposed_gang_hu := 6.0
@export var flip_jing := false
@export var jing_rounds: Array[int] = [0]
@export_range(0.0, 99.0, 0.5, "or_greater") var exposed_jing_hu := 1.0
@export_range(0.0, 99.0, 0.5, "or_greater") var concealed_jing_hu := 2.0

@export_group("吃碰杠")
@export var allow_chi := true
@export var chi_only_previous := true
@export var allow_peng := true
@export var allow_gang := true
@export var allow_added_gang := true


func win_tile_count() -> int:
	return win_groups * 3 + win_pairs * 2


func opening_count(seats: int) -> int:
	return (win_tile_count() - 1) * seats + 1


func validation_error(rounds: int, seats: int) -> String:
	if win_groups < 1 or win_pairs < 0 or copies_per_tile < 1 or games_per_room < 1:
		return "组数、每字张数和局数须为正数，对子数不能为负。"
	if opening_count(seats) > rounds * 3 * copies_per_tile:
		return "牌堆张数不足以完成发牌。"
	if mini(dealer_min_hu, player_min_hu) < 0:
		return "起胡线和胡息不能为负。"
	for hu in [sequence_hu, exposed_sequence_hu, concealed_triplet_hu, exposed_triplet_hu, gang_hu, exposed_gang_hu, exposed_jing_hu, concealed_jing_hu]:
		if hu < 0 or not is_equal_approx(hu * 2.0, round(hu * 2.0)):
			return "胡息必须为非负的半胡整数倍。"
	for r in scoring_rounds + jing_rounds:
		if r < 0 or r >= rounds:
			return "计分轮号 %d 越界。" % r
	return ""
