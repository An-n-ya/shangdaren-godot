extends RefCounted
## 已安装的 APK 在挂载游戏包之前加载 Boot。只读它已验签的清单，不再请求网络。
var current := 0
var pending := 0
var confirming := false


func version_label() -> String:
	if confirming:
		return "正在确认版本…"
	return "当前版本  %d" % current if current > 0 else "当前版本  1.3（内置）"


func watch(boot: Node, on_activated: Callable) -> void:
	if not boot.has_method("_read") or not boot.get("directory"):
		return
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
	# 旧版启动器没有下载信号。只检查原子改名后的文件，不读取下载中的临时文件。
	while is_instance_valid(boot) and boot.is_inside_tree():
		if boot.directory.file_exists("pending"):
			var revision := int(boot._read("pending").get("revision", 0))
			if revision > boot.highest and revision > current:
				pending = revision
			return
		await boot.get_tree().create_timer(1.5).timeout
