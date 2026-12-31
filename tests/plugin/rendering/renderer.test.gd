# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

extends VestTest

const GRAPH := preload("res://examples/scene_rooms/mine.edgar-graph")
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


func test_fractional_anchor_uses_the_transformed_layers_cell_axes() -> void:
	var host := _host()
	var layer := host.tile_map_layers[0]
	host.rotation = -0.17
	layer.rotation = 0.63
	layer.scale = Vector2(-1.25, 0.75)
	layer.skew = 0.14
	Vest.get_tree().root.add_child(host)
	var original := layer.global_transform
	expect(host.generate_and_render())
	host.anchor_offset = Vector2(4.25, -3.5)
	var expected := original * (host.anchor_offset * Vector2(TILES.tile_size))
	host.anchor_offset_mode = EdgarRenderer2D.AnchorOffsetMode.OFFSET_TILEMAP
	for i in 2:
		host.render()
		expect(layer.global_position.is_equal_approx(expected))
	host.anchor_offset_mode = EdgarRenderer2D.AnchorOffsetMode.OFFSET_CELL_COORD
	host.render()
	expect(layer.global_transform.is_equal_approx(original))
	host.free()


func test_painted_origins_survive_scene_reload_duplication_and_mode_changes() -> void:
	var host := _host()
	host.name = "World"
	var first := host.tile_map_layers[0]
	first.owner = host
	var second := first.duplicate() as TileMapLayer
	second.name = "Backdrop"
	second.position = Vector2(-85, 32)
	second.set_meta("tiled_layer", "col")
	host.add_child(second)
	second.owner = host
	host.tile_map_layers.append(second)
	var original := [first.position, second.position]
	host.anchor_offset_mode = EdgarRenderer2D.AnchorOffsetMode.OFFSET_TILEMAP
	host.generate_layout()
	host.anchor_offset = Vector2(4.25, -3.5)
	expect(host.render())
	var painted := [first.position, second.position]
	expect_not_equal(painted, original)
	host.tile_map_layers.reverse()
	var scene := PackedScene.new()
	expect_equal(scene.pack(host), OK)
	for copy: EdgarRenderer2D in [scene.instantiate(), host.duplicate(), scene.instantiate()]:
		var a := copy.get_node("col") as TileMapLayer
		var b := copy.get_node("Backdrop") as TileMapLayer
		expect_equal([a.position, b.position], painted)
		expect(copy.render())
		expect_equal([a.position, b.position], painted)
		copy.tile_map_layers = [a]
		expect_equal(b.position, original[1])
		copy.anchor_offset_mode = EdgarRenderer2D.AnchorOffsetMode.OFFSET_CELL_COORD
		expect(copy.render())
		expect_equal(a.position, original[0])
		copy.free()
	var detached := scene.instantiate() as EdgarRenderer2D
	detached.tile_map_layers = []
	expect_equal([detached.get_node("col").position, detached.get_node("Backdrop").position], original)
	detached.free()
	expect_equal([first.position, second.position], painted)
	host.free()


func test_a_renderer_releases_external_layer_offsets_on_replacement_and_exit() -> void:
	var host := _host()
	var layer := host.tile_map_layers[0]
	var initial := layer.position
	var root := Vest.get_tree().root
	root.add_child(host)
	layer.reparent(root, false)
	host.anchor_offset_mode = EdgarRenderer2D.AnchorOffsetMode.OFFSET_TILEMAP
	expect(host.generate_and_render())
	expect_not_equal(layer.position, initial)
	host.tile_map_layers = []
	expect_equal(layer.position, initial)
	host.tile_map_layers = [layer]
	host.render()
	expect_equal(layer.position, initial + host.anchor_offset * Vector2(TILES.tile_size))
	host.free()
	expect_equal(layer.position, initial)
	layer.free()


