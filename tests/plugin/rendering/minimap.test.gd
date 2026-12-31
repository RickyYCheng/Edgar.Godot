# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

extends VestTest


func _renderer() -> EdgarRenderer2D:
	var renderer := EdgarRenderer2D.new()
	renderer.layout = {"rooms": [{
		"room": "Entry", "position": Vector2i(3, 3), "edgar_layer": 1,
		"outline": [Vector2i.ZERO, Vector2i(8, 0), Vector2i(8, 4), Vector2i(0, 4)],
	}]}
	return renderer


func test_projection_is_independent_of_assignment_order_before_ready() -> void:
	var renderer := _renderer()
	for size_first in [true, false]:
		var map := EdgarMinimap2D.new()
		if size_first:
			map.size = Vector2(240, 120)
		map.renderer = renderer
		map.size = Vector2(240, 120)
		expect_equal(map.project(Vector2(7, 5)), Vector2(120, 60))
		expect(map.unproject(Vector2(120, 60)).is_equal_approx(Vector2(7, 5)))
		map.size = Vector2(160, 90)
		expect_equal(map.project(Vector2(7, 5)), Vector2(80, 45))
		map.free()
	renderer.free()


func test_returning_to_the_tree_refits_the_current_size_and_tracks_resizes_once() -> void:
	var renderer := _renderer()
	var map := EdgarMinimap2D.new()
	map.size = Vector2(240, 120)
	map.renderer = renderer
	var root := Vest.get_tree().root
	root.add_child(map)
	var center := Vector2(7, 5)
	for reset in [false, true]:
		root.remove_child(map)
		map.size += Vector2(40, 20)
		if reset:
			map.request_ready()
		root.add_child(map)
		expect_equal(map.project(center), map.size * 0.5)
	var notifications := []
	map.projection_changed.connect(func(): notifications.append(true))
	map.size = Vector2(320, 180)
	expect_equal(notifications.size(), 1)
	expect_equal(map.project(center), map.size * 0.5)
	map.free()
	renderer.free()


func test_reusing_the_example_map_keeps_its_fog_overlay_aligned() -> void:
	var renderer := _renderer()
	var map := preload("res://examples/shared/dungeon/plan.tscn").instantiate()
	var veil := EdgarFogOfWar2D.new()
	veil.name = "Veil"
	map.add_child(veil)
	map.renderer = renderer
	var root := Vest.get_tree().root
	root.add_child(map)
	var origin := Vector2i(3, 3)
	map.bind_sight(EdgarFogGrid.new(Vector2i(8, 4)), origin)
	var before := veil.position
	root.remove_child(map)
	map.size *= 1.5
	map.request_ready()
	root.add_child(map)
	expect_not_equal(veil.position, before)
	expect_equal(veil.position, map.project(origin))
	map.free()
	renderer.free()


func test_manual_marker_survives_entering_the_tree_without_a_tracking_pair() -> void:
	var map := EdgarMinimap2D.new()
	var layer := TileMapLayer.new()
	layer.tile_set = TileSet.new()
	map.add_child(layer)
	map.source_layer = layer
	map.marker = Vector2(4, 1)
	Vest.get_tree().root.add_child(map)
	expect_equal(map.marker, Vector2(4, 1))
	expect_not(map.is_processing())
	var player := Node2D.new()
	map.add_child(player)
	map.target = player
	player.position = Vector2(40, 8)
	for frame in 2:
		await Vest.get_tree().process_frame
	expect_equal(map.marker, Vector2(2.5, 0.5))
	player.free()
	for frame in 2:
		await Vest.get_tree().process_frame
	expect_equal(map.marker, Vector2.INF)
	expect_not(map.is_processing())
	map.marker = Vector2(2, 1)
	map.source_layer = null
	expect_equal(map.marker, Vector2(2, 1))
	map.free()


func test_projection_changes_ignore_repeated_and_non_finite_settings() -> void:
	var renderer := _renderer()
	var map := EdgarMinimap2D.new()
	map.size = Vector2(240, 120)
	map.renderer = renderer
	var notifications := []
	map.projection_changed.connect(func(): notifications.append(true))
	map.zoom = 2.0
	map.pan = Vector2(3, -1)
	map.padding = 7.0
	var expected := map.project(Vector2(2, 1))
	map.zoom = 2.0
	map.pan = Vector2(3, -1)
	map.padding = 7.0
	map.zoom = NAN
	map.pan = Vector2(INF, 0)
	map.padding = NAN
	expect_equal(notifications.size(), 3)
	expect_equal(map.project(Vector2(2, 1)), expected)
	expect(map.unproject(expected).is_equal_approx(Vector2(2, 1)))
	map.free()
	renderer.free()


