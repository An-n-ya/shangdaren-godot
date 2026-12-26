extends Node3D
## 一台透视相机。桌面以分米计，手牌与屏幕平行，按相机焦距反投影到握牌深度。
const DESK := preload("res://assets/desk/desk.glb")
const CARD := preload("res://assets/desk/card.glb")
const PRINT := preload("res://assets/desk/print.gdshader")
const CONTACT := preload("res://assets/desk/contact.gdshader")
const ATLAS := preload("res://assets/desk/faces.webp")
const BACK := preload("res://assets/desk/reverse.webp")
const MAPS := {"Baize": preload("res://assets/desk/baize.webp"),
	"Walnut": preload("res://assets/desk/walnut.webp")}
const NIGHT := preload("res://assets/table/qingjiang_night.png")
const FOCAL := 1215.0
const WIDTH := 0.29
const LENGTH := 1.18
const LAYER := 0.009
const CENTER := Vector2(640,360)
const HAND_DEPTH := FOCAL * WIDTH / 60.0
const HEAD := Vector2(0,60.0 * LENGTH / WIDTH * 0.5)
const ANGLES := [0.0, -2.03, 2.03]

var eye := Camera3D.new()
var _mesh: Mesh
var _shade := PlaneMesh.new()
var _pool: Array[MeshInstance3D] = []
var _used := 0
var _marks := false
var _random := RandomNumberGenerator.new()
var _river: Array[Transform3D] = []
var _keys: Array[int] = []
var claimed := Transform3D.IDENTITY


func _ready() -> void:
	get_viewport().msaa_3d = Viewport.MSAA_2X
	eye.fov = rad_to_deg(2 * atan(360.0 / FOCAL))
	eye.near = 1
	eye.far = 24
	eye.rotation_degrees.x = -55
	eye.position = eye.basis.z * 9.6
	var env := Environment.new()
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("e5ecff")
	env.ambient_light_energy = 0.53
	eye.environment = env
	add_child(eye)
	var sky := MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2(1280,1280.0 / 3) * (15.0 / FOCAL)
	var paint := StandardMaterial3D.new()
	paint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	paint.albedo_texture = NIGHT
	quad.material = paint
	sky.mesh = quad
	sky.position = Vector3(0,230 * 15.0 / FOCAL,-15)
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
	_shade.size = Vector2(.398,1.288)
	var shadow := ShaderMaterial.new()
	shadow.shader = CONTACT
	_shade.material = shadow


func begin_frame(marks: bool) -> void:
	_used = 0
	_marks = marks


func end_frame() -> void:
	for i in range(_used, _pool.size()):
		_pool[i].hide()


func card(tile: int, pose: Transform3D, accent := 0, drawn := false, resting := true) -> void:
	if _used == _pool.size():
		var obj := MeshInstance3D.new()
		obj.mesh = _mesh
		var print_mat := ShaderMaterial.new()
		print_mat.shader = PRINT
		print_mat.set_shader_parameter("atlas", ATLAS)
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
	instance.show()
	instance.transform = pose
	var mat := instance.get_surface_override_material(0) as ShaderMaterial
	mat.set_shader_parameter("tile", tile)
	mat.set_shader_parameter("accent", accent)
	mat.set_shader_parameter("drawn", drawn)
	mat.set_shader_parameter("marks", _marks)
	instance.get_child(0).visible = resting
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if resting and pose.origin.y < 0.9 else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func hand_pose(center: Vector2, angle := 0.0, row := 0) -> Transform3D:
	var depth := HAND_DEPTH - row * .012
	var pos := (center - CENTER) * (depth / FOCAL)
	# 前排更靠近镜头，按牌头而非牌心对齐，避免层数改变时字印上跳。
	if row < 5:
		pos += HEAD.rotated(angle) * ((HAND_DEPTH - depth) / FOCAL)
	var axes := eye.basis * Basis(Vector3.RIGHT, PI / 2) * Basis(Vector3.UP, -angle)
	return Transform3D(axes, eye.transform * Vector3(pos.x,-pos.y,-depth))


func in_hand(rect: Rect2, row := 0) -> Transform3D:
	return hand_pose(Vector2(rect.get_center().x,rect.position.y + HEAD.y),0,row)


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