func test_failed_template_resolution_does_not_clear_old_tiles() -> void:
	var host := _host()
	var errors := []
	host.render_failed.connect(func(message): errors.append(message))
	expect(host.generate_and_render())
	var layer := host.tile_map_layers[0]
	var previous := layer.get_used_cells()
	for path in ["res://nonexistent.tscn", "res://nonexistent.tmj", "res://examples/minimap/the_vault.tscn"]:
		host.layout.rooms[1].template = path
		host.render()
		expect_equal(layer.get_used_cells(), previous)
	expect_equal(errors.size(), 3)
	host.layout.rooms[1].erase("position")
	host.render()
	expect_equal(errors.size(), 4)
	expect_equal(layer.get_used_cells(), previous)
	host.free()


func test_invalid_filter_on_a_later_layer_stops_before_clearing_any_tiles() -> void:
	var host := _host()
	expect(host.generate_and_render())
	var first := host.tile_map_layers[0]
	var previous := first.tile_map_data
	var second := TileMapLayer.new()
	host.add_child(second)
	host.tile_map_layers.append(second)
	var events := []
	host.clear_tiles.connect(func(_renderer, _layer): events.append("clear"))
	host.render_failed.connect(func(_reason): events.append("error"))
	second.set_meta("room_inclusions", ["Room 0"])
	host.render()
	second.remove_meta("room_inclusions")
	second.set_meta("tiled_layer", 4)
	host.render()
	expect_equal(events, ["error", "error"])
	expect_equal(first.tile_map_data, previous)
	host.free()


func test_room_selection_is_safe_to_query_before_preparing_a_render() -> void:
	var renderer := EdgarRenderer2D.new()
	var layer := TileMapLayer.new()
	var room := {"room": "Vault", "edgar_layer": 1.0}
	expect(renderer.accepts_room(layer, room))
	expect_not(renderer.accepts_room(null, room))
	expect_not(renderer.accepts_room(layer, {}))
	for index in [-1, [], INF, NAN, 0.5]:
		expect_not(renderer.accepts_room(layer, {"room": "Vault", "edgar_layer": index}))
	for filter in ["Vault", ["Vault"], {"Vault": "yes"}, {"Vault": 2}]:
		layer.set_meta("room_inclusions", filter)
		expect_not(renderer.accepts_room(layer, room))
	layer.set_meta("room_inclusions", {&"Vault": 1})
	expect(renderer.accepts_room(layer, {"room": &"Vault"}))
	layer.set_meta("room_exceptions", {"Vault": true})
	expect(renderer.accepts_room(layer, room))
	layer.set_meta("edgar_layer_exceptions", {1: "no"})
	expect_not(renderer.accepts_room(layer, room))
	layer.set_meta("edgar_layer_exceptions", {1: 0})
	expect(renderer.accepts_room(layer, room))
	layer.free()
	renderer.free()


func test_invalid_filter_entries_and_room_indices_preserve_the_previous_frame() -> void:
	var host := _host()
	expect(host.generate_and_render())
	var first := host.tile_map_layers[0]
	var previous := first.tile_map_data
	var other := TileMapLayer.new()
	host.add_child(other)
	host.tile_map_layers.append(other)
	var issues := []
	var cleared := []
	host.render_failed.connect(func(reason): issues.append(reason))
	host.clear_tiles.connect(func(_renderer, layer): cleared.append(layer.name))
	var invalid := {
		"room_inclusions": {"Room 0": "yes"},
		"room_exceptions": {4: false},
		"edgar_layer_inclusions": {"0": true},
		"edgar_layer_exceptions": {-1: true},
		"tile_inclusions": {Vector2i.ZERO: true},
		"tile_exceptions": {Vector4i.ZERO: null},
	}
	for key in invalid:
		other.set_meta(key, invalid[key])
		host.render()
		other.remove_meta(key)
	var indices := [-1, NAN, INF, 0.5]
	for index in indices:
		host.layout.rooms[0].edgar_layer = index
		host.render()
	expect_equal(issues.size(), invalid.size() + indices.size())
	expect_empty(cleared)
	expect_equal(first.tile_map_data, previous)
	other.set_meta("room_inclusions", {&"Room 0": 1})
	expect(host.generate_and_render())
	expect_equal(cleared.size(), 2)
	host.free()


