# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

extends VestTest

const Guide := preload("res://examples/shared/guide.gd")
const Ink := preload("res://examples/shared/ink.gd")
const Vault := preload("res://examples/shared/dungeon/vault.gd")
const Clock := EdgarLoadableRenderer2D.UnloadClock
const StreamConfig2D := preload("res://examples/shared/dungeon/stream_config_2d.gd")
const RandomGraph := preload("res://examples/random_graph/route_generator.gd")


func _start(page: int) -> Node:
	var scene: Node = load(Guide.SCENES[page]).instantiate()
	Vest.get_tree().root.add_child(scene)
	return scene


func _press(scene: Node, key: Key) -> void:
	var event := InputEventKey.new()
	event.pressed = true
	event.keycode = key
	scene._unhandled_input(event)


func _tap(key: Key) -> void:
	var event := InputEventKey.new()
	event.keycode = key
	event.pressed = true
	Vest.get_tree().root.push_input(event, true)
	event.pressed = false
	Vest.get_tree().root.push_input(event, true)


func _walk(scene: Node, destination: Vector2i) -> void:
	var path: Array = scene.vault.route(scene.cell, destination)
	for next in path:
		scene._step(next - scene.cell)
	expect_equal(scene.cell, destination)


# A route can finish in a single simulation step. Move the camera to the new
# position and advance one full retention period before checking eviction.
func _settle_rooms(game: Node) -> void:
	game.player.place(Vault.pixel(game.cell) + game.FEET)
	game._framing(true)
	game._refresh_rooms()
	for chunk: EdgarLoadableRenderer2D in game.rooms.chunks.values():
		chunk._process(chunk.unload_delay)


func test_pickup_stars_draw_at_the_end_of_the_tween() -> void:
	var burst := Node2D.new()
	var drawn := [false]
	burst.draw.connect(func():
		for radius in [18.0, 0.000001, 0.0]:
			Ink.star(burst, Vector2(149, 228), radius)
		drawn[0] = true
	)
	Vest.get_tree().root.add_child(burst)
	await Vest.get_tree().process_frame
	await Vest.get_tree().process_frame
	expect(drawn[0])
	burst.free()


func test_generated_paths_reach_all_keys_and_unlock_the_actual_vault() -> void:
	var generator := RandomGraph.new()
	var layouts := {}
	for seed in 30:
		generator.graph_seed = seed
		generator.seed = seed
		generator.generate_layout()
		var vault := Vault.new(generator.layout, generator.cell_offset())
		layouts[vault.centers.size()] = true
		for i in generator.links.size():
			var hall: Dictionary = vault.floor_map.rooms["Hall %d" % (i + 1)]
			var targets: Array = hall.doors.map(func(door): return door.to_room)
			expect_equal(targets.size(), 2)
			for id in generator.links[i]:
				expect(id in targets)
		expect(vault.locked())
		expect_empty(vault.route(vault.entry, vault.exit))
		var at := vault.entry
		for key in vault.keys:
			for next in vault.route(at, key):
				at = vault.step(at, next - at)
			expect_equal(at, key)
		for next in vault.route(at, vault.exit):
			at = vault.step(at, next - at)
		expect(vault.escaped)
		expect_equal(at, vault.exit)
	expect(layouts.size() >= 3)
	generator.free()


func test_walk_stays_in_motion_between_cells_at_different_frame_rates() -> void:
	var game := _start(0)
	game.set_physics_process(false)
	game.set_process(false)
	for fps in [30, 60, 120, 144]:
		game.close = fps <= 60
		game._generate(7)
		game.walk_to(game.vault.centers.Gallery)
		var previous: Vector2 = game.player.position
		var phase := 0.0
		var remaining := 0.0
		for frame in floori(1.5 * fps):
			remaining += 1.0 / fps
			while remaining >= 1.0 / 60 - 0.000001:
				game._physics_process(1.0 / 60)
				remaining -= 1.0 / 60
			game._process(1.0 / fps)
			var speed: float = previous.distance_to(game.player.position) * fps / Vault.TILE
			if frame > fps / 4:
				expect(speed > 5.8 and speed < 7.4)
				expect(game.player.stride > phase)
				expect(game.player.gait > 0.8 and game.player.gait <= 1.0)
			phase = game.player.stride
			previous = game.player.position
		game._clear_route()
		for frame in fps:
			game._process(1.0 / fps)
		expect_equal(game.player.gait, 0.0)
		expect_equal(game.player.position, Vault.pixel(game.cell) + game.FEET)
	game.free()


