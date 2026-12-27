extends SceneTree
## Replay CLI traces without requiring a GDExtension build.
const EngineRef := preload("res://scripts/round_engine.gd")
const AI := preload("res://scripts/strategy.gd")
const KINDS := ["pass", "chi", "peng", "open", "hu", "self", "concealed", "added", "discard"]


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var f := FileAccess.open(args[0], FileAccess.READ)
	var rules := Rules.new(load("res://rulesets/%s.tres" % args[1]))
	var ai := AI.new(rules)
	var e := EngineRef.new(rules)
	var games := 0
	var choices := 0
	while f.get_position() < f.get_length():
		if not e.start(Array(PackedInt32Array(JSON.parse_string(f.get_line())))):
			quit(1)
			return
		while e.result == null:
			var actions := []
			for seat in e.actors():
				var v := e.decision_for(seat)
				var row: Array = JSON.parse_string(f.get_line())
				var codes := PackedInt32Array()
				for a in v.actions:
					codes.append(KINDS.find(a.get("mode", a.type)) * 24 + a.get("tile", 0))
				var counts := PackedInt32Array()
				counts.resize(24)
				for t in v.hand:
					counts[t] += 1
				var action: Dictionary = v.actions[int(row[0])]
				if codes != PackedInt32Array(row[1]) or counts != PackedInt32Array(row[2]) \
						or PackedInt32Array(v.unseen) != PackedInt32Array(row[3]) \
						or (args[2] != "random" and action != ai.decide(v, AI.Level.V2 if args[2] == "v2" else AI.Level.V1)):
					printerr("Mismatch at game ", games, " seat ", seat, " byte ", f.get_position())
					quit(1)
					return
				actions.append(action)
				choices += int(codes.size() > 1)
			if e.step(actions).is_empty():
				quit(1)
				return
		var result: Array = JSON.parse_string(f.get_line())
		if int(result[0]) != e.result.winner_seat or result[1] != e.result.hu * 2 or result[2] != e.result.self_draw:
			quit(1)
			return
		games += 1
	print("PASS ", games, " games ", choices, " decisions")
	quit(int(games == 0))
