extends VestTest

const State := EdgarFogGrid.State


func test_two_observers_share_memory_between_turns() -> void:
	var grid := EdgarFogGrid.new(Vector2i(10, 7))
	grid.paint_circle(Vector2i(2, 2), 2)
	grid.paint_circle(Vector2i(6, 2), 1)
	expect_equal(grid.state_at(Vector2i(4, 2)), State.VISIBLE)
	expect_equal(grid.state_at(Vector2i(6, 2)), State.VISIBLE)
	expect_equal(grid.state_at(Vector2i(4, 4)), State.HIDDEN)
	grid.begin_visibility_pass()
	grid.paint_circle(Vector2i(6, 2), 2)
	expect_equal(grid.state_at(Vector2i(2, 2)), State.EXPLORED)
	expect_equal(grid.state_at(Vector2i(4, 2)), State.VISIBLE)
	grid.paint_circle(Vector2i(2, 2), 0, false)
	expect_equal(grid.state_at(Vector2i(2, 2)), State.HIDDEN)


func test_bitmask_round_trip_and_bad_save() -> void:
	var grid := EdgarFogGrid.new(Vector2i(7, 5))
	grid.paint_circle(Vector2i(6, 4))
	var saved := grid.snapshot()
	expect_equal(saved.size(), 8)
	expect_equal(saved[4], 4)
	grid.reset()
	expect(grid.restore(saved, false))
	saved.fill(0)
	expect_not(grid.restore(PackedByteArray([255])))
	expect_equal(grid.state_at(Vector2i(6, 4)), State.EXPLORED)
	grid.resize(Vector2i(7, 5))
	expect_equal(grid.state_at(Vector2i(6, 4)), State.EXPLORED)
	grid.resize(Vector2i(8, 5))
	expect_equal(grid.state_at(Vector2i(6, 4)), State.HIDDEN)


func test_brush_clipping_and_noop_notifications() -> void:
	var grid := EdgarFogGrid.new(Vector2i(3, 3))
	var dirty: Array[Rect2i] = []
	grid.changed.connect(func(rect): dirty.append(rect))
	grid.paint_circle(Vector2i(-1, 0))
	grid.paint_circle(Vector2i.ONE, -1)
	grid.paint_polygon(PackedVector2Array([Vector2.ZERO, Vector2.ONE]))
	expect_empty(dirty)
	grid.paint_circle(Vector2i(-1, 0), 1)
	grid.paint_circle(Vector2i.ZERO)
	expect_equal(dirty.size(), 1)
	expect_equal(grid.state_at(Vector2i.ZERO), State.VISIBLE)
	grid.paint_circle(Vector2i.ZERO, 100000)
	grid.paint_polygon(PackedVector2Array([Vector2(-1, -1), Vector2(2, -1), Vector2(2, 2), Vector2(-1, 2)]), false)
	expect_equal(grid.state_at(Vector2i.ONE), State.HIDDEN)
	expect_equal(grid.state_at(Vector2i(2, 2)), State.VISIBLE)
	expect_equal(grid.state_at(Vector2i(3, 0)), State.HIDDEN)


func test_transformed_partial_edge_cells_and_shared_map() -> void:
	var fog := FogOfWarSprite2D.new()
	fog.soft_edges = false
	fog.width = 31
	fog.height = 25
	fog.tile_size = 10
	fog.offset = Vector2(3, -9)
	fog.rotation = 0.42
	fog.position = Vector2(125, 63)
	fog.scale = Vector2(2, 3)
	Vest.get_tree().root.add_child(fog)
	var map := FogOfWarSprite2D.new()
	map.tile_size = 2
	map.field = fog.field
	expect_equal(map.field.size, Vector2i(4, 3))
	for centered in [true, false]:
		fog.centered = centered
		expect_equal(fog.local_to_grid(fog.fog_rect().position - Vector2.ONE * 0.1), -Vector2i.ONE)
		var last := Vector2i(3, 2)
		expect_equal(fog.global_to_grid(fog.grid_to_global(last)), last)
		expect(fog.get_global_rect().has_point(fog.grid_to_global(last)))
		fog.unfog(last)
		expect_equal(map.field.state_at(last), State.VISIBLE)
		fog.update_shader_grid_data()
		expect_equal(fog._patches[Vector2i.ZERO].image.get_pixelv(last + Vector2i.ONE).a, 0.0)
	map.width = 2
	expect_equal(fog.field.size, Vector2i(4, 3))
	map.free()
	fog.free()


func test_patch_boundary_shares_samples_and_resets_without_textures() -> void:
	var fog := FogOfWarSprite2D.new()
	fog.tile_size = 1
	fog.width = 10000
	fog.height = 1000
	fog.refog_all()
	fog.unfog(Vector2i(127, 22), 2)
	fog.update_shader_grid_data()
	expect_equal(fog._patches.size(), 2)
	var left: Image = fog._patches[Vector2i.ZERO].image
	var right: Image = fog._patches[Vector2i.RIGHT].image
	expect_equal(left.get_pixel(129, 23), right.get_pixel(1, 23))
	expect_equal(left.get_pixel(128, 23), right.get_pixel(0, 23))
	expect(left.get_pixel(129, 23).a < 1)
	expect(left.get_pixel(129, 23).a > 0)
	fog.unfog_all()
	fog.update_shader_grid_data()
	expect_empty(fog._patches)
	fog.field.begin_visibility_pass()
	expect_equal(fog.field.state_at(Vector2i(500, 800)), State.EXPLORED)
	fog.free()