func test_camera_keeps_a_constant_lead_through_uneven_frames() -> void:
	var game := _start(0)
	game.set_physics_process(false)
	game.set_process(false)
	for sequence in [[12, 12, 12, 12, 12, 36], [8, 13, 14, 24, 19]]:
		game._generate(7)
		game.walk_to(game.vault.centers.Shrine)
		var elapsed := 0.0
		var ticks := 0.0
		var frame := 0
		var left := INF
		var right := -INF
		var start: float = game.world.position.x
		while elapsed < 4.4:
			var dt := float(sequence[frame % sequence.size()]) * 0.001
			frame += 1
			elapsed += dt
			ticks += dt
			while ticks >= 1.0 / 60 - 0.000001:
				game._physics_process(1.0 / 60)
				ticks -= 1.0 / 60
			game._process(dt)
			# Skip the initial acceleration and the map's left camera limit.
			if elapsed > 1.75:
				var x: float = game.player.get_global_transform_with_canvas().origin.x
				left = minf(left, x)
				right = maxf(right, x)
		expect(game.world.position.x < start - 500)
		expect(right - left < 0.5, "On-screen drift was %.3f pixels" % (right - left))
	game.free()


func test_walk_moves_the_pin_without_repainting_the_plan_or_guide() -> void:
	var game := _start(0)
	game.set_physics_process(false)
	game.set_process(false)
	var tree := Vest.get_tree()
	await tree.process_frame
	await tree.process_frame
	var repaints := []
	var positions := []
	game.chart.draw.connect(func(): repaints.append("rooms"))
	game.chart.legend.draw.connect(func(): repaints.append("legend"))
	game.hud.draw.connect(func(): repaints.append("guide"))
	game.chart.pins.draw.connect(func(): positions.append(game.chart.marker))
	for i in 4:
		game._step(Vector2i.RIGHT)
		game._process(game.STEP)
		await tree.process_frame
	await tree.process_frame
	expect_empty(repaints)
	expect(positions.size() >= 3)
	if positions.size() > 1:
		expect(positions.back().x > positions.front().x)
	expect_not(game.has_node("World/Fog"))
	expect_not(game.chart.has_node("Veil"))
	_press(game, KEY_M)
	await tree.process_frame
	await tree.process_frame
	expect("guide" in repaints)
	game.free()


func test_map_uses_the_rendered_floor_and_clicks_follow_the_doors() -> void:
	var game := _start(0)
	expect(game.close)
	expect(game.chart.visible)
	expect_not(game.chart.fogged)
	expect_not(game.has_node("World/Fog"))
	var cells: Array = game.edgar_renderer.tile_map_layers[0].get_used_cells()
	expect_equal(cells.size(), game.vault.floor_map.cells.size())
	for cell in cells:
		if not game.vault.floor_map.cells.has(cell):
			fail("Floor cell outside generated polygon")
			break
	_press(game, KEY_M)
	expect(game.chart.visible)
	var target: Vector2i = game.vault.keys[0]
	var button := InputEventMouseButton.new()
	button.pressed = true
	button.button_index = MOUSE_BUTTON_LEFT
	button.position = game.chart.project(Vector2(target) + Vector2(0.5, 0.5))
	game.chart._gui_input(button)
	expect_equal(game.trail.route.back(), target)
	for i in 100:
		game._physics_process(0.2)
		if game.cell == target:
			break
	expect_equal(game.cell, target)
	expect_equal(game.hud.count, 1)
	for key in game.vault.keys.slice(1):
		_walk(game, key)
	expect(game.rooms.relics.Vault.unlocked)
	_walk(game, game.vault.exit)
	expect(game.hud.won)
	var layout: Dictionary = game.edgar_renderer.layout
	_press(game, KEY_R)
	expect_equal(game.edgar_renderer.layout, layout)
	expect_equal(game.hud.count, 0)
	game.free()


func _check_single_player(game: Node) -> void:
	var actors := []
	var painted := {}
	for node in game.world.find_children("*", "Node2D", true, false):
		if not node.is_visible_in_tree():
			continue
		if node.get_script() == preload("res://examples/shared/dungeon/walker.gd"):
			actors.append(node)
		if node.get_script() == preload("res://examples/shared/dungeon/stonework.gd"):
			expect_not(painted.has(node._room), "Duplicate room %s" % node._room)
			painted[node._room] = true
	expect_equal(actors, [game.player])
	if game.rooms.has_signal("active_changed"):
		expect_equal(painted, game.rooms.active)
		expect_empty(game.world.get_node("col").get_used_cells())
		for chunk: EdgarLoadableRenderer2D in game.rooms.chunks.values():
			var expected: Array[Node] = []
			if game.hud.page == 2:
				expected.append(chunk.activation_area)
			if chunk.is_loaded():
				expected.append(chunk.payload)
			expect_equal(chunk.get_children(), expected)
	else:
		expect_equal(painted.size(), game.vault.centers.size())


