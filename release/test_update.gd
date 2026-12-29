extends SceneTree

class OfflineBoot extends "res://boot.gd":
	func _ready() -> void:
		pass


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var boot := OfflineBoot.new()
	root.add_child(boot)
	var status = load("res://update_status.gd").new()
	var activated := []
	assert("内置" in status.version_label())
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
		assert(dir.copy("res://%d.json" % i, boot.ROOT + "pending.tmp") == OK)
		if i == 2:
			await create_timer(1.6).timeout
			assert(status.current == 1 and status.pending == 0)
		assert(dir.rename("pending.tmp", "pending") == OK)
		if i == 2:
			await create_timer(1.6).timeout
			assert(status.current == 1 and status.pending == 2)
			assert(status.version_label().ends_with("1"))
		assert(boot._activate())
		assert(Engine.get_meta("family_update") == boot.ROOT + name)
		if i == 1:
			status.watch(boot, activated.append)
			assert(status.confirming and activated.is_empty())
			await create_timer(2.0).timeout
			assert(dir.rename("trial", "stable") == OK)
			await create_timer(0.1).timeout
			assert(not status.confirming and status.current == 1 and activated == [1])
	# 第二次试运行中断，重启只使用上一版。
	assert(not boot._activate() and boot.highest == 2)
	var recovered = load("res://update_status.gd").new()
	recovered.watch(boot, activated.append)
	await create_timer(2.1).timeout
	assert(recovered.current == 1 and recovered.pending == 0 and activated == [1])
	print("PASS committed revision, staged-only notice and interrupted trial")
	var first: String = boot._read("stable").sdr.hash + ".sdr"
	assert(Engine.get_meta("family_update") == boot.ROOT + first)
	boot._cleanup()
	assert(dir.get_files().size() == 3)
	var file := FileAccess.open(boot.ROOT + first, FileAccess.WRITE)
	file.store_buffer(PackedByteArray([1, 2, 3]))
	file.close()
	Engine.remove_meta("family_update")
	assert(not boot._activate() and not Engine.has_meta("family_update"))
	var fallback = load("res://update_status.gd").new()
	fallback.watch(boot, activated.append)
	await create_timer(2.1).timeout
	assert(not fallback.confirming and fallback.current == 0 and activated == [1])
	for name in dir.get_files():
		dir.remove(name)
	boot.free()
	print("PASS update verification, trial recovery and corruption fallback")
	quit()
