extends VestTest

const Voyage := preload("res://examples/shared/voyage.gd")


func _start(page: int) -> Node:
	var scene: Node = load(Voyage.SCENES[page]).instantiate()
	Vest.get_tree().root.add_child(scene)
	return scene


func _press(scene: Node, key: Key) -> void:
	var event := InputEventKey.new()
	event.pressed = true
	event.keycode = key
	scene._unhandled_input(event)


func _click(point: Vector2) -> void:
	for pressed in [true, false]:
		var event := InputEventMouseButton.new()
		event.pressed = pressed
		event.button_index = MOUSE_BUTTON_LEFT
		event.global_position = point
		event.position = point
		Vest.get_tree().root.push_input(event, true)


func test_clicking_graph_nodes_uses_room_ids_and_consumes_the_click() -> void:
	var scene := _start(Voyage.Page.GRAPH)
	var route := scene.get_node("Route")
	await Vest.get_tree().process_frame
	for value in [10, 11, 12, 13]:
		scene._generate(value)
		expect_equal(route.stops.size(), scene._centers.size() + 1)
		expect_equal(route.edges.size(), route.stops.size() - 1)
		for i in range(1, route.stops.size()):
			_click(route.get_global_transform_with_canvas() * route._point(i))
			var room: Dictionary = scene.edgar_renderer.layout.rooms.filter(func(r): return r.room == route.stops[i])[0]
			var center: Vector2 = Voyage.PROJECTION * scene.edgar_renderer.room_center(room)
			var index: int = scene._centers.find(center)
			expect(index >= 0)
			expect_equal(scene._destination, scene._prizes[index].position)
		var water := Vector2(719, 192)
		_click(water)
		expect(scene.stage.to_global(scene._destination).is_equal_approx(water))
		await Vest.get_tree().process_frame
	scene.free()


func test_bridge_passes_through_both_aligned_scene_doors() -> void:
	var scene := _start(Voyage.Page.SCENES)
	for value in [0, 3, 8, 13, 125]:
		scene._generate(value)
		var bridge: Node2D = scene._bridge
		for room in scene.edgar_renderer.layout.rooms:
			var line: Dictionary = room.doors[0].door_line
			var at := Vector2(room.position) + Vector2(scene.edgar_renderer.cell_offset())
			var door := Voyage.PROJECTION * (at + Vector2(line.from).lerp(line.to, 0.5))
			expect(door.is_equal_approx(bridge.position))
			expect(scene._on_land(door))
		expect(scene._on_land(bridge.start))
		expect(scene._on_land(bridge.end))
		_press(scene, KEY_SPACE)
		expect_not(bridge.is_visible_in_tree())
	scene.free()


func test_every_page_generates_and_rerolls() -> void:
	for page in Voyage.SCENES.size():
		var scene := _start(page)
		expect_equal(scene.page, page)
		expect(scene.hud.total > 0)
		var before: Dictionary = scene.edgar_renderer.layout
		expect_not(before.is_empty())
		if page == Voyage.Page.STREAMING:
			expect_empty(scene.survey.get_used_cells())
			expect_empty(scene.flora.get_used_cells())
		else:
			expect_not(scene.survey.get_used_cells().is_empty())
		_press(scene, KEY_G)
		expect_equal(scene.edgar_renderer.seed, 11)
		expect_not(is_same(before, scene.edgar_renderer.layout))
		expect_equal(scene._centers.size(), scene._prizes.size())
		expect_equal(scene.hud.collected, 0)
		scene.free()
		await Vest.get_tree().process_frame


func test_minimap_roundtrip_replay_and_collect_all_stars() -> void:
	var scene := _start(Voyage.Page.CHART)
	var chart: EdgarMinimap2D = scene.chart
	for center in scene._centers:
		var cell: Vector2 = Voyage.PROJECTION.affine_inverse() * center
		chart.zoom = 1.3
		chart.pan = Vector2(1, 3)
		expect(chart.unproject(chart.project(cell)).is_equal_approx(cell))
		chart.cell_pressed.emit(cell)
		for step in 40:
			scene._process(0.1)
	expect_equal(scene.hud.collected, 3)
	_press(scene, KEY_HOME)
	expect_equal(chart.pan, Vector2.ZERO)
	expect_equal(chart.zoom, 1.0)
	var layout: Dictionary = scene.edgar_renderer.layout
	scene._generate(10)
	expect_equal(scene.edgar_renderer.layout, layout)
	expect_equal(scene.hud.collected, 0)
	scene.free()


func test_fog_and_source_inspection_shortcuts() -> void:
	var scene := _start(Voyage.Page.FOG)
	expect(scene.fog.visible)
	_press(scene, KEY_U)
	expect_equal(scene.fog.field.state_at(Vector2i.ZERO), EdgarFogGrid.State.VISIBLE)
	_press(scene, KEY_R)
	expect_equal(scene.fog.field.state_at(Vector2i.ZERO), EdgarFogGrid.State.HIDDEN)
	_press(scene, KEY_V)
	expect_not(scene.fog.visible)
	scene.free()
	scene = _start(Voyage.Page.TILES)
	expect(scene.survey.visible)
	_press(scene, KEY_SPACE)
	expect_not(scene.survey.visible)
	expect(scene.islands.visible)
	scene.free()


func test_streamed_payloads_follow_the_boat_and_restore_tiles() -> void:
	var scene := _start(Voyage.Page.STREAMING)
	expect_equal(scene._chunks.size(), 3)
	for i in [0, 2, 0]:
		scene.courier.position = scene._centers[i]
		for chunk in scene._chunks:
			chunk.refresh_streaming()
		var active: LoadableEdgarRenderer2D = scene._chunks[i]
		expect(active.is_loaded())
		expect_equal(active.tile_map_layers.size(), 1)
		expect_not(active.tile_map_layers[0].get_used_cells().is_empty())
		expect_not(scene._chunks[2 - i].is_loaded())
	scene.free()


func test_seed_sweep_keeps_every_star_in_sailing_range_and_replays_layout() -> void:
	for page in [Voyage.Page.CHART, Voyage.Page.GRAPH, Voyage.Page.SCENES]:
		var scene := _start(page)
		for key in [0, 1, 2, 3, 17, 42, 123, 9999]:
			scene._generate(key)
			expect_equal(scene.hud.chart_seed, key)
			expect_equal(scene._prizes.size(), scene._centers.size())
			for star in scene._prizes:
				expect(scene._sailing_area.has_point(star.global_position))
			expect_not(scene.flora.get_used_cells().is_empty())
			var previous: Dictionary = scene.edgar_renderer.layout
			scene._generate(key)
			expect_equal(scene.edgar_renderer.layout, previous)
			await Vest.get_tree().process_frame
		scene.free()