func test_dungeon_pages_use_the_injected_seed_and_keep_old_views_detached() -> void:
	for page in [0, 1, 2, 6]:
		var game := _start(page)
		var seed: int = game.edgar_renderer.seed
		var original: Dictionary = game.edgar_renderer.layout
		expect_equal(game.hud.page, page)
		expect_not(original.is_empty())
		_check_single_player(game)
		_press(game, KEY_G)
		_check_single_player(game)
		expect_equal(game.edgar_renderer.seed, seed + 1)
		game._generate(seed)
		expect_equal(game.edgar_renderer.layout, original)
		_check_single_player(game)
		await Vest.get_tree().process_frame
		_check_single_player(game)
		if page in [2, 6]:
			expect_equal(game.rooms.chunks.size(), game.rooms.get_child_count())
		else:
			expect_not(game.edgar_renderer.tile_map_layers[0].get_used_cells().is_empty())
		game.free()
		await Vest.get_tree().process_frame


func test_lantern_radius_and_brush_are_local_to_each_scene() -> void:
	var first := _start(1)
	var second := _start(1)
	var original: Shader = second.fog.world_view.material.shader
	expect_not_equal(first.fog.world_view.material, second.fog.world_view.material)
	var point: Vector2i = first.cell + Vector2i.RIGHT * 2
	expect_equal(first.fog.state_at(point), EdgarFogGrid.State.VISIBLE)
	first.fog.vision_radius = 1
	expect_equal(first.fog.state_at(point), EdgarFogGrid.State.EXPLORED)
	first._generate(first.edgar_renderer.seed)
	expect_equal(first.fog.state_at(point), EdgarFogGrid.State.HIDDEN)
	expect_equal(second.fog.state_at(point), EdgarFogGrid.State.VISIBLE)
	_press(first, KEY_F)
	expect_equal(first.fog.world_view.material.shader, EdgarFogOfWar2D.DEFAULT_SHADER)
	expect_equal(second.fog.world_view.material.shader, original)
	first.free()
	second.free()


func test_fog_effect_does_not_mutate_visibility_and_unseen_destination_is_hidden() -> void:
	var game := _start(1)
	var grid: EdgarFogGrid = game.fog.field
	var before := EdgarFogDataFormat.new().encode(grid)
	expect_equal(grid.state_at(game.cell - game.fog.origin), EdgarFogGrid.State.VISIBLE)
	game.walk_to(game.vault.keys[0])
	expect_empty(game.trail.route)
	_press(game, KEY_F)
	expect_equal(game.fog.world_view.material.shader, EdgarFogOfWar2D.DEFAULT_SHADER)
	_press(game, KEY_F)
	expect_equal(game.fog.world_view.material.shader, preload("res://examples/shared/dungeon/charcoal.gdshader"))
	expect_equal(before, EdgarFogDataFormat.new().encode(grid))
	_walk(game, game.vault.centers.Gallery)
	expect_equal(grid.state_at(game.vault.entry - game.fog.origin), EdgarFogGrid.State.EXPLORED)
	game.free()


