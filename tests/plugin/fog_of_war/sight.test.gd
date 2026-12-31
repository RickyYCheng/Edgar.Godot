# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

extends VestTest

const State := EdgarFogGrid.State


func test_observers_see_walls_and_contribute_to_a_shared_pass() -> void:
	var grid := EdgarFogGrid.new(Vector2i(11, 7))
	var wall := func(cell): return cell.x == 5
	grid.reveal_sight(Vector2i(3, 3), 9, wall)
	expect_equal(grid.state_at(Vector2i(5, 3)), State.VISIBLE)
	expect_equal(grid.state_at(Vector2i(6, 3)), State.HIDDEN)
	grid.reveal_sight(Vector2i(7, 3), 9, wall)
	expect_equal(grid.state_at(Vector2i(3, 3)), State.VISIBLE)
	expect_equal(grid.state_at(Vector2i(6, 3)), State.VISIBLE)
	grid.begin_visibility_pass()
	grid.reveal_sight(Vector2i(3, 3), 9, wall)
	expect_equal(grid.state_at(Vector2i(6, 3)), State.EXPLORED)
	grid.reset()
	grid.reveal_sight(Vector2i(-1, 0), 9, wall)
	grid.reveal_sight(Vector2i.ZERO, 9, Callable())
	grid.reveal_sight(Vector2i.ZERO, -1, wall)
	expect_equal(grid.uniform_state, State.HIDDEN)
	grid.reveal_sight(Vector2i.ZERO, 0, wall)
	expect_equal(grid.state_at(Vector2i.ZERO), State.VISIBLE)
	expect_equal(grid.state_at(Vector2i.ONE), State.HIDDEN)


func test_octants_match_independent_cell_center_rays() -> void:
	var grid := EdgarFogGrid.new(Vector2i(19, 13))
	var rng := RandomNumberGenerator.new()
	rng.seed = 46781
	for example in 42:
		var origin := Vector2i(rng.randi_range(0, 18), rng.randi_range(0, 12))
		var radius := rng.randi_range(3, 23)
		var walls := {}
		for i in example * 2:
			walls[Vector2i(rng.randi_range(0, 18), rng.randi_range(0, 12))] = true
		grid.reset()
		grid.reveal_sight(origin, radius, func(point): return walls.has(point))
		for y in grid.size.y:
			for x in grid.size.x:
				var cell := Vector2i(x, y)
				var expected := cell.distance_squared_to(origin) <= radius * radius and _clear(origin, cell, walls)
				var seen := grid.state_at(cell) == State.VISIBLE
				if expected != seen:
					print("Sight mismatch at ", origin, " -> ", cell, " in case ", example, " walls ", walls)
					expect_equal(seen, expected)
					return
		expect_equal(grid.state_at(origin), State.VISIBLE)


func test_surrounded_observer_does_not_dirty_the_whole_world() -> void:
	var grid := EdgarFogGrid.new(Vector2i(10000, 1000))
	var changed: Array[Rect2i] = []
	grid.changed.connect(func(rect): changed.append(rect))
	for i in 2:
		grid.reveal_sight(Vector2i(555, 222), 20000, func(_cell): return true)
	expect_equal(changed, [Rect2i(554, 221, 3, 3)])


## Walk each ray across grid lines in order using integer cross products.
## A ray through an exact corner must clear both adjacent cells.
func _clear(origin: Vector2i, target: Vector2i, walls: Dictionary) -> bool:
	var delta := (target - origin).abs()
	var direction := (target - origin).sign()
	var x_step := Vector2i(direction.x, 0)
	var y_step := Vector2i(0, direction.y)
	var current := origin
	while current != target:
		var traveled := (current - origin).abs()
		var x_time := (traveled.x * 2 + 1) * delta.y
		var y_time := (traveled.y * 2 + 1) * delta.x
		if x_time == y_time and (walls.has(current + x_step) or walls.has(current + y_step)):
			return false
		if x_time <= y_time:
			current += x_step
		if y_time <= x_time:
			current += y_step
		if current != target and walls.has(current):
			return false
	return true


class WallMap extends Node:
	var cells := {Vector2i(1, 0): true}
	var calls := 0

	func opaque(cell: Vector2i) -> bool:
		calls += 1
		return cells.has(cell)


