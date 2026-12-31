# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

extends VestTest

const State := EdgarFogGrid.State
const BeamConfig := preload("res://tests/kernel_contract/editor/beam_config_2d.gd")


class SwitchingConfig extends EdgarFogCellSightConfig2D:
	var during_creation: Callable
	var during_paint: Callable

	func create_reveal() -> EdgarFogReveal2D:
		if during_creation.is_valid():
			during_creation.call()
		if during_paint.is_valid():
			return SwitchingRule.new(during_paint)
		return super.create_reveal()


class SwitchingRule extends EdgarFogReveal2D:
	var _after_stroke: Callable

	func _init(after_stroke: Callable) -> void:
		_after_stroke = after_stroke

	func paint(brush: EdgarFogBrush) -> void:
		brush.field.paint_circle(cell)
		_after_stroke.call()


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
	expect_not(sight.changed.has_connections())
	sight.vision_radius = 0
	root.add_child(view)
	view._process(0.0)
	expect_equal(view.field.state_at(Vector2i.RIGHT), State.EXPLORED)
	sight.vision_radius = 1
	view._process(0.0)
	expect_equal(view.field.state_at(Vector2i.RIGHT), State.VISIBLE)
	view.reveal_config = EdgarFogRadiusConfig2D.new()
	expect_not(sight.changed.has_connections())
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


func test_a_previous_config_notification_cannot_restart_the_new_stroke() -> void:
	var view := _view()
	var old := EdgarFogCellSightConfig2D.new()
	var disk := EdgarFogRadiusConfig2D.new()
	disk.brush_radius = 1
	old.changed.connect(func():
		view.reveal_config = disk
		view.refresh_observer()
	, CONNECT_ONE_SHOT)
	view.reveal_config = old
	Vest.get_tree().root.add_child(view)
	old.vision_radius = 0
	view.observer.position.x += 60
	view._process(0)
	expect_equal(view.field.state_at(Vector2i(3, 0)), State.EXPLORED)
	expect_not(old.changed.has_connections())
	view.free()
	expect_not(disk.changed.has_connections())


func test_config_replaced_inside_a_factory_cannot_publish_its_old_rule() -> void:
	var view := _view()
	var previous := SwitchingConfig.new()
	var current := EdgarFogCellSightConfig2D.new()
	current.vision_radius = 0
	previous.during_creation = func():
		view.reveal_config = current
		view.refresh_observer()
	view.reveal_config = previous
	Vest.get_tree().root.add_child(view)
	view.refresh_observer()
	expect_equal(view.field.state_at(Vector2i.ZERO), State.VISIBLE)
	expect_equal(view.field.state_at(Vector2i.RIGHT), State.HIDDEN)
	view.observer.position.x += 10
	view._process(0)
	expect_equal(view.field.state_at(Vector2i.RIGHT), State.VISIBLE)
	expect_equal(view.field.state_at(Vector2i(2, 0)), State.HIDDEN)
	view.free()


func test_replacing_the_grid_during_a_stroke_does_not_claim_the_next_grids_sight() -> void:
	var view := _view()
	var previous := SwitchingConfig.new()
	var current := EdgarFogGrid.new(view.field.size)
	var manual := Vector2i(8, 0)
	current.paint_circle(manual)
	previous.during_paint = func(): view.field = current
	view.reveal_config = previous
	Vest.get_tree().root.add_child(view)
	view.refresh_observer()
	view.observer = null
	expect_equal(view.field, current)
	expect_equal(current.state_at(manual), State.VISIBLE)
	view.free()


func test_retiring_sight_cannot_reconnect_a_view_during_tree_exit() -> void:
	var root := Vest.get_tree().root
	var view := _view()
	var config := EdgarFogCellSightConfig2D.new()
	var layer := TileMapLayer.new()
	root.add_child(view)
	view.refresh_observer()
	view.field.changed.connect(func(_cells): view.reveal_config = config, CONNECT_ONE_SHOT)
	view.tree_exiting.connect(func(): view.blocker_layer = layer, CONNECT_ONE_SHOT)
	root.remove_child(view)
	expect_equal(view.reveal_config, config)
	expect_equal(view.blocker_layer, layer)
	expect_not(config.changed.has_connections())
	expect_not(layer.changed.has_connections())
	expect_not(view.is_processing())
	root.add_child(view)
	expect_equal(config.changed.get_connections().size(), 1)
	expect_equal(layer.changed.get_connections().size(), 1)
	view.free()
	layer.free()
