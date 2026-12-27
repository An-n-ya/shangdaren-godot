extends Node
## 短促的纸面摩擦、落牌和木印声。使用独立随机源，播放与否不影响洗牌。
const RATE := 24000
const VOICES := 6
const LANDINGS := ["land", "land_short", "land_soft"]
var _last_landing := 0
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
	_clips["brush"] = _paper(0.048, 0.082)
	_clips["pull"] = _paper(0.088, 0.12)
	_clips["tap"] = _paper(0.072, 0.095, 175, 0.004)
	_clips["land"] = _paper(0.128, 0.18, 126, 0.010)
	_clips["seal"] = _paper(0.210, 0.32, 108)
	_clips["land_short"] = _paper(0.109, 0.165, 148, 0.006)
	_clips["land_soft"] = _paper(0.143, 0.16, 121, 0.013)


func _paper(seconds: float, gain: float, hz := 0.0, delay := 0.0) -> AudioStreamWAV:
	var bytes := PackedByteArray()
	var n := roundi(seconds * RATE)
	bytes.resize(n * 2)
	var filtered := 0.0
	var soft := 0.0
	var felt := 0.0
	var low := 0.0
	for i in n:
		var t := float(i) / RATE
		var progress := t / seconds
		filtered = lerpf(filtered, _rng.randf_range(-1.0, 1.0), 0.24)
		soft = lerpf(soft, filtered, 0.21)
		felt = lerpf(felt, soft, 0.105)
		low = lerpf(low, felt, 0.018)
		var wave: float
		if hz == 0.0:
			# 从牌堆取牌时的轻微滑动声。
			wave = (soft - low) * smoothstep(0.0, 0.14, progress) * (1.0 - smoothstep(0.14, 1.0, progress))
		else:
			# 牌边先触到绒面，几毫秒后牌身贴桌。只有短暂的低频共振。
			var age := maxf(0.0, t - delay)
			var edge := smoothstep(0.0, 0.0016, t) * exp(-t / 0.005)
			var body := smoothstep(0.0, 0.0028, age) * exp(-age * 7.0 / seconds)
			var phase := TAU * hz * age
			var resonance := (0.36 * sin(phase) + 0.13 * sin(phase * 2.18)) * exp(-age * 45.0)
			wave = (soft - low) * edge * 1.25 + ((felt - low) * 3.1 + resonance) * body
		wave *= gain * (1.0 - smoothstep(0.9, 1.0, progress))
		bytes.encode_s16(i * 2, roundi(clampf(wave, -1, 1) * 32767))
	var clip := AudioStreamWAV.new()
	clip.format = AudioStreamWAV.FORMAT_16_BITS
	clip.mix_rate = RATE
	clip.data = bytes
	return clip


func play(key: String, pitch := 1.0, db := 0.0) -> void:
	if not enabled or _players.is_empty() or DisplayServer.get_name() == "headless":
		return
	if key == "land":
		# 相邻两次落牌使用不同的接触时间和共振。
		_last_landing = (_last_landing + _rng.randi_range(1, LANDINGS.size() - 1)) % LANDINGS.size()
		key = LANDINGS[_last_landing]
	var p := _players[_voice]
	_voice = (_voice + 1) % VOICES
	p.stream = _clips[key]
	p.pitch_scale = pitch * _rng.randf_range(0.96, 1.04)
	p.volume_db = db
	p.play()


func _exit_tree() -> void:
	for player in _players:
		player.stop()
