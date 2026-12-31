# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

extends VestTest

const Mask := preload("res://addons/edgar.godot/fog_of_war/2d/internal/fog_mask.gd")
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


func test_memory_strokes_and_exact_region_restores_have_distinct_visibility_rules() -> void:
	var grid := EdgarFogGrid.new(Vector2i(11, 3))
	var area := Rect2i(2, 1, 5, 2)
	var eye := Vector2i(3, 1)
	grid.paint_circle(eye)
	grid.paint_rows(1, [2, 4, 6, 7], State.EXPLORED)
	expect_equal(grid.state_at(eye), State.VISIBLE)
	var memory := grid.read_region(area)
	var sight := grid.read_region(area, true)
	expect_equal(memory.size(), EdgarFogGrid.mask_bytes(area.size))
	expect_equal(memory, PackedByteArray([3, 2, 0, 0]))
	expect_equal(sight, PackedByteArray([2, 0, 0, 0]))
	grid.reset(true)
	expect(grid.restore_region(area, memory))
	expect_equal(grid.state_at(eye), State.EXPLORED)
	expect_equal(grid.state_at(Vector2i(5, 1)), State.HIDDEN)
	expect_equal(grid.state_at(Vector2i(7, 1)), State.VISIBLE)
	expect(grid.restore_region(area, memory, sight))
	expect_equal(grid.state_at(eye), State.VISIBLE)
	expect(grid.set_cells({eye: State.EXPLORED}))
	expect_equal(grid.state_at(eye), State.EXPLORED)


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


func test_circle_spans_preserve_neighbor_bits_and_exploration() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 136
	for width: int in [1, 7, 8, 9, 15, 16, 17, 35, 131]:
		var grid := EdgarFogGrid.new(Vector2i(width, 13))
		var states := PackedByteArray()
		states.resize(width * grid.size.y)
		var actual := states.duplicate()
		for turn in 32:
			if turn % 4 == 2:
				grid.begin_visibility_pass()
				for i in states.size():
					if states[i] == State.VISIBLE:
						states[i] = State.EXPLORED
			var center := Vector2i(rng.randi_range(-4, width + 3), rng.randi_range(-4, 16))
			var radius := rng.randi_range(0, 18)
			var reveal := turn % 3 != 2
			grid.paint_circle(center, radius, reveal)
			for i in states.size():
				var cell := Vector2i(i % width, i / width)
				if cell.distance_squared_to(center) <= radius * radius:
					states[i] = State.VISIBLE if reveal else State.HIDDEN
				actual[i] = grid.state_at(cell)
			expect_equal(actual, states)


func _sample(patch: Mask.Patch, cell: Vector2i) -> int:
	var local := cell - patch.rect.position + Mask.GUTTER
	var pixel := local.y * patch._stride + (local.x >> 3)
	var masks := patch._data.decode_u16(pixel * 2)
	var bit := 1 << (local.x & 7)
	if masks & (bit << 8):
		return State.VISIBLE
	return State.EXPLORED if masks & bit else State.HIDDEN


func test_packed_masks_repeat_partial_rows_without_reading_the_next_row() -> void:
	for width in [1, 2, 3, 4, 5, 6, 7, 8, 9, 15, 17, 127, 128, 129]:
		var field := EdgarFogGrid.new(Vector2i(width, 11))
		var edits: Dictionary[Vector2i, EdgarFogGrid.State] = {}
		for y in field.size.y:
			for x in width:
				edits[Vector2i(x, y)] = posmod(hash(Vector2i(x, y)), 3) as EdgarFogGrid.State
		expect(field.set_cells(edits))
		for y in range(-1, field.size.y + 1):
			var end: int = (width + 7) / 8 + 1
			var row := PackedByteArray()
			row.resize((end + 1) * 2)
			var split := end / 2
			field.copy_mask_row(-1, split, y, row, 0)
			field.copy_mask_row(split, end, y, row, (split + 1) * 2)
			for col in range(-1, end):
				var word := row.decode_u16((col + 1) * 2)
				for bit in 8:
					var cell := Vector2i(col * 8 + bit, y).clamp(Vector2i.ZERO, field.size - Vector2i.ONE)
					var actual := (word >> bit) & 0x101
					if actual != [0, 1, 0x101][field.state_at(cell)]:
						fail("Incorrect mask bit for %s in a %d-column field" % [cell, width])
						return