func test_custom_blocker_matches_a_grid_without_a_tile_layer_and_tracks_changes() -> void:
	var map := WallMap.new()
	var view := EdgarFogOfWar2D.new()
	view.centered = false
	view.tile_size = 10
	view.width = 50
	view.height = 10
	var actor := Node2D.new()
	view.add_child(actor)
	actor.position = Vector2(5, 5)
	view.observer = actor
	view.blocker_query = map.opaque
	Vest.get_tree().root.add_child(view)
	view._process(0)
	var sight := view.reveal_config as EdgarFogCellSightConfig2D
	var grid := EdgarFogGrid.new(view.field.size)
	grid.reveal_sight(Vector2i.ZERO, sight.vision_radius, map.opaque)
	expect_equal(view.field.snapshot(), grid.snapshot())
	expect_equal(view.field.state_at(Vector2i(1, 0)), State.VISIBLE)
	expect_equal(view.field.state_at(Vector2i(2, 0)), State.HIDDEN)
	map.cells.clear()
	view._process(sight.blocker_refresh_interval)
	expect_equal(view.field.state_at(Vector2i(2, 0)), State.VISIBLE)
	map.cells[Vector2i(1, 0)] = true
	view.refresh_observer()
	expect_equal(view.field.state_at(Vector2i(2, 0)), State.EXPLORED)
	var calls := map.calls
	var walls := TileMapLayer.new()
	view.add_child(walls)
	view.blocker_layer = walls
	view.blocker_property = &"opaque"
	walls.changed.emit()
	view._process(0)
	expect_not(_watching(view, walls))
	expect_equal(map.calls, calls)
	view.reveal_config = EdgarFogRadiusConfig2D.new()
	view.refresh_observer()
	expect_equal(map.calls, calls)
	view.free()
	map.free()


func test_clearing_or_losing_a_custom_blocker_restores_the_live_layer() -> void:
	var view := EdgarFogOfWar2D.new()
	view.centered = false
	view.tile_size = 16
	view.width = 80
	view.height = 16
	(view.reveal_config as EdgarFogCellSightConfig2D).blocker_refresh_interval = 0.0
	var actor := Node2D.new()
	view.add_child(actor)
	actor.position = Vector2(8, 8)
	view.observer = actor
	var layer := TileMapLayer.new()
	layer.tile_set = preload("res://examples/shared/old_tile_set.tres")
	layer.set_cell(Vector2i(3, 0), 0, Vector2i.ZERO)
	view.add_child(layer)
	view.blocker_layer = layer
	Vest.get_tree().root.add_child(view)
	var map := WallMap.new()
	for release in [false, true]:
		view.blocker_query = map.opaque
		view._process(0)
		expect_not(_watching(view, layer))
		expect_equal(view.field.state_at(Vector2i(2, 0)), State.EXPLORED if release else State.HIDDEN)
		if release:
			map.free()
		else:
			view.blocker_query = Callable()
		view._process(0)
		expect(_watching(view, layer))
		expect_equal(view.field.state_at(Vector2i(2, 0)), State.VISIBLE)
		expect_equal(view.field.state_at(Vector2i(3, 0)), State.VISIBLE)
		expect_equal(view.field.state_at(Vector2i(4, 0)), State.HIDDEN)
	view.free()


func test_a_stationary_observer_reacts_to_edits_on_a_transformed_tile_layer() -> void:
	var fog := EdgarFogOfWar2D.new()
	fog.centered = false
	fog.width = 72
	fog.height = 56
	fog.tile_size = 8
	fog.position = Vector2(53, -61)
	fog.rotation = 0.34
	fog.scale = Vector2(0.8, 1.2)
	var actor := Node2D.new()
	actor.position = Vector2(20, 28)
	fog.add_child(actor)
	fog.observer = actor
	var walls := TileMapLayer.new()
	walls.tile_set = preload("res://examples/shared/old_tile_set.tres").duplicate(true)
	walls.scale = Vector2.ONE * 0.5
	walls.position = Vector2(8, 0)
	fog.add_child(walls)
	fog.blocker_layer = walls
	var sight := fog.reveal_config as EdgarFogCellSightConfig2D
	Vest.get_tree().root.add_child(fog)
	walls.set_cell(Vector2i(3, 3), 0, Vector2i.ZERO)
	fog._process(sight.blocker_refresh_interval)
	expect_equal(fog.field.state_at(Vector2i(4, 3)), State.VISIBLE)
	expect_equal(fog.field.state_at(Vector2i(5, 3)), State.HIDDEN)
	walls.erase_cell(Vector2i(3, 3))
	fog._process(sight.blocker_refresh_interval)
	expect_equal(fog.field.state_at(Vector2i(5, 3)), State.VISIBLE)
	walls.set_cell(Vector2i(3, 3), 0, Vector2i.ZERO)
	fog._process(sight.blocker_refresh_interval)
	expect_equal(fog.field.state_at(Vector2i(5, 3)), State.EXPLORED)
	fog.blocker_property = &"opaque"
	fog._process(sight.blocker_refresh_interval)
	expect_equal(fog.field.state_at(Vector2i(5, 3)), State.VISIBLE)
	var index := walls.tile_set.get_custom_data_layers_count()
	walls.tile_set.add_custom_data_layer()
	walls.tile_set.set_custom_data_layer_name(index, "opaque")
	walls.tile_set.set_custom_data_layer_type(index, TYPE_BOOL)
	walls.get_cell_tile_data(Vector2i(3, 3)).set_custom_data("opaque", true)
	fog.refresh_observer()
	expect_equal(fog.field.state_at(Vector2i(5, 3)), State.EXPLORED)
	var previous := walls.transform
	walls.transform = Transform2D(Vector2.ZERO, Vector2.DOWN, Vector2.ZERO)
	fog._process(0)
	expect_false(fog.blocks_sight(Vector2i(4, 3)))
	expect_equal(fog.field.state_at(Vector2i(5, 3)), State.VISIBLE)
	walls.transform = previous
	fog._process(0)
	expect_equal(fog.field.state_at(Vector2i(5, 3)), State.EXPLORED)
	fog.blocker_layer = null
	expect_false(fog.blocks_sight(Vector2i(4, 3)))
	fog.free()


