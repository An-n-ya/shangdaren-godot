extends RefCounted
## 手持长牌的屏幕坐标。三个分量分别控制弧度、同列牌头间距和相邻列覆盖。
const KEYS := ["curve", "compactness", "overlap"]
const LEGACY_FAN := Vector3i(100, 100, 55)
const WIDTH := 60.0
const HEAD := 84.0
const ROWS := 4
const DRAW_GAP := 28.0
const FRONT := 100

var values := Vector3i.ZERO


func load_config(config: ConfigFile) -> void:
	var legacy := LEGACY_FAN if config.get_value("hand", "fan", false) == true else Vector3i.ZERO
	for i in KEYS.size():
		var v: Variant = config.get_value("hand", KEYS[i], legacy[i])
		values[i] = clampi(v, 0, 100) if v is int else legacy[i]


func save_config(config: ConfigFile) -> void:
	for i in KEYS.size():
		config.set_value("hand", KEYS[i], values[i])


func pitch() -> float:
	return lerpf(77.0, 46.0, values.y / 100.0)


func column(index: int, count: int, right_limit: float) -> Dictionary:
	var gaps := maxi(1, count - 1)
	var offset := index - (count - 1) * 0.5
	var t := 2.0 * offset / gaps
	var curve := values.x / 100.0
	# 以最下一排的牌头为轴。预留最外列四张牌旋转、抬起及右侧摸牌的空间。
	var height := pitch() * (ROWS - 1)
	var span := minf(780.0, right_limit - DRAW_GAP - WIDTH - 240.0)
	var angle_max := curve * minf(0.44, 0.058 * (count - 1))
	var reach := height + 32.0 + 15.0
	angle_max = minf(angle_max, asin(clampf((span - WIDTH - gaps * 34.0) / (2.0 * reach), 0, 1)))
	var extra := sin(angle_max) * reach
	var available := (span - WIDTH - 2.0 * extra) / gaps
	var wide := minf(66.0, available)
	var narrow := minf(wide, clampf(wide * 0.8, 34.0, 42.0))
	var spacing := lerpf(wide, narrow, values.z / 100.0)
	var half_width := spacing * (count - 1) * 0.5 + WIDTH * 0.5 + extra
	var cx := minf(640.0, right_limit - DRAW_GAP - WIDTH - half_width)
	var angle := t * angle_max
	var sag := 32.0 * t * t * angle_max / 0.44
	var pivot := Vector2(cx + offset * spacing, 628.0 + sag)
	var area := Rect2(-WIDTH * 0.5, -height - 32.0, WIDTH, height + HEAD)
	# 整手牌保持同样的字号。最左列无遮挡，其余列从右向左叠放，字印移到露出的右侧牌面中央。
	var visible := WIDTH if count == 1 else clampf(spacing - 2.0 * angle_max / gaps * 32.0, 30.0, WIDTH)
	var scale := minf(visible, pitch() / 1.10) / WIDTH
	var shift := (WIDTH - visible) / (2.0 * WIDTH) if index > 0 else 0.0
	return {"frame": Transform2D(angle, pivot), "area": area, "stamp": Vector2(scale, shift)}


func head(area: Rect2, row: int, rows: int, selected: int, lift: float) -> Rect2:
	var step := pitch()
	var y := area.end.y - HEAD - (rows - 1 - row) * step
	# 紧凑时先让出上方的空间，以免抬牌遮住上一张的字。
	if row == selected:
		y -= lift
	elif row < selected:
		y -= maxf(0, lift - maxf(0, step - 62.0))
	return Rect2(area.position.x, y, WIDTH, step if row < rows - 1 else HEAD)