func test_minimap_projects_cell_fog_and_forgets_only_on_a_fresh_run() -> void:
	for page in [1, 6]:
		var game := _start(page)
		var chart: EdgarMinimap2D = game.chart
		var veil: EdgarFogOfWar2D = game.chart.veil
		var field: EdgarFogGrid = game.fog.field
		var origin: Vector2i = game.fog.origin
		var entry: Vector2i = game.vault.entry
		var forge: Vector2i = game.vault.centers.Forge
		var initial := field.snapshot()
		expect_equal(veil.field, field)
		expect_equal(veil.partition_size, Vector2i(2, 2))
		expect_equal(veil.display_field.size, (field.size + Vector2i.ONE) / 2)
		expect_equal(game.fog.world_view.display_field, field)
		expect(veil.is_visible_in_tree())
		chart.cell_pressed.emit(Vector2(forge) + Vector2(0.5, 0.5))
		expect_empty(game.trail.route)
		_walk(game, forge)
		if page == 6:
			# Shared sight keeps the outgoing camera frame intact during motion.
			expect(game.rooms.chunks.Entry.is_loaded())
			expect_not(game.rooms.chunks.Entry.unload_pending)
			_walk(game, game.vault.centers.Crypt)
			_settle_rooms(game)
			expect_not(game.rooms.chunks.Entry.is_loaded())
			_walk(game, forge)
			_settle_rooms(game)
		_press(game, KEY_M)
		_press(game, KEY_F)
		expect(veil.is_visible_in_tree())
		for at: Vector2i in [entry, forge, game.vault.exit]:
			var point := chart.project(Vector2(at) + Vector2(0.5, 0.5))
			var pixel := chart.get_global_transform() * point
			expect_equal(veil.global_to_grid(pixel), at - origin)
		expect_equal(veil.field.state_at(forge - origin), EdgarFogGrid.State.VISIBLE)
		expect_equal(veil.field.state_at(entry - origin), EdgarFogGrid.State.EXPLORED)
		expect_equal(veil.field.state_at(game.vault.exit - origin), EdgarFogGrid.State.HIDDEN)
		chart.cell_pressed.emit(Vector2(entry) + Vector2(0.5, 0.5))
		expect_equal(game.trail.route.back(), entry)
		_walk(game, entry)
		expect_equal(veil.field.state_at(forge - origin), EdgarFogGrid.State.EXPLORED)
		expect_equal(veil.field.state_at(entry - origin), EdgarFogGrid.State.VISIBLE)
		_press(game, KEY_R)
		expect_not_equal(veil.field, field)
		expect_equal(veil.field, game.fog.field)
		expect_equal(veil.field.snapshot(), initial)
		expect_equal(veil.field.state_at(forge - origin), EdgarFogGrid.State.HIDDEN)
		game.free()


func _map_sample(game: Node, frame: Image, cell: Vector2i) -> float:
	var chart: EdgarMinimap2D = game.chart
	var pixel := chart.project(Vector2(cell) + Vector2(0.5, 0.5))
	var to_frame := chart.get_viewport_transform() * chart.get_global_transform()
	return frame.get_pixelv(Vector2i(to_frame * pixel)).get_luminance()


func test_minimap_hides_the_far_end_of_a_partially_seen_hall() -> void:
	var game := _start(1)
	var entry: Vector2i = game.vault.entry
	var near_end := entry + Vector2i(6, 0)
	var far_end := entry + Vector2i(9, 0)
	var map: EdgarLayoutGrid = game.vault.floor_map
	expect_equal(map.room_at(near_end), map.room_at(far_end))
	expect_equal(game.chart.veil.field.state_at(near_end - game.fog.origin), EdgarFogGrid.State.VISIBLE)
	expect_equal(game.chart.veil.field.state_at(far_end - game.fog.origin), EdgarFogGrid.State.HIDDEN)
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		var frame := game.get_viewport().get_texture().get_image()
		expect(_map_sample(game, frame, near_end) > 0.6)
		expect(_map_sample(game, frame, far_end) < 0.2)
		var forge: Vector2i = game.vault.centers.Forge
		_walk(game, forge)
		game.player.place(Vault.pixel(forge) + game.FEET)
		await RenderingServer.frame_post_draw
		frame = game.get_viewport().get_texture().get_image()
		var seen := _map_sample(game, frame, entry + Vector2i(2, 0))
		expect(seen > 0.3 and seen < 0.6)
		expect(_map_sample(game, frame, forge + Vector2i(2, 0)) > 0.8)
		expect(_map_sample(game, frame, game.vault.exit) < 0.2)
	game.free()


func test_reloading_rooms_releases_tiles_but_keeps_the_key_ring() -> void:
	var game := _start(2)
	var first: EdgarLoadableRenderer2D = game.rooms.chunks.Entry
	expect(first.is_loaded())
	expect(game.loaded < game.rooms.chunks.size())
	expect_not(first.tile_map_layers[0].get_used_cells().is_empty())
	_walk(game, game.vault.centers.Forge)
	# The room demonstration intentionally releases in view, on the same step.
	expect_not(first.is_loaded())
	expect_not(first.unload_pending)
	expect_not(game.rooms.active.has("Entry"))
	expect_equal(game.loaded, game.rooms.active.size())
	expect_empty(first.tile_map_layers)
	expect_empty(game.edgar_renderer.tile_map_layers)
	_walk(game, game.vault.entry)
	expect(first.is_loaded())
	expect_not(game.rooms.chunks.Forge.is_loaded())
	_walk(game, game.vault.centers.Forge)
	_check_single_player(game)
	expect_not(game.rooms.relics.Forge.visible)
	expect_equal(game.hud.count, 1)
	game.free()