func test_refresh_exclusions_and_unbinding_release_the_previous_projection() -> void:
	var renderer := _renderer()
	var map := EdgarMinimap2D.new()
	map.size = Vector2(160, 90)
	map.renderer = renderer
	var center := Vector2(7, 5)
	expect_equal(map.project(center), map.size * 0.5)
	map.excluded_layers = [1]
	expect_equal(map.project(center), center)
	map.excluded_layers = []
	renderer.layout.rooms[0].position += Vector2i(10, 3)
	map.refresh()
	expect_equal(map.project(center + Vector2(10, 3)), map.size * 0.5)
	map.renderer = null
	renderer.layout_generated.emit(renderer.layout)
	expect_equal(map.project(center), center)
	map.free()
	renderer.free()


func test_incomplete_room_or_door_does_not_break_the_other_rooms() -> void:
	var renderer := _renderer()
	var map := EdgarMinimap2D.new()
	map.size = Vector2(240, 120)
	map.renderer = renderer
	renderer.layout.rooms.insert(0, {"position": Vector2i(500, 0)})
	renderer.layout.rooms[1].doors = [{"door_line": {"from": Vector2i.ZERO}}]
	map.refresh()
	expect_equal(map.project(Vector2(7, 5)), Vector2(120, 60))
	renderer.layout = {"rooms": null}
	map.refresh()
	expect_equal(map.project(Vector2(7, 5)), Vector2(7, 5))
	map.free()
	renderer.free()


func test_marker_hides_while_the_tracked_layer_transform_is_singular() -> void:
	var map := EdgarMinimap2D.new()
	var layer := TileMapLayer.new()
	var player := Node2D.new()
	layer.tile_set = TileSet.new()
	map.add_child(layer)
	map.add_child(player)
	map.target = player
	map.source_layer = layer
	Vest.get_tree().root.add_child(map)
	player.position = Vector2(16, 32)
	layer.transform = Transform2D(Vector2.ZERO, Vector2.DOWN, Vector2.ZERO)
	for frame in 2:
		await Vest.get_tree().process_frame
	expect_equal(map.marker, Vector2.INF)
	layer.transform = Transform2D.IDENTITY
	for frame in 2:
		await Vest.get_tree().process_frame
	expect_equal(map.marker, Vector2(1, 2))
	map.free()


func test_map_listens_only_while_mounted_and_refits_after_a_layout_changed_off_tree() -> void:
	var root := Vest.get_tree().root
	var renderer := _renderer()
	var map := EdgarMinimap2D.new()
	map.renderer = renderer
	map.size = Vector2(160, 90)
	for iteration in 3:
		root.add_child(map)
		expect(renderer.layout_generated.is_connected(map._layout_generated.bind(map._layout_binding.revision)))
		expect_equal(map.project(Vector2(7 + iteration, 5)), map.size * 0.5)
		root.remove_child(map)
		expect_not(renderer.layout_generated.has_connections())
		renderer.layout.rooms[0].position += Vector2i.RIGHT
		renderer.layout_generated.emit(renderer.layout)
	map.free()
	renderer.free()


func test_an_earlier_layout_listener_can_replace_the_minimap_source() -> void:
	var previous := _renderer()
	var current := _renderer()
	current.layout.rooms[0].position += Vector2i(12, 0)
	var map := EdgarMinimap2D.new()
	previous.layout_generated.connect(func(_layout): map.renderer = current, CONNECT_ONE_SHOT)
	map.renderer = previous
	map.size = Vector2(160, 90)
	Vest.get_tree().root.add_child(map)
	previous.layout_generated.emit(previous.layout)
	expect_equal(map.project(Vector2(19, 5)), map.size * 0.5)
	expect_not(previous.layout_generated.has_connections())
	map.free()
	expect_not(current.layout_generated.has_connections())
	previous.free()
	current.free()


func test_a_renderer_selected_while_exiting_is_watched_only_on_return() -> void:
	var root := Vest.get_tree().root
	var map := EdgarMinimap2D.new()
	var renderer := _renderer()
	root.add_child(map)
	map.tree_exiting.connect(func(): map.renderer = renderer, CONNECT_ONE_SHOT)
	root.remove_child(map)
	expect_not(renderer.layout_generated.has_connections())
	root.add_child(map)
	expect_equal(renderer.layout_generated.get_connections().size(), 1)
	map.free()
	renderer.free()


class _GameMap extends EdgarMinimap2D:
	func _enter_tree() -> void: pass
	func _ready() -> void: pass
	func _exit_tree() -> void: pass
	func _notification(_what: int) -> void: pass


func test_game_callbacks_cannot_skip_map_binding_and_resize() -> void:
	var root := Vest.get_tree().root
	var map := _GameMap.new()
	var host := _renderer()
	map.renderer = host
	for cycle in 3:
		root.add_child(map)
		expect_not(map.is_processing())
		expect_equal(host.layout_generated.get_connections().size(), 1)
		map.size = Vector2(180 + cycle * 10, 100)
		expect_equal(map.project(Vector2(7, 5)), map.size * 0.5)
		root.remove_child(map)
		expect_not(host.layout_generated.has_connections())
	map.free()
	host.free()
