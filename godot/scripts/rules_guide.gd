extends RefCounted
## 玩法说明与结算共用笺纸、字模和计分单位。牌例只用于示意，不读写手牌。
enum Page { WIN, PLAY, SCORE, CARDS }
const TABS := ["怎样胡牌", "对局操作", "计分方法", "认牌速查"]
const FELT := preload("res://assets/desk/baize.webp")
const RED := Color("a33122")
const INK := Color("35271d")
const MUTED := Color("70553b")
const LINE := Color("996d3e85")
const CLOSE := Rect2(536, 600, 208, 56)


static func tab_rect(i: int) -> Rect2:
	return Rect2(448 + i * 174, 61, 174, 70)


static func draw(c: TableDraw, page: int, select: Callable, close: Callable) -> void:
	c.draw_rect(Rect2(0, 0, 1280, 720), Color("031511bd"))
	var paper := Rect2(82, 36, 1116, 648)
	c.rrect(paper.grow(9), Color("392116"), 9, c.TRIM, 2)
	c.draw_texture_rect(c.PAPER, paper, false)
	c.rrect(paper.grow(-11), Color.TRANSPARENT, 2, LINE, 1)
	c.txt("玩法说明", 177, 112, 46, INK, c.BRUSH)
	c.draw_line(Vector2(124, 132), Vector2(1156, 132), LINE, 2)
	for i in TABS.size():
		var tab := tab_rect(i)
		var x := tab.get_center().x
		c.txt_c(TABS[i], x, 106, 25, RED if i == page else MUTED)
		if i == page:
			c.rrect(Rect2(x - 58, 129, 116, 5), RED, 2)
		if i > 0:
			c.draw_line(Vector2(tab.position.x, 86), Vector2(tab.position.x, 106), LINE)
		c._add_hot(tab, select.bind(i))
	match page:
		Page.WIN: _win(c)
		Page.PLAY: _play(c)
		Page.SCORE: _score(c)
		Page.CARDS: _cards(c)
	c.draw_lacquer_button(CLOSE, "知道了", 28)
	c._add_hot(CLOSE, close)


static func _felt(c: TableDraw, rect: Rect2) -> void:
	c.rrect(rect.grow(4), Color("543921"), 9, Color("bf9251"), 2)
	# 只取绒面内部，避免把整桌的铜钱纹和边角拉伸。
	c.draw_texture_rect_region(FELT, rect, Rect2(FELT.get_size() * Vector2(0.1, 0.6), FELT.get_size() * Vector2(0.8, 0.3)))
	c.rrect(rect.grow(-6), Color.TRANSPARENT, 4, c.TRIM, 1)


static func _tiles(c: TableDraw, tiles: Array, x: float, y: float, w: float, mark_jing := false) -> void:
	var step := w + 5
	var left := x - (step * tiles.size() - 5) * 0.5
	for t in tiles:
		c.draw_card_head(Rect2(left, y, w, w * 1.23), t, mark_jing and c.game.rules.is_jing(t))
		left += step


static func target(c: TableDraw) -> String:
	var cfg: RuleSet = c.game.rules.config
	var shape := "凑齐 %d 组牌" % cfg.win_groups
	if cfg.win_pairs > 0:
		if cfg.allow_mixed_pairs:
			shape += " ＋ " + ("2 张收尾" if cfg.win_pairs == 1 else "%d 组收尾牌" % cfg.win_pairs)
		else:
			shape += " ＋ %d 个对子" % cfg.win_pairs
	var dealer: String = c._qty_text(cfg.dealer_min_hu)
	var player: String = c._qty_text(cfg.player_min_hu)
	if dealer == player:
		return shape + "，满 %s 就能胡" % dealer
	return shape + "，庄家至少 %s，闲家至少 %s" % [dealer, player]


