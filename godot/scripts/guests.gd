extends RefCounted
## Stable IDs in strategy.Level order, also used by the online room protocol.
const NAMES := ["小满", "砚书", "未央", "凌锋", "红绡", "松隐"]
const Portraits := preload("res://scripts/portraits.gd")
const STYLES := ["入门", "精算", "陪练", "强攻", "抢胡", "攻守"]
# 高手标签固定配色，入座状态由整张卡片的金边和文字表示。
const EXPERT_COLORS := {"强攻": Color("aa382d"), "抢胡": Color("8c407d"), "攻守": Color("305e9a")}
const LINES := [
	"我带了桂花糕，趁热吃呀！",
	"说好一壶茶，怎么又多算了两文？",
	"你慢慢说，我听着呢。",
	"走，咱俩比比谁先到桥头！",
	"赢了我，今晚的酒钱就算我的。",
	"嘘，听听外头的雨。",
]


static func face(id: int) -> int:
	return Portraits.PLAYER_COUNT + id


static func card(i: int) -> Rect2:
	return Rect2(170 + i % 2 * 478, 164 + floori(i / 2.0) * 144, 462, 130)


static func draw(c, slot: int, current: int, online: bool) -> void:
	c._hot.clear()
	c.draw_rect(Rect2(0, 0, 1280, 720), Color("03161bd9"))
	c.rrect(Rect2(138, 64, 1004, 592), Color("0b2928"), 24, Color("caab71"), 2)
	c.txt("请牌友入座", 177, 130, 38, c.C_GOLD, c.BRUSH)
	c.txt("好友桌  ·  两人开局时补位" if online else ("上家  ·  左席" if slot == 2 else "下家  ·  右席"), 410, 125, 20, c.C_CREAM)
	c._online_button(Rect2(988, 91, 118, 46), "返回", c._close_guests)
	for i in NAMES.size():
		var r := card(i)
		var p := r.position
		var selected := i == current
		var enabled: bool = online or c._can_invite(i)
		var gold := Color("ffdc92") if selected else Color("debc83")
		c.rrect(r, Color("24594b") if selected else Color("123936"), 15, gold if selected else Color("386058"), 2 if selected else 1)
		c._portraits.draw(c, 1, p + Vector2(66, 65), 47, 0, 0, 1, face(i))
		c.txt(NAMES[i], p.x + 133, p.y + 49, 31, c.C_CREAM, c.BRUSH)
		var expert := EXPERT_COLORS.has(STYLES[i])
		var fill: Color = EXPERT_COLORS.get(STYLES[i], Color("25534d"))
		c.rrect(Rect2(p + Vector2(211, 22), Vector2(61, 32)), fill, 7, Color("ebc787") if expert else Color.TRANSPARENT, 1)
		c.txt_c(STYLES[i], p.x + 241, p.y + 45, 18, Color("fff4d6") if expert else gold)
		if selected:
			c.txt_r("已入座", p.x + 438, p.y + 45, 17, gold)
		c.txt(LINES[i], p.x + 133, p.y + 94, 18, Color("d4e2d5"))
		if not enabled:
			c.rrect(r, Color("081b1a99"), 15)
		c._add_hot(r, c._invite.bind(i))
	var hint := "点头像选择补位牌友，第三位好友入座后由真人出战" if online else "点选即入座，选中另一席的牌友可交换座位"
	if not online and not c._guest_error.is_empty():
		hint = c._guest_error
	c.txt_c(hint, 640, 624, 18, Color("b2cfc0"))
