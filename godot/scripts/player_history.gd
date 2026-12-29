extends RefCounted
## head 保存累计统计和未满 100 局的压缩尾块。整块先落盘，再原子替换 head 提交。
## 中断后未提交的整块不在 count 范围内，下次追加会安全覆盖。
const BLOCK_SIZE := 100
const MAX_BYTES := 256 * 1024 * 1024

var count := 0
var points := 0.0
var wins := 0
var draws := 0
var _dir: String
var _tail := PackedByteArray()
var _cache := {}
var _memory := []


func _init(path: String) -> void:
	_dir = path + ".history/" if not path.is_empty() else ""


static func write_atomic(path: String, data: Variant) -> bool:
	var temp := path + ".tmp"
	var file := FileAccess.open(temp, FileAccess.WRITE)
	if not file:
		return false
	file.store_var(data)
	file.flush()
	var error := file.get_error()
	file.close()
	return error == OK and DirAccess.rename_absolute(temp, path) == OK


static func _read(path: String) -> Variant:
	var file := FileAccess.open(path, FileAccess.READ)
	return file.get_var(false) if file else null


static func _pack(rows: Array) -> PackedByteArray:
	if rows.is_empty():
		return PackedByteArray()
	var raw := var_to_bytes(rows)
	var packed := raw.compress(FileAccess.COMPRESSION_ZSTD)
	if packed.is_empty() or raw.size() > 1024 * 1024:
		return PackedByteArray()
	var block := PackedByteArray()
	block.resize(4)
	block.encode_u32(0, raw.size())
	block.append_array(packed)
	return block


static func unpack(packed: PackedByteArray, length: int) -> Variant:
	if length < 1 or length > MAX_BYTES:
		return null
	var raw := packed.decompress(length, FileAccess.COMPRESSION_ZSTD)
	return bytes_to_var(raw) if raw.size() == length else null


static func _valid(rows: Variant) -> bool:
	if not rows is Array:
		return false
	for row in rows:
		if not row is Dictionary or not row.get("delta") is float or not row.get("time") is String \
				or not row.get("detail") is String or row.get("outcome") not in ["胜", "负", "流"]:
			return false
	return true


func restore() -> bool:
	var head: Variant = _read(_dir + "head")
	if not head is Dictionary or not head.get("count") is int or not head.get("points") is float \
			or not head.get("wins") is int or not head.get("draws") is int or not head.get("tail") is PackedByteArray \
			or head.count < 0 or head.wins < 0 or head.draws < 0 or head.wins + head.draws > head.count \
			or (head.count % BLOCK_SIZE == 0) != head.tail.is_empty():
		return false
	count = head.count
	points = head.points
	wins = head.wins
	draws = head.draws
	_tail = head.tail
	return true


func _commit(rows: Array) -> bool:
	var packed := _pack(rows)
	if not rows.is_empty() and packed.is_empty():
		return false
	if rows.size() == BLOCK_SIZE:
		if not write_atomic(_dir + str((count - 1) / BLOCK_SIZE), packed):
			return false
		packed = PackedByteArray()
	if not write_atomic(_dir + "head", {"count": count, "points": points, "wins": wins,
			"draws": draws, "tail": packed}):
		return false
	_tail = packed
	return true


func _tally(row: Dictionary, direction: int) -> void:
	count += direction
	points += direction * row.delta
	wins += direction * int(row.outcome == "胜")
	draws += direction * int(row.outcome == "流")


## 旧档仍是权威来源，直到调用方最后替换 player.dat。
func migrate(rows: Variant) -> bool:
	if not _valid(rows) or DirAccess.make_dir_recursive_absolute(_dir) != OK:
		return false
	for start in range(0, rows.size(), BLOCK_SIZE):
		var block: Array = rows.slice(start, start + BLOCK_SIZE)
		for row in block:
			_tally(row, 1)
		if block.size() == BLOCK_SIZE:
			var packed := _pack(block)
			if packed.is_empty() or not write_atomic(_dir + str(start / BLOCK_SIZE), packed):
				return false
	return _commit(rows.slice(count - count % BLOCK_SIZE))


func _load_block(index: int) -> Array:
	if _cache.has(index):
		return _cache[index]
	var partial := index == count / BLOCK_SIZE
	var data: Variant = _tail if partial else _read(_dir + str(index))
	var rows: Variant = null
	if data is PackedByteArray and data.size() > 4 and data.decode_u32(0) <= 1024 * 1024:
		rows = unpack(data.slice(4), data.decode_u32(0))
	if not _valid(rows) or rows.size() != (count % BLOCK_SIZE if partial else BLOCK_SIZE):
		rows = []
	_cache_block(index, rows)
	return rows


# 一页可能跨块，保留两块避免在同一页反复解压。
func _cache_block(index: int, rows: Array) -> void:
	if _cache.size() >= 2:
		_cache.erase(_cache.keys()[0])
	_cache[index] = rows


func at(index: int) -> Dictionary:
	if index < 0 or index >= count:
		return {}
	if _dir.is_empty():
		return _memory[index]
	var rows := _load_block(index / BLOCK_SIZE)
	return {} if rows.is_empty() else rows[index % BLOCK_SIZE]


func append(row: Dictionary) -> bool:
	if _dir.is_empty():
		_memory.append(row)
		_tally(row, 1)
		return true
	var index := count / BLOCK_SIZE
	var rows := [] if count % BLOCK_SIZE == 0 else _load_block(index)
	if rows.size() != count % BLOCK_SIZE:
		return false
	rows.append(row)
	_tally(row, 1)
	if not _commit(rows):
		rows.pop_back()
		_tally(row, -1)
		return false
	if rows.size() == 1:
		_cache_block(index, rows)
	return true
