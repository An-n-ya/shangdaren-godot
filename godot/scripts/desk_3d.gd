extends Node3D
## 一台透视相机。桌面以分米计，手牌与屏幕平行，按相机焦距反投影到握牌深度。
const DESK := preload("res://assets/desk/desk.glb")
const CARD := preload("res://assets/desk/card.glb")
const PRINT := preload("res://assets/desk/print.gdshader")
const CONTACT := preload("res://assets/desk/contact.gdshader")
const ATLAS := preload("res://assets/desk/faces.webp")
const CLASSIC_ATLAS := preload("res://assets/desk/faces_classic.webp")
const BACK := preload("res://assets/desk/reverse.webp")
const MAPS := {"Baize": preload("res://assets/desk/baize.webp"),
	"Walnut": preload("res://assets/desk/walnut.webp")}
const TITLE := preload("res://assets/desk/title.gdshader")
const PAPER := preload("res://assets/table/ledger.webp")
const STOCK := preload("res://assets/desk/stock.gdshader")
const STOCK_LAYER := 0.008
const LAND_AT := 0.93
const TITLE_BREATH_PERIOD := 4.6
const DECK_ANGLE := -1.50
const DECK_POS := Vector3(-1.99, 0.004, -2.25)
const FOCAL := 1215.0
const WIDTH := 0.29
const LENGTH := 1.18
const LAYER := 0.009
const CENTER := Vector2(640,360)
const HAND_DEPTH := FOCAL * WIDTH / 60.0
const HEAD := Vector2(0,60.0 * LENGTH / WIDTH * 0.5)
const ANGLES := [0.0, -2.03, 2.03]

var eye := Camera3D.new()
var scenery := SubViewport.new()
var _mesh: Mesh
var _titles: Array[MeshInstance3D] = []
var _stock := MeshInstance3D.new()
var _top := MeshInstance3D.new()
var _shade := PlaneMesh.new()
var _pool: Array[MeshInstance3D] = []
var _used := 0
var _marks := false
var _classic_faces := false
var _jing_mask := 0
var _seconds := 0.0
var _random := RandomNumberGenerator.new()
var _river: Array[Transform3D] = []
var _keys: Array[int] = []
var claimed := Transform3D.IDENTITY


