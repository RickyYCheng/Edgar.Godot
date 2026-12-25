# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT


extends VestTest

const State := EdgarFogGrid.State


func test_every_region_is_visible_to_the_first_listener_and_replay_is_quiet() -> void:
	var codec := EdgarFogCodec.new()
	var source := EdgarFogGrid.new(Vector2i(277, 29))
	var target := EdgarFogGrid.new(source.size)
	var left := Vector2i(10, 3)
	var right := Vector2i(269, 17)
	source.paint_circle(left)
	source.paint_circle(right)
	var packet := codec.encode(source, [Rect2i(7, 1, 5, 7), Rect2i(266, 13, 9, 12)])
	var states := []
	var observe := func(_area): states.append([target.state_at(left), target.state_at(right)])
	target.changed.connect(observe)
	expect(codec.apply(target, packet))
	expect_equal(states, [[State.VISIBLE, State.VISIBLE], [State.VISIBLE, State.VISIBLE]])
	states.clear()
	expect(codec.apply(target, packet))
	target.changed.disconnect(observe)
	expect_empty(states)


func test_reset_in_a_listener_supersedes_the_entire_restore() -> void:
	var codec := EdgarFogCodec.new()
	var source := EdgarFogGrid.new(Vector2i(300, 11))
	source.reset(true)
	var target := EdgarFogGrid.new(source.size)
	var events := []
	var reset := func(area):
		events.append(area)
		if events.size() == 1:
			target.reset()
	target.changed.connect(reset)
	expect(codec.apply(target, codec.encode(source, [Rect2i(0, 0, 10, 8), Rect2i(234, 1, 9, 8)])))
	target.changed.disconnect(reset)
	expect_equal(events.size(), 2)
	expect_equal(target.state_at(Vector2i(238, 2)), State.HIDDEN)
	expect_equal(target.uniform_state, State.HIDDEN)


func test_intersecting_rectangles_are_rejected_before_writing_either_plane() -> void:
	var codec := EdgarFogCodec.new()
	codec.compress = false
	var source := EdgarFogGrid.new(Vector2i(40, 20))
	source.reset(true)
	var regions: Array[Rect2i] = [Rect2i(3, 3, 8, 8), Rect2i(11, 7, 8, 8)]
	var valid := codec.encode(source, regions)
	var copy := EdgarFogGrid.new(source.size)
	expect(codec.apply(copy, valid))
	expect_equal(copy.state_at(Vector2i(12, 10)), State.VISIBLE)
	copy.reset()
	regions[1].position.x = 10
	expect_empty(codec.encode(source, regions))
	var bad := valid.duplicate()
	# Move the second rectangle one column into the first.
	bad.encode_u16(EdgarFogCodec.HEADER + EdgarFogCodec.REGION_HEADER + 16, 10)
	expect_not(codec.apply(copy, bad))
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
	var codec := EdgarFogCodec.new()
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
		codec.compress = trial % 2 == 0
		var original := regions.duplicate()
		var data := codec.encode(source, regions)
		expect_equal(data.is_empty(), overlaps, "case %d" % trial)
		expect_equal(regions, original)
		if not overlaps:
			var copy := EdgarFogGrid.new(source.size)
			expect(codec.apply(copy, data))
			for cell: Vector2i in cells:
				expect_equal(copy.state_at(cell), State.VISIBLE)