func test_link_rolls_and_layout_rolls_are_independent_and_replayable() -> void:
	var game := _start(4)
	var graph: RandomGraph = game.graph
	var old_links: Array = graph.links.duplicate(true)
	var source: Dictionary = RandomGraph.VAULT.nodes.duplicate(true)
	for attempt in 5:
		var layout_seed := graph.seed
		_press(game, KEY_G)
		_check_single_player(game)
		expect_equal(graph.seed, layout_seed)
		expect_not_equal(graph.links, old_links)
		var graph_seed := graph.graph_seed
		var resource := graph.level
		var cards: Dictionary = game.diagram.cards.duplicate()
		var centers: Dictionary = game.vault.centers
		old_links = graph.links.duplicate(true)
		_press(game, KEY_L)
		_check_single_player(game)
		expect_not_equal(graph.seed, layout_seed)
		expect_equal(graph.graph_seed, graph_seed)
		expect_equal(graph.level, resource)
		expect_equal(graph.links, old_links)
		expect_equal(game.diagram.cards, cards)
		expect_not_equal(game.vault.centers, centers)
		var solution := graph.layout.duplicate(true)
		var next_seed := graph.seed
		_press(game, KEY_R)
		expect_equal(graph.seed, next_seed)
		expect_equal(graph.layout, solution)
		expect_equal(graph.links, old_links)
	expect_equal(RandomGraph.VAULT.nodes, source)
	game.free()


func test_graph_view_routes_clicks_by_room_and_toggles_in_place() -> void:
	var game := _start(4)
	expect(game.diagram.visible)
	var destination: Vector2i = game.vault.keys[0]
	var id: String = game.vault.floor_map.room_at(destination)
	var point: Vector2 = game.diagram.cards[id]
	expect_equal(game.diagram.room_at(point), id)
	expect(game.rooms.visible)
	expect(game.world.to_global(Vault.pixel(destination)).x > 620)
	for pressed in [true, false]:
		var event := InputEventMouseButton.new()
		event.pressed = pressed
		event.button_index = MOUSE_BUTTON_LEFT
		event.global_position = point
		event.position = point
		Vest.get_tree().root.push_input(event, true)
	expect_equal(game.trail.route.back(), destination)
	_press(game, KEY_B)
	expect_not(game.diagram.visible)
	expect(game.rooms.visible)
	expect_equal(game.trail.route.back(), destination)
	_press(game, KEY_B)
	expect(game.diagram.visible)
	_press(game, KEY_M)
	expect_not(game.diagram.visible)
	expect(game.chart.visible)
	_press(game, KEY_M)
	expect(game.diagram.visible)
	expect_equal(game.trail.route.back(), destination)
	game.free()


func _click(point: Vector2, button := MOUSE_BUTTON_LEFT, shift := false) -> void:
	var event := InputEventMouseButton.new()
	event.position = point
	event.global_position = point
	event.button_index = button
	event.shift_pressed = shift
	event.pressed = true
	Vest.get_tree().root.push_input(event, true)
	event.pressed = false
	Vest.get_tree().root.push_input(event, true)


func test_player_distance_demo_loads_and_releases_on_camera_without_a_map() -> void:
	var game := _start(2)
	var entry: EdgarLoadableRenderer2D = game.rooms.chunks.Entry
	var gallery: EdgarLoadableRenderer2D = game.rooms.chunks.Gallery
	expect(game.margins.show_unloaded)
	expect_equal(entry.preload_margin, 7.0 * Vault.TILE)
	expect_equal(entry.unload_margin, 2.0 * Vault.TILE)
	expect_equal(entry.unload_delay, 0.0)
	expect_not(entry.include_viewport)
	expect_equal(game.loaded, 2)
	expect_not(gallery.is_loaded())
	expect((gallery.get_global_transform_with_canvas() * gallery.bounds).intersects(gallery.get_viewport_rect()))
	game.chart.hide()
	for i in 14:
		game._step(Vector2i.RIGHT)
		for tick in 9:
			game._process(1.0 / 60.0)
		# The next room appears on the third step. The previous one
		# remains until leaving its two additional tiles of retention.
		expect_equal(gallery.is_loaded(), i >= 2)
		expect_equal(entry.is_loaded(), i < 13)
	expect((entry.get_global_transform_with_canvas() * entry.bounds).intersects(entry.get_viewport_rect()))
	expect_empty(entry.tile_map_layers)
	expect_not(entry.unload_pending)
	expect_equal(game.hud.detail, "%d / 14 LOADED" % game.loaded)
	_check_single_player(game)
	game.free()


