extends Node
## APK 启动入口。挂载前不能 preload 游戏脚本或场景。
const ROOT := "user://updates-v1/"
const BASE := "https://paradise-lost-1301848969.cos.ap-nanjing.myqcloud.com/shangdaren/v1/"
const LIMIT := {"pck": 160 * 1024 * 1024, "sdr": 219026}

var directory: DirAccess
# 1.7 includes all changes through the last 1.6 release. Do not mount older scripts on upgrade.
const BUNDLED_REVISION := 1798548887
var highest := 0
var _checking := false


func _ready() -> void:
	var trial := false
	if OS.has_feature("android"):
		DirAccess.make_dir_recursive_absolute(ROOT)
		directory = DirAccess.open(ROOT)
		if directory:
			trial = _activate()
	var scene := load("res://scenes/Main.tscn") as PackedScene
	if not scene or not scene.can_instantiate():
		_failed()
		return
	var table := scene.instantiate()
	add_child(table)
	if not table or not table.get_meta("table_ready", false):
		_failed()
		return
	if directory:
		# 首帧及初始化均成功才替换稳定版。中途退出留下 trial，下一次跳过。
		await get_tree().create_timer(2.0).timeout
		if trial and directory.rename("trial", "stable") != OK:
			return
		_cleanup()
		_check()


func _failed() -> void:
	push_error("Table initialization failed")
	get_tree().quit(1)


func _verify(raw: String) -> Dictionary:
	var envelope = JSON.parse_string(raw)
	if not envelope is Dictionary or not envelope.get("payload") is String or not envelope.get("signature") is String:
		return {}
	var key := CryptoKey.new()
	if key.load_from_string(FileAccess.get_file_as_string("res://update.pub"), true) != OK:
		return {}
	var payload: String = envelope.payload
	if not Crypto.new().verify(HashingContext.HASH_SHA256, payload.sha256_buffer(),
			Marshalls.base64_to_raw(envelope.signature), key):
		return {}
	var data = JSON.parse_string(payload)
	if not data is Dictionary or data.get("channel") != "shangdaren/v1" or int(data.get("revision", 0)) <= 0:
		return {}
	for ext in LIMIT:
		if not data.has(ext):
			continue
		var item = data[ext]
		if not item is Dictionary or not item.get("hash") is String or item.hash.length() != 64 \
				or not item.hash.is_valid_hex_number() or int(item.get("size", 0)) <= 0 or item.size > LIMIT[ext]:
			return {}
	return data


func _read(name: String) -> Dictionary:
	if not directory.file_exists(name):
		return {}
	return _verify(FileAccess.get_file_as_string(ROOT + name))


func _valid(path: String, item: Dictionary) -> bool:
	var file := FileAccess.open(path, FileAccess.READ)
	if not file or file.get_length() != int(item.size):
		return false
	file.close()
	return FileAccess.get_sha256(path) == item.hash


func _activate() -> bool:
	# A trial left over from an interrupted launch is quarantined by revision.
	highest = int(_read("trial").get("revision", 0))
	if OS.has_feature("android"):
		highest = maxi(highest, BUNDLED_REVISION)
	for name in ["pending", "stable"]:
		var data := _read(name)
		if data.is_empty():
			continue
		if OS.has_feature("android") and int(data.revision) <= BUNDLED_REVISION:
			directory.remove(name)
			continue
		highest = maxi(highest, int(data.revision))
		var trial: bool = name == "pending"
		if trial and directory.rename("pending", "trial") != OK:
			continue
		if data.has("sdr") and not _valid(ROOT + data.sdr.hash + ".sdr", data.sdr):
			continue
		if data.has("pck"):
			var path: String = ROOT + data.pck.hash + ".pck"
			if not _valid(path, data.pck) or not ProjectSettings.load_resource_pack(path, true):
				continue
		if data.has("sdr"):
			Engine.set_meta("family_update", ROOT + data.sdr.hash + ".sdr")
		print("SDR active ", int(data.revision))
		return trial
	return false


func _cleanup() -> void:
	var stable := _read("stable")
	for name in directory.get_files():
		var ext := name.get_extension()
		if LIMIT.has(ext) and name.get_basename() != stable.get(ext, {}).get("hash", ""):
			directory.remove(name)


func _download(name: String, limit: int, destination := "", span := "") -> PackedByteArray:
	var http := HTTPRequest.new()
	add_child(http)
	http.use_threads = true
	http.timeout = 10 if destination.is_empty() else 300
	http.body_size_limit = limit
	http.download_file = destination
	http.accept_gzip = false
	http.max_redirects = 0
	var result := PackedByteArray()
	var headers := PackedStringArray()
	if not span.is_empty():
		headers.append("Range: bytes=" + span)
	if http.request(BASE + name, headers) == OK:
		var response: Array = await http.request_completed
		if response[0] == HTTPRequest.RESULT_SUCCESS and response[1] == (200 if span.is_empty() else 206):
			result = response[3] if destination.is_empty() else PackedByteArray([1])
	http.queue_free()
	return result