func test_unavailable_configured_layers_do_not_signal_a_successful_draw() -> void:
	var host := _host()
	var events := []
	host.render_completed.connect(func(): events.append("done"))
	host.render_failed.connect(func(_reason): events.append("failed"))
	host.tile_map_layers[0].queue_free()
	expect_not(host.generate_and_render())
	host.tile_map_layers.clear()
	# The streaming examples generate the layout before they create room layers.
	expect(host.generate_and_render())
	expect_equal(events, ["failed", "done"])
	host.free()


func test_clearing_a_layer_cannot_change_the_prepared_tile_selection() -> void:
	var host := _host()
	var layer := host.tile_map_layers[0]
	var filter := {Vector4i.ZERO: true}
	layer.set_meta("tile_inclusions", filter)
	host.clear_tiles.connect(func(_renderer, target):
		filter.clear()
		target.set_meta("tiled_layer", "another")
	, CONNECT_ONE_SHOT)
	expect(host.generate_and_render())
	expect_not(layer.get_used_cells().is_empty())
	for cell in layer.get_used_cells():
		expect_equal(layer.get_cell_atlas_coords(cell), Vector2i.ZERO)
	host.render()
	expect_empty(layer.get_used_cells())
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


class SwapRenderer extends EdgarRenderer2D:
	const OUTLINE := [Vector2i.ZERO, Vector2i(12, 0), Vector2i(12, 1), Vector2i(0, 1)]

	func _load_room(_template: String, _proxy: GDScript = null) -> Node:
		var room := Node2D.new()
		room.set_meta("lnk", {"boundary": OUTLINE})
		var source := TileMapLayer.new()
		source.name = "Floor"
		source.tile_set = TILES
		room.add_child(source)
		for x in 12:
			source.set_cell(Vector2i(x, 0), 0, Vector2i(3 + x % 2, 0))
		return room


func test_repeated_tile_swaps_are_local_to_each_operation_and_respect_source_filters() -> void:
	var host := SwapRenderer.new()
	var output := TileMapLayer.new()
	output.name = "Floor"
	output.tile_set = TILES
	host.add_child(output)
	host.tile_map_layers = [output]
	var room := {"room": "Hall", "template": "memory", "position": Vector2i.ZERO,
			"outline": SwapRenderer.OUTLINE}
	host.layout = {"rooms": [room]}
	for op in [4, 0, 4]:
		room.transformation = op
		output.set_meta("tile_inclusions", {Vector4i(0, 3, 0, 0): true} if op == 0 else {})
		expect(host.render())
		for x in 12:
			var expected := Vector2i(4 - x % 2, 0)
			if op == 0:
				expected = Vector2i(3, 0) if x % 2 == 0 else Vector2i(-1, -1)
			expect_equal(output.get_cell_atlas_coords(Vector2i(x, 0)), expected)
	room.transformation = 0
	output.set_meta("tile_exceptions", {Vector4i(0, 3, 0, 0): 1, Vector4i(0, 4, 0, 0): false})
	expect(host.render())
	expect_equal(output.get_used_cells().size(), 6)
	for cell in output.get_used_cells():
		expect_equal(output.get_cell_atlas_coords(cell), Vector2i(4, 0))
	host.free()


func test_a_nested_render_cannot_overwrite_the_callers_result() -> void:
	var host := _host()
	var failures := []
	var completed := []
	host.render_failed.connect(func(reason): failures.append(reason))
	host.render_completed.connect(func():
		completed.append(true)
		host.layout = {}
		expect_not(host.render())
	, CONNECT_ONE_SHOT)
	expect(host.generate_and_render())
	expect_equal(completed.size(), 1)
	expect_equal(failures.size(), 1)
	host.layout_generated.connect(func(fresh): fresh.rooms[0].erase("template"), CONNECT_ONE_SHOT)
	host.render_failed.connect(func(_reason): completed.append(host.generate_and_render()), CONNECT_ONE_SHOT)
	expect_not(host.generate_and_render())
	expect_equal(completed, [true, true])
	expect_equal(failures.size(), 2)
	host.free()


