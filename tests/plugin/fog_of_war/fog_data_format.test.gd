# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

extends VestTest

const State := EdgarFogGrid.State


func test_file_access_round_trip_keeps_the_format_in_the_project() -> void:
	var data_format := EdgarFogDataFormat.new()
	var field := EdgarFogGrid.new(Vector2i(23, 7))
	field.paint_circle(Vector2i(3, 2), 2)
	field.begin_visibility_pass()
	field.paint_circle(Vector2i(15, 4), 1)
	var path := "user://edgar-fog-%d-%d.bin" % [OS.get_process_id(), Time.get_ticks_usec()]
	if FileAccess.file_exists(path):
		fail("Fog save fixture must not overwrite a file")
		return
	var file := FileAccess.open(path, FileAccess.WRITE)
	if not file:
		fail(error_string(FileAccess.get_open_error()))
		return
	var bytes := data_format.encode(field)
	expect(file.store_buffer(bytes))
	file.close()
	var saved := FileAccess.get_file_as_bytes(path)
	expect_equal(DirAccess.remove_absolute(path), OK)
	expect_equal(saved, bytes)
	var restored := EdgarFogGrid.new(field.size)
	expect(data_format.apply(restored, saved))
	expect_equal(restored.state_at(Vector2i(3, 2)), State.EXPLORED)
	expect_equal(restored.state_at(Vector2i(15, 4)), State.VISIBLE)
	expect_equal(restored.state_at(Vector2i.ZERO), State.HIDDEN)
	expect_not(data_format.apply(restored, saved.slice(0, saved.size() - 1)))
	expect_equal(data_format.encode(restored), bytes)


func test_every_region_is_visible_to_the_first_listener_and_replay_is_quiet() -> void:
	var data_format := EdgarFogDataFormat.new()
	var source := EdgarFogGrid.new(Vector2i(277, 29))
	var target := EdgarFogGrid.new(source.size)
	var left := Vector2i(10, 3)
	var right := Vector2i(269, 17)
	source.paint_circle(left)
	source.paint_circle(right)
	var packet := data_format.encode(source, [Rect2i(7, 1, 5, 7), Rect2i(266, 13, 9, 12)])
	var states := []
	var observe := func(_area): states.append([target.state_at(left), target.state_at(right)])
	target.changed.connect(observe)
	expect(data_format.apply(target, packet))
	expect_equal(states, [[State.VISIBLE, State.VISIBLE], [State.VISIBLE, State.VISIBLE]])
	states.clear()
	expect(data_format.apply(target, packet))
	target.changed.disconnect(observe)
	expect_empty(states)


func test_reset_in_a_listener_supersedes_the_entire_restore() -> void:
	var data_format := EdgarFogDataFormat.new()
	var source := EdgarFogGrid.new(Vector2i(300, 11))
	source.reset(true)
	var target := EdgarFogGrid.new(source.size)
	var events := []
	var reset := func(area):
		events.append(area)
		if events.size() == 1:
			target.reset()
	target.changed.connect(reset)
	expect(data_format.apply(target, data_format.encode(source, [Rect2i(0, 0, 10, 8), Rect2i(234, 1, 9, 8)])))
	target.changed.disconnect(reset)
	expect_equal(events.size(), 2)
	expect_equal(target.state_at(Vector2i(238, 2)), State.HIDDEN)
	expect_equal(target.uniform_state, State.HIDDEN)


func test_intersecting_rectangles_are_rejected_before_writing_either_plane() -> void:
	var data_format := EdgarFogDataFormat.new()
	data_format.compress = false
	var source := EdgarFogGrid.new(Vector2i(40, 20))
	source.reset(true)
	var regions: Array[Rect2i] = [Rect2i(3, 3, 8, 8), Rect2i(11, 7, 8, 8)]
	var valid := data_format.encode(source, regions)
	var copy := EdgarFogGrid.new(source.size)
	expect(data_format.apply(copy, valid))
	expect_equal(copy.state_at(Vector2i(12, 10)), State.VISIBLE)
	copy.reset()
	regions[1].position.x = 10
	expect_empty(data_format.encode(source, regions))
	var bad := valid.duplicate()
	# Move the second rectangle one column into the first.
	bad.encode_u16(EdgarFogDataFormat.HEADER + EdgarFogDataFormat.REGION_HEADER + 16, 10)
	expect_not(data_format.apply(copy, bad))
	expect_equal(copy.uniform_state, State.HIDDEN)