func _ready() -> void:
	get_viewport().msaa_3d = Viewport.MSAA_2X
	eye.fov = rad_to_deg(2 * atan(360.0 / FOCAL))
	eye.near = 1
	eye.far = 24
	frame_table(0.0)
	var env := Environment.new()
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("e5ecff")
	env.ambient_light_energy = 0.53
	eye.environment = env
	add_child(eye)
	# 将灯影和江面绘在远处的背景板上，桌沿和长牌由深度测试自然遮挡。
	scenery.size = Vector2i(1280, 512)
	# 首帧就绘制夜景，避免等背景板进入可见列表后才更新纹理。
	scenery.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	scenery.disable_3d = true
	add_child(scenery)
	var sky := MeshInstance3D.new()
	var quad := QuadMesh.new()
	var scale_at_sky := 15.0 / FOCAL
	quad.size = Vector2(scenery.size) * scale_at_sky
	var paint := StandardMaterial3D.new()
	paint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	paint.albedo_texture = scenery.get_texture()
	quad.material = paint
	sky.mesh = quad
	sky.position = Vector3(0, (CENTER.y - scenery.size.y * 0.5) * scale_at_sky, -15)
	sky.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	eye.add_child(sky)
	var key := DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-58,-32,0)
	key.light_color = Color("ffebcd")
	key.light_energy = 0.52
	key.shadow_enabled = true
	key.directional_shadow_max_distance = 15
	key.shadow_normal_bias = 0.25
	add_child(key)
	var lamp := OmniLight3D.new()
	lamp.position = Vector3(4,2,-2.5)
	lamp.omni_range = 5.0
	lamp.light_color = Color("ffc078")
	lamp.light_energy = 0.78
	add_child(lamp)
	var table := DESK.instantiate()
	add_child(table)
	for obj: MeshInstance3D in table.get_children():
		for i in obj.mesh.get_surface_count():
			var mat := obj.mesh.surface_get_material(i) as StandardMaterial3D
			if mat.resource_name in MAPS:
				var finish := mat.duplicate() as StandardMaterial3D
				finish.albedo_texture = MAPS[mat.resource_name]
				finish.albedo_color = Color.WHITE
				finish.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
				obj.set_surface_override_material(i,finish)
	var sample := CARD.instantiate()
	_mesh = sample.get_node("LongCard").mesh.duplicate()
	sample.free()
	var reverse := StandardMaterial3D.new()
	reverse.albedo_texture = BACK
	_mesh.surface_set_material(2, reverse)
	# 用一块连续的纸边代替几十张亚像素厚的牌，避免移动时出现摩尔纹。
	var block := BoxMesh.new()
	block.size = Vector3(WIDTH - 0.012, 1.0, LENGTH - 0.012)
	var stock_mat := ShaderMaterial.new()
	stock_mat.shader = STOCK
	block.material = stock_mat
	_stock.mesh = block
	_stock.rotation.y = DECK_ANGLE
	_stock.hide()
	add_child(_stock)
	_top.mesh = _mesh
	_top.hide()
	add_child(_top)
	for i in 3:
		var title := MeshInstance3D.new()
		title.mesh = _mesh
		var face := ShaderMaterial.new()
		face.shader = TITLE
		_set_print(face)
		face.set_shader_parameter("paper", PAPER)
		face.set_shader_parameter("tile", i)
		title.set_surface_override_material(0, face)
		title.hide()
		add_child(title)
		_titles.append(title)
	_shade.size = Vector2(.398,1.288)
	var shadow := ShaderMaterial.new()
	shadow.shader = CONTACT
	_shade.material = shadow


## 机位从江面俯向牌桌。末帧就是手牌反投影所用的相机。
func frame_table(t: float) -> float:
	var enter := smoothstep(0.08, 0.91, t)
	eye.rotation_degrees.x = lerpf(-29, -55, enter)
	eye.position = eye.basis.z * 9.6 + Vector3.UP * (1.42 * (1.0 - enter))
	return enter


## 第 n 张牌的中心。从底往上数，顶牌、题字牌落点和发牌起点共用此变换。
func deck_pose(n: int) -> Transform3D:
	var back := Basis(Vector3.UP, DECK_ANGLE) * Basis(Vector3.FORWARD, PI)
	return Transform3D(back, DECK_POS + Vector3.UP * ((n - 1) * STOCK_LAYER))


## 碰牌时，原弃牌的模型会被首张手牌复用。即使模型一直可见，也要在 _draw 中
## 同步位置，否则新牌面可能在上一帧的牌位上显示一帧。
func _reveal(node: MeshInstance3D) -> void:
	node.force_update_transform()
	if not node.visible:
		node.show()


func show_deck(count: int, opening: bool, t: float, scene_time := 0.0) -> void:
	var remaining := count - 3 if opening else count
	if remaining > 0:
		_top.transform = deck_pose(remaining)
		_reveal(_top)
	else:
		_top.hide()
	if remaining > 1:
		var height := (remaining - 1) * STOCK_LAYER
		_stock.scale.y = height
		_stock.position = Vector3(DECK_POS.x, height * 0.5, DECK_POS.z)
		_reveal(_stock)
	else:
		_stock.hide()
	for i in 3:
		var title := _titles[i]
		if opening:
			title.transform = title_pose(i, t, count, scene_time)
			title.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if t > 0.7 else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			_reveal(title)
		else:
			title.hide()


