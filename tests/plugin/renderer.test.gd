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
