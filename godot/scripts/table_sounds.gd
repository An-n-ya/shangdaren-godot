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
	_clips["brush"] = _paper(0.052, 0.10, 0, 0)
	_clips["pull"] = _paper(0.149, 0.23, 0, 0)
	_clips["tap"] = _paper(0.085, 0.17, 0.22, 335)
	_clips["land"] = _paper(0.142, 0.39, 0.38, 181)
	_clips["seal"] = _paper(0.245, 0.32, 0.65, 108)


func _paper(seconds: float, grain: float, impact: float, hz: float) -> AudioStreamWAV:
	var bytes := PackedByteArray()
	var n := roundi(seconds * RATE)
	bytes.resize(n * 2)
	var soft := 0.0
	var low := 0.0
	for i in n:
		var t := float(i) / RATE
		var progress := t / seconds
		var noise := _rng.randf_range(-1.0, 1.0)
		soft = lerpf(soft, noise, 0.68)
		low = lerpf(low, soft, 0.21)
		var scratch := (soft - low) * grain
		var wave: float
		if impact == 0:
			wave = scratch * sin(PI * progress) * (0.75 + 0.25 * sin(343 * t))
		else:
			var phase := TAU * hz * t
			var body := sin(phase) * 0.65 + sin(phase * 2.37) * 0.25 + low
			wave = scratch * exp(-progress * 14) + impact * body * exp(-progress * 7)
		wave *= smoothstep(0.0, 0.001, t) * (1.0 - smoothstep(0.94, 1.0, progress))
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
