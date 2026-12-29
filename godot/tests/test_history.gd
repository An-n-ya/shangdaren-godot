extends SceneTree

const Profile := preload("res://scripts/player_profile.gd")
const Room := preload("res://scripts/room.gd")


func _initialize() -> void:
	var path := "user://history-test-%d.dat" % OS.get_process_id()
	var dir := path + ".history/"
	var old := []
	for i in 202:
		old.append({"time": str(i), "detail": "我自摸", "outcome": "胜", "delta": 1.5,
			"snapshot": PackedByteArray([i])})
	var raw := var_to_bytes(old)
	var legacy := FileAccess.open(path, FileAccess.WRITE)
	legacy.store_var({"nickname": "阿云", "avatar": 3, "photo": PackedByteArray(),
		"history_size": raw.size(), "history": raw.compress(FileAccess.COMPRESSION_ZSTD)})
	legacy.close()
	var player := Profile.new(path)
	assert(player.readable and player.points == 303 and player.history.count == 202)
	assert(player.history._cache.is_empty())
	for i in range(201, -1, -1):
		assert(player.history.at(i) == old[i])
		assert(player.history._cache.size() <= 2)
	var head := FileAccess.get_file_as_bytes(dir + "head")
	assert(player.edit("明月", 5, PackedByteArray()))
	assert(FileAccess.get_file_as_bytes(dir + "head") == head)
	# 将一个冷块临时移走，验证启动、跨块翻页和追加不会依赖它。
	assert(DirAccess.rename_absolute(dir + "0", dir + "offline") == OK)
	player = Profile.new(path)
	assert(player.readable and player.history._cache.is_empty() and player.nickname == "明月")
	for i in [201, 200, 199, 198, 197]:
		assert(player.history.at(i) == old[i])
	assert(player.history.at(0).is_empty())
	var loss := {"draw": false, "fan": -2.5, "winner_seat": 1, "self_draw": false}
	for i in 97:
		assert(player.record(loss, Room.NAMES))
	assert(player.history.count == 299 and not FileAccess.file_exists(dir + "0"))
	# 第 300 局整块写完、head 提交失败，必须仍以 299 局为准。
	assert(DirAccess.make_dir_absolute(dir + "head.tmp") == OK)
	assert(not player.record(loss, Room.NAMES))
	assert(player.history.count == 299 and player.history.at(298).delta == -2.5)
	assert(DirAccess.remove_absolute(dir + "head.tmp") == OK)
	player = Profile.new(path)
	assert(player.history.count == 299 and player.points == 60.5)
	assert(player.record({"draw": true}, Room.NAMES))
	assert(player.record(loss, Room.NAMES))
	assert(DirAccess.rename_absolute(dir + "offline", dir + "0") == OK)
	player = Profile.new(path)
	assert(player.history.count == 301 and player.wins == 202 and player.draws == 1 and player.points == 58)
	assert(player.history.at(0) == old[0] and player.history.at(299).outcome == "流")
	assert(player.history.at(300).delta == -2.5 and player.history.at(301).is_empty())
	for name in ["head", "0", "1", "2"]:
		DirAccess.remove_absolute(dir + name)
	DirAccess.remove_absolute(dir)
	DirAccess.remove_absolute(path)
	print("301 局分块迁移、按需加载、跨块翻页、增量写入及中断恢复通过")
	quit()