static func _win(c: TableDraw) -> void:
	var cfg: RuleSet = c.game.rules.config
	c.txt_c(target(c), 640, 203, 31, RED, c.BRUSH)
	var examples := [["句", [0, 1, 2], "同一句的三个字"], ["克", [4, 4, 4], "三张相同的字"]]
	if cfg.allow_gang:
		examples.append([c._gang_name(), [17, 17, 17, 17], "四张相同的字"])
	if cfg.win_pairs > 0:
		examples.append(["收尾", [21, 21], "对子或同句两个不同字" if cfg.allow_mixed_pairs else "两张相同的字"])
	_felt(c, Rect2(130, 238, 1020, 224))
	var step := 1000.0 / examples.size()
	for i in examples.size():
		var x := 140 + (i + 0.5) * step
		var example: Array = examples[i]
		if i > 0:
			c.draw_line(Vector2(x - step / 2, 274), Vector2(x - step / 2, 426), c.TRIM)
		c.txt_c(example[0], x, 295, 34, c.C_GOLD, c.BRUSH)
		if example[0] == "收尾" and cfg.allow_mixed_pairs:
			_tiles(c, example[1], x - 66, 321, 44)
			c.txt_c("或", x, 355, 18, c.C_CREAM)
			_tiles(c, [21, 23], x + 66, 321, 44)
		else:
			_tiles(c, example[1], x, 317, 50)
		c.txt_c(example[2], x, 427, 21, c.C_CREAM)
	var groups: String = "句、克" + ("、" + c._gang_name() if cfg.allow_gang else "")
	c.txt_c(groups + "各算一组，可以任意搭配。", 640, 517, 23, INK)
	var tip := "自己摸到最后一张叫自摸，用别人打出的牌胡叫接胡。"
	if cfg.flip_jing:
		tip = "接胡时，别人打出的牌只能补克%s，不能补句。%s" % ["或收尾" if cfg.win_pairs else "", "句子要自己摸齐。" if not cfg.allow_chi else ""]
	c.txt_c(tip, 640, 558, 21, MUTED)


static func opening(cfg: RuleSet) -> String:
	var n := cfg.win_tile_count()
	return "庄家 %d 张先出，两位闲家各 %d 张。" % [n, n - 1]


static func _play(c: TableDraw) -> void:
	var cfg: RuleSet = c.game.rules.config
	var gang: String = c._gang_name()
	var order := PackedStringArray(["胡"])
	var rows := [["开局", opening(cfg), "之后轮流摸一张、打一张，每桌 %d 局。" % cfg.games_per_room]]
	var actions := []
	if cfg.allow_chi:
		actions.append("只可吃上家的牌。" if cfg.chi_only_previous else "可吃任一家打出的牌。")
	if cfg.allow_peng:
		actions.append("两张同字，可碰任一家打出的第三张。")
	if not actions.is_empty():
		var label := ("吃" if cfg.allow_chi else "") + ("碰" if cfg.allow_peng else "")
		var note := label + "后打一张。"
		if cfg.allow_gang and cfg.allow_peng and not cfg.allow_added_gang:
			note += "碰过的牌不能补%s。" % gang
		rows.append([label, actions[0], actions[1] if actions.size() > 1 else note])
	if cfg.allow_gang:
		order.append(gang)
		rows.append([gang, "接第四张叫明%s，自己凑齐四张叫暗%s。" % [gang, gang],
			("碰后可补%s。" % gang if cfg.allow_added_gang and cfg.allow_peng else "") + "%s后补摸一张，牌堆空时不能%s。" % [gang, gang]])
	if cfg.allow_peng:
		order.append("碰")
	if cfg.allow_chi:
		order.append("吃")
	rows.append(["要牌", "优先顺序  " + " ＞ ".join(order) + ("。本桌不吃。" if not cfg.allow_chi else "。吃碰后打一张。"),
		"同级按座位编号先后，点「过」可放弃。"])
	for i in rows.size():
		var y := 186 + i * 88
		c.draw_coin(Vector2(175, y + 7), 30, rows[i][0], Color("823226"), true)
		c.txt(rows[i][1], 226, y, 20, INK)
		c.txt(rows[i][2], 226, y + 31, 19, MUTED)
	c.txt("出牌限时 %d 秒，响应限时 %d 秒，超时自动处理。" % [SdrGame.TURN_TIME, SdrGame.CLAIM_TIME], 143, 553, 19, RED)
	_felt(c, Rect2(678, 165, 461, 398))
	c.txt_c("拖过虚线松手出牌", 908, 215, 25, c.C_GOLD, c.BRUSH)
	c.txt_c("也可点选一张，再点一次打出", 908, 251, 20, c.C_CREAM)
	c.draw_dashed_line(Vector2(710, 311), Vector2(1106, 311), c.C_GOLD, 2, 9)
	_tiles(c, [0, 1, 2], 819, 371, 50)
	c.draw_long_card(Vector2(990, 382), Vector2(55, 86), -0.08, 22, 0.5, true, true)
	c._draw_curve_arrow(Vector2(987, 331), Vector2(987, 270), c.C_GOLD)
	c.txt_c("新摸的牌左上角有红点", 908, 473, 19, c.C_GOLD)
	c.txt_c("虚线下可拖动理牌，同字或同句放一列", 908, 510, 20, c.C_CREAM)
	c.txt_c("每列最多 4 张，等牌时也能整理", 908, 539, 19, c.C_CREAM)


