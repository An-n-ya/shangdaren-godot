extends Node
## 短促的纸面摩擦、落牌和木印声。使用独立随机源，播放与否不影响洗牌。
const RATE := 24000
const VOICES := 6
var _rng := RandomNumberGenerator.new()
var _clips := {}
var _players: Array[AudioStreamPlayer] = []
var _voice := 0
var enabled := true:
	set(value):
		enabled = value
		if not value:
			for player in _players:
				player.stop()


func _ready() -> void:
	_rng.seed = 7281
	for i in VOICES:
		var player := AudioStreamPlayer.new()
		add_child(player)
		_players.append(player)
	# 长度、纸面噪声、低频撞击、共振频率
	_clips["brush"] = _paper(0.048, 0.10, 0, 0)
	_clips["pull"] = _paper(0.106, 0.19, 0, 0)
	_clips["tap"] = _paper(0.076, 0.16, 0.11, 230)
	_clips["land"] = _paper(0.120, 0.28, 0.21, 155)
	_clips["seal"] = _paper(0.210, 0.24, 0.39, 108)


func _paper(seconds: float, grain: float, impact: float, hz: float) -> AudioStreamWAV:
	var bytes := PackedByteArray()
	var n := roundi(seconds * RATE)
	bytes.resize(n * 2)
	var filtered := 0.0
	var soft := 0.0
	var low := 0.0
	for i in n:
		var t := float(i) / RATE
		var progress := t / seconds
		var noise := _rng.randf_range(-1.0, 1.0)
		# 两级低通削掉尖锐的嘶声，再滤去低频隆隆声。
		filtered = lerpf(filtered, noise, 0.34)
		soft = lerpf(soft, filtered, 0.34)
		low = lerpf(low, soft, 0.075)
		var rustle := (soft - low) * grain
		var wave: float
		if impact == 0:
			# 纸边先松开，随后是更轻的滑动声。
			var edge := smoothstep(0.0, 0.10, progress) * (1.0 - smoothstep(0.10, 0.44, progress))
			var slide := smoothstep(0.18, 0.48, progress) * (1.0 - smoothstep(0.48, 1.0, progress))
			wave = soft * grain * edge + rustle * 0.58 * slide
		else:
			var phase := TAU * hz * t
			var body := sin(phase) * 0.52 + sin(phase * 2.37) * 0.16 + low
			wave = rustle * exp(-progress * 8) + impact * body * exp(-progress * 7)
			wave *= smoothstep(0.0, 0.0025, t) * (1.0 - smoothstep(0.94, 1.0, progress))
		bytes.encode_s16(i * 2, roundi(clampf(wave, -1, 1) * 32767))
	var clip := AudioStreamWAV.new()
	clip.format = AudioStreamWAV.FORMAT_16_BITS
	clip.mix_rate = RATE
	clip.data = bytes
	return clip


func play(key: String, pitch := 1.0, db := 0.0) -> void:
	if not enabled or _players.is_empty() or DisplayServer.get_name() == "headless":
		return
	var p := _players[_voice]
	_voice = (_voice + 1) % VOICES
	p.stream = _clips[key]
	p.pitch_scale = pitch * _rng.randf_range(0.96, 1.04)
	p.volume_db = db
	p.play()


func _exit_tree() -> void:
	for player in _players:
		player.stop()