func test_a_sparse_commit_stops_notifying_old_regions_after_a_resize() -> void:
	var field := EdgarFogGrid.new(Vector2i(401, 21))
	var areas := []
	var resize := func(area):
		areas.append(area)
		if areas.size() == 1:
			field.resize(Vector2i(5, 5))
	field.changed.connect(resize)
	expect(field.set_cells({Vector2i(4, 0): State.VISIBLE, Vector2i(392, 2): State.VISIBLE}))
	field.changed.disconnect(resize)
	expect_equal(areas.size(), 2)
	expect_equal(field.size, Vector2i(5, 5))
	expect_equal(field.uniform_state, State.HIDDEN)


func test_region_order_and_overlap_match_a_cell_oracle() -> void:
	var random := RandomNumberGenerator.new()
	random.seed = 19371
	var source := EdgarFogGrid.new(Vector2i(67, 25))
	source.reset(true)
	var data_format := EdgarFogDataFormat.new()
	for trial in 80:
		var regions: Array[Rect2i] = []
		var cells := {}
		var overlaps := false
		for i in random.randi_range(3, 15):
			var area := Rect2i(random.randi_range(0, 60), random.randi_range(0, 18),
				random.randi_range(1, 7), random.randi_range(1, 7))
			regions.append(area)
			for y in range(area.position.y, area.end.y):
				for x in range(area.position.x, area.end.x):
					overlaps = overlaps or cells.has(Vector2i(x, y))
					cells[Vector2i(x, y)] = true
		data_format.compress = trial % 2 == 0
		var original := regions.duplicate()
		var data := data_format.encode(source, regions)
		expect_equal(data.is_empty(), overlaps, "case %d" % trial)
		expect_equal(regions, original)
		if not overlaps:
			var copy := EdgarFogGrid.new(source.size)
			expect(data_format.apply(copy, data))
			for cell: Vector2i in cells:
				expect_equal(copy.state_at(cell), State.VISIBLE)


func _sample(size := Vector2i(43, 29)) -> EdgarFogGrid:
	var field := EdgarFogGrid.new(size)
	field.paint_circle(Vector2i(8, 10), 7)
	field.paint_circle(size - Vector2i(8, 9), 6)
	field.begin_visibility_pass()
	field.paint_circle(size / 2, 6)
	return field


func _same(a: EdgarFogGrid, b: EdgarFogGrid) -> bool:
	var all := Rect2i(Vector2i.ZERO, a.size)
	return a.size == b.size and a.snapshot() == b.snapshot() and a.read_region(all, true) == b.read_region(all, true)


func test_non_aligned_partial_rows_preserve_neighbors() -> void:
	var field := _sample()
	for x in 8:
		for width in [1, 7, 8, 11, 19, 28]:
			var area := Rect2i(x, 3, width, 17)
			var explored := field.read_region(area)
			var visible := field.read_region(area, true)
			var copy := EdgarFogGrid.new(field.size)
			copy.reset(true)
			expect(copy.restore_region(area, explored, visible))
			for y in field.size.y:
				for col in field.size.x:
					var p := Vector2i(col, y)
					var expected := field.state_at(p) if area.has_point(p) else State.VISIBLE
					if copy.state_at(p) != expected:
						fail("Bit mismatch in %s at %s" % [area, p])
						return
			copy.begin_visibility_pass()
			expect_equal(copy.state_at(Vector2i(40, 1)), State.EXPLORED)
	expect_empty(field.read_region(Rect2i(-1, 1, 10, 4)))
	expect_empty(field.read_region(Rect2i(2147483647, 0, 2, 1)))
	expect_not(field.valid_region(Rect2i(2, 0, 2147483647, 1), PackedByteArray()))
	expect_not(field.restore_region(Rect2i(2, 1, 2, 2), PackedByteArray([1, 0, 0, 0]), PackedByteArray([3, 0, 0, 0])))


func test_data_format_save_choices_and_current_visibility_lifetime() -> void:
	var data_format := EdgarFogDataFormat.new()
	for dense in [false, true]:
		var source := _sample()
		if dense:
			source.reset(true)
			source.paint_circle(Vector2i(8, 3), 3, false)
			source.begin_visibility_pass()
			source.paint_circle(Vector2i(20, 19), 2)
		for visible in [true, false]:
			data_format.include_visibility = visible
			for compressed in [true, false]:
				data_format.compress = compressed
				var data := data_format.encode(source)
				var raw := 24 + source.snapshot().size() * (2 if visible else 1)
				expect(data.size() < raw if compressed else data.size() == raw)
				var copy := EdgarFogGrid.new(source.size)
				expect(data_format.apply(copy, data))
				expect_equal(copy.snapshot(), source.snapshot())
				if visible:
					expect(_same(source, copy))
				else:
					expect_equal(copy.state_at(Vector2i(21, 15)), State.EXPLORED)
				copy.begin_visibility_pass()
				var mask := copy.read_region(Rect2i(Vector2i.ZERO, copy.size), true)
				expect_equal(mask.count(0), mask.size())