func test_minimap_keeps_its_plan_and_routes_when_room_payloads_change() -> void:
	var game := _start(2)
	var chart: EdgarMinimap2D = game.chart
	var gallery: EdgarLoadableRenderer2D = game.rooms.chunks.Gallery
	var target: Vector2i = game.vault.centers.Gallery
	expect_not(gallery.is_loaded())
	var before := 0.0
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		before = _map_sample(game, game.get_viewport().get_texture().get_image(), target)
		expect(before > 0.8)
	game.stream_config.include_viewport = true
	expect(gallery.is_loaded())
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		var after := _map_sample(game, game.get_viewport().get_texture().get_image(), target)
		expect_equal(before, after)
	game.stream_config.include_viewport = false
	expect_not(gallery.is_loaded())
	var pin := chart.project(Vector2(target) + Vector2(0.5, 0.5))
	_click(chart.get_global_transform_with_canvas() * pin)
	expect_equal(game.trail.route, game.vault.route(game.cell, target))
	expect_not(game.trail.route.is_empty())
	expect_not(gallery.is_loaded())
	game.free()


func test_stream_config_is_an_inspector_resource_local_to_each_scene() -> void:
	var packed: PackedScene = load(Guide.SCENES[2])
	var first := packed.instantiate()
	var second := packed.instantiate()
	var config: StreamConfig2D = first.stream_config
	expect(config.resource_local_to_scene)
	expect_not_equal(config, second.stream_config)
	var exported := []
	for object in [first, config]:
		for entry in object.get_property_list():
			if entry.usage & PROPERTY_USAGE_EDITOR and entry.usage & PROPERTY_USAGE_STORAGE:
				exported.append(entry.name)
	expect_not("region_radius" in exported)
	for field in ["stream_config", "preload_margin", "unload_margin", "room_hops",
			"include_viewport", "unload_delay", "unload_clock"]:
		expect(field in exported, field)
	config.preload_margin = 3.5
	config.unload_delay = 4.25
	config.room_hops = 1
	Vest.get_tree().root.add_child(first)
	expect_equal(first.rooms.chunks.Entry.preload_margin, 3.5 * Vault.TILE)
	expect_equal(first.rooms.chunks.Entry.unload_delay, 4.25)
	_tap(KEY_T)
	_click(first.tuner.position + Vector2(206, 297))
	expect(config.include_viewport)
	_click(first.tuner.position + Vector2(75, 297))
	expect_equal(config.preload_margin, 3.5)
	expect_equal(config.unload_delay, 4.25)
	expect_equal(config.room_hops, 1)
	expect_equal(second.stream_config.preload_margin, 7.0)
	expect_equal(second.stream_config.unload_delay, 0.0)
	first.free()
	second.free()


func test_tuning_emits_once_per_change_and_ignores_nonfinite_input() -> void:
	var config := StreamConfig2D.new()
	var readings := []
	var observe := func(): readings.append([config.preload_margin, config.include_viewport, config.unload_delay])
	config.changed.connect(observe)
	config.preload_margin = 7
	config.unload_delay = -1
	config.room_hops = -1
	config.preload_margin = NAN
	config.unload_delay = INF
	expect_empty(readings)
	config.copy_from(StreamConfig2D.camera())
	expect_equal(readings, [[7.0, true, 1.25]])
	config.set_block_signals(true)
	config.copy_from(StreamConfig2D.new())
	expect(config.is_blocking_signals())
	expect_equal(readings.size(), 1)
	config.changed.disconnect(observe)


func test_live_config_replacement_updates_both_streaming_examples_and_detaches_old_settings() -> void:
	for index in [2, 6]:
		var game := _start(index)
		var original: StreamConfig2D = game.stream_config
		var next := StreamConfig2D.new()
		next.preload_margin = 0.0
		next.unload_margin = 0.0
		next.room_hops = 1
		game.stream_config = next
		expect_equal(game.rooms.stream_config, next)
		expect_equal(game.rooms.active, {"Entry": true, "Hall 1": true, "Gallery": true})
		original.preload_margin = 28.0
		expect_equal(game.rooms.chunks.Entry.preload_margin, 0.0)
		next.room_hops = 0
		expect_equal(game.rooms.active, {"Entry": true})
		_press(game, KEY_G)
		expect_equal(game.rooms.stream_config, next)
		expect_equal(game.rooms.chunks.Entry.preload_margin, 0.0)
		game.stream_config = null
		expect(game.stream_config != null and game.stream_config == game.rooms.stream_config)
		game.free()


