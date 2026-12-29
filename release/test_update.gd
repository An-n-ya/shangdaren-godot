extends SceneTree

func _initialize() -> void:
	var boot = load("res://boot.gd").new()
	DirAccess.make_dir_recursive_absolute(boot.ROOT)
	var dir := DirAccess.open(boot.ROOT)
	boot.directory = dir
	for i in [1, 2]:
		var raw := FileAccess.get_file_as_string("res://%d.json" % i)
		assert(boot._verify(raw.replace("shangdaren", "tampered")).is_empty())
		var data: Dictionary = boot._verify(raw)
		assert(data.revision == i)
		var name: String = data.sdr.hash + ".sdr"
		assert(dir.copy("res://" + name, boot.ROOT + name) == OK)
		assert(dir.copy("res://%d.json" % i, boot.ROOT + "pending") == OK)
		assert(boot._activate())
		assert(Engine.get_meta("family_update") == boot.ROOT + name)
		if i == 1:
			assert(dir.rename("trial", "stable") == OK)
	# 第二次试运行中断，重启只使用上一版。
	assert(not boot._activate() and boot.highest == 2)
	var first: String = boot._read("stable").sdr.hash + ".sdr"
	assert(Engine.get_meta("family_update") == boot.ROOT + first)
	boot._cleanup()
	assert(dir.get_files().size() == 3)
	var file := FileAccess.open(boot.ROOT + first, FileAccess.WRITE)
	file.store_buffer(PackedByteArray([1, 2, 3]))
	file.close()
	Engine.remove_meta("family_update")
	assert(not boot._activate() and not Engine.has_meta("family_update"))
	for name in dir.get_files():
		dir.remove(name)
	boot.free()
	print("PASS update verification, trial recovery and corruption fallback")
	quit()