func test_transformed_partial_edge_cells_and_shared_map() -> void:
	var fog := EdgarFogOfWar2D.new()
	fog.soft_edges = false
	fog.width = 31
	fog.height = 25
	fog.tile_size = 10
	fog.offset = Vector2(3, -9)
	fog.rotation = 0.42
	fog.position = Vector2(125, 63)
	fog.scale = Vector2(2, 3)
	Vest.get_tree().root.add_child(fog)
	var map := EdgarFogOfWar2D.new()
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
		expect_equal(_sample(fog._mask.patches[Vector2i.ZERO], last), State.VISIBLE)
	map.width = 2
	expect_equal(fog.field.size, Vector2i(4, 3))
	map.free()
	fog.free()


func test_patch_boundary_shares_samples_and_resets_without_textures() -> void:
	var fog := EdgarFogOfWar2D.new()
	fog.tile_size = 1
	fog.width = 10000
	fog.height = 1000
	fog.refog_all()
	fog.unfog(Vector2i(127, 22), 2)
	fog.update_shader_grid_data()
	expect_equal(fog._mask.patches.size(), 2)
	var left: Mask.Patch = fog._mask.patches[Vector2i.ZERO]
	var right: Mask.Patch = fog._mask.patches[Vector2i.RIGHT]
	for x in range(Mask.SIDE - Mask.GUTTER.x, Mask.SIDE + Mask.GUTTER.x):
		expect_equal(_sample(left, Vector2i(x, 22)), _sample(right, Vector2i(x, 22)))
	expect_equal(_sample(right, Vector2i(128, 22)), State.VISIBLE)
	expect_equal(_sample(right, Vector2i(130, 22)), State.HIDDEN)
	expect_equal(left._data.size(), 18 * 134 * 2)
	fog.unfog_all()
	fog.update_shader_grid_data()
	expect_empty(fog._mask.patches)
	fog.field.begin_visibility_pass()
	expect_equal(fog.field.state_at(Vector2i(500, 800)), State.EXPLORED)
	fog.free()


func test_distant_observers_remain_sparse_after_sharing_and_restore() -> void:
	var grid := EdgarFogGrid.new(Vector2i(10000, 1000))
	var left := Vector2i(90, 45)
	var right := Vector2i(9900, 950)
	grid.paint_circle(left, 7)
	grid.paint_circle(right, 7)
	var map := EdgarFogOfWar2D.new()
	map.field = grid
	expect_equal(map._mask.dirty.size(), 2)
	map.update_shader_grid_data()
	grid.begin_visibility_pass()
	expect_equal(map._mask.dirty.size(), 2)
	map.soft_edges = false
	expect_equal(map._mask.dirty.size(), 2)
	var explored := grid.snapshot()
	grid.reset(true)
	grid.paint_circle(left, 4, false)
	grid.begin_visibility_pass()
	expect_equal(map._mask.dirty.size(), 1)
	expect_equal(grid.state_at(right), State.EXPLORED)
	expect_equal(grid.state_at(left), State.HIDDEN)
	expect(grid.restore(explored, false))
	expect_equal(map._mask.dirty.size(), 2)
	expect_equal(grid.state_at(right), State.EXPLORED)
	expect_equal(grid.state_at(left), State.EXPLORED)
	grid.paint_circle(Vector2i.ZERO, 20000)
	expect_equal(grid.uniform_state, State.VISIBLE)
	expect_empty(map._mask.dirty)
	map.free()


func test_incremental_coverage_matches_both_masks_including_edge_gutters() -> void:
	var view := EdgarFogOfWar2D.new()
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
		for patch in view._mask.patches.values():
			var pixels: Rect2i = patch._pixels
			for y in range(pixels.position.y, pixels.end.y):
				for x in range(pixels.position.x, pixels.end.x):
					var cell := Vector2i(x, y)
					var sample := cell.clamp(Vector2i.ZERO, view.field.size - Vector2i.ONE)
					if _sample(patch, cell) != view.field.state_at(sample):
						fail("Stale coverage at %s" % cell)
						view.free()
						return
		expect_equal(view._mask.patches.size(), 2)
	view.free()


func test_views_share_one_upload_but_keep_independent_ink() -> void:
	var field := EdgarFogGrid.new(Vector2i(512, 64))
	var world := EdgarFogOfWar2D.new()
	var map := EdgarFogOfWar2D.new()
	world.field = field
	map.field = field
	expect_equal(world._mask, map._mask)
	field.paint_circle(Vector2i(127, 9), 3)
	expect_equal(world._mask.dirty.size(), 2)
	map.update_shader_grid_data()
	expect_empty(world._mask.dirty)
	var patch: Mask.Patch = world._mask.patches[Vector2i.ZERO]
	world.soft_edges = false
	map.explored_opacity = 0.8
	expect_empty(world._mask.dirty)
	field.begin_visibility_pass()
	world.update_shader_grid_data()
	expect_equal(patch.texture, map._mask.patches[Vector2i.ZERO].texture)
	expect_empty(map._mask.dirty)
	var cache: WeakRef = weakref(map._mask)
	world.free()
	map.free()
	expect_equal(cache.get_ref(), null)
	var later := EdgarFogOfWar2D.new()
	later.field = field
	expect_equal(later._mask.dirty.size(), 2)
	later.free()