func test_distant_observers_remain_sparse_after_sharing_and_restore() -> void:
	var grid := EdgarFogGrid.new(Vector2i(10000, 1000))
	var left := Vector2i(90, 45)
	var right := Vector2i(9900, 950)
	grid.paint_circle(left, 7)
	grid.paint_circle(right, 7)
	var map := FogOfWarSprite2D.new()
	map.field = grid
	expect_equal(map._dirty.size(), 2)
	map.update_shader_grid_data()
	grid.begin_visibility_pass()
	expect_equal(map._dirty.size(), 2)
	map.soft_edges = false
	expect_equal(map._dirty.size(), 2)
	var explored := grid.snapshot()
	grid.reset(true)
	grid.paint_circle(left, 4, false)
	grid.begin_visibility_pass()
	expect_equal(map._dirty.size(), 1)
	expect_equal(grid.state_at(right), State.EXPLORED)
	expect_equal(grid.state_at(left), State.HIDDEN)
	expect(grid.restore(explored, false))
	expect_equal(map._dirty.size(), 2)
	expect_equal(grid.state_at(right), State.EXPLORED)
	expect_equal(grid.state_at(left), State.EXPLORED)
	grid.paint_circle(Vector2i.ZERO, 20000)
	expect_equal(grid.uniform_state, State.VISIBLE)
	expect_empty(map._dirty)
	map.free()


func test_incremental_alpha_matches_full_blur_including_edge_gutters() -> void:
	var view := FogOfWarSprite2D.new()
	view.field = EdgarFogGrid.new(Vector2i(137, 9))
	view.explored_opacity = 0.4
	for revealed in [false, true]:
		view.field.reset(revealed)
		view.field.paint_circle(Vector2i(128, 0), 4, not revealed)
		view.field.paint_circle(Vector2i(0, 8), 1, not revealed)
		view.update_shader_grid_data()
		var save := view.field.snapshot()
		expect(view.field.restore(save, false))
		view.update_shader_grid_data()
		view.field.paint_circle(Vector2i(129, 3), 2)
		view.update_shader_grid_data()
		var max_error := 0.0
		for patch in view._patches.values():
			var image: Image = patch.image
			for y in image.get_height():
				for x in image.get_width():
					var cell: Vector2i = patch.rect.position + Vector2i(x, y) - Vector2i.ONE
					max_error = maxf(max_error, absf(image.get_pixel(x, y).a - _alpha(view.field, cell)))
		expect_equal(view._patches.size(), 2)
		expect(max_error <= 1.0 / 255.0 + 0.00001)
	view.free()


func _alpha(grid: EdgarFogGrid, cell: Vector2i) -> float:
	var weights := [1, 4, 6, 4, 1]
	var opacity := [1.0, 0.4, 0.0]
	var total := 0.0
	for y in 5:
		for x in 5:
			var sample := cell + Vector2i(x - 2, y - 2)
			var state := grid.state_at(sample.clamp(Vector2i.ZERO, grid.size - Vector2i.ONE))
			total += weights[x] * weights[y] * opacity[state]
	return total / 256.0


func test_resize_and_extreme_coordinates() -> void:
	var fog := FogOfWarSprite2D.new()
	fog.width = 12
	fog.height = 13
	fog.tile_size = 32
	fog.field.paint_circle(Vector2i.MIN, 1)
	expect_equal(fog.field.state_at(Vector2i.ZERO), State.HIDDEN)
	fog.unfog(Vector2i.ZERO)
	expect_equal(fog.field.size, Vector2i.ONE)
	expect_equal(fog.field.state_at(Vector2i.ZERO), State.VISIBLE)
	fog.field.resize(Vector2i(7, 8))
	expect_equal(fog.grid_cols, 7)
	expect_equal(fog.grid_rows, 8)
	expect_equal(fog.field.state_at(Vector2i.ZERO), State.HIDDEN)
	fog.free()


func test_observer_tracks_partial_cells_and_exits_bounds() -> void:
	var fog := FogOfWarSprite2D.new()
	fog.width = 41
	fog.height = 18
	fog.tile_size = 10
	fog.vision_radius = 0
	fog.observer = Node2D.new()
	fog.centered = false
	fog.add_child(fog.observer)
	Vest.get_tree().root.add_child(fog)
	fog.observer.position = Vector2(40.2, 17.0)
	fog._process(0)
	expect_equal(fog.field.state_at(Vector2i(4, 1)), State.VISIBLE)
	fog.observer.position = Vector2(41, 18)
	fog._process(0)
	expect_equal(fog.field.state_at(Vector2i(4, 1)), State.EXPLORED)
	fog.observer.position = Vector2(2, 2)
	fog._process(0)
	expect_equal(fog.field.state_at(Vector2i.ZERO), State.VISIBLE)
	fog.refog_all()
	fog._process(0)
	expect_equal(fog.field.state_at(Vector2i.ZERO), State.VISIBLE)
	fog.free()
