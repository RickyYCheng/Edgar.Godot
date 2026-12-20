extends VestTest


func _scene(paths: Variant = null) -> PackedScene:
	var root := Node2D.new()
	var group := Node2D.new()
	group.name = "Rooms"
	root.add_child(group)
	group.owner = root
	var layer := TileMapLayer.new()
	layer.name = "Floor"
	group.add_child(layer)
	layer.owner = root
	if paths != null:
		root.set_meta("tile_map_layers", paths)
	var scene := PackedScene.new()
	expect_equal(scene.pack(root), OK)
	root.free()
	return scene


func test_same_frame_reload_rename_and_name_collision() -> void:
	var host := LoadableEdgarRenderer2D.new()
	var permanent := TileMapLayer.new()
	permanent.name = host.payload_name
	host.add_child(permanent)
	host.tile_map_layers = [permanent]
	host.payload_scene = _scene()
	Vest.get_tree().root.add_child(host)
	var events := []
	host.content_loaded.connect(func(node): events.append("in"))
	host.content_unloaded.connect(func(): events.append("out"))
	for i in 4:
		expect(host.load_content())
		expect(host.load_content())
		expect_equal(host.tile_map_layers.size(), 2)
		host.payload.name = "Renamed"
		host.unload_content()
		host.unload_content()
		expect_equal(host.tile_map_layers, [permanent])
		expect_equal(host.get_child_count(), 1)
	expect_equal(events.size(), 8)
	host.free()


func test_bad_paths_are_atomic_and_recoverable() -> void:
	var host := LoadableEdgarRenderer2D.new()
	var failures := []
	host.load_failed.connect(func(reason): failures.append(reason))
	for paths in [[], ["Floor"], [^"Rooms"], [^"Missing"], [^"Rooms/Floor", ^"Rooms/Floor"], [^"/root"]]:
		host.payload_scene = _scene(paths)
		expect_not(host.load_content())
		expect_empty(host.tile_map_layers)
		expect_not(host.is_loaded())
	expect_equal(failures.size(), 6)
	host.payload_scene = _scene([^"Rooms/Floor"])
	expect(host.load_content())
	host.payload_scene = null
	expect_not(host.is_loaded())
	expect_empty(host.tile_map_layers)
	host.free()


func test_target_hysteresis_and_tree_exit() -> void:
	var host := LoadableEdgarRenderer2D.new()
	var target := Node2D.new()
	host.target = target
	host.position = Vector2(-120, 66)
	host.scale = Vector2(2, 1)
	host.stream_mode = LoadableEdgarRenderer2D.StreamMode.TARGET
	host.bounds = Rect2(0, 0, 100, 100)
	host.preload_margin = 5
	host.unload_margin = 10
	host.payload_scene = _scene()
	var root := Vest.get_tree().root
	root.add_child(target)
	root.add_child(host)
	for distance in [110, 104, 110, 116, 99]:
		target.global_position = host.to_global(Vector2(distance, 10))
		var before := host.is_loaded()
		host.refresh_streaming()
		expect_equal(host.is_loaded(), distance < (115 if before else 105))
	root.remove_child(host)
	expect_not(host.is_loaded())
	expect_empty(host.tile_map_layers)
	root.add_child(host)
	host.refresh_streaming()
	expect(host.is_loaded())
	target.free()
	host.refresh_streaming()
	expect_not(host.is_loaded())
	host.free()


func test_external_payload_removal_and_recovery() -> void:
	var host := LoadableEdgarRenderer2D.new()
	host.payload_scene = _scene()
	Vest.get_tree().root.add_child(host)
	expect(host.load_content())
	var instance := host.payload
	host.remove_child(instance)
	expect_empty(host.tile_map_layers)
	expect_not(host.is_loaded())
	instance.free()
	expect(host.load_content())
	host.payload.free()
	expect_empty(host.tile_map_layers)
	expect(host.load_content())
	expect_equal(host.tile_map_layers.size(), 1)
	host.free()


func test_root_layer_keeps_source_name_after_mount_and_replacement() -> void:
	var root := TileMapLayer.new()
	root.name = "col"
	root.tile_set = preload("res://examples/shared/old_tile_set.tres")
	var scene := PackedScene.new()
	expect_equal(scene.pack(root), OK)
	root.free()
	var host := LoadableEdgarRenderer2D.new()
	host.level = preload("res://examples/shared/scene_2d_graph.edgar-graph")
	host.payload_scene = _scene()
	Vest.get_tree().root.add_child(host)
	expect(host.load_content())
	# A listener may immediately refresh a still-visible chunk.
	host.content_unloaded.connect(host.refresh_streaming, CONNECT_ONE_SHOT)
	host.stream_mode = LoadableEdgarRenderer2D.StreamMode.VIEWPORT
	host.payload_scene = scene
	expect(host.generate_and_render())
	expect_equal(host.tile_map_layers, [host.payload])
	expect_equal(String(host.payload.name), host.payload_name)
	expect_not(host.tile_map_layers[0].get_used_cells().is_empty())
	host.free()


func test_viewport_activation_and_deferred_generation() -> void:
	var host := LoadableEdgarRenderer2D.new()
	host.level = preload("res://examples/shared/scene_2d_graph.edgar-graph")
	host.generate_on_ready = true
	host.stream_mode = LoadableEdgarRenderer2D.StreamMode.VIEWPORT
	host.payload_scene = preload("res://examples/loadable/payload.tscn")
	host.bounds = Rect2(0, 0, 120, 120)
	host.position = Vector2(-400, 0)
	Vest.get_tree().root.add_child(host)
	expect_not(host.layout.is_empty())
	host.refresh_streaming()
	expect_not(host.is_loaded())
	host.position.x = -130
	host.refresh_streaming()
	expect(host.is_loaded())
	expect_not(host.tile_map_layers[0].get_used_cells().is_empty())
	host.position.x = -230
	host.refresh_streaming()
	expect(host.is_loaded())
	host.position.x = -400
	host.refresh_streaming()
	expect_not(host.is_loaded())
	host.free()
