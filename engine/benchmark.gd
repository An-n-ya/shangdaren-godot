extends SceneTree
## Reference run for benchmark.py, reading only the initial decks.
const Reference := preload("res://scripts/round_engine.gd")
const Strategy := preload("res://scripts/strategy.gd")


func _initialize() -> void:
	var engine := Reference.new(Rules.new())
	var ai := Strategy.new(engine.rules)
	var file := FileAccess.open(OS.get_cmdline_user_args()[0], FileAccess.READ)
	var counts := [0, 0, 0, 0, 0]
	while file.get_position() < file.get_length():
		if not engine.start(Array(PackedInt32Array(JSON.parse_string(file.get_line())))):
			quit(1)
			return
		while engine.result == null:
			var actions := []
			for seat in engine.actors():
				var view := engine.decision_for(seat)
				counts[0] += int(view.actions.size() > 1)
				actions.append(ai.decide(view, Strategy.Level.V2))
			if engine.step(actions).is_empty():
				quit(1)
				return
		counts[engine.result.winner_seat + 1 if not engine.result.draw else 4] += 1
	print("STATS ", counts)
	quit()
