# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

extends VestTest

const State := EdgarFogGrid.State


func test_floating_brush_tracks_fractional_positions_at_arbitrary_resolution() -> void:
	var canvas := Rect2(-40, -15, 80, 30)
	var field := EdgarFogGrid.new(Vector2i(20, 15))
	var brush := EdgarFogBrush.new(field, canvas)
	expect_equal(brush.cell_at(canvas.position), Vector2i.ZERO)
	expect_equal(brush.cell_at(Vector2(39.99, 14.99)), Vector2i(19, 14))
	expect_not(field.contains(brush.cell_at(canvas.end)))
	brush.coverage = EdgarFogBrush.Coverage.CENTER
	var start := Vector2(-5.75, -1.5)
	var finish := Vector2(18.25, 8.625)
	var radius := 4.1
	brush.paint_stroke(start, finish, radius)
	for y in field.size.y:
		for x in field.size.x:
			var p := canvas.position + Vector2(x * 4 + 2, y * 2 + 1)
			var d := Geometry2D.get_closest_point_to_segment(p, start, finish).distance_to(p)
			expect_equal(brush.state_at(p), State.VISIBLE if d <= radius else State.HIDDEN)
	var saved := field.snapshot()
	field.reset()
	brush.paint_stroke(finish, start, radius)
	expect_equal(field.snapshot(), saved)
	brush.paint_stroke(start, finish, radius, State.HIDDEN)
	expect_equal(field.snapshot().count(0), saved.size())
	brush.paint_circle(Vector2(-6.6, 0), 1.5)
	expect_equal(brush.state_at(Vector2(-6, 0)), State.VISIBLE)
	expect_equal(brush.state_at(Vector2(-2, 0)), State.HIDDEN)
	brush.paint_circle(Vector2(-4.1, 0), 1.5)
	expect_equal(brush.state_at(Vector2(-2, 0)), State.HIDDEN)
	brush.paint_circle(Vector2(-3.4, 0), 1.5)
	expect_equal(brush.state_at(Vector2(-2, 0)), State.VISIBLE)


func test_thin_strokes_cross_many_samples_without_tunneling_or_revealing_off_map() -> void:
	var field := EdgarFogGrid.new(Vector2i(65, 37))
	var brush := EdgarFogBrush.new(field)
	var notifications := []
	field.changed.connect(func(rect): notifications.append(rect))
	brush.paint_circle(Vector2(-10, 13), 4)
	brush.paint_stroke(Vector2(1, 7), Vector2.INF, 3)
	brush.paint_circle(Vector2(20, 3), -0.5)
	brush.paint_circle(Vector2(NAN, 8), 3)
	brush.paint_circle(Vector2.ZERO, INF)
	expect_empty(notifications)
	brush.paint_stroke(Vector2(-1000, 18.2), Vector2(1000, 18.2), 0.1)
	expect_equal(notifications, [Rect2i(0, 18, 65, 1)])
	for x in field.size.x:
		expect_equal(field.state_at(Vector2i(x, 18)), State.VISIBLE)
		expect_equal(field.state_at(Vector2i(x, 19)), State.HIDDEN)
	brush.paint_stroke(Vector2(32.25, 50), Vector2(32.25, -50), 0.2, State.EXPLORED)
	expect_equal(field.state_at(Vector2i(32, 18)), State.VISIBLE)
	expect_equal(field.state_at(Vector2i(32, 1)), State.EXPLORED)
	field.begin_visibility_pass()
	expect_equal(field.state_at(Vector2i(32, 18)), State.EXPLORED)
	brush.paint_circle(Vector2(64.5, 36.2), 0)
	expect_equal(field.state_at(Vector2i(64, 36)), State.VISIBLE)


func test_paint_rows_clips_odd_width_and_batch_edits_are_atomic() -> void:
	var field := EdgarFogGrid.new(Vector2i(11, 5))
	var changes := []
	field.changed.connect(func(area): changes.append(area))
	field.paint_rows(-1, [0, 11, -8, 4, 9, 112, 7, 2])
	field.paint_rows(1, [3, 9, 11])
	expect_equal(changes, [Rect2i(0, 0, 11, 2)])
	expect_equal(field.state_at(Vector2i(3, 0)), State.VISIBLE)
	expect_equal(field.state_at(Vector2i(4, 0)), State.HIDDEN)
	expect_equal(field.state_at(Vector2i(8, 1)), State.HIDDEN)
	expect_equal(field.state_at(Vector2i(10, 1)), State.VISIBLE)
	expect_equal(field.state_at(Vector2i(0, 2)), State.HIDDEN)
	var brush := EdgarFogBrush.new(field, Rect2(-10, -10, 22, 10))
	brush.paint_polygon([Vector2(-10, -10), Vector2(-10, -5), Vector2(1, -5), Vector2(1, -10)], false)
	expect_equal(field.state_at(Vector2i.ZERO), State.HIDDEN)
	expect_equal(field.state_at(Vector2i(9, 1)), State.VISIBLE)


