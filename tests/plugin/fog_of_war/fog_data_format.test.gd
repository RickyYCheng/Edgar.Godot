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
