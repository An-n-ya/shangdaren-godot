extends SceneTree
## Run after engine/install.sh. Never overwrite a user's imported model.
var failures := 0


func _check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL ", label)
	else:
		print("PASS ", label)


func _initialize() -> void:
	seed(20261227)
	var game := SdrGame.new()
	_check(game.engine.guest_error().is_empty(), "family roster available")
	var policy = game.policy
	_check(policy.available(), "SDR1 native policy loaded")
	if not policy.available():
		game.free()
		quit(1)
		return
	var invalid: PackedByteArray = policy.data.duplicate()
	invalid[100] ^= 1
	var path := "user://invalid-test-%d.sdr" % OS.get_process_id()
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_buffer(invalid)
	f.close()
	var version: int = policy.version
	_check(not policy.replace(path) and policy.version == version, "corrupt weight rejected without changing policy")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	var legacy := SdrGame.new(preload("res://rulesets/legacy.tres"))
	_check(not legacy.policy.available(), "different rules rejected")
	_check(legacy.engine.guest_error().contains("规则"), "incompatible rules diagnosed")
	legacy.free()
	var ok := true
	var decisions := 0
	var different := 0
	game.ai_level = SdrGame.Strategy.Level.V3
	for i in 20:
		game.engine.start()
		policy.attach(game.engine)
		for j in 500:
			if game.engine.result != null:
				break
			var actions := []
			for seat in game.engine.actors():
				var a := game._ai_action(seat)
				var options := game.engine.legal_actions(seat)
				ok = ok and a in options
				if options.size() > 1:
					decisions += 1
					var v2 := game.strategy_action(seat, SdrGame.Strategy.Level.V2)
					different += int(v2 != a)
					if decisions == 1:
						policy.failed = true
						_check(game._ai_action(seat) == v2, "V3 falls back to V2")
						policy.failed = false
				actions.append(a)
			if game.engine.step(actions).is_empty():
				ok = false
				break
		ok = ok and game.engine.result != null and game.engine.has_native_state() and policy.available()
	_check(ok and different > 0, "20 games, %d decisions, %d different from V2" % [decisions, different])
	var differences := [0, 0, 0]
	game.seat_levels = [0, 4, 5]
	for i in 12:
		game.engine.start()
		for j in 500:
			if game.engine.result != null:
				break
			var moves := []
			for seat in game.engine.actors():
				var options := game.engine.legal_actions(seat)
				var choices := []
				for id in [3, 4, 5]:
					var idx: int = game.engine.backend.guest_move(seat, id)
					if idx < 0 or idx >= options.size():
						_check(false, "invalid guest move")
						game.free()
						quit(1)
						return
					choices.append(options[idx])
				if seat != 0 and game._ai_action(seat) != choices[seat]:
					failures += 1
				for k in 3:
					differences[k] += int(choices[k] != choices[(k+1)%3])
				moves.append(choices[seat])
			game.engine.step(moves)
		_check(game.engine.result != null and game.engine.has_native_state(), "trained table %d" % i)
	_check(differences.min() > 0, "distinct V4 / V6 Race / V6 Balance decisions %s" % str(differences))
	game.free()
	quit(int(failures > 0))
