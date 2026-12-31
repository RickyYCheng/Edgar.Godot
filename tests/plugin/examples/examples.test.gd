# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

extends VestTest

const Guide := preload("res://examples/shared/guide.gd")


func test_each_demo_owns_its_scene_and_uses_only_local_or_shared_assets() -> void:
	var directories := {}
	for path: String in Guide.SCENES:
		var directory := path.get_base_dir() + "/"
		expect_not(directories.has(directory), directory)
		directories[directory] = true
		var packed := load(path) as PackedScene
		var state := packed.get_state()
		expect_equal(state.get_node_instance(0), null, path)
		var root := packed.instantiate()
		var script: Script = root.get_script()
		expect(script.resource_path.begins_with(directory), script.resource_path)
		root.free()
		_check_dependencies(path, directory)


func _check_dependencies(scene: String, directory: String) -> void:
	var visited := {}
	var pending: Array[String] = [scene]
	while not pending.is_empty():
		var path: String = pending.pop_back()
		if visited.has(path):
			continue
		visited[path] = true
		for dependency in ResourceLoader.get_dependencies(path):
			var target := dependency.get_slice("::", 2)
			if target.is_empty():
				target = dependency.get_slice("::", 0)
				if target.begins_with("uid://"):
					target = ResourceUID.get_id_path(ResourceUID.text_to_id(target))
			if not target.begins_with("res://examples/"):
				continue
			expect(target.begins_with(directory) or target.begins_with("res://examples/shared/"),
					"%s requires %s through %s" % [scene, target, path])
			if target.get_extension() in ["tscn", "gd", "tres", "edgar-graph"]:
				pending.append(target)


func test_only_the_scenes_demonstrating_a_feature_mount_its_nodes() -> void:
	for path: String in Guide.SCENES:
		var root: Node = load(path).instantiate()
		var demo := path.get_file().get_basename()
		var sight := demo in ["lantern_light", "two_wicks"]
		var coop := sight or demo == "room_by_room"
		expect_equal(root.has_node("Party"), coop, path)
		expect_equal(root.has_node("World/Rook"), coop, path)
		expect_equal(root.has_node("World/Fog"), sight, path)
		expect_equal(root.has_node("TeamSight"), sight, path)
		expect_equal(root.has_node("FogSync"), sight, path)
		if sight:
			expect_equal(root.get_node("FogSync").get_script(), preload("res://examples/shared/network/fog_channel.gd"), path)
		expect_equal(root.has_node("Minimap/Veil"), sight, path)
		expect_equal(root.has_node("Spawner"), demo == "two_wicks", path)
		expect_equal(root.has_node("Tuner"), demo == "room_by_room", path)
		expect_equal(root.has_node("Diagram"), demo == "secret_passages", path)
		expect_equal(root.has_node("HUD/Survey"), demo == "the_old_mine", path)
		expect_equal(root.has_node("Patrols"), demo == "the_belfry", path)
		root.free()


func _tap(key: Key) -> void:
	var event := InputEventKey.new()
	event.keycode = key
	event.pressed = true
	Vest.get_tree().root.push_input(event, true)
	event.pressed = false
	Vest.get_tree().root.push_input(event, true)


func test_detached_previews_leave_no_orphan_nodes() -> void:
	var before := Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)
	for path in Guide.SCENES:
		var scene: Node = load(path).instantiate()
		scene.free()
		expect_equal(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT), before)
	var survey := preload("res://examples/scene_rooms/survey.gd").new()
	survey.free()
	expect_equal(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT), before)


func test_examples_host_switches_children_without_replacing_the_project_scene() -> void:
	var tree := Vest.get_tree()
	var previous := tree.current_scene
	var host := preload("res://examples/examples.tscn").instantiate()
	host.start_page = Guide.SCENES.size()
	tree.root.add_child(host)
	tree.current_scene = host
	expect_equal(load(ProjectSettings.get_setting("application/run/main_scene")), preload("res://examples/examples.tscn"))
	expect_equal(host.active.hud.page, 0)
	var original: WeakRef = weakref(host.active)
	_tap(KEY_2)
	_tap(KEY_3)
	await tree.process_frame
	expect_equal(host.active.hud.page, 2)
	expect_equal(original.get_ref(), null)
	for index in [6, 3, 4, 5, 0, 1, 2]:
		_tap(KEY_1 + index)
		await tree.process_frame
		expect_equal(tree.current_scene, host)
		expect_equal(host.get_child_count(), 1)
		expect_equal(host.active.hud.page, index)
		expect_equal(host.active.scene_file_path, Guide.SCENES[index])
	var same: int = host.active.get_instance_id()
	host.select(-1)
	host.select(Guide.SCENES.size())
	host.select(2)
	await tree.process_frame
	expect_equal(host.active.get_instance_id(), same)
	tree.current_scene = previous
	host.free()


func test_an_embedded_example_leaves_scene_navigation_to_its_parent() -> void:
	var tree := Vest.get_tree()
	var previous := tree.current_scene
	var parent := Node.new()
	tree.root.add_child(parent)
	tree.current_scene = parent
	var embedded: Node = load(Guide.SCENES[0]).instantiate()
	parent.add_child(embedded)
	_tap(KEY_TAB)
	expect_not(embedded.hud.menu)
	_tap(KEY_2)
	expect_equal(tree.current_scene, parent)
	tree.current_scene = previous
	parent.free()


func test_switching_real_scenes_by_key_menu_and_click() -> void:
	var tree := Vest.get_tree()
	var previous := tree.current_scene
	var initial: Node = load(Guide.SCENES[0]).instantiate()
	tree.root.add_child(initial)
	tree.current_scene = initial
	for index in [1, 2, 6, 3, 4, 5, 0]:
		_tap(KEY_1 + index)
		await tree.process_frame
		await tree.process_frame
		expect_equal(tree.current_scene.hud.page, index)
		expect_equal(tree.current_scene.scene_file_path, Guide.SCENES[index])
	_tap(KEY_TAB)
	_tap(KEY_UP)
	_tap(KEY_ENTER)
	await tree.process_frame
	await tree.process_frame
	expect_equal(tree.current_scene.hud.page, 6)
	_tap(KEY_TAB)
	var click := InputEventMouseButton.new()
	click.position = Vector2(480, 202)
	click.global_position = click.position
	click.pressed = true
	click.button_index = MOUSE_BUTTON_LEFT
	tree.root.push_input(click, true)
	click.pressed = false
	tree.root.push_input(click, true)
	await tree.process_frame
	await tree.process_frame
	expect_equal(tree.current_scene.hud.page, 0)
	var last := tree.current_scene
	tree.current_scene = previous
	last.free()
