# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

extends VestTest

const Guide := preload("res://examples/shared/guide.gd")
const Ink := preload("res://examples/shared/ink.gd")
const Vault := preload("res://examples/dungeon/vault.gd")
const RandomGraph := preload("res://examples/random_graph/random_graph_test.gd")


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


func test_switching_real_scenes_by_key_menu_and_click() -> void:
	var tree := Vest.get_tree()
	var previous := tree.current_scene
	tree.current_scene = _start(0)
	for index in [1, 2, 6, 3, 4, 5, 0]:
		_tap(KEY_1 + index)
		await tree.process_frame
		await tree.process_frame
		expect_equal(tree.current_scene.hud.page, index)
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
	game._sync_loaded()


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
	expect_equal(game.fog._field, null)
	expect_equal(game.chart.veil._field, null)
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
	expect_not(game.fog.visible)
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
		if node.get_script() == preload("res://examples/dungeon/walker.gd"):
			actors.append(node)
		if node.get_script() == preload("res://examples/dungeon/stonework.gd"):
			expect_not(painted.has(node._room), "Duplicate room %s" % node._room)
			painted[node._room] = true
	expect_equal(actors, [game.player])
	if game._streams:
		expect_equal(painted, game.rooms.active)
		expect_empty(game.world.get_node("col").get_used_cells())
		for chunk in game.rooms.chunks.values():
			expect_equal(chunk.get_child_count(), 1 if chunk.is_loaded() else 0)
	else:
		expect_equal(painted.size(), game.vault.centers.size())


func test_dungeon_pages_use_the_injected_seed_and_keep_old_views_detached() -> void:
	for page in [0, 1, 2, 6]:
		var game := _start(page)
		var seed: int = game.edgar_renderer.seed
		var original: Dictionary = game.edgar_renderer.layout
		expect_equal(game.page, page)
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


func test_fog_effect_does_not_mutate_visibility_and_unseen_destination_is_hidden() -> void:
	var game := _start(1)
	var grid: EdgarFogGrid = game.fog.field
	var before := EdgarFogCodec.new().encode(grid)
	expect_equal(grid.state_at(game.cell - game.fog_origin), EdgarFogGrid.State.VISIBLE)
	game.walk_to(game.vault.keys[0])
	expect_empty(game.trail.route)
	_press(game, KEY_F)
	expect_equal(game.fog.material.shader, EdgarFogOfWar2D.DEFAULT_SHADER)
	_press(game, KEY_F)
	expect_equal(game.fog.material.shader, game.CHARCOAL)
	expect_equal(before, EdgarFogCodec.new().encode(grid))
	_walk(game, game.vault.centers.Gallery)
	expect_equal(grid.state_at(game.vault.entry - game.fog_origin), EdgarFogGrid.State.EXPLORED)
	game.free()


func test_minimap_projects_cell_fog_and_forgets_only_on_a_fresh_run() -> void:
	for page in [1, 6]:
		var game := _start(page)
		var chart: EdgarMinimap2D = game.chart
		var veil: EdgarFogOfWar2D = game.chart.veil
		var field: EdgarFogGrid = game.fog.field
		var origin: Vector2i = game.fog_origin
		var entry: Vector2i = game.vault.entry
		var forge: Vector2i = game.vault.centers.Forge
		var initial := field.snapshot()
		expect_equal(veil.field, field)
		expect_equal(veil.partition_size, Vector2i(2, 2))
		expect_equal(veil.display_field.size, (field.size + Vector2i.ONE) / 2)
		expect_equal(game.fog.display_field, field)
		expect(veil.is_visible_in_tree())
		chart.cell_pressed.emit(Vector2(forge) + Vector2(0.5, 0.5))
		expect_empty(game.trail.route)
		_walk(game, forge)
		if page == 6:
			expect(game.rooms.chunks.Entry.unload_pending)
			_settle_rooms(game)
			expect_not(game.rooms.chunks.Entry.is_loaded())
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
	expect_equal(game.chart.veil.field.state_at(near_end - game.fog_origin), EdgarFogGrid.State.VISIBLE)
	expect_equal(game.chart.veil.field.state_at(far_end - game.fog_origin), EdgarFogGrid.State.HIDDEN)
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
	# The old room is still on screen while the player and camera catch up.
	expect(first.is_loaded())
	expect_not(first.unload_pending)
	_settle_rooms(game)
	expect_not(first.is_loaded())
	expect_not(game.chart.active.has("Entry"))
	expect_equal(game.loaded, game.rooms.active.size())
	expect_empty(first.tile_map_layers)
	expect_empty(game.edgar_renderer.tile_map_layers)
	_walk(game, game.vault.entry)
	expect(first.is_loaded())
	_settle_rooms(game)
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
	var source: Dictionary = RandomGraph.VAULT.get_meta("nodes").duplicate(true)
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
	expect_equal(RandomGraph.VAULT.get_meta("nodes"), source)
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
