# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

extends VestTest

const State := EdgarFogGrid.State


func test_any_visible_sample_wins_and_exploration_survives_the_last_observer() -> void:
	var grid := EdgarFogGrid.new(Vector2i(11, 7))
	var map := EdgarFogPartition.new(grid, Vector2i(4, 3))
	expect_equal(map.field.size, Vector2i(3, 3))
	expect_equal(map.source_rect(Vector2i(2, 2)), Rect2i(8, 6, 3, 1))
	expect_equal(map.source_rect(Vector2i(-1, 0)), Rect2i())
	expect_not(map.field.contains(map.project(Vector2i(-1, 0))))
	expect_not(map.field.contains(map.project(Vector2i(11, 0))))
	grid.paint_circle(Vector2i(3, 2))
	grid.paint_circle(Vector2i(1, 1))
	expect_equal(grid.state_at(Vector2i.ZERO), State.HIDDEN)
	expect_equal(map.field.state_at(Vector2i.ZERO), State.VISIBLE)
	grid.paint_circle(Vector2i(1, 1), 0, false)
	expect_equal(map.field.state_at(Vector2i.ZERO), State.VISIBLE)
	grid.begin_visibility_pass()
	expect_equal(map.field.state_at(Vector2i.ZERO), State.EXPLORED)
	grid.paint_circle(Vector2i(3, 2), 0, false)
	expect_equal(map.field.state_at(Vector2i.ZERO), State.HIDDEN)
	grid.paint_circle(grid.size - Vector2i.ONE)
	expect_equal(map.field.state_at(Vector2i(2, 2)), State.VISIBLE)
	grid.fill(State.EXPLORED)
	expect_equal(map.field.uniform_state, State.EXPLORED)
	grid.reset(true)
	grid.paint_circle(Vector2i(2, 2), 0, false)
	expect_equal(map.field.state_at(Vector2i.ZERO), State.VISIBLE)
	grid.reset()
	expect_equal(map.field.uniform_state, State.HIDDEN)


func test_uneven_partitions_match_a_naive_projection_through_restore_and_resize() -> void:
	var source := EdgarFogGrid.new(Vector2i(133, 17))
	var map := EdgarFogPartition.new(source, Vector2i(7, 4))
	var initial := map.field
	var rng := RandomNumberGenerator.new()
	rng.seed = 81
	for i in 48:
		if i == 12:
			source.resize(Vector2i(134, 18))
		if i == 24:
			source.resize(Vector2i(16, 130))
		if i % 8 == 0:
			source.reset(i % 16 == 0)
		if i % 3 == 0:
			source.begin_visibility_pass()
		for k in 3:
			var p := Vector2i(rng.randi_range(0, source.size.x), rng.randi_range(0, source.size.y))
			source.paint_circle(p, rng.randi_range(0, 6), k != 1)
		if i % 5 == 0:
			expect(source.restore(source.snapshot(), i % 2 == 0))
		expect_equal(map.field, initial)
		var expected := PackedByteArray()
		var actual := PackedByteArray()
		expected.resize(map.field.size.x * map.field.size.y)
		for y in source.size.y:
			for x in source.size.x:
				var cell := Vector2i(x, y)
				var block := cell / map.span
				var index := block.y * map.field.size.x + block.x
				expected[index] = maxi(expected[index], source.state_at(cell))
		for y in map.field.size.y:
			for x in map.field.size.x:
				actual.append(map.field.state_at(Vector2i(x, y)))
		expect_equal(actual, expected)


func test_reduced_views_share_only_matching_masks_and_keep_world_coordinates() -> void:
	var field := EdgarFogGrid.new(Vector2i(4099, 2053))
	var first := Vector2i(21, 14)
	var last := field.size - Vector2i.ONE
	field.paint_circle(first, 1)
	field.paint_circle(last, 1)
	var world := EdgarFogOfWar2D.new()
	var map := EdgarFogOfWar2D.new()
	var twin := EdgarFogOfWar2D.new()
	world.field = field
	map.partition_size = Vector2i(4, 3)
	map.tile_size = 2
	map.field = field
	twin.field = field
	twin.partition_size = map.partition_size
	expect_equal(world.display_field, field)
	expect_equal(map.field, field)
	expect_equal(map.display_field, twin.display_field)
	expect_equal(map._mask, twin._mask)
	expect_not_equal(world._mask, map._mask)
	expect_equal(map.display_field.size, Vector2i(1025, 685))
	expect_equal(map.display_field.modified_regions().size(), 2)
	# The last column is on a 128-sample seam. One neighbor holds the filter gutter.
	expect_equal(map._mask.dirty.size(), 3)
	expect(map._mask.dirty.has(Vector2i(7, 5)))
	expect(map._mask.dirty.has(Vector2i(8, 5)))
	expect_equal(map.global_to_grid(map.grid_to_global(last)), last)
	expect_equal(map.display_field.state_at(last / map.partition_size), State.VISIBLE)
	var cache: WeakRef = weakref(map._partition)
	twin.partition_size = Vector2i.ZERO
	expect_equal(twin._mask, world._mask)
	map.free()
	expect_equal(cache.get_ref(), null)
	field.resize(Vector2i(9, 8))
	expect_equal(world.grid_cols, 9)
	expect_equal(twin.grid_rows, 8)
	twin.free()
	world.free()


