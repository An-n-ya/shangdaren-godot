extends SceneTree
## 通过 Godot 的实际手牌分组和投影参数生成 Blender 布景。
func columns(t: Transform3D) -> Array:
	var p := Projection(t)
	var result := []
	for i in 4:
		result.append([p[i].x,p[i].y,p[i].z,p[i].w])
	return result


func _initialize() -> void:
	var view = load("res://scenes/Main.tscn").instantiate()
	view._preferences_path = ""
	root.add_child(view)
	await process_frame
	await view._run_demo("desk", "")
	for i in 4:
		await process_frame
	var desk = view._desk
	var cards := []
	var river: int = view.game.river.size()
	var hand: int = view._hand_slots.size()
	for i in desk._used:
		var ob: MeshInstance3D = desk._pool[i]
		var tile: int = ob.get_surface_override_material(0).get_shader_parameter("tile")
		var group := "River" if i < river else ("Hand" if i >= desk._used - hand else "Meld")
		cards.append({"name": "%s %02d %s" % [group,i,Rules.char_of(tile)], "tile":tile, "transform":columns(ob.transform)})
	var file := FileAccess.open(ProjectSettings.globalize_path("res://").path_join("../art/layout.json"),FileAccess.WRITE)
	var rows := PackedStringArray()
	for card in cards:
		rows.append(JSON.stringify(card,"",true,true))
	file.store_string('{\n"camera": %s,\n"cards": [\n%s\n]\n}\n' % [
		JSON.stringify(columns(desk.eye.transform),"",true,true), ",\n".join(rows)])
	print(cards.size(), " cards")
	quit()