func test_mislabeled_blocker_data_does_not_interrupt_sight_sampling() -> void:
	var view := EdgarFogOfWar2D.new()
	view.centered = false
	view.tile_size = 16
	var walls := TileMapLayer.new()
	var tiles := preload("res://examples/shared/old_tile_set.tres").duplicate(true) as TileSet
	walls.tile_set = tiles
	view.add_child(walls)
	view.blocker_layer = walls
	view.blocker_property = &"opaque"
	var index := tiles.get_custom_data_layers_count()
	tiles.add_custom_data_layer()
	tiles.set_custom_data_layer_name(index, "opaque")
	walls.set_cell(Vector2i.ZERO, 0, Vector2i.ZERO)
	for sample in [["false", false], ["true", false], [1, true], [0, false],
			[1.0, true], [NAN, false], [true, true], [false, false]]:
		tiles.set_custom_data_layer_type(index, typeof(sample[0]))
		walls.get_cell_tile_data(Vector2i.ZERO).set_custom_data("opaque", sample[0])
		expect_equal(view.blocks_sight(Vector2i.ZERO), sample[1])
	view.free()


func test_removed_observer_dims_its_last_pass_once_and_can_return() -> void:
	var sight := EdgarFogCellSightConfig2D.new()
	sight.vision_radius = 0
	var disk := EdgarFogRadiusConfig2D.new()
	disk.brush_radius = 1
	for config in [sight, disk]:
		var view := EdgarFogOfWar2D.new()
		view.centered = false
		view.reveal_config = config
		var actor := Node2D.new()
		actor.position = Vector2(12, 12)
		view.add_child(actor)
		view.observer = actor
		Vest.get_tree().root.add_child(view)
		view.refresh_observer()
		expect_equal(view.field.state_at(Vector2i.ZERO), State.VISIBLE)
		view.remove_child(actor)
		view._process(0)
		expect_equal(view.field.state_at(Vector2i.ZERO), State.EXPLORED)
		# An absent observer must not keep clearing a shared field.
		view.unfog(Vector2i.RIGHT)
		view._process(0)
		expect_equal(view.field.state_at(Vector2i.RIGHT), State.VISIBLE)
		view.add_child(actor)
		view._process(0)
		expect_equal(view.field.state_at(Vector2i.ZERO), State.VISIBLE)
		actor.free()
		view._process(0)
		expect_equal(view.field.state_at(Vector2i.ZERO), State.EXPLORED)
		expect_false(view.is_processing())
		view.free()


func test_clearing_an_observer_only_dims_a_pass_owned_by_this_view() -> void:
	var view := EdgarFogOfWar2D.new()
	var actor := Node2D.new()
	view.add_child(actor)
	Vest.get_tree().root.add_child(view)
	var cell := view.global_to_grid(actor.global_position)
	view.unfog(cell)
	view.observer = actor
	view.observer = null
	expect_equal(view.field.state_at(cell), State.VISIBLE)
	view.observer = actor
	view.refresh_observer()
	view.observer = null
	expect_equal(view.field.state_at(cell), State.EXPLORED)
	view.observer = actor
	view.refresh_observer()
	view.field = EdgarFogGrid.new(view.field.size)
	view.unfog(cell)
	view.observer = null
	expect_equal(view.field.state_at(cell), State.VISIBLE)
	view.dim_explored = false
	view.observer = actor
	view.refresh_observer()
	view.observer = null
	expect_equal(view.field.state_at(cell), State.VISIBLE)
	view.free()