func _check() -> void:
	if _checking or not directory:
		return
	_checking = true
	await _run_check()
	_checking = false


func _run_check() -> void:
	var raw := (await _download("latest.json", 16384)).get_string_from_utf8()
	if raw.is_empty():
		return
	var data := _verify(raw)
	if int(data.get("revision", 0)) <= highest:
		return
	for ext in LIMIT:
		if not data.has(ext):
			continue
		var item: Dictionary = data[ext]
		var name: String = item.hash + "." + ext
		if directory.file_exists(name) and await _worker(_valid.bind(ROOT + name, item)):
			continue
		if ext == "pck" and data.has("index") and await _delta(name, item, data.index):
			continue
		if not await _full(name, item):
			return
	var file := FileAccess.open(ROOT + "pending.tmp", FileAccess.WRITE)
	if file and file.store_string(raw):
		file.close()
		if directory.rename("pending.tmp", "pending") == OK:
			print("SDR staged ", int(data.revision))


# 复制、散列与回填在工作线程完成。只有最后验签清单中的整包散列匹配才提交。
const PART := ROOT + "download.tmp"
const RANGE_FILE := ROOT + "range.tmp"


func _worker(job: Callable) -> bool:
	var result := [false]
	var task := WorkerThreadPool.add_task(func(): result[0] = job.call())
	while not WorkerThreadPool.is_task_completed(task):
		await get_tree().process_frame
	WorkerThreadPool.wait_for_task_completion(task)
	return result[0]


func _commit(name: String, item: Dictionary) -> bool:
	return _valid(PART, item) and DirAccess.rename_absolute(PART, ROOT + name) == OK


func _full(name: String, item: Dictionary) -> bool:
	if not (await _download(name, int(item.size), PART)).is_empty() and await _worker(_commit.bind(name, item)):
		return true
	directory.remove("download.tmp")
	return false


func _delta(name: String, item: Dictionary, index) -> bool:
	if not index is Dictionary or not index.get("hash") is String or index.hash.length() != 64 \
			or not index.hash.is_valid_hex_number() or int(index.get("size", 0)) <= 0 or index.size > 2097152:
		return false
	var raw := await _download(index.hash + ".index", int(index.size))
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(raw)
	if raw.size() != int(index.size) or ctx.finish().hex_encode() != index.hash:
		return false
	var missing := []
	if not await _worker(_prepare.bind(raw, int(item.size), missing)):
		return false
	var transferred := int(index.size)
	for entry in missing:
		transferred += entry[1]
	# 大面积替换直接下载整包，避免大量往返。
	if transferred >= int(item.size) or missing.size() > 64:
		return false
	for entry in missing:
		var span := "%d-%d" % [entry[0], entry[0] + entry[1] - 1]
		var received := await _download(name, entry[1], RANGE_FILE, span)
		var ok := not received.is_empty() and await _worker(_fill.bind(entry[0], entry[1]))
		directory.remove("range.tmp")
		if not ok:
			return false
	if not await _worker(_commit.bind(name, item)):
		return false
	print("SDR delta %d files, %d/%d bytes" % [missing.size(), transferred, item.size])
	return true


func _copy(source: FileAccess, target: FileAccess, size: int) -> bool:
	while size > 0:
		var count := mini(size, 262144)
		var chunk := source.get_buffer(count)
		if chunk.size() != count or not target.store_buffer(chunk):
			return false
		size -= count
	return true


func _fill(offset: int, size: int) -> bool:
	var source := FileAccess.open(RANGE_FILE, FileAccess.READ)
	var target := FileAccess.open(PART, FileAccess.READ_WRITE)
	if not source or not target or source.get_length() != size:
		return false
	target.seek(offset)
	return _copy(source, target, size)


func _prepare(raw: PackedByteArray, total: int, missing: Array) -> bool:
	var index = JSON.parse_string(raw.get_string_from_utf8())
	if not index is Dictionary or not index.get("files") is Array \
			or not index.get("header") is String or not index.get("directory") is String:
		return false
	var header := Marshalls.base64_to_raw(index.header)
	var tail := Marshalls.base64_to_raw(index.directory)
	var out := FileAccess.open(PART, FileAccess.WRITE)
	if not out or not out.store_buffer(header):
		return false
	# 新文件中的空洞自动补零，包含 PCK 文件对齐填充和待下载的区域。
	for row in index.files:
		if not row is Array or row.size() != 4 or not row[2] is String or not row[3] is String:
			return false
		var start := int(row[0])
		var size := int(row[1])
		var path: String = "res://" + row[2]
		if start < out.get_position() or size < 0 or start + size > total - tail.size() or ".." in path.split("/"):
			return false
		out.seek(start)
		if size == 0:
			continue
		# res:// 已叠加当前稳定包，跨版本更新同样只需比较目标文件。
		if FileAccess.file_exists(path) and FileAccess.get_sha256(path) == row[3]:
			var source := FileAccess.open(path, FileAccess.READ)
			if not source or not _copy(source, out, size):
				return false
		else:
			missing.append([start, size])
			out.seek(start + size)
	out.seek(total - tail.size())
	return out.store_buffer(tail)