func test_sparse_views_update_in_place_and_catch_up_when_shown() -> void:
	var view := EdgarFogOfWar2D.new()
	view.field = EdgarFogGrid.new(Vector2i(4099, 2053))
	var grid := view.field
	var here := Vector2i(18, 34)
	var far := Vector2i(4070, 1900)
	grid.paint_circle(here, 3)
	grid.paint_circle(far, 3)
	var tree := Vest.get_tree()
	tree.root.add_child(view)
	await tree.process_frame
	await tree.process_frame
	var drawn := []
	view.draw.connect(func(): drawn.append(true))
	var mask: Mask = view._mask
	expect_equal(mask.patches.size(), 2)
	expect(mask.gaps.size() <= 6)
	var regions := mask.gaps.duplicate()
	for patch in mask.patches.values():
		regions.append(patch.rect)
	var area := 0
	for i in regions.size():
		area += regions[i].get_area()
		for j in i:
			expect_not(regions[i].intersects(regions[j]))
	expect_equal(area, grid.size.x * grid.size.y)
	grid.begin_visibility_pass()
	grid.paint_circle(far, 2)
	await tree.process_frame
	await tree.process_frame
	expect_empty(drawn)
	expect_empty(mask.dirty)
	expect_equal(_sample(mask.patches[Vector2i.ZERO], here), State.EXPLORED)
	view.hide()
	grid.paint_circle(here, 1)
	await tree.process_frame
	view.show()
	await tree.process_frame
	await tree.process_frame
	expect_empty(mask.dirty)
	expect_equal(_sample(mask.patches[Vector2i.ZERO], here), State.VISIBLE)
	view.free()


func test_gpu_soft_edges_match_the_five_tap_kernel_across_patches() -> void:
	var field := EdgarFogGrid.new(Vector2i(260, 9))
	field.paint_circle(Vector2i(128, 0), 4)
	field.paint_circle(Vector2i(0, 8), 2)
	field.begin_visibility_pass()
	field.paint_circle(Vector2i(129, 3), 2)
	var viewport := SubViewport.new()
	viewport.transparent_bg = true
	viewport.disable_3d = true
	viewport.size = field.size * Vector2i(3, 6)
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	Vest.get_tree().root.add_child(viewport)
	var fog := EdgarFogOfWar2D.new()
	fog.tile_size = 3
	fog.centered = false
	fog.explored_opacity = 0.4
	fog.field = field
	viewport.add_child(fog)
	var map := EdgarFogOfWar2D.new()
	map.tile_size = 3
	map.centered = false
	map.soft_edges = false
	map.explored_opacity = 0.7
	map.position.y = field.size.y * 3
	map.field = field
	map.material = fog.material
	viewport.add_child(map)
	fog.update_shader_grid_data()
	expect_equal(fog.material.shader, EdgarFogOfWar2D.DEFAULT_SHADER)
	expect_equal(fog._mask.patches.size(), 2)
	expect_equal(map._mask, fog._mask)
	if DisplayServer.get_name() == "headless":
		viewport.free()
		return
	for edit in [false, true]:
		if edit:
			field.paint_circle(Vector2i(127, 3), 3, false)
			field.paint_circle(Vector2i(128, 7), 1)
			field.paint_circle(Vector2i(259, 8), 1)
		await RenderingServer.frame_post_draw
		var frame := viewport.get_texture().get_image()
		var error := 0.0
		for y in field.size.y:
			for x in [0, 1, 3, 120, 124, 125, 126, 127, 128, 129, 130, 131, 132, 133, 255, 256, 258, 259]:
				var cell := Vector2i(x, y)
				var pixel := cell * 3 + Vector2i.ONE
				var expected := _alpha(field, cell)
				error = maxf(error, absf(frame.get_pixelv(pixel).a - expected))
				# Test the in-between sample, including the 127 to 128 seam.
				var right := _alpha(field, cell + Vector2i.RIGHT)
				var between := frame.get_pixelv(pixel + Vector2i.RIGHT).a
				error = maxf(error, absf(between - lerpf(expected, right, 1.0 / 3.0)))
				var hard := frame.get_pixelv(pixel + Vector2i(0, field.size.y * 3)).a
				error = maxf(error, absf(hard - [1.0, 0.7, 0.0][field.state_at(cell)]))
		expect(error <= 0.012, "GPU coverage error %f" % error)
	viewport.free()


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
	var fog := EdgarFogOfWar2D.new()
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
	var fog := EdgarFogOfWar2D.new()
	fog.width = 41
	fog.height = 18
	fog.tile_size = 10
	(fog.reveal_config as EdgarFogCellSightConfig2D).vision_radius = 0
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


