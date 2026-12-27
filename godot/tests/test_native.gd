extends SceneTree
## Run after engine/install.sh. Compare each decision and event against the reference engine.
const Reference := preload("res://scripts/round_engine.gd")
const Native := preload("res://scripts/native_round.gd")
const AI := preload("res://scripts/strategy.gd")
var decisions := 0
var steps := 0
var coverage := {}


func _initialize() -> void:
	seed(314159)
	var custom := Rules.new()
	custom.config.dealer_min_hu += 1
	var fallback := Native.new(custom)
	if not fallback.start() or fallback.backend != null:
		quit(1)
		return
	for preset in [Rules.DEFAULT, preload("res://rulesets/classic.tres"), preload("res://rulesets/legacy.tres")]:
		var rules := Rules.new(preset)
		for i in 24:
			if not _compare(rules, i):
				printerr("Mismatch ", preset.resource_path, " game ", i, " step ", steps)
				quit(1)
				return
	print("PASS 72 games, ", steps, " steps, ", decisions, " decisions ", coverage)
	quit()


func _compare(rules: Rules, i: int) -> bool:
	var ref := Reference.new(rules)
	var native := Native.new(rules)
	var ai := AI.new(rules)
	ref.start()
	if not native.start(ref.wall_tiles) or native.backend == null:
		printerr("Build native backend with engine/install.sh first")
		return false
	if rules.config.flip_jing and (ref.rules.jing_tile != ref.wall_tiles[0] or native.rules.jing_tile != ref.rules.jing_tile):
		return false
	while ref.result == null:
		var actions := []
		for seat in ref.actors():
			decisions += 1
			var view := ref.decision_for(seat)
			if view != native.decision_for(seat):
				return false
			var idx := randi_range(0, view.actions.size() - 1)
			if i < 8:
				var v2 := i % 2 == 0
				idx = native.backend.decide(seat, v2)
				if idx < 0 or view.actions[idx] != ai.decide(view, AI.Level.V2 if v2 else AI.Level.V1):
					return false
			actions.push_front(view.actions[idx])
		if actions.size() == 2 and not native.step([actions[0], actions[0]]).is_empty():
			return false
		var event := ref.step(actions)
		steps += 1
		var key: String = event.get("mode", event.kind)
		coverage[key] = coverage.get(key, 0) + 1
		if event.is_empty() or event != native.step(actions) or not native.has_native_state() \
				or ref.phase != native.phase \
				or ref.current_seat != native.current_seat or ref.hands != native.hands \
				or ref.melds != native.melds or ref.river != native.river or ref.river_seats != native.river_seats \
				or ref.wall_tiles != native.wall_tiles or ref.result != native.result:
			return false
	return true