func test_rebinding_an_open_tuner_keeps_its_tab_and_resets_to_the_new_preset() -> void:
	var game := _start(2)
	var panel: Control = game.tuner
	var closed := panel.get_rect()
	_press(game, KEY_T)
	var old: StreamConfig2D = game.stream_config
	var next := StreamConfig2D.new()
	next.preload_margin = 4.5
	game.stream_config = next
	game.stream_config = next
	_click(panel.position + Vector2(257, 73))
	expect_equal(next.preload_margin, 5.0)
	expect_equal(old.preload_margin, 7.0)
	_click(panel.position + Vector2(75, 297))
	expect_equal(next.preload_margin, 4.5)
	_press(game, KEY_T)
	expect_equal(panel.get_rect(), closed)
	game.free()


func test_tuner_mouse_keyboard_and_live_presets() -> void:
	var game := _start(2)
	var tree := Vest.get_tree()
	var previous := tree.current_scene
	tree.current_scene = game
	var initial: int = game.generation
	var panel: Control = game.tuner
	var config: StreamConfig2D = game.stream_config
	var step := Vector2(257, 73)
	_click(panel.position + panel.size / 2)
	expect(panel.expanded)
	_click(panel.position + step)
	expect_equal(config.preload_margin, 7.5)
	expect_equal(panel.preview(), &"preload_margin")
	expect(game.get_node("World/Ranges").visible)
	_click(panel.position + step, MOUSE_BUTTON_WHEEL_UP)
	expect_equal(config.preload_margin, 8.0)
	_click(panel.position + Vector2(155, 109))
	expect_equal(config.unload_margin, 1.5)
	expect_equal(panel.preview(), &"unload_margin")
	expect_not(game.rooms.chunks.Gallery.is_loaded())
	_click(panel.position + Vector2(257, 145))
	expect_equal(config.room_hops, 1)
	expect_equal(panel.preview(), &"room_hops")
	expect(game.rooms.chunks.Gallery.is_loaded())
	expect_not(game.rooms.chunks.Library.is_loaded())
	_click(panel.position + Vector2(257, 145), MOUSE_BUTTON_WHEEL_UP, true)
	expect_equal(config.room_hops, 6)
	_click(panel.position + Vector2(207, 216))
	expect(config.include_viewport)
	expect_not(game.get_node("World/Ranges").visible)
	for chunk: EdgarLoadableRenderer2D in game.rooms.chunks.values():
		expect(chunk.include_viewport)
		expect_equal(chunk.preload_margin, 8.0 * Vault.TILE)
	expect_empty(game.trail.route)
	expect_equal(game.generation, initial)
	_tap(KEY_M)
	game._framing(true)
	_click(panel.position + Vector2(206, 297))
	expect_equal(game.loaded, game.rooms.chunks.size())
	expect_equal(config.unload_delay, 1.25)
	_click(panel.position + Vector2(75, 297))
	expect_equal(game.loaded, 2)
	expect_equal(config.preload_margin, 7.0)
	expect_equal(config.unload_margin, 2.0)
	expect_equal(config.room_hops, 0)
	expect_not(config.include_viewport)
	expect_equal(config.unload_delay, 0.0)
	_tap(KEY_T)
	expect_not(panel.expanded)
	_tap(KEY_T)
	expect(panel.expanded)
	_tap(KEY_TAB)
	game._process(0.0)
	expect_not(panel.visible)
	_tap(KEY_T)
	expect(panel.expanded)
	_tap(KEY_TAB)
	game._process(0.0)
	expect(panel.visible)
	_click(panel.position + Vector2(254, 29))
	expect_not(panel.expanded)
	expect_empty(game.trail.route)
	tree.current_scene = previous
	game.free()


func test_room_hops_start_at_occupied_rooms_and_do_not_cascade_from_loaded_neighbors() -> void:
	var game := _start(2)
	game.stream_config.preload_margin = 0
	game.stream_config.unload_margin = 0
	expect_equal(game.rooms.active, {"Entry": true})
	game.stream_config.room_hops = 1
	expect_equal(game.rooms.active, {"Entry": true, "Hall 1": true, "Gallery": true})
	var first: Node = game.rooms.chunks.Gallery.payload
	for i in 4:
		game._step(Vector2i.RIGHT)
		expect_equal(game.loaded, 3)
		expect_equal(game.rooms.chunks.Gallery.payload, first)
	_walk(game, game.vault.centers.Gallery)
	expect_equal(game.loaded, 7)
	expect(game.rooms.chunks.Forge.is_loaded())
	expect_not(game.rooms.chunks.Crypt.is_loaded())
	_press(game, KEY_G)
	expect_equal(game.rooms.linked, {"Entry": 0, "Hall 1": 1, "Gallery": 1})
	game.stream_config.room_hops = 0
	expect_empty(game.rooms.linked)
	expect_equal(game.rooms.active, {"Entry": true})
	game.free()


