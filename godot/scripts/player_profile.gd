extends RefCounted

const Room := preload("res://scripts/room.gd")
const History := preload("res://scripts/player_history.gd")
const PRESETS := 9
const CUSTOM := -1
const NAME_LIMIT := 4

var nickname: String = Room.NAMES[Rules.ME]
var avatar := 0
var photo := PackedByteArray()
var history: History
var points: float:
	get: return history.points
var wins: int:
	get: return history.wins
var draws: int:
	get: return history.draws
var _path: String
var readable := true
var _initialized := false


func _init(path := "user://player.dat") -> void:
	_path = path
	history = History.new(path)
	if path.is_empty() or not FileAccess.file_exists(path):
		return
	var file := FileAccess.open(path, FileAccess.READ)
	var data: Variant = file.get_var(false) if file else null
	if file:
		file.close()
	readable = false
	if not data is Dictionary or not data.get("nickname") is String \
			or not data.get("photo") is PackedByteArray or not data.get("avatar") is int \
			or data.avatar < CUSTOM or data.avatar >= PRESETS:
		return
	nickname = data.nickname
	avatar = data.avatar
	photo = data.photo
	if data.get("format") == 3:
		readable = history.restore()
	elif data.has("history"):
		var rows: Variant = data.history
		if rows is PackedByteArray and data.get("history_size") is int:
			rows = History.unpack(rows, data.history_size)
		readable = history.migrate(rows) and _save(nickname, avatar, photo)
	_initialized = readable


func record(result: Dictionary, names: Array, snapshot := PackedByteArray()) -> bool:
	var row := {
		"time": Time.get_datetime_string_from_system(false, true).left(16),
		"delta": 0.0 if result.draw else float(result.fan),
		"outcome": "流" if result.draw else ("胜" if result.winner_seat == Rules.ME else "负"),
		"detail": "流局" if result.draw else "%s%s" % [
			"我" if result.winner_seat == Rules.ME else names[result.winner_seat],
			"自摸" if result.self_draw else "接胡"],
	}
	if not snapshot.is_empty():
		row.snapshot = snapshot
	if not _ensure_storage():
		return false
	return history.append(row)


func edit(label: String, index: int, png: PackedByteArray) -> bool:
	label = label.strip_edges()
	if label.is_empty() or label.length() > NAME_LIMIT or index < CUSTOM or index >= PRESETS:
		return false
	if index == CUSTOM and png.is_empty():
		return false
	if not _ensure_storage() or not _save(label, index, png):
		return false
	nickname = label
	avatar = index
	photo = png
	return true


func _ensure_storage() -> bool:
	if not readable:
		return false
	if _path.is_empty() or _initialized:
		return true
	_initialized = history.migrate([]) and _save(nickname, avatar, photo)
	return _initialized


func _save(label: String, index: int, png: PackedByteArray) -> bool:
	return _path.is_empty() or History.write_atomic(_path,
		{"format": 3, "nickname": label, "avatar": index, "photo": png})


static func crop(image: Image) -> PackedByteArray:
	if image == null or image.is_empty():
		return PackedByteArray()
	var side := mini(image.get_width(), image.get_height())
	var square := image.get_region(Rect2i((image.get_size() - Vector2i(side, side)) / 2, Vector2i(side, side)))
	square.resize(256, 256, Image.INTERPOLATE_LANCZOS)
	return square.save_png_to_buffer()