## 先绕牌尾收拢，再将三张牌当作一叠翻扣。翻面后最靠近镜头的“大”在最下层。
func title_pose(i: int, t: float, count: int, scene_time: float) -> Transform3D:
	var side := i - 1
	var delay := 0.045 if side > 0 else 0.0
	# “大”先浮起，两侧稍后跟随。收牌时从当前相位渐退，翻扣前回到原轨迹。
	var phase := TAU * scene_time / TITLE_BREATH_PERIOD
	var idle := 1.0 - smoothstep(0.0, 0.36, t)
	var lift := 3.0 * sin(phase - absf(side) * 0.55 - side * 0.14) * idle
	var fan := 0.004 * sin(phase - 0.72) * idle
	var open := sin(PI * smoothstep(0.0, 0.24, t))
	var close := smoothstep(0.075 + delay, 0.365 + delay, t)
	var angle := side * (0.36 + fan + open * 0.034) * (1.0 - close)
	var spread := Basis(Vector3.UP, -angle)
	var grip := Vector3.BACK * 0.87
	var layer: int = [0, 2, 1][i]
	var offset := grip - spread * grip + Vector3.UP * (layer * STOCK_LAYER)
	var travel := smoothstep(0.38, LAND_AT, t)
	var flip := smoothstep(0.405, 0.865, t)
	var target := deck_pose(count)
	var depth := lerpf(3.56, 3.75, idle)
	var start := facing_pose(Vector2(640, 224 - 5 * open - lift), 0, depth)
	var center := start.origin.lerp(target.origin, travel)
	center += eye.basis * Vector3(0.52, -0.26, 0.18) * sin(PI * travel)
	var pose := Transform3D(start.basis.slerp(target.basis, flip), center)
	return pose * Transform3D(spread, offset)


func set_classic_faces(enabled: bool) -> void:
	if enabled == _classic_faces:
		return
	_classic_faces = enabled
	for card in _titles + _pool:
		_set_print(card.get_surface_override_material(0))


func _set_print(material: ShaderMaterial) -> void:
	material.set_shader_parameter("atlas", CLASSIC_ATLAS if _classic_faces else ATLAS)
	if material.shader == TITLE:
		material.set_shader_parameter("classic", _classic_faces)


func begin_frame(marks: bool, jing_mask := 0, seconds := 0.0) -> void:
	_used = 0
	_marks = marks
	_jing_mask = jing_mask
	_seconds = seconds


func end_frame() -> void:
	for i in range(_used, _pool.size()):
		_pool[i].hide()


func card(tile: int, pose: Transform3D, accent := 0, drawn := false, resting := true) -> void:
	if _used == _pool.size():
		var obj := MeshInstance3D.new()
		obj.hide()
		obj.mesh = _mesh
		var print_mat := ShaderMaterial.new()
		print_mat.shader = PRINT
		_set_print(print_mat)
		obj.set_surface_override_material(0,print_mat)
		var shadow := MeshInstance3D.new()
		shadow.mesh = _shade
		shadow.position = Vector3(.009,-.005,.012)
		shadow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		obj.add_child(shadow)
		add_child(obj)
		_pool.append(obj)
	var instance := _pool[_used]
	_used += 1
	instance.transform = pose
	var mat := instance.get_surface_override_material(0) as ShaderMaterial
	mat.set_shader_parameter("tile", tile)
	mat.set_shader_parameter("accent", accent)
	mat.set_shader_parameter("drawn", drawn)
	mat.set_shader_parameter("marks", _marks)
	mat.set_shader_parameter("jing", tile >= 0 and (_jing_mask & (1 << tile)) != 0)
	mat.set_shader_parameter("seconds", _seconds)
	var contact := instance.get_child(0) as MeshInstance3D
	contact.visible = resting
	if resting:
		contact.force_update_transform()
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if resting and pose.origin.y < 0.9 else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_reveal(instance)


