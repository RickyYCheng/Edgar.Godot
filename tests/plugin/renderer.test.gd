extends VestTest

const GRAPH := preload("res://examples/shared/scene_2d_graph.edgar-graph")
const TILES := preload("res://examples/shared/old_tile_set.tres")


func _host() -> EdgarRenderer2D:
	var host := EdgarRenderer2D.new()
	host.level = GRAPH
	host.seed = 42
	var layer := TileMapLayer.new()
	layer.name = "col"
	layer.tile_set = TILES
	layer.position = Vector2(48, -17)
	host.add_child(layer)
	host.tile_map_layers = [layer]
	return host


func test_ready_and_offset_modes_do_not_accumulate_translation() -> void:
	var host := _host()
	var layer := host.tile_map_layers[0]
	var initial := layer.position
	host.generate_on_ready = true
	var jobs := []
	host.room_rendered.connect(func(_layer, room, transform): jobs.append(room.room))
	Vest.get_tree().root.add_child(host)
	expect_equal(jobs.size(), 2)
	var cells := layer.get_used_cells()
	expect_not(cells.is_empty())
	host.anchor_offset_mode = EdgarRenderer2D.AnchorOffsetMode.OFFSET_TILEMAP
	host.render()
	host.render()
	expect_equal(layer.position, initial + host.anchor_offset * Vector2(TILES.tile_size))
	var offset := Vector2i(host.anchor_offset)
	for cell in cells:
		expect(layer.get_cell_source_id(cell - offset) >= 0)
	host.anchor_offset_mode = EdgarRenderer2D.AnchorOffsetMode.OFFSET_CELL_COORD
	host.render()
	expect_equal(layer.position, initial)
	expect_equal(layer.get_used_cells().size(), cells.size())
	host.free()


func test_failed_template_resolution_does_not_clear_old_tiles() -> void:
	var host := _host()
	var errors := []
	host.render_failed.connect(func(message): errors.append(message))
	expect(host.generate_and_render())
	var layer := host.tile_map_layers[0]
	var previous := layer.get_used_cells()
	for path in ["res://nonexistent.tscn", "res://nonexistent.tmj", "res://examples/dungeon/dungeon.tscn"]:
		host.layout.rooms[1].template = path
		host.render()
		expect_equal(layer.get_used_cells(), previous)
	expect_equal(errors.size(), 3)
	host.layout.rooms[1].erase("position")
	host.render()
	expect_equal(errors.size(), 4)
	expect_equal(layer.get_used_cells(), previous)
	host.free()


func test_inclusions_win_and_duplicate_layers_only_render_once() -> void:
	var host := _host()
	var layer := host.tile_map_layers[0]
	host.tile_map_layers.append(layer)
	layer.set_meta("room_exceptions", {"Room 0": true})
	layer.set_meta("room_inclusions", {"Room 0": true})
	layer.set_meta("edgar_layer_exceptions", {0: true})
	layer.set_meta("edgar_layer_inclusions", {0: true})
	layer.set_meta("tile_inclusions", {Vector4i.ZERO: true})
	layer.set_meta("tile_exceptions", {Vector4i.ZERO: true})
	var rooms := []
	host.room_rendered.connect(func(_layer, room, _transform): rooms.append(room.room))
	expect(host.generate_and_render())
	expect_equal(rooms, ["Room 0"])
	expect_not(layer.get_used_cells().is_empty())
	for cell in layer.get_used_cells():
		expect_equal(layer.get_cell_atlas_coords(cell), Vector2i.ZERO)
	host.free()


func test_marker_parent_transform_source_pixel_scale_and_offsets() -> void:
	var host := _host()
	var markers := Node2D.new()
	markers.position = Vector2(8, -16)
	var point := Marker2D.new()
	point.position = Vector2(8, 32)
	markers.add_child(point)
	var line := Line2D.new()
	line.position = Vector2(-8, 16)
	line.points = [Vector2.ZERO, Vector2(32, 16)]
	markers.add_child(line)
	var poly := Polygon2D.new()
	poly.offset = Vector2(8, 16)
	poly.polygon = [Vector2.ZERO, Vector2(16, 0), Vector2(16, 16)]
	markers.add_child(poly)
	var data := []
	host.marker_post_process.connect(func(_r, _l, _m, value): data.append(value))
	var placement := EdgarRoomTransform2D.new(Rect2i(0, 0, 4, 6), Rect2i(2, 3, 6, 4), 1)
	host._emit_markers(markers, host.tile_map_layers[0], placement, Vector2(16, 16))
	expect_equal(data[0], Vector2(3, 6))
	expect_equal(data[1], PackedVector2Array([Vector2(2, 7), Vector2(3, 5)]))
	expect_equal(data[2][0], Vector2(2, 6))
	markers.free()
	host.free()


