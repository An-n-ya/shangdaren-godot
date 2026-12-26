class_name RuleSet
extends Resource
## 三人上大人的玩法参数。一桌使用一份快照，重建牌桌时应用新配置。

@export_group("牌型")
@export_range(1, 8, 1, "or_greater") var win_groups := 6
@export_range(0, 4, 1, "or_greater") var win_pairs := 1
@export_range(1, 8) var copies_per_tile := 4
@export_range(1, 99, 1, "or_greater") var games_per_room := 6

@export_group("起胡")
@export_range(0, 99, 1, "or_greater") var dealer_min_hu := 12
@export_range(0, 99, 1, "or_greater") var player_min_hu := 12

@export_group("计分")
## 轮号从 0 起，依次为上大人、孔乙己、化三千、七十士、尔小生、八九子、佳作仁、可知礼。
@export var scoring_rounds: Array[int] = [0, 1, 2]
@export_range(0, 99, 1, "or_greater") var sequence_hu := 3
@export_range(0, 99, 1, "or_greater") var concealed_triplet_hu := 6
@export_range(0, 99, 1, "or_greater") var exposed_triplet_hu := 6

@export_group("吃碰")
@export var allow_chi := true
@export var chi_only_previous := true
@export var allow_peng := true


func win_tile_count() -> int:
	return win_groups * 3 + win_pairs * 2


func opening_count(seats: int) -> int:
	return (win_tile_count() - 1) * seats + 1


func validation_error(rounds: int, seats: int) -> String:
	if win_groups < 1 or win_pairs < 0 or copies_per_tile < 1 or games_per_room < 1:
		return "组数、每字张数和局数须为正数，对子数不能为负。"
	if opening_count(seats) > rounds * 3 * copies_per_tile:
		return "牌堆张数不足以完成发牌。"
	if mini(dealer_min_hu, player_min_hu) < 0 or mini(sequence_hu, mini(concealed_triplet_hu, exposed_triplet_hu)) < 0:
		return "起胡线和胡息不能为负。"
	for r in scoring_rounds:
		if r < 0 or r >= rounds:
			return "荤牌轮号 %d 越界。" % r
	return ""
