extends RefCounted
## 只读本家手牌和公开信息。每次牌局事件后丢弃缓存，悬停同字牌复用同一份试算。

var _waits := {}
var _shape: Variant
var _checked := false
var _response: Variant
var _claims := {}


func reset() -> void:
	_waits.clear()
	_checked = false
	_response = null
	_claims.clear()


func shape(game: SdrGame) -> Variant:
	if not _checked:
		_shape = game.rules.find_wins(game.hands[Rules.ME], game.melds[Rules.ME], 0)
		_checked = true
	return _shape


func claims(game: SdrGame) -> Dictionary:
	var pending = game.pending_claim
	if pending == null:
		return {}
	if is_same(pending, _response):
		return _claims
	_response = pending
	_claims = {}
	var hand: Array = game.hands[Rules.ME]
	var melds: Array = game.melds[Rules.ME]
	var before: float = game.rules.analyze(hand, melds).hu
	# 只预览本次实际提供的动作（引擎可能因其他玩家已响应而过滤部分选项）。
	for action in game.engine.claim_actions(Rules.ME, pending.tile, pending.from):
		if action.type not in pending.options or action.type not in ["peng", "chi"]:
			continue
		var left := hand.duplicate()
		for t in action.pair:
			left.erase(t)
		var after: float = game.rules.analyze(left, melds + [Rules.meld_from_action(action)]).hu
		_claims[action.type] = {"pair": action.pair, "hu": after, "delta": after - before}
	return _claims


## discard 为 -1 时查看现有待牌。拟打出的牌从暗手移入弃牌，未见数不变。
func waits(game: SdrGame, discard := -1) -> Dictionary:
	if _waits.has(discard):
		return _waits[discard]
	var hand: Array = game.hands[Rules.ME].duplicate()
	var melds: Array = game.melds[Rules.ME]
	if discard >= 0:
		hand.erase(discard)
	var out := {"live": [], "short": [], "spent": []}
	_waits[discard] = out
	if hand.size() + melds.size() * 3 + 1 != game.rules.config.win_tile_count():
		return out
	var unseen := game.unseen_counts()
	var threshold := game.threshold(Rules.ME)
	for t in Rules.CHARS.length():
		# 零门槛求完整拆法，避免把局部最优胡息当作能胡。
		var win = game.rules.find_wins(hand + [t], melds, 0)
		if win == null:
			continue
		var item := {"tile": t, "hu": win.hu, "count": unseen[t]}
		if unseen[t] <= 0:
			out.spent.append(item)
		elif win.hu < threshold:
			out.short.append(item)
		else:
			out.live.append(item)
	return out