func test_minimap_uses_room_local_door_lines_and_transformed_layer() -> void:
	var host := _host()
	var map := EdgarMinimap2D.new()
	var target := Node2D.new()
	host.add_child(map)
	host.add_child(target)
	map.renderer = host
	map.source_layer = host.tile_map_layers[0]
	map.target = target
	map.size = Vector2(280, 190)
	Vest.get_tree().root.add_child(host)
	expect(host.generate_and_render())
	expect_equal(map._rooms[0].doors[0], map._rooms[1].doors[0])
	map.source_layer.rotation = 0.23
	target.global_position = map.source_layer.to_global(Vector2(40, -12))
	map._process(0)
	expect(map.marker.is_equal_approx(Vector2(2.5, -0.75)))
	host.remove_child(target)
	map._process(0)
	expect_equal(map.marker, Vector2.INF)
	host.add_child(target)
	map._process(0)
	expect(map.marker.is_finite())
	map.target = null
	expect_equal(map.marker, Vector2.INF)
	expect_not(map.is_processing())
	host.free()


func _render_async(host: EdgarRenderer2D, results: Array) -> void:
	results.append(await host.generate_and_render_async(1, 0))


func test_await_and_manual_generation_agree_on_placement_and_events() -> void:
	var host := _host()
	var tree := Vest.get_tree()
	tree.root.add_child(host)
	var events := []
	host.layout_generated.connect(func(_layout): events.append("layout"))
	host.render_completed.connect(func(): events.append("render"))
	expect(host.generate_and_render())
	var expected := host.layout.duplicate(true)
	var offset := host.anchor_offset
	var cells := host.tile_map_layers[0].get_used_cells()
	host.seed = 42
	var start := Engine.get_process_frames()
	expect(await host.generate_and_render_async(1, 0))
	expect(Engine.get_process_frames() > start)
	expect_equal(host.layout, expected)
	expect_equal(host.anchor_offset, offset)
	expect_equal(host.tile_map_layers[0].get_used_cells(), cells)
	expect_equal(events, ["layout", "render", "layout", "render"])
	host.seed = 42
	expect_equal(await host.generate_layout_async(1, 0), expected)
	expect_equal(events.back(), "layout")
	expect_not(host.is_generating())
	host.free()


func test_cancelled_layout_keeps_tiles_and_resolves_await_on_exit() -> void:
	var host := _host()
	var tree := Vest.get_tree()
	tree.root.add_child(host)
	expect(host.generate_and_render())
	var before := host.layout
	var cells := host.tile_map_layers[0].get_used_cells()
	var published := []
	host.layout_generated.connect(func(_layout): published.append(true))
	var results := []
	for reason in ["cancel", "seed", "replace", "edit", "exit"]:
		_render_async(host, results)
		expect(host.is_generating())
		expect_not(host.generate_and_render())
		expect_not(await host.generate_and_render_async())
		await tree.process_frame
		match reason:
			"cancel": host.cancel_generation()
			"seed": host.seed = 17
			"replace": host.level = GRAPH.duplicate() as EdgarGraphResource
			"edit": host.level.emit_changed()
			"exit": tree.root.remove_child(host)
		expect_not(host.is_generating())
		expect(is_same(host.layout, before))
		expect_equal(host.tile_map_layers[0].get_used_cells(), cells)
	expect_equal(results, [false, false, false, false, false])
	expect(published.is_empty())
	tree.root.add_child(host)
	expect(await host.generate_and_render_async(1, 0))
	expect_equal(published, [true])
	_render_async(host, results)
	host.free()
	await tree.process_frame
	expect_equal(results, [false, false, false, false, false, false])