func test_wrong_shape_and_truncated_or_corrupt_batch_cannot_partially_apply() -> void:
	var source := _sample()
	var copy := EdgarFogGrid.new(source.size)
	var data_format := EdgarFogDataFormat.new()
	data_format.compress = false
	var data := data_format.encode(source, [Rect2i(3, 3, 8, 8), Rect2i(20, 9, 11, 8)])
	expect_not(data_format.apply(EdgarFogGrid.new(Vector2i(29, 43)), data))
	for length in data.size():
		expect_not(data_format.apply(copy, data.slice(0, length)))
	var invalid := data.duplicate()
	invalid.encode_u16(40, 500)
	expect_not(data_format.apply(copy, invalid))
	invalid = data.duplicate()
	invalid[-1] = 255
	expect_not(data_format.apply(copy, invalid))
	expect_equal(copy.uniform_state, State.HIDDEN)
	expect(data_format.apply(copy, data))
	expect_equal(copy.state_at(Vector2i(6, 8)), State.EXPLORED)
	expect_equal(copy.state_at(Vector2i(21, 12)), State.VISIBLE)
	expect_equal(copy.state_at(Vector2i(35, 20)), State.HIDDEN)


func test_sparse_updates_are_absolute_bounded_and_atomic() -> void:
	var grid := EdgarFogGrid.new(Vector2i(16384, 5))
	var far := Vector2i(16383, 4)
	var middle := Vector2i(8190, 1)
	grid.paint_circle(far)
	grid.begin_visibility_pass()
	grid.paint_circle(middle)
	var cells: Array[Rect2i] = [Rect2i(far, Vector2i.ONE), Rect2i(0, 0, 1, 1), Rect2i(middle, Vector2i.ONE)]
	var data_format := EdgarFogDataFormat.new()
	var frame := data_format.encode(grid, cells)
	expect(frame.size() < 24)
	var copy := EdgarFogGrid.new(grid.size)
	copy.reset(true)
	var before := data_format.encode(copy)
	for length in frame.size():
		expect_not(data_format.apply(copy, frame.slice(0, length)))
	var bad_state := frame.duplicate()
	bad_state[EdgarFogDataFormat.HEADER] |= 3
	expect_not(data_format.apply(copy, bad_state))
	var bad_end := frame.duplicate()
	bad_end[-1] = 127
	expect_not(data_format.apply(copy, bad_end))
	var bad_count := frame.duplicate()
	bad_count.encode_u16(10, 2)
	expect_not(data_format.apply(copy, bad_count))
	expect_equal(before, data_format.encode(copy))
	expect(data_format.apply(copy, frame))
	expect_equal(copy.state_at(Vector2i.ZERO), State.HIDDEN)
	expect_equal(copy.state_at(middle), State.VISIBLE)
	expect_equal(copy.state_at(far), State.EXPLORED)
	expect_equal(copy.state_at(Vector2i.ONE), State.VISIBLE)
	data_format.include_visibility = false
	expect(data_format.apply(copy, data_format.encode(grid, cells)))
	expect_equal(copy.state_at(middle), State.EXPLORED)
	copy.begin_visibility_pass()
	expect_equal(copy.state_at(Vector2i.ZERO), State.HIDDEN)
	expect_equal(copy.state_at(far), State.EXPLORED)
	expect_empty(data_format.encode(grid, [cells[0], cells[0]]))


func test_one_read_only_notification_per_commit_can_drive_an_incremental_save() -> void:
	var field := EdgarFogGrid.new(Vector2i(400, 9))
	var copy := EdgarFogGrid.new(field.size)
	var data := EdgarFogDataFormat.new()
	var batches := []
	var cells := []
	var on_commit := func(areas: Array[Rect2i], generation: int):
		expect(areas.is_read_only())
		expect_equal(generation, field.reset_revision)
		expect_empty(cells)
		expect(data.apply(copy, data.encode(field, areas)))
		batches.append(areas)
	field.regions_changed.connect(on_commit)
	field.changed.connect(cells.append)
	field.batch_update(func(grid: EdgarFogGrid):
		grid.paint_circle(Vector2i(3, 4), 2)
		grid.paint_circle(Vector2i(395, 4), 2)
		grid.begin_visibility_pass()
		grid.paint_circle(Vector2i(395, 4), 1)
	)
	field.regions_changed.disconnect(on_commit)
	expect_equal(batches.size(), 1)
	expect_equal(cells.size(), 2)
	expect_equal(batches[0], cells)
	expect(_same(field, copy))