func test_freeing_the_target_from_clear_stops_painting_and_allows_a_retry() -> void:
	var host := _host()
	var events := []
	host.clear_tiles.connect(func(_renderer, layer): layer.free(), CONNECT_ONE_SHOT)
	host.render_completed.connect(func(): events.append("done"))
	host.render_failed.connect(func(_reason): events.append("failed"))
	host.room_rendered.connect(func(_layer, _room, _placement): events.append("room"))
	expect_not(host.generate_and_render())
	expect_equal(events, ["failed"])
	var replacement := TileMapLayer.new()
	replacement.name = "col"
	replacement.tile_set = TILES
	host.add_child(replacement)
	host.tile_map_layers = [replacement]
	expect(host.generate_and_render())
	expect_equal(events, ["failed", "room", "room", "done"])
	host.free()


func test_room_callbacks_cannot_keep_painting_a_replaced_layout_or_unmounted_layer() -> void:
	for remove_layer in [true, false]:
		var host := _host()
		var events := []
		host.room_rendered.connect(func(_layer, _room, _placement):
			events.append("room")
			if remove_layer:
				host.tile_map_layers.clear()
			else:
				host.layout = {}
		)
		host.post_process.connect(func(_r, _l, _name): events.append("post"))
		host.render_completed.connect(func(): events.append("done"))
		host.render_failed.connect(func(_reason): events.append("failed"))
		expect_not(host.generate_and_render())
		expect_equal(events, ["room", "failed"])
		host.free()


class MarkerRenderer extends EdgarRenderer2D:
	var borrowed: Node
	var pixels: Variant = Vector2(16, 16)

	func _load_room(_template: String, _proxy: GDScript = null) -> Node:
		if borrowed:
			return borrowed
		var source := Node2D.new()
		source.set_meta("lnk", {"boundary": PackedVector2Array([
			Vector2.ZERO, Vector2(4, 0), Vector2(4, 6), Vector2(0, 6)])})
		source.set_meta("origin_tile_size", pixels)
		var markers := Node2D.new()
		markers.name = "markers"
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
		source.add_child(markers)
		return source


func _marker_renderer() -> MarkerRenderer:
	var host := MarkerRenderer.new()
	var layer := TileMapLayer.new()
	host.add_child(layer)
	host.tile_map_layers = [layer]
	host.layout = {"rooms": [{"room": "Markers", "template": "memory", "transformation": 1,
		"position": Vector2i(2, 3), "outline": PackedVector2Array([
			Vector2.ZERO, Vector2(6, 0), Vector2(6, 4), Vector2(0, 4)])}]}
	return host


func test_an_invalid_loader_cannot_delete_a_live_node_or_clear_a_destination() -> void:
	var host := _marker_renderer()
	var events := []
	host.clear_tiles.connect(func(_renderer, _layer): events.append("clear"))
	host.render_failed.connect(func(_reason): events.append("error"))
	host.borrowed = host.tile_map_layers[0]
	host.render()
	expect_not(host.borrowed.is_queued_for_deletion())
	host.borrowed = null
	for invalid in ["16x16", Vector2i(0, 16), Vector2(-1, 8)]:
		host.pixels = invalid
		host.render()
	expect_equal(events, ["error", "error", "error", "error"])
	host.free()


func test_marker_parent_transform_source_pixel_scale_and_offsets() -> void:
	var host := _marker_renderer()
	var data := []
	host.marker_post_process.connect(func(_r, _l, _m, value): data.append(value))
	host.render()
	expect_equal(data.size(), 3)
	expect_equal(data[0], Vector2(3, 6))
	expect_equal(data[1], PackedVector2Array([Vector2(2, 7), Vector2(3, 5)]))
	expect_equal(data[2][0], Vector2(2, 6))
	host.free()


func test_marker_callbacks_can_remove_pending_siblings_and_stop_a_render() -> void:
	var host := _marker_renderer()
	var events := []
	host.marker_post_process.connect(func(_renderer, layer, marker, _value):
		events.append(marker.get_class())
		if marker is Marker2D:
			marker.get_parent().get_child(1).free()
		else:
			layer.queue_free()
	)
	host.room_rendered.connect(func(_layer, _room, _mapping): events.append("room"))
	host.render_failed.connect(func(_message): events.append("stop"))
	host.render()
	expect_equal(events, ["Marker2D", "Polygon2D", "stop"])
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
	results.append(await host.generate_and_render_async(host.seed, 1, 0))


