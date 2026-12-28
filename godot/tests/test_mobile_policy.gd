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
	var policy = game.policy
	var args := OS.get_cmdline_user_args()
	if not args.is_empty():
		var candidate: PackedByteArray = policy._read(args[0])
		policy._use(candidate, false)
		_check(policy.version == 4, "SDR4 ranker loaded")
	_check(policy.available(), "native policy loaded")
	if not policy.available():
		game.free()
		quit(1)
		return
	var invalid: PackedByteArray = policy.data.duplicate()
	invalid[32] ^= 1
	var path := "user://invalid-test-%d.sdr" % OS.get_process_id()
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_buffer(invalid)
	f.close()
	var version: int = policy.version
	_check(not policy.replace(path) and policy.version == version, "corrupt weight rejected without changing policy")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	var legacy := SdrGame.new(preload("res://rulesets/legacy.tres"))
	_check(not legacy.policy.available(), "different rules rejected")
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
	game.free()
	quit(int(failures > 0))
