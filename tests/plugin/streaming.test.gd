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
	var host := EdgarLoadableRenderer2D.new()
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
	var host := EdgarLoadableRenderer2D.new()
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
	var host := EdgarLoadableRenderer2D.new()
	var target := Node2D.new()
	host.target = target
	host.position = Vector2(-120, 66)
	host.scale = Vector2(2, 1)
	host.stream_mode = EdgarLoadableRenderer2D.StreamMode.TARGET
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
	var host := EdgarLoadableRenderer2D.new()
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
	var host := EdgarLoadableRenderer2D.new()
	host.level = preload("res://examples/shared/scene_2d_graph.edgar-graph")
	host.payload_scene = _scene()
	Vest.get_tree().root.add_child(host)
	expect(host.load_content())
	# A listener may immediately refresh a still-visible chunk.
	host.content_unloaded.connect(host.refresh_streaming, CONNECT_ONE_SHOT)
	host.stream_mode = EdgarLoadableRenderer2D.StreamMode.VIEWPORT
	host.payload_scene = scene
	expect(host.generate_and_render())
	expect_equal(host.tile_map_layers, [host.payload])
	expect_equal(String(host.payload.name), host.payload_name)
	expect_not(host.tile_map_layers[0].get_used_cells().is_empty())
	host.free()


func test_viewport_activation_and_deferred_generation() -> void:
	var host := EdgarLoadableRenderer2D.new()
	host.level = preload("res://examples/shared/scene_2d_graph.edgar-graph")
	host.generate_on_ready = true
	host.stream_mode = EdgarLoadableRenderer2D.StreamMode.VIEWPORT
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


func test_last_observer_leaving_releases_chunk_including_disconnects() -> void:
	var host := EdgarLoadableRenderer2D.new()
	host.payload_scene = _scene()
	host.stream_mode = EdgarLoadableRenderer2D.StreamMode.TARGET
	host.bounds = Rect2(0, 0, 100, 100)
	host.preload_margin = 0
	host.unload_margin = 5
	var a := Node2D.new()
	var b := Node2D.new()
	var parent := Node2D.new()
	Vest.get_tree().root.add_child(parent)
	parent.add_child(a)
	parent.add_child(b)
	parent.add_child(host)
	host.targets = [a, b]
	a.position = Vector2(30, 50)
	b.position = Vector2(300, 40)
	host.refresh_streaming()
	expect(host.is_loaded())
	var initial := host.payload
	a.position.x = -55
	b.position.x = 103
	host.refresh_streaming()
	expect_equal(host.payload, initial)
	b.queue_free()
	host.refresh_streaming()
	expect_not(host.is_loaded())
	await Vest.get_tree().process_frame
	a.position.x = 26
	host.refresh_streaming()
	expect(host.is_loaded())
	a.free()
	host.refresh_streaming()
	expect_not(host.is_loaded())
	parent.free()


func test_manual_stream_accepts_simulation_positions_and_no_avatar_nodes() -> void:
	var chunk := EdgarLoadableRenderer2D.new()
	chunk.payload_scene = _scene()
	chunk.bounds = Rect2(50, 100, 25, 25)
	chunk.preload_margin = 0
	chunk.unload_margin = 5
	chunk.position = Vector2(412, 280)
	chunk.scale = Vector2(0.75, 1.25)
	chunk.rotation = 0.4
	Vest.get_tree().root.add_child(chunk)
	var near := chunk.to_global(Vector2(60, 105))
	var far := chunk.to_global(Vector2(82, 105))
	chunk.refresh_for_positions([far, near])
	expect(chunk.is_loaded())
	chunk.refresh_for_positions([chunk.to_global(Vector2(78, 105))])
	expect(chunk.is_loaded())
	chunk.refresh_for_positions([far, Vector2.INF])
	expect_not(chunk.is_loaded())
	chunk.refresh_for_positions([near])
	expect(chunk.is_loaded())
	chunk.refresh_for_positions([])
	expect_not(chunk.is_loaded())
	chunk.free()