func test_separate_generation_and_render_calls_report_their_own_result() -> void:
	var host := _host()
	var accepted := host.generate_layout()
	expect_not(accepted.is_empty())
	expect(is_same(accepted, host.layout))
	expect_empty(host.tile_map_layers[0].get_used_cells())
	expect(host.generator.begin_generation(42))
	expect_empty(host.generate_layout())
	expect(is_same(accepted, host.layout))
	host.cancel_generation()
	var nested := []
	host.clear_tiles.connect(func(_renderer, _layer): nested.append(host.render()))
	expect(host.render())
	expect_equal(nested, [false])
	expect_not(host.tile_map_layers[0].get_used_cells().is_empty())
	var issues := []
	host.render_failed.connect(func(reason): issues.append(reason))
	host.layout = {}
	expect_not(host.render())
	expect_equal(issues.size(), 1)
	host.free()


func test_superseded_layout_events_skip_painting_for_both_generation_modes() -> void:
	var host := _host()
	Vest.get_tree().root.add_child(host)
	host.generate_layout()
	var old := host.layout.duplicate(true)
	var events := []
	host.layout_generated.connect(func(_generated): host.layout = old.duplicate(true))
	host.clear_tiles.connect(func(_renderer, _layer): events.append("clear"))
	host.render_completed.connect(func(): events.append("render"))
	host.seed = 48
	expect_not(host.generate_and_render())
	host.seed = 48
	expect_not(await host.generate_and_render_async())
	expect_empty(events)
	expect_empty(host.tile_map_layers[0].get_used_cells())
	host.free()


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
	expect(await host.generate_and_render_async(host.seed, 1, 0))
	expect(Engine.get_process_frames() > start)
	expect_equal(host.layout, expected)
	expect_equal(host.anchor_offset, offset)
	expect_equal(host.tile_map_layers[0].get_used_cells(), cells)
	expect_equal(events, ["layout", "render", "layout", "render"])
	host.seed = 42
	expect_equal(await host.generate_layout_async(host.seed, 1, 0), expected)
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
	expect(await host.generate_and_render_async(host.seed, 1, 0))
	expect_equal(published, [true])
	_render_async(host, results)
	host.free()
	await tree.process_frame
	expect_equal(results, [false, false, false, false, false, false])


func test_async_runs_can_be_discarded_and_restart_from_callbacks() -> void:
	var generator := EdgarGodotGenerator.from_resource(GRAPH)
	var expected := generator.generate_layout(42)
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
	var example := preload("res://examples/random_graph/route_generator.gd").new()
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
			expect_not(await host.generate_and_render_async(host.seed, 1, 0))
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
				expect_not(await host.generate_and_render_async(host.seed, 1, 0))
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
			expect_equal(host.generator.generate_layout(137), reference.generator.generate_layout(137))
			reference.free()
		else:
			expect(host.generator == null and host.level == null)
		host.free()


func test_draft_assignment_and_repainting_do_not_resolve_a_generation_backend() -> void:
	var host := _host()
	expect(host.generate_and_render())
	var previous := host.layout
	var expected := host.tile_map_layers[0].get_used_cells()
	var graph := EdgarGraphResource.new()
	host.level = graph
	graph.minimum_room_distance = 3
	host.seed = 17
	expect_not(host.is_generating())
	expect(host.render())
	expect(is_same(previous, host.layout))
	expect_equal(host.tile_map_layers[0].get_used_cells(), expected)
	host.level = GRAPH
	expect(host.generate_and_render())
	host.free()


func test_off_tree_disposal_cancels_a_pending_frame_search_and_releases_the_graph() -> void:
	var host := _host()
	var graph := GRAPH.duplicate(true) as EdgarGraphResource
	host.level = graph
	var results := []
	_render_async(host, results)
	var job := host.generator
	expect(job.is_generating())
	expect(graph.changed.is_connected(host._on_level_changed.bind(host._level_binding.revision)))
	host.free()
	expect_not(job.is_generating())
	expect_equal(results, [false])
	await Vest.get_tree().process_frame
	expect_equal(results, [false])
	expect_not(graph.changed.has_connections())