func test_first_change_can_upload_the_entire_shared_mask_immediately() -> void:
	var source := EdgarFogGrid.new(Vector2i(800, 12))
	var view := EdgarFogOfWar2D.new()
	var counts := []
	source.changed.connect(func(_area):
		view.update_shader_grid_data()
		counts.append(view._mask.patches.size())
	)
	view.field = source
	var refreshes := []
	view._mask.changed.connect(func(layout): refreshes.append(layout))
	source.set_cells({Vector2i(3, 2): State.VISIBLE, Vector2i(700, 1): State.VISIBLE})
	expect_equal(counts, [2, 2])
	expect_equal(refreshes, [true])
	expect_empty(view._mask.dirty)
	view.free()


func test_automatic_sight_never_publishes_a_pass_without_its_observer() -> void:
	var sight := EdgarFogCellSightConfig2D.new()
	sight.vision_radius = 0
	var disk := EdgarFogRadiusConfig2D.new()
	disk.brush_radius = 1
	for config in [sight, disk]:
		var view := EdgarFogOfWar2D.new()
		view.centered = false
		view.tile_size = 10
		view.reveal_config = config
		view.observer = Node2D.new()
		view.add_child(view.observer)
		Vest.get_tree().root.add_child(view)
		view.observer.position = Vector2(5, 5)
		view._process(0)
		var states := []
		view.field.changed.connect(func(_area):
			states.append([view.field.state_at(Vector2i.ZERO), view.field.state_at(Vector2i(9, 0))])
		)
		view.observer.position = Vector2(95, 5)
		view._process(0)
		expect_equal(states, [[State.EXPLORED, State.VISIBLE]])
		view.free()


func test_display_settings_cannot_replace_a_grid_assigned_by_the_game() -> void:
	var field := EdgarFogGrid.new(Vector2i(16, 10))
	var world := EdgarFogOfWar2D.new()
	var map := EdgarFogOfWar2D.new()
	world.field = field
	map.field = field
	var root := Vest.get_tree().root
	root.add_child(world)
	root.add_child(map)
	var last := Vector2i(15, 9)
	world.unfog(last)
	map.tile_size = 2
	map.partition_size = Vector2i(2, 2)
	expect_equal(map.field, field)
	expect_equal(map.display_field.size, Vector2i(8, 5))
	expect_equal(map.display_field.state_at(last / 2), State.VISIBLE)
	expect_equal(map.fog_rect().size, Vector2(32, 20))
	# A partial edge is valid. A different cell count requires a different grid.
	map.width = 31
	map.height = 50
	expect_equal(map.fog_rect().size, Vector2(31, 20))
	expect_equal(map.field, field)
	expect_equal(world.field.size, Vector2i(16, 10))
	expect_equal(map.global_to_grid(map.grid_to_global(last)), last)
	root.remove_child(map)
	expect_equal(field.regions_changed.get_connections().size(), 1)
	expect_equal(field.state_at(last), State.VISIBLE)
	field.begin_visibility_pass()
	root.add_child(map)
	expect_equal(map.display_field.state_at(last / 2), State.EXPLORED)
	map.field = null
	expect_equal(field.regions_changed.get_connections().size(), 1)
	map.width = 4
	expect_equal(map.field.size, Vector2i(2, 10))
	expect_equal(world.field.state_at(last), State.EXPLORED)
	map.free()
	world.free()
	expect_not(field.regions_changed.has_connections())


func test_last_view_releases_shared_mask_and_rebinds_after_detached_edits() -> void:
	var grid := EdgarFogGrid.new(Vector2i(12, 8))
	var world := EdgarFogOfWar2D.new()
	var map := EdgarFogOfWar2D.new()
	world.field = grid
	map.field = grid
	var root := Vest.get_tree().root
	root.add_child(world)
	root.add_child(map)
	var cache: WeakRef = weakref(world._mask)
	expect_equal(map._mask, cache.get_ref())
	root.remove_child(map)
	expect_equal(cache.get_ref().changed.get_connections().size(), 1)
	root.remove_child(world)
	expect_equal(cache.get_ref(), null)
	grid.resize(Vector2i(6, 4))
	grid.paint_circle(Vector2i(5, 3))
	root.add_child(map)
	expect_equal(map.fog_rect().size, Vector2(6, 4) * map.tile_size)
	expect_equal(map.display_field.state_at(Vector2i(5, 3)), State.VISIBLE)
	expect_equal(grid.regions_changed.get_connections().size(), 1)
	map.free()
	world.free()
	expect_not(grid.regions_changed.has_connections())