func test_sight_loads_distant_rooms_without_extending_the_graph_frontier() -> void:
	var game := _start(2)
	game.set_process(false) # Hold the aim still independently of the desktop pointer.
	var sight: Area2D = game.get_node("World/Sight")
	var forge: EdgarLoadableRenderer2D = game.rooms.chunks.Forge
	var gallery: EdgarLoadableRenderer2D = game.rooms.chunks.Gallery
	game.stream_config.preload_margin = 0.0
	game.stream_config.unload_margin = 0.0
	game.stream_config.room_hops = 1
	expect(gallery.is_loaded())
	expect_not(forge.is_loaded())
	sight.rotation = Vector2(game.vault.centers.Forge - game.cell).angle()
	_tap(KEY_V)
	for tick in 4:
		await Vest.get_tree().physics_frame
	expect(forge.is_loaded())
	expect_not(game.rooms.linked.has("Forge"))
	expect_not(game.rooms.chunks.Crypt.is_loaded())
	game.stream_config.room_hops = 0
	expect_not(gallery.is_loaded())
	expect(forge.is_loaded())
	_tap(KEY_V)
	for tick in 4:
		await Vest.get_tree().physics_frame
	expect_not(forge.is_loaded())
	expect_equal(game.rooms.active, {"Entry": true})
	_check_single_player(game)
	game.free()


func test_tuner_manual_delay_ticks_and_seed_replay_preserve_policy_and_progress() -> void:
	var game := _start(2)
	_tap(KEY_T)
	var panel: Control = game.tuner
	var config: StreamConfig2D = game.stream_config
	var entry: EdgarLoadableRenderer2D = game.rooms.chunks.Entry
	for i in 2:
		_click(panel.position + Vector2(201, 253))
	expect_equal(config.unload_clock, Clock.MANUAL)
	for i in 5:
		_click(panel.position + Vector2(257, 181))
	expect_equal(config.unload_delay, 1.25)
	_walk(game, game.vault.centers.Forge)
	expect(entry.unload_pending)
	expect_equal(game.hud.count, 1)
	_click(panel.position + Vector2(207, 297))
	expect_equal(entry.unload_remaining, 0.25)
	expect("NEXT 0.25S" in game.hud.detail)
	expect(entry.is_loaded())
	_click(panel.position + Vector2(207, 297))
	expect_not(entry.is_loaded())
	expect_equal(game.hud.count, 1)
	expect_not(game.rooms.relics.Forge.visible)
	_tap(KEY_R)
	expect_equal(game.rooms.chunks.Entry.unload_delay, 1.25)
	expect_equal(game.rooms.chunks.Entry.unload_clock, Clock.MANUAL)
	expect_equal(game.hud.count, 0)
	expect_equal(game.cell, game.vault.entry)
	expect_empty(game.trail.route)
	game.free()


func test_two_wicks_covers_visible_rooms_through_motion_and_zoom_without_debug_plans() -> void:
	var game := _start(6)
	var entry: EdgarLoadableRenderer2D = game.rooms.chunks.Entry
	expect_not(game.margins.show_unloaded)
	expect_not("LOADED" in game.hud.detail)
	expect_not(game.has_node("Tuner"))
	expect(entry.include_viewport)
	var view := entry.get_viewport_rect()
	_walk(game, game.vault.centers.Shrine)
	var before: PackedByteArray = game.fog.field.snapshot()
	for frame in 240:
		if frame == 80 or frame == 120:
			_press(game, KEY_M)
		var delta := 1.0 / 40.0
		game._process(delta)
		for chunk: EdgarLoadableRenderer2D in game.rooms.chunks.values():
			chunk._process(delta)
			if (chunk.get_global_transform_with_canvas() * chunk.bounds).intersects(view) and not chunk.is_loaded():
				fail("Camera crossed unloaded %s at frame %d" % [chunk.name, frame])
				game.free()
				return
		if frame == 119:
			expect_equal(game.loaded, game.rooms.chunks.size())
	expect_not(entry.is_loaded())
	expect_equal(before, game.fog.field.snapshot())
	expect_equal(game.chart.veil.field, game.fog.field)
	_check_single_player(game)
	game.free()