func test_rebinding_a_detached_level_does_not_leave_stale_subscriptions() -> void:
	var root := Vest.get_tree().root
	var host := _host()
	var first := GRAPH.duplicate(true) as EdgarGraphResource
	var next := GRAPH.duplicate(true) as EdgarGraphResource
	host.level = first
	root.add_child(host)
	var previous := host.generator
	expect(first.changed.is_connected(host._on_level_changed.bind(host._level_binding.revision)))
	root.remove_child(host)
	host.level = next
	expect_not(first.changed.has_connections())
	expect_not(next.changed.has_connections())
	root.add_child(host)
	expect(next.changed.is_connected(host._on_level_changed.bind(host._level_binding.revision)))
	expect(host.generator != previous)
	expect(host.generate_and_render())
	host.free()


func test_a_level_notification_cannot_discard_a_generator_installed_by_an_earlier_listener() -> void:
	var host := EdgarRenderer2D.new()
	var first := GRAPH.duplicate(true) as EdgarGraphResource
	var next := GRAPH.duplicate(true) as EdgarGraphResource
	var replacement := EdgarGodotGenerator.from_resource(next)
	first.changed.connect(func():
		host.level = next
		host.generator = replacement
	, CONNECT_ONE_SHOT)
	host.level = first
	first.minimum_room_distance += 1
	expect_equal(host.generator, replacement)
	expect_not(first.changed.has_connections())
	host.free()
	expect_not(next.changed.has_connections())


func test_cancel_inside_frame_delivery_does_not_step_the_replacement_search() -> void:
	# A suspended coroutine retains its captured locals until it returns.
	var reference: WeakRef = await _replace_frame_search()
	await Vest.get_tree().process_frame
	expect_equal(reference.get_ref(), null)


func _replace_frame_search() -> WeakRef:
	var tree := Vest.get_tree()
	var generator := EdgarGodotGenerator.from_resource(GRAPH)
	var reference: WeakRef = weakref(generator)
	var expected := generator.generate_layout(17)
	tree.process_frame.connect(func():
		generator.cancel_generation()
		expect(generator.begin_generation(17))
	, CONNECT_ONE_SHOT)
	generator.generate_layout_async(42, 2147483647, 0)
	await tree.process_frame
	expect(generator.is_generating())
	var report := generator.step_generation(2147483647, 0)
	expect_equal(report.status, "success")
	expect_equal(report.layout, expected)
	return reference


func test_disposing_a_second_renderer_does_not_cancel_the_first_renderers_job() -> void:
	var owner := _host()
	var other := _host()
	other.generator = owner.generator
	var completed := []
	_render_async(owner, completed)
	expect(owner.is_generating())
	other.free()
	expect(owner.is_generating())
	expect_empty(completed)
	owner.cancel_generation()
	expect_equal(completed, [false])
	owner.free()


func test_a_finished_listener_can_start_a_manual_search_before_the_renderer_detaches() -> void:
	var host := _host()
	var generator := host.generator
	generator.generation_finished.connect(func(_report):
		expect(generator.begin_generation(17))
		host.level = null
	, CONNECT_ONE_SHOT)
	expect_empty(await host.generate_layout_async())
	expect(generator.is_generating())
	generator.cancel_generation()
	host.free()


func test_a_supplied_layout_reuses_placement_and_minimap_without_a_generator() -> void:
	var original := _host()
	var copy := _host()
	copy.level = null
	var map := EdgarMinimap2D.new()
	map.renderer = copy
	copy.add_child(map)
	Vest.get_tree().root.add_child(original)
	Vest.get_tree().root.add_child(copy)
	expect(original.generate_and_render())
	var saved := original.layout.duplicate(true)
	var events := []
	copy.layout_generated.connect(func(current):
		events.append("layout")
		expect_equal(copy.anchor_offset, original.anchor_offset)
		expect_not(copy.apply_layout(current.duplicate(true)))
	)
	copy.render_completed.connect(func(): events.append("draw"))
	expect(copy.apply_layout(saved))
	expect_equal(events, ["layout"])
	expect_equal(map._rooms.size(), saved.rooms.size())
	expect(copy.render())
	expect_equal(events, ["layout", "draw"])
	expect_equal(copy.tile_map_layers[0].tile_map_data, original.tile_map_layers[0].tile_map_data)
	expect_equal(copy.generator, null)
	for key in ["position", "template", "is_pivot", "outline", "transformation"]:
		var invalid := saved.duplicate(true)
		invalid.rooms[0][key] = null
		expect_not(copy.apply_layout(invalid))
		expect(is_same(copy.layout, saved))
		expect_equal(copy.anchor_offset, original.anchor_offset)
	expect_not(copy.apply_layout({}))
	expect_equal(events, ["layout", "draw"])
	copy.free()
	original.free()