func test_radius_observer_sweeps_memory_only_and_breaks_on_teleport() -> void:
	var view := EdgarFogOfWar2D.new()
	view.centered = false
	view.tile_size = 4
	view.width = 320
	view.height = 100
	view.offset = Vector2(7, -41)
	view.position = Vector2(-120, 6)
	view.scale = Vector2(2, 3)
	view.rotation = 0.6
	var disk := EdgarFogRadiusConfig2D.new()
	disk.brush_radius = 5.25
	disk.sweep_limit = 70
	view.reveal_config = disk
	var eye := Node2D.new()
	view.add_child(eye)
	view.observer = eye
	Vest.get_tree().root.add_child(view)
	var start := view.offset + Vector2(16.8, 20.5)
	eye.position = start
	view._process(0)
	eye.position.x += 63.5
	view._process(0)
	var brush := view.brush
	expect_equal(brush.state_at(start), State.EXPLORED)
	expect_equal(brush.state_at(start + Vector2(40, 0)), State.EXPLORED)
	expect_equal(brush.state_at(eye.position), State.VISIBLE)
	eye.position.x += 180.7
	view._process(0)
	expect_equal(brush.state_at(start + Vector2(140, 0)), State.HIDDEN)
	expect_equal(brush.state_at(eye.position), State.VISIBLE)
	view.dim_explored = false
	eye.position.y += 50.25
	view._process(0)
	eye.position.y -= 50.25
	view._process(0)
	expect_equal(brush.state_at(eye.position + Vector2(0, 25)), State.VISIBLE)
	view.refog_all()
	view._process(0)
	expect_equal(brush.state_at(eye.position), State.VISIBLE)
	expect_equal(brush.state_at(start), State.HIDDEN)
	view.field = EdgarFogGrid.new(Vector2i(80, 25))
	expect_not_equal(view.brush, brush)
	view.free()


func test_cell_options_and_repeated_assignments_do_not_break_a_radius_stroke() -> void:
	var view := EdgarFogOfWar2D.new()
	view.centered = false
	view.tile_size = 10
	view.width = 200
	view.height = 10
	var sight := view.reveal_config as EdgarFogCellSightConfig2D
	var disk := EdgarFogRadiusConfig2D.new()
	disk.brush_radius = 1.0
	view.reveal_config = disk
	var walls := TileMapLayer.new()
	var eye := Node2D.new()
	view.add_child(walls)
	view.add_child(eye)
	view.blocker_layer = walls
	view.observer = eye
	eye.position = Vector2(5, 5)
	Vest.get_tree().root.add_child(view)
	view._process(0)
	for change in [
		func(): walls.changed.emit(),
		func(): view.blocker_property = &"wall",
		func(): sight.vision_radius = 2,
		func(): view.blocker_layer = null,
		func(): view.reveal_config = disk,
		func(): view.observer = eye,
		func(): disk.brush_radius = 1.0,
		func(): view.dim_explored = true,
	]:
		change.call()
		eye.position.x += 20
		view._process(0)
		expect_equal(view.brush.state_at(eye.position - Vector2(10, 0)), State.EXPLORED)
		expect_equal(view.brush.state_at(eye.position), State.VISIBLE)
	view.free()


func test_continuous_trail_replays_over_fragmented_updates_and_save_restore() -> void:
	var field := EdgarFogGrid.new(Vector2i(243, 85))
	var brush := EdgarFogBrush.new(field, Rect2(-1920, -600, 3840, 1200))
	var peer := EdgarFogGrid.new(field.size)
	var sender := EdgarFogSync.new()
	var reader := EdgarFogSync.new()
	sender.max_packet_bytes = 64
	sender.bind_field(field, 65)
	reader.bind_field(peer, 65, false)
	sender.packet_ready.connect(reader.receive_packet)
	brush.paint_stroke(Vector2(-1800, -350), Vector2(620, 212), 115.75)
	expect(sender.flush() > 64)
	for i in 8:
		field.begin_visibility_pass()
		brush.paint_circle(Vector2(620 + 33.5 * i, 212 + 16.2 * i), 180.25)
		brush.paint_circle(Vector2(-400, 282 - 42.75 * i), 200.5)
		expect(sender.flush() > 0)
		expect_equal(peer.snapshot(), field.snapshot())
		var all := Rect2i(Vector2i.ZERO, field.size)
		expect_equal(field.read_region(all, true), peer.read_region(all, true))
	var saved := field.snapshot()
	field.reset()
	expect(field.restore(saved, false))
	expect_equal(brush.state_at(Vector2(-1800, -350)), State.EXPLORED)
	sender.free()
	reader.free()