func test_suspending_an_automatic_view_dims_its_last_sight_and_resumes_at_the_same_position() -> void:
	var root := Vest.get_tree().root
	for config in [EdgarFogCellSightConfig2D.new(), EdgarFogRadiusConfig2D.new()]:
		var view := EdgarFogOfWar2D.new()
		view.centered = false
		view.reveal_config = config
		var actor := Node2D.new()
		actor.position = Vector2(12, 12)
		view.add_child(actor)
		view.observer = actor
		root.add_child(view)
		view.refresh_observer()
		var field := view.field
		var map := EdgarFogOfWar2D.new()
		map.field = field
		root.add_child(map)
		root.remove_child(map)
		expect_equal(field.state_at(Vector2i.ZERO), State.VISIBLE)
		root.remove_child(view)
		expect_equal(field.state_at(Vector2i.ZERO), State.EXPLORED)
		root.add_child(view)
		view._process(0.0)
		expect_equal(field.state_at(Vector2i.ZERO), State.VISIBLE)
		view.free()
		expect_equal(field.state_at(Vector2i.ZERO), State.EXPLORED)
		map.free()


func test_retiring_an_observer_cannot_dim_a_newer_snapshot_or_team_pass() -> void:
	var view := EdgarFogOfWar2D.new()
	view.centered = false
	(view.reveal_config as EdgarFogCellSightConfig2D).vision_radius = 0
	var actor := Node2D.new()
	actor.position = Vector2(12, 12)
	view.add_child(actor)
	Vest.get_tree().root.add_child(view)
	var field := view.field
	var team := EdgarFogGrid.new(field.size)
	team.paint_circle(Vector2i.RIGHT)
	for update in [
		func(): expect(field.restore(team.snapshot())),
		func():
			field.begin_visibility_pass()
			field.paint_circle(Vector2i.RIGHT),
		func(): expect(field.set_cells({Vector2i.RIGHT: State.VISIBLE})),
	]:
		view.observer = actor
		view.refresh_observer()
		expect_equal(field.state_at(Vector2i.ZERO), State.VISIBLE)
		update.call()
		view.observer = null
		expect_equal(field.state_at(Vector2i.RIGHT), State.VISIBLE)
	view.free()


func test_moving_the_automatic_observer_to_another_field_retires_only_the_old_sight() -> void:
	var view := EdgarFogOfWar2D.new()
	view.centered = false
	(view.reveal_config as EdgarFogCellSightConfig2D).vision_radius = 0
	var actor := Node2D.new()
	actor.position = Vector2(12, 12)
	view.add_child(actor)
	view.observer = actor
	Vest.get_tree().root.add_child(view)
	view.refresh_observer()
	var original := view.field
	var other := EdgarFogGrid.new(original.size)
	other.paint_circle(Vector2i.RIGHT)
	view.partition_size = Vector2i(3, 2)
	expect_equal(original.state_at(Vector2i.ZERO), State.VISIBLE)
	view.field = other
	expect_equal(original.state_at(Vector2i.ZERO), State.EXPLORED)
	expect_equal(other.state_at(Vector2i.RIGHT), State.VISIBLE)
	# A listener can replace the sight during the observer's own notification.
	other.changed.connect(func(_area): other.paint_circle(Vector2i.DOWN), CONNECT_ONE_SHOT)
	view.refresh_observer()
	view.free()
	expect_equal(other.state_at(Vector2i.DOWN), State.VISIBLE)


func test_singular_fog_transform_suspends_sampling_until_it_is_restored() -> void:
	var view := EdgarFogOfWar2D.new()
	view.centered = false
	(view.reveal_config as EdgarFogCellSightConfig2D).vision_radius = 0
	var actor := Node2D.new()
	actor.position = Vector2(12, 12)
	view.observer = actor
	var root := Vest.get_tree().root
	root.add_child(view)
	root.add_child(actor)
	view.refresh_observer()
	expect_equal(view.field.state_at(Vector2i.ZERO), State.VISIBLE)
	view.transform = Transform2D(Vector2.ZERO, Vector2.DOWN, Vector2.ZERO)
	view._process(0)
	expect_false(view.field.contains(view.global_to_grid(actor.global_position)))
	expect_equal(view.field.state_at(Vector2i.ZERO), State.EXPLORED)
	view.transform = Transform2D.IDENTITY
	view._process(0)
	expect_equal(view.field.state_at(Vector2i.ZERO), State.VISIBLE)
	view.free()
	actor.free()