func test_async_runs_can_be_discarded_and_restart_from_callbacks() -> void:
	var generator := EdgarGodotGenerator.from_resource(GRAPH)
	var expected := generator.generate_layout_with_seed_injection(42)
	var completed := []
	_restart_from_await(generator, completed)
	generator.cancel_generation()
	expect(generator.is_generating())
	for frame in 20:
		if completed.size() == 2:
			break
		await Vest.get_tree().process_frame
	expect_equal(completed, [{}, expected])
	expect_not(generator.is_generating())
	expect_equal(await EdgarGodotGenerator.from_resource(GRAPH).generate_layout_async(42, 1, 0), expected)


func _restart_from_await(generator: EdgarGodotGenerator, completed: Array) -> void:
	completed.append(await generator.generate_layout_async(42, 1, 0))
	completed.append(await generator.generate_layout_async(42, 1, 0))


func test_async_random_graph_uses_the_current_link_seed() -> void:
	var example := preload("res://examples/random_graph/random_graph_test.gd").new()
	example.graph_seed = 36
	example.seed = 28
	var first := await example.generate_layout_async()
	expect(not first.is_empty())
	var links := example.links.duplicate(true)
	example.graph_seed += 1
	var second := await example.generate_layout_async()
	expect(not second.is_empty() and links != example.links)
	example.free()


func test_generator_listener_can_supersede_a_renderer_request() -> void:
	for asynchronous in [false, true]:
		var host := _host()
		Vest.get_tree().root.add_child(host)
		var drawn := []
		var replacement := []
		host.render_completed.connect(func(): drawn.append(host.layout))
		host.generator.generation_finished.connect(func(_report):
			host.seed = 17
			replacement.append(host.generate_and_render())
			replacement.append(host.layout), CONNECT_ONE_SHOT)
		if asynchronous:
			expect_not(await host.generate_and_render_async(1, 0))
		else:
			expect_not(host.generate_and_render())
		expect_equal(replacement.size(), 2)
		expect(replacement[0])
		expect(is_same(host.layout, replacement[1]))
		expect_equal(drawn.size(), 1)
		host.free()


func test_generator_listener_can_invalidate_a_completed_layout_before_publication() -> void:
	for asynchronous in [false, true]:
		var host := _host()
		Vest.get_tree().root.add_child(host)
		expect(host.generate_and_render())
		var before := host.layout
		var changes := []
		host.layout_generated.connect(func(_layout): changes.append("layout"))
		host.render_completed.connect(func(): changes.append("draw"))
		for reason in ["seed", "level", "exit", "queue_free"]:
			var invalidate := func(_report):
				match reason:
					"seed": host.seed = 17
					"level": host.level = GRAPH.duplicate() as EdgarGraphResource
					"exit": Vest.get_tree().root.remove_child(host)
					"queue_free": host.queue_free()
			host.generator.generation_finished.connect(invalidate, CONNECT_ONE_SHOT)
			if asynchronous:
				expect_not(await host.generate_and_render_async(1, 0))
			else:
				expect_not(host.generate_and_render())
			expect(is_same(before, host.layout))
			if reason == "exit":
				Vest.get_tree().root.add_child(host)
		expect(changes.is_empty())
		host.free()


func test_cancellation_listener_can_clear_the_level_or_restart_with_the_new_seed() -> void:
	for action in ["seed", "level", "restart"]:
		var host := _host()
		Vest.get_tree().root.add_child(host)
		var pending := []
		_render_async(host, pending)
		var cancelled := []
		var on_finished := func(report):
			cancelled.append(report.status)
			if action == "restart":
				host.generate_layout()
			else:
				host.level = null
		host.generator.generation_finished.connect(on_finished, CONNECT_ONE_SHOT)
		if action == "level":
			host.level = GRAPH.duplicate() as EdgarGraphResource
		else:
			host.seed = 137
		expect_equal(cancelled, ["cancelled"])
		expect_equal(pending, [false])
		if action == "restart":
			var reference := _host()
			reference.seed = 137
			reference.generate_layout()
			expect_equal(host.layout, reference.layout)
			expect_equal(host.generator.generate_layout(), reference.generator.generate_layout())
			reference.free()
		else:
			expect(host.generator == null and host.level == null)
		host.free()
