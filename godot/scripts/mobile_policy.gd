extends RefCounted
## SDR1 和 SDR4 只接受固定长度浮点权重。导入前验证格式、规则签名、校验和与权重范围。
const BUILTIN := "res://models/family.sdr"
const CLASSIC := "res://models/ppo.sdr"
var builtin_path := BUILTIN
const CUSTOM := "user://policy.sdr"
const SIZE := 219026
const RANK_SIZE := 98
var data := PackedByteArray()
var version := 0
var custom := false
var signature: PackedInt32Array
var failed := false


func _read(path: String) -> PackedByteArray:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null or f.get_length() not in [SIZE, RANK_SIZE]:
		return PackedByteArray()
	var size := f.get_length()
	var bytes := f.get_buffer(size)
	if bytes.size() != size or bytes.slice(0, 4).get_string_from_ascii() != ("SDR1" if size == SIZE else "SDR4"):
		return PackedByteArray()
	if PackedInt32Array(Array(bytes.slice(8, 26))) != signature:
		return PackedByteArray()
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(bytes.slice(0, size - 32))
	if ctx.finish() != bytes.slice(size - 32):
		return PackedByteArray()
	var validator = ClassDB.instantiate("SdrNative")
	if validator.set_policy(bytes) <= 0:
		return PackedByteArray()
	return bytes


func _use(bytes: PackedByteArray, imported: bool) -> void:
	data = bytes
	custom = imported
	version = bytes.decode_u32(4) if not bytes.is_empty() else 0
	failed = false


func setup(engine) -> void:
	if not engine.load_native():
		return
	var native = ClassDB.instantiate("SdrNative")
	if not native.has_method("set_policy"):
		return
	signature = engine.rule_signature()
	builtin_path = BUILTIN if engine.rules.config.flip_jing else CLASSIC
	if FileAccess.file_exists(CUSTOM):
		var saved := _read(CUSTOM)
		if not saved.is_empty():
			_use(saved, true)
			return
	_use(_read(builtin_path), false)


func replace(path: String) -> bool:
	if signature.is_empty():
		return false
	var bytes := _read(path)
	if bytes.is_empty():
		return false
	if path == builtin_path:
		if FileAccess.file_exists(CUSTOM) and DirAccess.remove_absolute(ProjectSettings.globalize_path(CUSTOM)) != OK:
			return false
	else:
		var f := FileAccess.open(CUSTOM + ".tmp", FileAccess.WRITE)
		if f == null:
			return false
		f.store_buffer(bytes)
		f.close()
		if _read(CUSTOM + ".tmp") != bytes or DirAccess.rename_absolute(
				ProjectSettings.globalize_path(CUSTOM + ".tmp"), ProjectSettings.globalize_path(CUSTOM)) != OK:
			return false
	_use(bytes, path != builtin_path)
	return true


func attach(engine) -> void:
	if version > 0:
		failed = engine.backend == null or engine.backend.set_policy(data) != version


func available() -> bool:
	return version > 0 and not failed