func test_switching_reveal_config_rebinds_walls_without_reusing_old_motion() -> void:
	var view := EdgarFogOfWar2D.new()
	view.centered = false
	view.tile_size = 10
	view.width = 100
	view.height = 10
	var sight := view.reveal_config as EdgarFogCellSightConfig2D
	sight.vision_radius = 0
	var disk := EdgarFogRadiusConfig2D.new()
	disk.brush_radius = 1.0
	var eye := Node2D.new()
	var walls := TileMapLayer.new()
	var replacement := TileMapLayer.new()
	for child in [eye, walls, replacement]:
		view.add_child(child)
	view.blocker_layer = walls
	view.observer = eye
	eye.position = Vector2(5, 5)
	var root := Vest.get_tree().root
	root.add_child(view)
	view._process(0)
	expect(_watching(view, walls))
	view.field.paint_circle(Vector2i(9, 0), 0)
	disk.brush_radius = 2.0
	view._process(0)
	expect_equal(view.field.state_at(Vector2i(9, 0)), State.VISIBLE)
	view.reveal_config = disk
	expect_not(_watching(view, walls))
	view._process(0)
	expect_equal(view.field.state_at(Vector2i(9, 0)), State.EXPLORED)
	view.blocker_layer = replacement
	root.remove_child(view)
	root.add_child(view)
	expect_not(_watching(view, replacement))
	view._process(0)
	view.reveal_config = sight
	expect(_watching(view, replacement))
	expect_not(_watching(view, walls))
	eye.position.x += 60
	view._process(0)
	expect_equal(view.field.state_at(Vector2i(6, 0)), State.VISIBLE)
	view.reveal_config = disk
	view._process(0)
	expect_equal(view.field.state_at(Vector2i(3, 0)), State.HIDDEN)
	view.free()


func test_view_reconnects_to_the_current_wall_layer_after_reentering() -> void:
	var root := Vest.get_tree().root
	var first := TileMapLayer.new()
	var second := TileMapLayer.new()
	var fog := EdgarFogOfWar2D.new()
	fog.blocker_layer = first
	root.add_child(fog)
	expect(_watching(fog, first))
	root.remove_child(fog)
	expect_not(_watching(fog, first))
	fog.blocker_layer = second
	fog.soft_edges = false
	expect_not(_watching(fog, second))
	root.add_child(fog)
	expect(_watching(fog, second))
	expect_not(_watching(fog, first))
	if DisplayServer.get_name() != "headless":
		expect_equal(fog.get_instance_shader_parameter(&"soft_edges"), false)
	fog.free()
	first.free()
	second.free()


func _watching(view: EdgarFogOfWar2D, layer: TileMapLayer) -> bool:
	for connection in layer.changed.get_connections():
		var listener: Callable = connection.callable
		if listener.get_object() == view:
			return true
	return false


class _GameFog extends EdgarFogOfWar2D:
	func _init() -> void: pass
	func _enter_tree() -> void: pass
	func _ready() -> void: pass
	func _exit_tree() -> void: pass
	func _notification(_what: int) -> void: pass


func test_game_callbacks_do_not_skip_fog_subscriptions_or_retain_the_view_cache() -> void:
	var root := Vest.get_tree().root
	var walls := TileMapLayer.new()
	var view := _GameFog.new()
	var grid := EdgarFogGrid.new(Vector2i(11, 8))
	view.field = grid
	view.blocker_layer = walls
	for cycle in 3:
		view.partition_size = Vector2i.ONE * (cycle + 1)
		root.add_child(view)
		expect_not(view.is_processing())
		expect(_watching(view, walls))
		expect_equal(view.reveal_config.changed.get_connections().size(), 1)
		expect_equal(grid.regions_changed.get_connections().size(), 1)
		grid.paint_circle(Vector2i(cycle, 0))
		root.remove_child(view)
		expect_not(_watching(view, walls))
		expect_not(view.reveal_config.changed.has_connections())
		expect_not(grid.regions_changed.has_connections())
		expect_equal(view.field, grid)
		expect_equal(grid.state_at(Vector2i(cycle, 0)), State.VISIBLE)
	view.free()
	walls.free()
