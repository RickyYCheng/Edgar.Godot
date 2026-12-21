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
		generator.seed = seed
		generator.generate_layout()
		var vault := Vault.new(generator.layout, generator.cell_offset())
		layouts[vault.centers.size()] = true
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


func test_map_uses_the_rendered_floor_and_clicks_follow_the_doors() -> void:
	var game := _start(0)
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


func test_dungeon_pages_use_the_injected_seed_and_keep_old_views_detached() -> void:
	for page in [0, 1, 2, 4, 6]:
		var game := _start(page)
		var seed: int = game.edgar_renderer.seed
		var original: Dictionary = game.edgar_renderer.layout
		expect_equal(game.page, page)
		expect_not(original.is_empty())
		_press(game, KEY_G)
		expect_equal(game.edgar_renderer.seed, seed + 1)
		game._generate(seed)
		expect_equal(game.edgar_renderer.layout, original)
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
	expect_equal(game.fog.material.shader, null)
	_press(game, KEY_F)
	expect_not_equal(game.fog.material.shader, null)
	expect_equal(before, EdgarFogCodec.new().encode(grid))
	_walk(game, game.vault.centers.Gallery)
	expect_equal(grid.state_at(game.vault.entry - game.fog_origin), EdgarFogGrid.State.EXPLORED)
	game.free()


func test_reloading_rooms_releases_tiles_but_keeps_the_key_ring() -> void:
	var game := _start(2)
	var first: EdgarLoadableRenderer2D = game.rooms.chunks.Entry
	expect(first.is_loaded())
	expect(game.loaded < game.rooms.chunks.size())
	expect_not(first.tile_map_layers[0].get_used_cells().is_empty())
	_walk(game, game.vault.centers.Forge)
	expect_not(first.is_loaded())
	expect_empty(first.tile_map_layers)
	expect_empty(game.edgar_renderer.tile_map_layers)
	_walk(game, game.vault.entry)
	expect(first.is_loaded())
	expect_not(game.rooms.chunks.Forge.is_loaded())
	_walk(game, game.vault.centers.Forge)
	expect_not(game.rooms.relics.Forge.visible)
	expect_equal(game.hud.count, 1)
	game.free()


func test_graph_view_routes_clicks_by_room_and_toggles_in_place() -> void:
	var game := _start(4)
	expect(game.diagram.visible)
	var destination: Vector2i = game.vault.keys[0]
	var point: Vector2 = game.world.to_global(Vault.pixel(destination))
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
	game.free()
