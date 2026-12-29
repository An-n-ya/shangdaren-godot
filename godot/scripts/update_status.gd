extends RefCounted
## 已安装的 APK 在挂载游戏包之前加载 Boot。通过宿主 Boot 复用验签与下载逻辑，
## 支持 10 分钟定时轮询、切回前台重检以及设置页手动检查更新。
const POLL_INTERVAL := 600.0
const RESUME_COOLDOWN := 15.0

var current := 0
var pending := 0
var confirming := false
var checking := false
var feedback := ""
var poll_interval := POLL_INTERVAL
var resume_cooldown := RESUME_COOLDOWN

var _boot: Node = null
var _last_check_ms := 0


func version_label() -> String:
	if confirming:
		return "正在确认版本…"
	var base := str(ProjectSettings.get_setting("application/config/version", "旧版"))
	return "底包 %s  ·  更新 %d" % [base, current] if current > 0 else "当前版本  %s（内置）" % base


func _ready_boot() -> bool:
	return _boot != null and is_instance_valid(_boot) and _boot.is_inside_tree() \
		and _boot.has_method("_read") and _boot.get("directory") != null


func _read_pending() -> int:
	if not _ready_boot() or not _boot.directory.file_exists("pending"):
		return 0
	var revision := int(_boot._read("pending").get("revision", 0))
	if revision > int(_boot.highest) and revision > current:
		pending = revision
		return revision
	return 0


func _download_busy() -> bool:
	if not _ready_boot():
		return false
	for name in ["download.tmp", "range.tmp", "pending.tmp"]:
		if _boot.directory.file_exists(name):
			return true
	return false


func watch(boot: Node, on_activated: Callable) -> void:
	if not boot.has_method("_read") or not boot.get("directory"):
		return
	_boot = boot
	# trial 也可能是上次启动中断的残留。等 Boot 完成两秒试运行后再认 stable。
	var trial := int(boot._read("trial").get("revision", 0))
	if trial > 0:
		confirming = true
		await boot.get_tree().create_timer(2.0).timeout
		# Boot 在添加牌桌后才注册定时器，同一帧中它的回调会稍后执行。
		await boot.get_tree().process_frame
		confirming = false
	var stable: Dictionary = boot._read("stable")
	# 模型损坏时 Boot 会退回内置资源，但保留原签名清单。
	if not stable.has("sdr") or Engine.get_meta("family_update", "") == boot.ROOT + stable.sdr.hash + ".sdr":
		current = int(stable.get("revision", 0))
	if current > 0 and current == trial:
		on_activated.call(current)
	_last_check_ms = Time.get_ticks_msec()
	# 旧版启动器没有下载信号。只检查原子改名后的文件，不读取下载中的临时文件。
	while is_instance_valid(boot) and boot.is_inside_tree():
		if _read_pending() > 0:
			return
		var elapsed := (Time.get_ticks_msec() - _last_check_ms) * 0.001
		if elapsed >= poll_interval and not checking:
			check_now(false)
		await boot.get_tree().create_timer(1.5).timeout


func on_foreground() -> void:
	if pending > 0 or checking or not _ready_boot():
		return
	var elapsed := (Time.get_ticks_msec() - _last_check_ms) * 0.001
	if elapsed < resume_cooldown:
		return
	check_now(false)


func check_now(manual := true) -> void:
	if pending > 0:
		if manual:
			feedback = "新版 %d 已下载，请重启游戏" % pending
		return
	if checking:
		if manual:
			feedback = "正在检查更新…"
		return
	if not _ready_boot() or not _boot.has_method("_download") or not _boot.has_method("_verify") \
			or not _boot.has_method("_check"):
		if manual:
			feedback = "仅 Android 端支持在线更新"
		return
	if _read_pending() > 0:
		if manual:
			feedback = "新版 %d 已下载，请重启游戏" % pending
		return
	if _download_busy():
		if manual:
			feedback = "正在后台下载更新…"
		return
	checking = true
	_last_check_ms = Time.get_ticks_msec()
	if manual:
		feedback = "正在检查更新…"
	var raw: String = (await _boot._download("latest.json", 16384)).get_string_from_utf8()
	if not _ready_boot():
		checking = false
		return
	if raw.is_empty():
		checking = false
		if manual:
			feedback = "检查失败，请检查网络"
		return
	var data: Dictionary = _boot._verify(raw)
	if data.is_empty():
		checking = false
		if manual:
			feedback = "更新清单校验失败"
		return
	var rev := int(data.get("revision", 0))
	var floor_rev := maxi(current, int(_boot.highest))
	if rev <= floor_rev:
		checking = false
		if manual:
			feedback = "已是最新版本"
		return
	if manual:
		feedback = "发现新版 %d，正在下载…" % rev
	if not _download_busy():
		await _boot._check()
	checking = false
	_last_check_ms = Time.get_ticks_msec()
	if _read_pending() > 0:
		feedback = "新版 %d 已下载，请重启游戏" % pending
	elif manual:
		feedback = "下载失败，请稍后重试"