func test_a_projection_listener_sees_the_whole_team_across_distant_regions() -> void:
	var source := EdgarFogGrid.new(Vector2i(800, 4))
	var map := EdgarFogPartition.new(source, Vector2i(2, 2))
	var views := []
	var observe := func(_area): views.append([map.field.state_at(Vector2i.ZERO), map.field.state_at(Vector2i(350, 0))])
	map.field.changed.connect(observe)
	expect(source.set_cells({Vector2i.ZERO: State.VISIBLE, Vector2i(700, 0): State.VISIBLE}))
	expect_equal(views.size(), 2)
	for view in views:
		expect_equal(view, [State.VISIBLE, State.VISIBLE])
	map.field.changed.disconnect(observe)


func test_nested_team_pass_keeps_distant_regions_separate_and_reveals_together() -> void:
	var source := EdgarFogGrid.new(Vector2i(800, 8))
	var map := EdgarFogPartition.new(source, Vector2i(2, 2))
	source.paint_circle(Vector2i.ZERO)
	var areas: Array[Rect2i] = []
	var observe := func(area):
		areas.append(area)
		expect_equal(map.field.state_at(Vector2i.ZERO), State.EXPLORED)
		expect_equal(map.field.state_at(Vector2i(4, 1)), State.VISIBLE)
		expect_equal(map.field.state_at(Vector2i(350, 0)), State.VISIBLE)
	source.changed.connect(observe)
	source.batch_update(func(field: EdgarFogGrid):
		field.begin_visibility_pass()
		field.paint_circle(Vector2i(8, 2))
		field.batch_update(func(inner): inner.paint_circle(Vector2i(700, 1)))
		expect_empty(areas)
	)
	expect_equal(areas, [Rect2i(0, 0, 9, 3), Rect2i(700, 1, 1, 1)])
	areas.clear()
	source.batch_update(func(field): field.paint_circle(Vector2i(8, 2)))
	expect_empty(areas)
	source.changed.disconnect(observe)


func test_a_resize_during_a_batch_replaces_old_regions_and_publishes_one_final_map() -> void:
	var source := EdgarFogGrid.new(Vector2i(800, 8))
	var map := EdgarFogPartition.new(source, Vector2i(2, 2))
	var world_areas: Array[Rect2i] = []
	var map_areas: Array[Rect2i] = []
	var observe := func(area):
		map_areas.append(area)
		expect_equal(map.field.state_at(Vector2i(3, 1)), State.VISIBLE)
	map.field.changed.connect(observe)
	source.changed.connect(world_areas.append)
	source.batch_update(func(field: EdgarFogGrid):
		field.paint_circle(Vector2i(700, 1))
		field.batch_update(func(inner): inner.resize(Vector2i(7, 3)))
		field.paint_circle(Vector2i(6, 2))
		expect_empty(map_areas)
		expect_empty(world_areas)
	)
	expect_equal(world_areas, [Rect2i(0, 0, 7, 3)])
	expect_equal(map_areas, [Rect2i(0, 0, 4, 2)])
	map.field.changed.disconnect(observe)


func test_custom_reducer_can_require_every_sample_to_be_seen() -> void:
	var source := EdgarFogGrid.new(Vector2i(8, 4))
	var cautious := func(grid: EdgarFogGrid, cells: Rect2i) -> EdgarFogGrid.State:
		for x in range(cells.position.x, cells.end.x):
			for y in range(cells.position.y, cells.end.y):
				if grid.state_at(Vector2i(x, y)) == State.HIDDEN:
					return State.HIDDEN
		return grid.strongest_state(cells)
	var map := EdgarFogPartition.new(source, Vector2i(2, 2), cautious)
	source.paint_circle(Vector2i.ZERO, 1)
	expect_equal(map.field.state_at(Vector2i.ZERO), State.HIDDEN)
	source.paint_circle(Vector2i.ONE)
	expect_equal(map.field.state_at(Vector2i.ZERO), State.VISIBLE)
	source.begin_visibility_pass()
	expect_equal(map.field.state_at(Vector2i.ZERO), State.EXPLORED)