func test_a_supplied_layout_cannot_interrupt_a_search_or_paint_pass() -> void:
	var host := _host()
	Vest.get_tree().root.add_child(host)
	var saved := host.generate_layout().duplicate(true)
	var results := []
	_render_async(host, results)
	expect(host.is_generating())
	expect_not(host.apply_layout(saved))
	host.cancel_generation()
	expect_equal(results, [false])
	host.clear_tiles.connect(func(_renderer, _layer): expect_not(host.apply_layout(saved)))
	expect(host.render())
	host.generator.generation_finished.connect(func(_report):
		expect(host.apply_layout(saved)), CONNECT_ONE_SHOT)
	expect_not(host.generate_and_render())
	expect(is_same(host.layout, saved))
	host.free()


class _GameRenderer extends EdgarRenderer2D:
	var calls: Array[String] = []

	func _init() -> void: pass
	func _enter_tree() -> void: pass
	func _ready() -> void: pass
	func _exit_tree() -> void: pass
	func _notification(_what: int) -> void: pass

	func _clear_tiles(layer: TileMapLayer) -> void:
		calls.append("clear")
		super(layer)

	func _post_process(_layer: TileMapLayer, _name: String) -> void:
		calls.append("post")


func test_renderer_hooks_and_owned_search_survive_game_lifecycle_overrides() -> void:
	var root := Vest.get_tree().root
	var graph := GRAPH.duplicate(true) as EdgarGraphResource
	var host := _GameRenderer.new()
	host.level = graph
	host.generate_on_ready = true
	var layer := TileMapLayer.new()
	layer.name = "col"
	layer.tile_set = TILES
	host.add_child(layer)
	host.tile_map_layers = [layer]
	host.clear_tiles.connect(func(_host, _layer): host.calls.append("event"))
	var pending := []
	for cycle in 3:
		host.calls.clear()
		root.add_child(host)
		expect_equal(graph.changed.get_connections().size(), 1)
		expect_equal(host.calls, ["clear", "event", "post"] if cycle != 1 else [])
		var job := host.generator
		_render_async(host, pending)
		expect(job.is_generating())
		root.remove_child(host)
		expect_not(job.is_generating())
		expect_not(graph.changed.has_connections())
		expect_equal(pending.size(), cycle + 1)
		if cycle == 1:
			host.request_ready()
	host.free()
	expect_equal(pending, [false, false, false])


func test_seed_is_local_to_each_request_even_with_a_shared_generator() -> void:
	var host := _host()
	var other := _host()
	other.seed = 17
	other.generator = host.generator
	var baseline := host.generate_layout().duplicate(true)
	var alternative := other.generate_layout().duplicate(true)
	expect_not(baseline.is_empty() or alternative.is_empty())
	expect_not(baseline == alternative)
	expect(host.generate_and_render(17))
	expect_equal(host.layout, alternative)
	expect_equal(host.seed, 42)
	expect_equal(host.generate_layout(), baseline)
	expect_equal(await other.generate_layout_async(42, 1, 0), baseline)
	expect(await other.generate_and_render_async())
	expect_equal(other.layout, alternative)
	expect_equal(other.seed, 17)
	var pending := []
	_render_async(host, pending)
	expect_not(other.generate_and_render(111))
	expect_not(await host.generate_and_render_async(222))
	expect(host.is_generating())
	host.cancel_generation()
	expect_equal(pending, [false])
	expect_equal(host.generate_layout(), baseline)
	expect_equal(other.generate_layout(), alternative)
	expect_equal(host.generate_layout(-1), await host.generate_layout_async(0xffffffff))
	expect_equal([host.seed, other.seed], [42, 17])
	other.free()
	host.free()