func hand_pose(center: Vector2, angle := 0.0, layer := 0) -> Transform3D:
	# 每列压住右邻（露出右上角小字），列内下一张压住上一张。同步缩放以保持屏幕上的牌宽和点击区域一致。
	var depth := HAND_DEPTH - layer * .010
	var pose := facing_pose(center, angle, depth)
	pose.basis = pose.basis.scaled(Vector3.ONE * (depth / HAND_DEPTH))
	return pose


func facing_pose(center: Vector2, angle: float, depth: float) -> Transform3D:
	var pos := (center - CENTER) * (depth / FOCAL)
	var axes := eye.basis * Basis(Vector3.RIGHT, PI / 2) * Basis(Vector3.UP, -angle)
	return Transform3D(axes, eye.transform * Vector3(pos.x,-pos.y,-depth))


func in_hand(rect: Rect2, layer := 0, angle := 0.0) -> Transform3D:
	var center := rect.get_center() + Vector2.DOWN.rotated(angle) * (HEAD.y - rect.size.y * 0.5)
	return hand_pose(center, angle, layer)


func meld_pose(seat: int, group: int, index: int) -> Transform3D:
	var loc: Vector3
	var angle := 0.0
	if seat == Rules.ME:
		loc = Vector3(-4.03 + group * .331,0,.66 + index * .35)
	else:
		var side := 1 if seat == Rules.OPP else -1
		loc = Vector3(side * (3.43 + index * .35),0,-1.94 + group * .35)
		angle = -side * PI * .5
	loc.y = .005 + index * LAYER
	return Transform3D(Basis(Vector3.UP,-angle),loc)


## 用矩形分离轴判断相交。新牌只垫到相交牌的最高处，避免整叠漂浮、闪面或穿插。
static func _overlaps(a: Transform3D,b: Transform3D) -> bool:
	var delta := a.origin - b.origin
	for axis: Vector3 in [a.basis.x,a.basis.z,b.basis.x,b.basis.z]:
		var w := absf(axis.dot(a.basis.x)) + absf(axis.dot(b.basis.x))
		var h := absf(axis.dot(a.basis.z)) + absf(axis.dot(b.basis.z))
		if absf(delta.dot(axis)) > (WIDTH*w + LENGTH*h)*.5:
			return false
	return true


func sync_river(tiles: Array, seats: Array, game_no: int) -> void:
	var count := tiles.size()
	if _river.size() == count+1:
		claimed = _river.back()
	for i in count:
		var seat: int = seats[i] if i < seats.size() else i % Rules.SEATS
		var key: int = game_no * 128 + tiles[i] * 3 + seat
		if i < _keys.size() and _keys[i] == key:
			continue
		_keys.resize(i)
		_river.resize(i)
		# 局内只算一次；使用独立随机源，不消耗洗牌或 AI 的随机序列。
		_random.seed = key * 7919 + i * 21563
		var angle: float = ANGLES[seat] + clampf(_random.randfn(0,.215), -.48, .48)
		var side := 0 if seat == Rules.ME else (1 if seat == Rules.OPP else -1)
		var x := side * .73 + _random.randf_range(-.81,.81)
		var z := (-.98 if seat == Rules.ME else -1.33) + _random.randf_range(-.23,.23)
		var pose := Transform3D(Basis(Vector3.UP,-angle),Vector3(x,.005,z))
		for lower in _river:
			if _overlaps(pose,lower):
				pose.origin.y = maxf(pose.origin.y,lower.origin.y + LAYER)
		_river.append(pose)
		_keys.append(key)
	_river.resize(count)
	_keys.resize(count)


func river_pose(index: int) -> Transform3D:
	return _river[index]


func fly(tile: int, start: Transform3D, target: Transform3D, t: float, lift := .52) -> void:
	var pose := start.interpolate_with(target,t)
	var arc := sin(t*PI)
	pose.origin.y += lift*arc
	pose.basis *= Basis(Vector3.FORWARD,.13*arc)
	card(tile,pose,0,false,false)