func test_send_only_the_coarse_field_and_skip_changes_within_a_block() -> void:
	var source := EdgarFogGrid.new(Vector2i(98, 67))
	var map := EdgarFogPartition.new(source, Vector2i(4, 3))
	var replica := EdgarFogGrid.new(map.field.size)
	var host := EdgarFogSync.new()
	var guest := EdgarFogSync.new()
	host.bind_field(map.field, 20)
	guest.bind_field(replica, 20, false)
	host.packet_ready.connect(guest.receive_packet)
	source.paint_circle(Vector2i(4, 3))
	expect(host.flush() > 0)
	expect_equal(replica.state_at(Vector2i.ONE), State.VISIBLE)
	expect(map.field.snapshot().size() * 10 < source.snapshot().size())
	source.paint_circle(Vector2i(5, 4))
	expect_not(host.pending)
	expect_equal(host.flush(), 0)
	source.begin_visibility_pass()
	expect(host.flush() > 0)
	expect_equal(replica.state_at(Vector2i.ONE), State.EXPLORED)
	host.free()
	guest.free()


func test_partitioned_gpu_view_clips_last_sample_and_preserves_aspect_ratio() -> void:
	var field := EdgarFogGrid.new(Vector2i(259, 8))
	var view := EdgarFogOfWar2D.new()
	view.centered = false
	view.soft_edges = false
	view.tile_size = 2
	view.width = 517
	view.height = 15
	view.partition_size = Vector2i(2, 3)
	view.field = field
	field.paint_circle(Vector2i(255, 1))
	field.begin_visibility_pass()
	field.paint_circle(Vector2i(256, 5))
	field.paint_circle(Vector2i(258, 7))
	var vp := SubViewport.new()
	vp.size = Vector2i(531, 21)
	vp.disable_3d = true
	vp.transparent_bg = true
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	Vest.get_tree().root.add_child(vp)
	vp.add_child(view)
	view.update_shader_grid_data()
	expect_equal(view._mask.patches.size(), 2)
	expect_equal(view.display_field.size, Vector2i(130, 3))
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		var pixels := vp.get_texture().get_image()
		var error := 0.0
		for y in pixels.get_height():
			for x in range(490, pixels.get_width()):
				var alpha := 0.0
				if x < view.width and y < view.height:
					var state := view.display_field.state_at(Vector2i(x / 4, y / 6))
					alpha = [1.0, view.explored_opacity, 0.0][state]
				error = maxf(error, absf(pixels.get_pixel(x, y).a - alpha))
		expect(error < 0.012, "Partition coverage error %f" % error)
	vp.free()


func test_full_size_edits_keep_the_minimap_texture_until_reset() -> void:
	var source := EdgarFogGrid.new(Vector2i(12, 8))
	var map := EdgarFogOfWar2D.new()
	map.partition_size = Vector2i(3, 2)
	map.field = source
	# The affected rectangle spans the entire grid but the corners stay dark.
	source.paint_circle(Vector2i(6, 4), 6)
	map.update_shader_grid_data()
	var patch = map._mask.patches[Vector2i.ZERO]
	var texture: Texture2D = patch.texture
	for x in [5, 6, 5]:
		source.begin_visibility_pass()
		source.paint_circle(Vector2i(x, 4), 6)
		map.update_shader_grid_data()
		expect_equal(map._mask.patches[Vector2i.ZERO].texture, texture)
		expect_equal(map.display_field.state_at(Vector2i(1, 2)), State.VISIBLE)
	# A full reset still releases the old texture and returns to a solid color.
	source.reset()
	map.update_shader_grid_data()
	expect_empty(map._mask.patches)
	source.resize(Vector2i(11, 7))
	expect_equal(map.display_field.size, Vector2i(4, 4))
	expect_equal(map.grid_cols, 11)
	expect_equal(map.grid_rows, 7)
	map.free()


func test_first_display_field_read_can_bind_a_coarse_publisher() -> void:
	var view := EdgarFogOfWar2D.new()
	view.tile_size = 4
	view.width = 33
	view.height = 23
	view.partition_size = Vector2i(4, 3)
	var sender := EdgarFogSync.new()
	sender.bind_field(view.display_field, 16)
	expect_equal(sender.field.size, Vector2i(3, 2))
	expect_equal(sender.field, view.display_field)
	expect_not_equal(sender.field, view.field)
	view.field.paint_circle(Vector2i(8, 5))
	expect_equal(sender.field.state_at(Vector2i(2, 1)), State.VISIBLE)
	sender.free()
	view.free()


func test_changing_the_display_partition_preserves_the_gameplay_brush() -> void:
	var view := EdgarFogOfWar2D.new()
	var brush := view.brush
	brush.coverage = EdgarFogBrush.Coverage.CENTER
	var source := view.field
	for span in [Vector2i(3, 2), Vector2i(5, 1), Vector2i.ONE]:
		view.partition_size = span
		expect_equal(view.field, source)
		expect_equal(view.brush, brush)
		expect_equal(view.brush.coverage, EdgarFogBrush.Coverage.CENTER)
	view.field = EdgarFogGrid.new(source.size)
	expect_not_equal(view.brush, brush)
	expect_equal(view.brush.field, view.field)
	view.free()