class _ProceduralRenderer extends EdgarRenderer2D:
	var prepare: Callable

	func _prepare_level() -> void:
		var action := prepare
		prepare = Callable()
		if action.is_valid():
			action.call()


func test_preparation_accepts_a_new_graph_but_cannot_start_another_search() -> void:
	var host := _ProceduralRenderer.new()
	var events := []
	host.layout_generated.connect(func(_layout): events.append("published"))
	host.prepare = func():
		host.level = GRAPH
		events.append(host.generate_and_render(23))
	expect(host.generate_and_render(7))
	expect_equal(events, [false, "published"])
	var accepted := host.layout
	host.prepare = host.cancel_generation
	expect_empty(host.generate_layout(15))
	expect(is_same(host.layout, accepted))
	var root := Vest.get_tree().root
	root.add_child(host)
	host.prepare = root.remove_child.bind(host)
	var results := []
	_render_async(host, results)
	expect_not(host.is_generating())
	expect_equal(results, [false])
	expect(is_same(host.layout, accepted))
	host.free()


func test_explicit_generator_survives_reentry_and_rejects_an_unrelated_graph() -> void:
	var host := _host()
	var root := Vest.get_tree().root
	var provided := EdgarGodotGenerator.from_resource(GRAPH)
	host.generator = provided
	root.add_child(host)
	expect(host.generate_and_render())
	var accepted := host.layout
	root.remove_child(host)
	root.add_child(host)
	expect_equal(host.generator, provided)
	var different := GRAPH.duplicate(true) as EdgarGraphResource
	different.nodes = {"Other": {}}
	host.level = different
	host.generator = provided
	expect_empty(host.generate_layout(17))
	expect_empty(await host.generate_layout_async(17))
	expect(is_same(host.layout, accepted))
	host.level = GRAPH
	expect_not(host.generator == provided)
	expect(host.generate_and_render())
	host.free()


func test_reentering_during_clear_cannot_resume_the_previous_paint() -> void:
	var host := _host()
	var root := Vest.get_tree().root
	root.add_child(host)
	var events := []
	host.clear_tiles.connect(func(_renderer, _layer):
		root.remove_child(host)
		root.add_child(host)
	, CONNECT_ONE_SHOT)
	host.render_failed.connect(func(_reason): events.append("failed"))
	host.render_completed.connect(func(): events.append("done"))
	expect_not(host.generate_and_render())
	expect_empty(host.tile_map_layers[0].get_used_cells())
	expect(host.render())
	expect_equal(events, ["failed", "done"])
	host.free()


class _ChangingGraph extends EdgarGraphResource:
	var on_read: Callable

	func get_edgar_graph_data() -> Dictionary:
		var data := super()
		var change := on_read
		on_read = Callable()
		if change.is_valid():
			change.call()
		return data


func test_graph_callbacks_cannot_publish_a_stale_generator_during_construction() -> void:
	for change in ["replace", "edit", "supply"]:
		var graph := _ChangingGraph.new()
		expect(graph.replace_data(GRAPH.get_edgar_graph_data()))
		var host := _host()
		var replacement := host.generator
		host.level = graph
		graph.on_read = func():
			match change:
				"replace": host.level = GRAPH
				"edit": graph.emit_changed()
				"supply": host.generator = replacement
		expect_empty(host.generate_layout(27))
		expect_empty(host.layout)
		if change == "supply":
			expect_equal(host.generator, replacement)
		expect(host.generate_and_render(27))
		host.free()
		expect_not(graph.changed.has_connections())


func test_generation_normalizes_json_pivot_flags_to_booleans() -> void:
	var graph := GRAPH.duplicate(true) as EdgarGraphResource
	var pivot: String = graph.nodes.keys()[0]
	for name in graph.nodes:
		graph.nodes[name].is_pivot = 1.0 if name == pivot else 0.0
	var host := EdgarRenderer2D.new()
	host.level = graph
	var result := host.generate_layout(42)
	expect_not(result.is_empty())
	for room in result.rooms:
		expect(room.is_pivot is bool and room.is_pivot == (room.room == pivot))
	host.free()