static func _score(c: TableDraw) -> void:
	var cfg: RuleSet = c.game.rules.config
	var rows := [["普通句", cfg.exposed_sequence_hu, cfg.sequence_hu],
		["普通克", cfg.exposed_triplet_hu, cfg.concealed_triplet_hu]]
	if cfg.flip_jing:
		rows.append(["三大、三人", 4, 4])
	if cfg.allow_gang:
		rows.append(["普通" + c._gang_name(), cfg.exposed_gang_hu if cfg.flip_jing else cfg.gang_hu, cfg.gang_hu])
	c.txt("牌组计分", 156, 202, 32, RED, c.BRUSH)
	c.txt_r("1 根 = 4 胡", 620, 199, 22, MUTED)
	c.draw_line(Vector2(655, 181), Vector2(655, 550), LINE)
	for i in 3:
		c.txt_c(["牌组", "明", "暗"][i], 230 + i * 166, 260, 23, MUTED)
	for i in rows.size():
		var y := 278 + i * 52
		c.draw_line(Vector2(153, y), Vector2(622, y), LINE)
		c.txt_c(rows[i][0], 230, y + 35, 22, INK)
		for j in [1, 2]:
			c.txt_c(c._qty_text(rows[i][j]), 230 + j * 166, y + 35, 22, INK)
	c.txt("碰出的克算明克，自己凑齐或接胡补成算暗克。", 156, 516, 19, MUTED)
	if cfg.win_pairs > 0:
		c.txt("收尾牌没有基础分，带分的字仍按张算。", 156, 550, 19, MUTED)
	c.txt("翻精与加分" if cfg.flip_jing else "计分牌字", 697, 202, 32, RED, c.BRUSH)
	if cfg.flip_jing:
		var jing: int = c.game.rules.jing_tile if c.screen == "table" else -1
		var shown := jing if jing >= 0 else 4
		var bonus := cfg.concealed_jing_hu
		_felt(c, Rect2(697, 233, 435, 115))
		_tiles(c, [shown, shown, shown], 798, 259, 50)
		c.txt_c(("本局精字" if jing >= 0 else "例如翻到") + "「%s」" % Rules.char_of(shown), 1002, 284, 22, c.C_CREAM)
		c.txt_c("三张共 %s" % c._qty_text(3 * (bonus + (4 if shown == 0 else 0))), 1002, 320, 23, c.C_GOLD)
		c.txt("每局翻一个字，只有这个字是精。", 697, 396, 21, INK)
		c.txt("每张「上」计 %s，每张精计 %s。" % [c._qty_text(4), c._qty_text(bonus)], 697, 432, 21, INK)
		c.txt("翻到「上」时，每张合计 %s。" % c._qty_text(4 + bonus), 697, 468, 21, INK)
		c.txt("「上」和精只按张算，不再加牌组分。", 697, 535, 20, RED)
	elif not cfg.jing_rounds.is_empty():
		c.txt("精牌每张另计分，可与牌组分相加。", 697, 265, 21, INK)
		c.txt("明牌 %s，暗牌 %s。" % [c._qty_text(cfg.exposed_jing_hu), c._qty_text(cfg.concealed_jing_hu)], 697, 311, 21, INK)
		c.txt("在「认牌速查」查看标有「精」的牌。", 697, 382, 20, MUTED)
	else:
		c.txt("只有荤轮的牌组才计分。", 697, 265, 21, INK)
		c.txt("在「认牌速查」查看标有「荤」的牌。", 697, 311, 20, MUTED)


static func _cards(c: TableDraw) -> void:
	var cfg: RuleSet = c.game.rules.config
	c.txt_c("共 %d 张，%d 个字各 %d 张。下列每组三个字为一句。" % [c._full_deck(), Rules.CHARS.length(), cfg.copies_per_tile], 640, 199, 24, INK)
	_felt(c, Rect2(130, 233, 1020, 328))
	for i in Rules.ROUNDS:
		var x := 265 + (i % 4) * 250
		var y := 263 + (i / 4) * 150
		var t := i * 3
		var label: String = Rules.ROUND_NAMES[i]
		var mark := ""
		if cfg.flip_jing:
			var jing: int = c.game.rules.jing_tile
			if c.screen == "table" and jing >= 0 and Rules.round_of(jing) == i:
				mark = "「%s」为精" % Rules.char_of(jing)
		elif i in cfg.jing_rounds:
			mark = "精"
		elif cfg.jing_rounds.is_empty() and i in cfg.scoring_rounds:
			mark = "荤"
		_tiles(c, [t, t + 1, t + 2], x, y, 58, not mark.is_empty() and mark != "荤")
		c.txt_c(label if mark.is_empty() else label + " · " + mark, x, y + 110, 22, c.C_GOLD if mark else c.C_CREAM)
