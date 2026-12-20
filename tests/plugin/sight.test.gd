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


func test_a_stationary_observer_reacts_to_edits_on_a_transformed_tile_layer() -> void:
	var fog := FogOfWarSprite2D.new()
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
	Vest.get_tree().root.add_child(fog)
	walls.set_cell(Vector2i(3, 3), 0, Vector2i.ZERO)
	fog._process(fog.blocker_refresh_interval)
	expect_equal(fog.field.state_at(Vector2i(4, 3)), State.VISIBLE)
	expect_equal(fog.field.state_at(Vector2i(5, 3)), State.HIDDEN)
	walls.erase_cell(Vector2i(3, 3))
	fog._process(fog.blocker_refresh_interval)
	expect_equal(fog.field.state_at(Vector2i(5, 3)), State.VISIBLE)
	walls.set_cell(Vector2i(3, 3), 0, Vector2i.ZERO)
	fog._process(fog.blocker_refresh_interval)
	expect_equal(fog.field.state_at(Vector2i(5, 3)), State.EXPLORED)
	fog.blocker_property = &"opaque"
	fog._process(fog.blocker_refresh_interval)
	expect_equal(fog.field.state_at(Vector2i(5, 3)), State.VISIBLE)
	var index := walls.tile_set.get_custom_data_layers_count()
	walls.tile_set.add_custom_data_layer()
	walls.tile_set.set_custom_data_layer_name(index, "opaque")
	walls.tile_set.set_custom_data_layer_type(index, TYPE_BOOL)
	walls.get_cell_tile_data(Vector2i(3, 3)).set_custom_data("opaque", true)
	fog.refresh_observer()
	expect_equal(fog.field.state_at(Vector2i(5, 3)), State.EXPLORED)
	fog.free()
