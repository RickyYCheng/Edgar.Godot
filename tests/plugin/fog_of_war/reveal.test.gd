# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

extends VestTest

const State := EdgarFogGrid.State
const BeamConfig := preload("res://tests/kernel_contract/editor/beam_config_2d.gd")


func _view() -> EdgarFogOfWar2D:
	var view := EdgarFogOfWar2D.new()
	view.tile_size = 10
	view.width = 160
	view.height = 10
	view.centered = false
	var eye := Node2D.new()
	eye.position = Vector2(5, 5)
	view.add_child(eye)
	eye.owner = view
	view.observer = eye
	return view


func test_default_sight_is_ready_and_independent_without_an_assigned_preset() -> void:
	var first := _view()
	var second := _view()
	var sight := first.reveal_config as EdgarFogCellSightConfig2D
	expect(sight != null)
	expect_not_equal(first.reveal_config, second.reveal_config)
	Vest.get_tree().root.add_child(first)
	Vest.get_tree().root.add_child(second)
	first._process(0)
	expect_equal(first.field.state_at(Vector2i.RIGHT), State.VISIBLE)
	sight.vision_radius = 0
	first._process(0)
	second._process(0)
	expect_equal(first.field.state_at(Vector2i.RIGHT), State.EXPLORED)
	expect_equal(second.field.state_at(Vector2i.RIGHT), State.VISIBLE)
	first.free()
	second.free()


func test_scene_instances_share_a_preset_without_sharing_strokes() -> void:
	var disk := EdgarFogRadiusConfig2D.new()
	disk.brush_radius = 1.0
	var source := _view()
	source.reveal_config = disk
	var scene := PackedScene.new()
	expect_equal(scene.pack(source), OK)
	source.free()
	var left := scene.instantiate() as EdgarFogOfWar2D
	var right := scene.instantiate() as EdgarFogOfWar2D
	expect_equal(left.reveal_config, disk)
	expect_equal(right.reveal_config, disk)
	right.observer.position.x = 145
	Vest.get_tree().root.add_child(left)
	Vest.get_tree().root.add_child(right)
	left._process(0)
	right._process(0)
	left.observer.position.x += 40
	right.observer.position.x -= 40
	left._process(0)
	right._process(0)
	expect_equal(left.field.state_at(Vector2i(2, 0)), State.EXPLORED)
	expect_equal(right.field.state_at(Vector2i(12, 0)), State.EXPLORED)
	for view in [left, right]:
		expect_equal(view.field.state_at(Vector2i(7, 0)), State.HIDDEN)
	disk.brush_radius = 13.0
	left._process(0)
	right._process(0)
	expect_equal(left.field.state_at(Vector2i(5, 0)), State.VISIBLE)
	expect_equal(right.field.state_at(Vector2i(9, 0)), State.VISIBLE)
	left.reveal_config = null
	expect_not(left.is_processing())
	expect_equal(left.field.state_at(Vector2i(4, 0)), State.EXPLORED)
	expect_equal(right.field.state_at(Vector2i(10, 0)), State.VISIBLE)
	left.observer.position.x = 125
	left.reveal_config = disk
	expect(left.is_processing())
	left._process(0)
	expect_equal(left.field.state_at(Vector2i(7, 0)), State.HIDDEN)
	expect_equal(left.field.state_at(Vector2i(12, 0)), State.VISIBLE)
	left.free()
	right.free()


func test_config_connections_stop_outside_the_tree_and_resume_with_fresh_settings() -> void:
	var view := _view()
	var sight := view.reveal_config as EdgarFogCellSightConfig2D
	var root := Vest.get_tree().root
	root.add_child(view)
	view._process(0.0)
	expect_equal(view.field.state_at(Vector2i.RIGHT), State.VISIBLE)
	root.remove_child(view)
	expect_not(sight.changed.is_connected(view._reveal_changed))
	sight.vision_radius = 0
	root.add_child(view)
	view._process(0.0)
	expect_equal(view.field.state_at(Vector2i.RIGHT), State.EXPLORED)
	sight.vision_radius = 1
	view._process(0.0)
	expect_equal(view.field.state_at(Vector2i.RIGHT), State.VISIBLE)
	view.reveal_config = EdgarFogRadiusConfig2D.new()
	expect_not(sight.changed.is_connected(view._reveal_changed))
	view.free()


func test_a_custom_rule_sees_local_facing_and_changes_while_stationary() -> void:
	var config := BeamConfig.new()
	var view := _view()
	view.position = Vector2(51, 8)
	view.rotation = 0.4
	view.scale = Vector2(1.25, 0.75)
	view.reveal_config = config
	view.observer.position.x = 65
	Vest.get_tree().root.add_child(view)
	view._process(0.0)
	expect_equal(view.field.state_at(Vector2i(8, 0)), State.VISIBLE)
	view.observer.rotation = PI
	view._process(0.0)
	expect_equal(view.field.state_at(Vector2i(8, 0)), State.EXPLORED)
	expect_equal(view.field.state_at(Vector2i(4, 0)), State.VISIBLE)
	config.reach = 4
	view._process(0.0)
	expect_equal(view.field.state_at(Vector2i(2, 0)), State.VISIBLE)
	view.blocker_query = func(cell: Vector2i): return cell.x == 5
	view._process(0.0)
	expect_equal(view.field.state_at(Vector2i(5, 0)), State.VISIBLE)
	expect_equal(view.field.state_at(Vector2i(4, 0)), State.EXPLORED)
	view.free()


func test_offscreen_observers_add_to_a_single_pass_and_only_sample_their_own_walls() -> void:
	var field := EdgarFogGrid.new(Vector2i(16, 1))
	var brush := EdgarFogBrush.new(field, Rect2(0, 0, 160, 10))
	var sight := EdgarFogCellSightConfig2D.new()
	sight.vision_radius = 3
	var a := sight.create_reveal()
	var b := sight.create_reveal()
	var wall := [Vector2i(3, 0)]
	a.blocker_query = func(cell: Vector2i): return cell in wall
	b.blocker_query = a.blocker_query
	a.transform.origin = Vector2(15, 5)
	b.transform.origin = Vector2(125, 5)
	field.begin_visibility_pass()
	for rule in [a, b]:
		rule.cell = brush.cell_at(rule.transform.origin)
		rule.paint(brush)
	expect_equal(field.state_at(Vector2i(3, 0)), State.VISIBLE)
	expect_equal(field.state_at(Vector2i(4, 0)), State.HIDDEN)
	expect_equal(field.state_at(Vector2i(12, 0)), State.VISIBLE)
	wall.clear()
	expect(a.needs_update(sight.blocker_refresh_interval))
	expect_not(b.needs_update(sight.blocker_refresh_interval))
	a.paint(brush)
	expect_equal(field.state_at(Vector2i(4, 0)), State.VISIBLE)
	expect_equal(field.state_at(Vector2i(12, 0)), State.VISIBLE)
