# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

extends VestTest

const Chunk := preload("res://addons/edgar.godot/rendering/2d/edgar_loadable_renderer_2d.gd")


func _scene(paths: Variant = null) -> PackedScene:
	var root := Node2D.new()
	var group := Node2D.new()
	group.name = "Rooms"
	root.add_child(group)
	group.owner = root
	var layer := TileMapLayer.new()
	layer.name = "Floor"
	group.add_child(layer)
	layer.owner = root
	if paths != null:
		root.set_meta("tile_map_layers", paths)
	var scene := PackedScene.new()
	expect_equal(scene.pack(root), OK)
	root.free()
	return scene


func test_same_frame_reload_rename_and_name_collision() -> void:
	var host := EdgarLoadableRenderer2D.new()
	var permanent := TileMapLayer.new()
	permanent.name = host.payload_name
	host.add_child(permanent)
	host.tile_map_layers = [permanent]
	host.payload_scene = _scene()
	Vest.get_tree().root.add_child(host)
	var events := []
	host.content_loaded.connect(func(node): events.append("in"))
	host.content_unloaded.connect(func(): events.append("out"))
	for i in 4:
		expect(host.load_content())
		expect(host.load_content())
		expect_equal(host.tile_map_layers.size(), 2)
		host.payload.name = "Renamed"
		host.unload_content()
		host.unload_content()
		expect_equal(host.tile_map_layers, [permanent])
		expect_equal(host.get_child_count(), 1)
	expect_equal(events.size(), 8)
	host.free()


func test_unloading_the_payload_from_a_room_callback_stops_the_current_paint() -> void:
	var host := Chunk.new()
	host.level = preload("res://examples/scene_rooms/mine.edgar-graph")
	host.payload_scene = _scene()
	Vest.get_tree().root.add_child(host)
	var events := []
	host.room_rendered.connect(func(_layer, _room, _placement):
		events.append("first room")
		host.unload_content()
	, CONNECT_ONE_SHOT)
	host.content_unloaded.connect(func(): events.append("unloaded"))
	host.render_failed.connect(func(_reason): events.append("interrupted"))
	host.post_process.connect(func(_renderer, _layer, _name): events.append("post"))
	host.render_completed.connect(func(): events.append("complete"))
	expect_not(host.generate_and_render())
	expect_equal(events, ["first room", "unloaded", "interrupted"])
	expect_not(host.is_loaded())
	expect(host.render())
	expect_equal(events.slice(3), ["post", "complete"])
	expect(host.is_loaded())
	host.free()


func test_unloading_saves_live_payload_once_before_detach_and_can_restore_it() -> void:
	var chunk := Chunk.new()
	chunk.payload_scene = _scene()
	Vest.get_tree().root.add_child(chunk)
	var saved := []
	var releases := []
	chunk.content_unloading.connect(func(root):
		expect_equal(root, chunk.payload)
		expect_equal(root.get_parent(), chunk)
		expect_equal(chunk.tile_map_layers, [root.get_node("Rooms/Floor")])
		saved.append(root.position)
		chunk.unload_content()
		expect_not(chunk.load_content())
	)
	chunk.content_unloaded.connect(func():
		expect_equal(chunk.payload, null)
		expect_empty(chunk.tile_map_layers)
		releases.append(true)
	)
	chunk.content_loaded.connect(func(root):
		if not saved.is_empty():
			root.position = saved.back()
	)
	expect(chunk.load_content())
	chunk.payload.position = Vector2(7, 9)
	chunk.unload_delay = 1.0
	chunk.unload_clock = Chunk.UnloadClock.MANUAL
	chunk.refresh_for_positions([])
	chunk.advance_unload(0.8)
	expect_empty(saved)
	chunk.advance_unload(0.2)
	expect_equal(saved, [Vector2(7, 9)])
	expect(chunk.load_content())
	expect_equal(chunk.payload.position, Vector2(7, 9))
	chunk.payload_scene = _scene()
	expect_equal(saved.size(), 2)
	expect(chunk.load_content())
	chunk.payload.free()
	expect_equal(saved.size(), 2)
	expect_equal(releases.size(), 3)
	chunk.free()


func test_unloading_listener_can_take_ownership_of_the_live_instance() -> void:
	var chunk := Chunk.new()
	chunk.payload_scene = _scene()
	Vest.get_tree().root.add_child(chunk)
	expect(chunk.load_content())
	var instance := chunk.payload
	chunk.content_unloading.connect(chunk.remove_child, CONNECT_ONE_SHOT)
	chunk.unload_content()
	expect_not(instance.is_queued_for_deletion())
	expect_equal(instance.get_parent(), null)
	expect_empty(chunk.tile_map_layers)
	instance.free()
	var permanent := TileMapLayer.new()
	chunk.add_child(permanent)
	chunk.tile_map_layers.append(permanent)
	expect(chunk.load_content())
	chunk.content_unloading.connect(func(root): root.free(), CONNECT_ONE_SHOT)
	chunk.unload_content()
	expect_equal(chunk.payload, null)
	expect_equal(chunk.tile_map_layers, [permanent])
	chunk.free()


func test_bad_paths_are_atomic_and_recoverable() -> void:
	var host := EdgarLoadableRenderer2D.new()
	var failures := []
	host.load_failed.connect(func(reason): failures.append(reason))
	for paths in [[], ["Floor"], [^"Rooms"], [^"Missing"], [^"Rooms/Floor", ^"Rooms/Floor"], [^"/root"]]:
		host.payload_scene = _scene(paths)
		expect_not(host.load_content())
		expect_empty(host.tile_map_layers)
		expect_not(host.is_loaded())
	expect_equal(failures.size(), 6)
	expect_not(host.render())
	expect_equal(failures.size(), 7)
	host.payload_scene = _scene([^"Rooms/Floor"])
	expect(host.load_content())
	host.payload_scene = null
	expect_not(host.is_loaded())
	expect_empty(host.tile_map_layers)
	host.free()


func test_target_hysteresis_and_tree_exit() -> void:
	var host := EdgarLoadableRenderer2D.new()
	var target := Node2D.new()
	host.target = target
	host.position = Vector2(-120, 66)
	host.scale = Vector2(2, 1)
	host.stream_mode = EdgarLoadableRenderer2D.StreamMode.TARGET
	host.bounds = Rect2(0, 0, 100, 100)
	host.preload_margin = 5
	host.unload_margin = 10
	host.payload_scene = _scene()
	var root := Vest.get_tree().root
	root.add_child(target)
	root.add_child(host)
	for distance in [110, 104, 110, 116, 99]:
		target.global_position = host.to_global(Vector2(distance, 10))
		var before := host.is_loaded()
		host.refresh_streaming()
		expect_equal(host.is_loaded(), distance < (115 if before else 105))
	root.remove_child(host)
	expect_not(host.is_loaded())
	expect_empty(host.tile_map_layers)
	root.add_child(host)
	host.refresh_streaming()
	expect(host.is_loaded())
	target.free()
	host.refresh_streaming()
	expect_not(host.is_loaded())
	host.free()


func test_external_payload_removal_and_recovery() -> void:
	var host := EdgarLoadableRenderer2D.new()
	host.payload_scene = _scene()
	Vest.get_tree().root.add_child(host)
	expect(host.load_content())
	var instance := host.payload
	host.remove_child(instance)
	expect_empty(host.tile_map_layers)
	expect_not(host.is_loaded())
	instance.free()
	expect(host.load_content())
	host.payload.free()
	expect_empty(host.tile_map_layers)
	expect(host.load_content())
	expect_equal(host.tile_map_layers.size(), 1)
	host.free()


func test_root_layer_keeps_source_name_after_mount_and_replacement() -> void:
	var root := TileMapLayer.new()
	root.name = "col"
	root.tile_set = preload("res://examples/shared/old_tile_set.tres")
	var scene := PackedScene.new()
	expect_equal(scene.pack(root), OK)
	root.free()
	var host := EdgarLoadableRenderer2D.new()
	host.level = preload("res://examples/scene_rooms/mine.edgar-graph")
	host.payload_scene = _scene()
	Vest.get_tree().root.add_child(host)
	expect(host.load_content())
	# A listener may immediately refresh a still-visible chunk.
	host.content_unloaded.connect(host.refresh_streaming, CONNECT_ONE_SHOT)
	host.stream_mode = EdgarLoadableRenderer2D.StreamMode.VIEWPORT
	host.payload_scene = scene
	expect(host.generate_and_render())
	expect_equal(host.tile_map_layers, [host.payload])
	expect_equal(String(host.payload.name), host.payload_name)
	expect_not(host.tile_map_layers[0].get_used_cells().is_empty())
	host.free()


func test_viewport_activation_and_deferred_generation() -> void:
	var host := EdgarLoadableRenderer2D.new()
	host.level = preload("res://examples/scene_rooms/mine.edgar-graph")
	host.generate_on_ready = true
	host.stream_mode = EdgarLoadableRenderer2D.StreamMode.VIEWPORT
	host.payload_scene = preload("res://examples/shared/dungeon/payload.tscn")
	host.bounds = Rect2(0, 0, 120, 120)
	host.position = Vector2(-400, 0)
	Vest.get_tree().root.add_child(host)
	expect_not(host.layout.is_empty())
	host.refresh_streaming()
	expect_not(host.is_loaded())
	host.position.x = -130
	host.refresh_streaming()
	expect(host.is_loaded())
	expect_not(host.tile_map_layers[0].get_used_cells().is_empty())
	host.position.x = -230
	host.refresh_streaming()
	expect(host.is_loaded())
	host.position.x = -400
	host.refresh_streaming()
	expect_not(host.is_loaded())
	host.free()


func test_last_observer_leaving_releases_chunk_including_disconnects() -> void:
	var host := EdgarLoadableRenderer2D.new()
	host.payload_scene = _scene()
	host.stream_mode = EdgarLoadableRenderer2D.StreamMode.TARGET
	host.bounds = Rect2(0, 0, 100, 100)
	host.preload_margin = 0
	host.unload_margin = 5
	var a := Node2D.new()
	var b := Node2D.new()
	var parent := Node2D.new()
	Vest.get_tree().root.add_child(parent)
	parent.add_child(a)
	parent.add_child(b)
	parent.add_child(host)
	host.targets = [a, b]
	a.position = Vector2(30, 50)
	b.position = Vector2(300, 40)
	host.refresh_streaming()
	expect(host.is_loaded())
	var initial := host.payload
	a.position.x = -55
	b.position.x = 103
	host.refresh_streaming()
	expect_equal(host.payload, initial)
	b.queue_free()
	host.refresh_streaming()
	expect_not(host.is_loaded())
	await Vest.get_tree().process_frame
	a.position.x = 26
	host.refresh_streaming()
	expect(host.is_loaded())
	a.free()
	host.refresh_streaming()
	expect_not(host.is_loaded())
	parent.free()


func test_manual_stream_accepts_simulation_positions_and_no_avatar_nodes() -> void:
	var chunk := EdgarLoadableRenderer2D.new()
	chunk.payload_scene = _scene()
	chunk.bounds = Rect2(50, 100, 25, 25)
	chunk.preload_margin = 0
	chunk.unload_margin = 5
	chunk.position = Vector2(412, 280)
	chunk.scale = Vector2(0.75, 1.25)
	chunk.rotation = 0.4
	Vest.get_tree().root.add_child(chunk)
	var near := chunk.to_global(Vector2(60, 105))
	var far := chunk.to_global(Vector2(82, 105))
	chunk.refresh_for_positions([far, near])
	expect(chunk.is_loaded())
	chunk.refresh_for_positions([chunk.to_global(Vector2(78, 105))])
	expect(chunk.is_loaded())
	chunk.refresh_for_positions([far, Vector2.INF])
	expect_not(chunk.is_loaded())
	chunk.refresh_for_positions([near])
	expect(chunk.is_loaded())
	chunk.refresh_for_positions([])
	expect_not(chunk.is_loaded())
	chunk.free()


func _chunk() -> EdgarLoadableRenderer2D:
	var chunk := Chunk.new()
	chunk.payload_scene = _scene()
	chunk.bounds = Rect2(0, 0, 64, 32)
	chunk.preload_margin = 0
	chunk.unload_margin = 0
	Vest.get_tree().root.add_child(chunk)
	return chunk


func test_combined_checks_allow_a_shared_rule_without_subclassing() -> void:
	var chunk := _chunk()
	var eye := Vector2(16, 12)
	var view := Rect2(50, -8, 60, 20)
	chunk.include_viewport = true
	chunk.refresh_for_positions([])
	expect(chunk.is_loaded())
	var samples := []
	var mission := [false]
	chunk.interest_policy = func(subject: EdgarLoadableRenderer2D, hits: int) -> bool:
		samples.append(hits)
		return (mission[0] and subject.is_loaded()) or (hits & Chunk.Interest.TARGET and hits & Chunk.Interest.REGION)
	chunk.refresh_for_positions([eye])
	expect_equal(samples.back(), Chunk.Interest.TARGET | Chunk.Interest.VIEWPORT)
	expect_not(chunk.is_loaded())
	chunk.refresh_for_positions([eye], [view])
	expect_equal(samples.back(), Chunk.Interest.TARGET | Chunk.Interest.VIEWPORT | Chunk.Interest.REGION)
	expect(chunk.is_loaded())
	mission[0] = true
	chunk.refresh_for_positions([])
	expect(chunk.is_loaded())
	mission[0] = false
	chunk.refresh_streaming()
	expect_not(chunk.is_loaded())
	chunk.interest_policy = Callable()
	chunk.include_viewport = false
	chunk.refresh_for_positions([], [view])
	expect(chunk.is_loaded())
	chunk.refresh_for_positions([], [Rect2(Vector2.INF, Vector2.ONE), Rect2()])
	expect_not(chunk.is_loaded())
	chunk.free()


func test_camera_activation_applies_the_buffer_to_stationary_players_and_regions() -> void:
	var chunk := _chunk()
	chunk.unload_margin = 8
	var player := Vector2(68, 16)
	var region := Rect2(-6, 4, 3, 5)
	for use_point in [true, false]:
		if use_point:
			chunk.refresh_for_positions([player])
		else:
			chunk.refresh_for_positions([], [region])
		chunk.refresh_streaming()
		expect_not(chunk.is_loaded())
		# A camera enters and leaves before the next simulation sample.
		chunk.include_viewport = true
		chunk.refresh_streaming()
		expect(chunk.is_loaded())
		var payload := chunk.payload
		chunk.include_viewport = false
		chunk.refresh_streaming()
		expect_equal(chunk.payload, payload)
		chunk.refresh_for_positions([])
		expect_not(chunk.is_loaded())
	# A new manual load owns its lifetime even without a player.
	expect(chunk.load_content())
	chunk.refresh_streaming()
	expect(chunk.is_loaded())
	chunk.unload_content()
	chunk.refresh_streaming()
	expect_not(chunk.is_loaded())
	chunk.free()


func test_preload_only_expands_the_primary_check() -> void:
	var chunk := _chunk()
	chunk.preload_margin = 12
	chunk.unload_margin = 3
	var eye := Vector2(78, 10)
	# The eye and its footprint both miss. Adding their radii would load this room.
	var footprint := Rect2(70, 5, 16, 10)
	chunk.refresh_for_positions([eye], [footprint])
	expect_not(chunk.is_loaded())
	chunk.refresh_for_positions([Vector2(75, 10)], [footprint])
	expect(chunk.is_loaded())
	chunk.refresh_for_positions([], [footprint])
	expect_not(chunk.is_loaded())
	chunk.refresh_for_positions([], [Rect2(62, 5, 16, 10)])
	expect(chunk.is_loaded())
	chunk.refresh_for_positions([], [Rect2(66, 5, 16, 10)])
	expect(chunk.is_loaded())
	chunk.refresh_for_positions([])
	expect_not(chunk.is_loaded())
	# A secondary camera protects the visible frame. In viewport mode the
	# camera itself is the primary observer and does get the preload margin.
	chunk.position.x = -70
	chunk.include_viewport = true
	chunk.refresh_streaming()
	expect_not(chunk.is_loaded())
	chunk.stream_mode = Chunk.StreamMode.VIEWPORT
	chunk.refresh_streaming()
	expect(chunk.is_loaded())
	chunk.free()


func test_combined_policy_keeps_the_last_sample_through_camera_eviction() -> void:
	var canvas := CanvasLayer.new()
	Vest.get_tree().root.add_child(canvas)
	var chunk := _chunk()
	chunk.reparent(canvas, false)
	chunk.include_viewport = true
	chunk.unload_margin = 8
	chunk.unload_clock = Chunk.UnloadClock.MANUAL
	chunk.interest_policy = func(_room, hits: int) -> bool:
		return hits & Chunk.Interest.TARGET and hits & Chunk.Interest.VIEWPORT
	for delay in [0.0, 1.0]:
		chunk.unload_delay = delay
		chunk.refresh_for_positions([Vector2(60, 16)])
		expect(chunk.is_loaded())
		canvas.offset.x = -512
		chunk.refresh_streaming()
		chunk.advance_unload(delay)
		expect_not(chunk.is_loaded())
		canvas.offset.x = 0
		chunk.refresh_streaming()
		expect(chunk.is_loaded())
		# A player in the buffer can retain a loaded room, never start a new load.
		chunk.refresh_for_positions([Vector2(68, 16)])
		expect(chunk.is_loaded())
		canvas.offset.x = -512
		chunk.refresh_streaming()
		chunk.advance_unload(delay)
		canvas.offset.x = 0
		chunk.refresh_streaming()
		expect_not(chunk.is_loaded())
	chunk.refresh_for_positions([Vector2.ONE])
	chunk.unload_content()
	chunk.refresh_streaming()
	expect_not(chunk.is_loaded())
	canvas.free()


func test_global_regions_handle_rotation_and_multiple_independent_cameras() -> void:
	var chunk := _chunk()
	chunk.rotation = PI / 4
	chunk.position = Vector2(-340, -280)
	chunk.scale = Vector2(2, 0.75)
	var false_positive := Rect2(-355, -278, 2, 2)
	expect((chunk.global_transform * chunk.bounds).intersects(false_positive))
	chunk.refresh_for_positions([], [false_positive])
	expect_not(chunk.is_loaded())
	var hit := Rect2(chunk.to_global(Vector2(56, 13)), Vector2(2, 3))
	chunk.refresh_for_positions([], [false_positive, hit])
	expect(chunk.is_loaded())
	chunk.refresh_for_positions([], [false_positive])
	expect_not(chunk.is_loaded())
	chunk.free()


func test_minute_after_last_observer_cancels_on_return_and_can_be_stepped_offline() -> void:
	var chunk := _chunk()
	var a := Vector2(20, 20)
	var b := Vector2(60, 25)
	chunk.unload_delay = 60
	chunk.unload_clock = Chunk.UnloadClock.MANUAL
	chunk.refresh_for_positions([a, b])
	var first := chunk.payload
	var releases := []
	chunk.content_unloaded.connect(func(): releases.append(true))
	chunk.refresh_for_positions([b])
	chunk.advance_unload(200)
	expect_not(chunk.unload_pending)
	chunk.refresh_for_positions([])
	expect(chunk.unload_pending)
	expect_not(chunk.is_processing())
	chunk.advance_unload(59.75)
	chunk.advance_unload(-3.0)
	chunk.advance_unload(NAN)
	chunk.advance_unload(INF)
	chunk.refresh_for_positions([])
	expect_equal(chunk.unload_remaining, 0.25)
	chunk.refresh_for_positions([], [Rect2(7, 7, 10, 10)])
	chunk.advance_unload(180)
	expect_equal(chunk.payload, first)
	expect_not(chunk.unload_pending)
	chunk.refresh_for_positions([])
	chunk.advance_unload(59.99)
	expect_equal(chunk.payload, first)
	chunk.advance_unload(0.01)
	expect_not(chunk.is_loaded())
	expect_equal(releases.size(), 1)
	chunk.refresh_for_positions([a])
	chunk.refresh_for_positions([])
	chunk.unload_content()
	expect_not(chunk.is_loaded())
	expect_not(chunk.unload_pending)
	expect_equal(releases.size(), 2)
	chunk.free()


func test_game_time_and_explicit_replacement_do_not_leave_running_deadlines() -> void:
	var chunk := _chunk()
	chunk.unload_delay = 2
	chunk.refresh_for_positions([Vector2.ONE])
	chunk.refresh_for_positions([])
	expect(chunk.is_processing())
	chunk._process(0.75)
	chunk.refresh_for_positions([])
	chunk.advance_unload(20)
	expect_equal(chunk.unload_remaining, 1.25)
	chunk.unload_clock = Chunk.UnloadClock.MANUAL
	chunk.advance_unload(0.75)
	expect_equal(chunk.unload_remaining, 0.5)
	chunk.unload_clock = Chunk.UnloadClock.GAME
	chunk._process(0.5)
	expect_not(chunk.is_loaded())
	expect_not(chunk.is_processing())
	chunk.refresh_for_positions([Vector2.ONE])
	chunk.refresh_for_positions([])
	chunk.payload_scene = _scene()
	expect_not(chunk.unload_pending)
	expect(chunk.load_content())
	chunk._process(61)
	expect(chunk.is_loaded())
	chunk.refresh_for_positions([])
	Vest.get_tree().root.remove_child(chunk)
	expect_not(chunk.is_loaded())
	expect_not(chunk.unload_pending)
	chunk.free()


func test_real_time_counts_suspended_frames_and_game_time_does_not() -> void:
	var real := _chunk()
	var game := _chunk()
	real.unload_clock = Chunk.UnloadClock.REAL_TIME
	for chunk in [real, game]:
		chunk.unload_delay = 0.025
		chunk.refresh_for_positions([Vector2.ONE])
		chunk.refresh_for_positions([])
		chunk.set_process(false)
	# A simulated frame may advance a SceneTreeTimer by more than real time.
	var until := Time.get_ticks_usec() + 35000
	while Time.get_ticks_usec() < until:
		await Vest.get_tree().process_frame
	real.refresh_streaming()
	game.refresh_streaming()
	expect_not(real.is_loaded())
	expect(game.is_loaded())
	real.free()
	game.free()


func _collision(parent: CollisionObject2D) -> void:
	var collider := CollisionShape2D.new()
	collider.shape = CircleShape2D.new()
	parent.add_child(collider)
	Vest.get_tree().root.add_child(parent)


func _settle_physics() -> void:
	for i in 3:
		await Vest.get_tree().physics_frame
	await Vest.get_tree().process_frame


func test_area_only_stream_keeps_its_payload_until_the_last_observer_leaves() -> void:
	var chunk := _chunk()
	var area := Area2D.new()
	area.collision_mask = 16
	_collision(area)
	var player := CharacterBody2D.new()
	player.collision_layer = 16
	_collision(player)
	var peer := Area2D.new()
	peer.collision_layer = 16
	_collision(peer)
	await _settle_physics()
	# The trigger is occupied before it is assigned. No polling or manual refresh.
	chunk.activation_area = area
	expect(chunk.wants_content()) # A query must not consume the pending event.
	await _settle_physics()
	expect(chunk.is_loaded())
	expect_not(chunk.is_processing())
	var releases := []
	chunk.content_unloaded.connect(func(): releases.append(true))
	player.free()
	await _settle_physics()
	expect(chunk.is_loaded())
	expect_empty(releases)
	peer.free()
	await _settle_physics()
	expect_not(chunk.is_loaded())
	expect_equal(releases.size(), 1)
	area.free()
	chunk.free()


func test_area_masks_and_viewport_keep_payload_alive_between_position_samples() -> void:
	var chunk := _chunk()
	var area := Area2D.new()
	area.collision_mask = 16
	_collision(area)
	var body := StaticBody2D.new()
	body.collision_layer = 16
	_collision(body)
	var other := Area2D.new()
	other.collision_layer = 32
	_collision(other)
	chunk.activation_area = area
	chunk.refresh_for_positions([])
	for _i in 3:
		await Vest.get_tree().physics_frame
	chunk.refresh_streaming()
	expect(chunk.is_loaded())
	body.position.x = 600
	for _i in 3:
		await Vest.get_tree().physics_frame
	chunk.refresh_streaming()
	expect_not(chunk.is_loaded())
	area.collision_mask = 32
	for _i in 3:
		await Vest.get_tree().physics_frame
	chunk.refresh_streaming()
	expect(chunk.is_loaded())
	chunk.include_viewport = true
	area.free()
	chunk._process(0.1)
	expect(chunk.is_loaded())
	chunk.include_viewport = false
	chunk._process(0.1)
	expect_not(chunk.is_loaded())
	expect_not(chunk.is_processing())
	body.free()
	other.free()
	chunk.free()


func test_cancelling_while_the_payload_enters_never_publishes_it() -> void:
	var chunk := Chunk.new()
	chunk.payload_scene = _scene()
	Vest.get_tree().root.add_child(chunk)
	var events := []
	chunk.child_entered_tree.connect(chunk.unload_content.unbind(1), CONNECT_ONE_SHOT)
	chunk.content_loaded.connect(func(_payload): events.append("loaded"))
	chunk.content_unloading.connect(func(_payload): events.append("saving"))
	chunk.content_unloaded.connect(func(): events.append("released"))
	chunk.load_failed.connect(func(_reason): events.append("failed"))
	expect_not(chunk.load_content())
	expect_empty(events)
	expect_not(chunk.is_loaded())
	expect_empty(chunk.tile_map_layers)
	expect_equal(chunk.get_child_count(), 0)
	expect(chunk.load_content())
	expect_equal(events, ["loaded"])
	chunk.free()


func test_changing_payload_scene_while_mounting_cannot_publish_the_old_instance() -> void:
	var chunk := Chunk.new()
	chunk.payload_scene = _scene()
	var next := _scene()
	var entered := []
	var loaded := []
	chunk.child_entered_tree.connect(func(node):
		entered.append(node.get_instance_id())
		chunk.payload_scene = next
	, CONNECT_ONE_SHOT)
	chunk.content_loaded.connect(func(node): loaded.append(node.get_instance_id()))
	Vest.get_tree().root.add_child(chunk)
	expect_not(chunk.load_content())
	expect_equal(chunk.payload_scene, next)
	expect_empty(loaded)
	expect(chunk.load_content())
	expect_equal(loaded.size(), 1)
	expect_not_equal(loaded.front(), entered.front())
	expect_equal(chunk.get_child_count(), 1)
	chunk.free()


class CustomChunk extends EdgarLoadableRenderer2D:
	var selected: Array[TileMapLayer] = []

	func collect_layers(root: Node) -> Array[TileMapLayer]:
		if selected.is_empty():
			selected = super.collect_layers(root)
		return selected


func test_a_custom_layer_mapping_is_borrowed_and_cannot_claim_a_permanent_layer() -> void:
	var chunk := CustomChunk.new()
	chunk.payload_scene = _scene()
	var permanent := TileMapLayer.new()
	chunk.add_child(permanent)
	chunk.tile_map_layers = [permanent]
	Vest.get_tree().root.add_child(chunk)
	expect(chunk.load_content())
	chunk.unload_content()
	expect_equal(chunk.selected.size(), 1)
	expect_equal(chunk.tile_map_layers, [permanent])
	chunk.selected = [permanent]
	var failures := []
	chunk.load_failed.connect(failures.append)
	expect_not(chunk.load_content())
	expect_equal(failures.size(), 1)
	expect_equal(chunk.tile_map_layers, [permanent])
	expect_not(chunk.is_loaded())
	chunk.free()


func test_an_occupied_trigger_picks_up_repaired_and_replaced_payloads_without_polling() -> void:
	var chunk := _chunk()
	var area := Area2D.new()
	area.collision_mask = 16
	_collision(area)
	var player := CharacterBody2D.new()
	player.collision_layer = 16
	_collision(player)
	var errors := []
	var arrivals := []
	chunk.load_failed.connect(errors.append)
	chunk.content_loaded.connect(func(root): arrivals.append(root.get_instance_id()))
	chunk.payload_scene = _scene([^"missing"])
	chunk.activation_area = area
	await _settle_physics()
	expect_equal(errors.size(), 1)
	expect_not(chunk.is_loaded())
	chunk.payload_scene = _scene()
	await _settle_physics()
	expect(chunk.is_loaded())
	chunk.payload_scene = _scene()
	await _settle_physics()
	expect(chunk.is_loaded())
	expect_equal(arrivals.size(), 2)
	expect_equal(errors.size(), 1)
	expect_not(chunk.is_processing())
	player.free()
	area.free()
	chunk.free()


func test_collapsed_transforms_are_not_a_spatial_hit_and_recover_on_restore() -> void:
	var chunk := _chunk()
	var observer := Node2D.new()
	observer.position = Vector2(8, 16)
	Vest.get_tree().root.add_child(observer)
	chunk.transform = Transform2D(Vector2.ZERO, Vector2.DOWN, Vector2.ZERO)
	chunk.refresh_for_positions([observer.global_position], [Rect2(0, 0, 30, 30)])
	expect_not(chunk.is_loaded())
	chunk.stream_mode = Chunk.StreamMode.TARGET
	chunk.target = observer
	chunk.refresh_streaming()
	expect_not(chunk.is_loaded())
	chunk.transform = Transform2D.IDENTITY
	chunk.refresh_streaming()
	expect(chunk.is_loaded())
	observer.queue_free()
	chunk.refresh_streaming()
	expect_not(chunk.is_loaded())
	chunk.free()


func _rectangle(rect: Rect2) -> PackedVector2Array:
	return PackedVector2Array([rect.position, Vector2(rect.end.x, rect.position.y),
		rect.end, Vector2(rect.position.x, rect.end.y)])


func test_manual_hits_match_world_geometry_through_reflections_and_skew() -> void:
	var chunk := _chunk()
	chunk.preload_margin = 13
	chunk.unload_margin = 9
	var samples := []
	chunk.interest_policy = func(room, hits):
		samples.append(hits)
		return room.is_loaded()
	var random := RandomNumberGenerator.new()
	random.seed = 12968
	for round_index in 2:
		if round_index:
			expect(chunk.load_content())
		for i in 100:
			var scale := Vector2(random.randf_range(0.4, 2.0), random.randf_range(0.7, 2.0))
			if i % 2 == 0:
				scale.y = -scale.y
			var pos := Vector2(random.randf_range(-140, 140), random.randf_range(-80, 80))
			chunk.transform = Transform2D(random.randf_range(-PI, PI), scale, random.randf_range(-0.6, 0.6), pos)
			var point := Vector2(random.randf_range(-100, 100), random.randf_range(-80, 80))
			var viewport := Rect2(-57, -25, 106, 44)
			var region := chunk.bounds.grow(chunk.unload_margin if chunk.is_loaded() else 0)
			var polygon := chunk.global_transform * _rectangle(region)
			var expected := 0
			if Geometry2D.is_point_in_polygon(point, chunk.global_transform * _rectangle(chunk.interest_area())):
				expected |= Chunk.Interest.TARGET
			if not Geometry2D.intersect_polygons(polygon, _rectangle(viewport)).is_empty():
				expected |= Chunk.Interest.REGION
			chunk.refresh_for_positions([Vector2.INF, point], [Rect2(), viewport])
			expect_equal(samples.back(), expected, "sample %d, mounted %d" % [i, round_index])
	chunk.free()


func test_manual_load_is_visible_to_a_refresh_from_content_loaded() -> void:
	var chunk := _chunk()
	var decisions := []
	chunk.content_loaded.connect(func(_instance):
		decisions.append(chunk.wants_content())
		chunk.refresh_streaming()
	)
	expect(chunk.load_content())
	expect_equal(decisions, [true])
	expect(chunk.is_loaded())
	chunk.free()


func test_an_observer_update_during_content_loaded_supersedes_manual_interest() -> void:
	var chunk := _chunk()
	chunk.unload_delay = 60
	chunk.unload_clock = Chunk.UnloadClock.MANUAL
	chunk.content_loaded.connect(func(_instance): chunk.refresh_for_positions([]))
	expect(chunk.load_content())
	expect(chunk.unload_pending)
	chunk.refresh_streaming()
	expect(chunk.unload_pending)
	chunk.advance_unload(60)
	expect_not(chunk.is_loaded())
	chunk.free()


func test_a_transferred_layer_is_never_cleared_by_the_previous_chunk() -> void:
	var chunk := _chunk()
	chunk.level = preload("res://examples/scene_rooms/mine.edgar-graph")
	expect(chunk.load_content())
	var floor_layer := chunk.tile_map_layers[0]
	floor_layer.reparent(Vest.get_tree().root)
	var cleared := []
	chunk.clear_tiles.connect(func(_host, layer): cleared.append(layer))
	expect_not(chunk.is_loaded())
	expect(chunk.generate_and_render())
	expect_not(floor_layer in cleared)
	expect_not(floor_layer in chunk.tile_map_layers)
	expect_equal(chunk.tile_map_layers.size(), 1)
	chunk.free()
	expect(is_instance_valid(floor_layer))
	floor_layer.free()


func test_deleting_a_nested_layer_releases_the_invalid_payload_once() -> void:
	var chunk := _chunk()
	var events := []
	chunk.content_unloading.connect(func(_payload): events.append("save"))
	chunk.content_unloaded.connect(func(): events.append("released"))
	expect(chunk.load_content())
	chunk.tile_map_layers[0].free()
	await Vest.get_tree().process_frame
	expect_equal(events, ["released"])
	expect_not(chunk.is_loaded())
	expect_empty(chunk.tile_map_layers)
	expect_equal(chunk.payload, null)
	expect(chunk.load_content())
	expect_equal(chunk.tile_map_layers.size(), 1)
	chunk.unload_content()
	expect_equal(events, ["released", "save", "released"])
	chunk.free()


func test_reorganizing_layers_inside_the_payload_keeps_the_same_room() -> void:
	var chunk := _chunk()
	var releases := []
	chunk.content_unloaded.connect(func(): releases.append(true))
	expect(chunk.load_content())
	var root := chunk.payload
	var floor_layer := chunk.tile_map_layers[0]
	floor_layer.reparent(root)
	await Vest.get_tree().process_frame
	expect(chunk.is_loaded())
	expect_equal(chunk.payload, root)
	expect_equal(chunk.tile_map_layers, [floor_layer])
	expect_empty(releases)
	chunk.free()


func test_a_deferred_layer_exit_cannot_remove_an_immediate_replacement() -> void:
	var chunk := _chunk()
	var events := []
	chunk.content_unloaded.connect(func(): events.append("released"))
	chunk.content_loaded.connect(func(_payload): events.append("loaded"))
	expect(chunk.load_content())
	var floor_layer := chunk.tile_map_layers[0]
	floor_layer.reparent(Vest.get_tree().root)
	expect(chunk.load_content())
	var replacement := chunk.payload
	await Vest.get_tree().process_frame
	expect_equal(events, ["loaded", "released", "loaded"])
	expect_equal(chunk.payload, replacement)
	expect(chunk.is_loaded())
	floor_layer.free()
	chunk.free()


func test_a_load_listener_can_replace_content_without_drawing_the_old_request_into_it() -> void:
	var chunk := _chunk()
	chunk.level = preload("res://examples/scene_rooms/mine.edgar-graph")
	var replacement := _scene()
	var drawn := []
	chunk.render_completed.connect(func(): drawn.append(chunk.payload))
	chunk.content_loaded.connect(func(_instance):
		chunk.payload_scene = replacement
		expect(chunk.load_content())
	, CONNECT_ONE_SHOT)
	expect_not(chunk.generate_and_render())
	expect(chunk.is_loaded())
	expect_equal(chunk.payload_scene, replacement)
	expect_empty(drawn)
	expect(chunk.render())
	expect_equal(drawn, [chunk.payload])
	chunk.free()


func test_a_layout_supplied_during_mount_is_left_for_its_own_render() -> void:
	var chunk := _chunk()
	chunk.level = preload("res://examples/scene_rooms/mine.edgar-graph")
	var replacement := chunk.generate_layout().duplicate(true)
	chunk.content_loaded.connect(func(_instance):
		expect(chunk.apply_layout(replacement)), CONNECT_ONE_SHOT)
	expect_not(chunk.generate_and_render())
	expect(is_same(chunk.layout, replacement))
	expect(chunk.render())
	chunk.free()


class _ClaimedChunk extends EdgarLoadableRenderer2D:
	var destination: Node

	func collect_layers(root: Node) -> Array[TileMapLayer]:
		var layers := super.collect_layers(root)
		if destination:
			destination.add_child(root)
		else:
			root.free()
		return layers


func test_a_layer_selector_can_remove_or_take_the_payload_without_a_double_free() -> void:
	var chunk := _ClaimedChunk.new()
	chunk.payload_scene = _scene()
	Vest.get_tree().root.add_child(chunk)
	var errors := []
	chunk.load_failed.connect(errors.append)
	expect_not(chunk.load_content())
	expect_not(chunk.is_loaded())
	chunk.destination = Node.new()
	expect_not(chunk.load_content())
	expect_equal(errors.size(), 2)
	expect_equal(chunk.destination.get_child_count(), 1)
	expect_empty(chunk.tile_map_layers)
	chunk.destination.free()
	chunk.free()


func test_changing_the_trigger_while_exiting_does_not_register_an_off_tree_listener() -> void:
	var root := Vest.get_tree().root
	var chunk := _chunk()
	var trigger := Area2D.new()
	chunk.tree_exiting.connect(func(): chunk.activation_area = trigger, CONNECT_ONE_SHOT)
	root.remove_child(chunk)
	expect_not(trigger.body_entered.has_connections())
	root.add_child(chunk)
	expect_equal(trigger.body_entered.get_connections().size(), 1)
	chunk.free()
	trigger.free()


class _GameChunk extends EdgarLoadableRenderer2D:
	func _enter_tree() -> void: pass
	func _ready() -> void: pass
	func _exit_tree() -> void: pass
	func _notification(_what: int) -> void: pass


func test_streaming_subclass_rebinds_triggers_and_releases_every_mount() -> void:
	var root := Vest.get_tree().root
	var chunk := _GameChunk.new()
	chunk.payload_scene = _scene()
	var area := Area2D.new()
	chunk.activation_area = area
	chunk.level = preload("res://examples/scene_rooms/mine.edgar-graph")
	chunk.generate_on_ready = true
	var events := []
	chunk.content_unloaded.connect(func(): events.append(chunk.generate_and_render()))
	for cycle in 3:
		root.add_child(chunk)
		expect_not(chunk.layout.is_empty())
		expect_not(chunk.is_loaded())
		expect_not(chunk.is_processing())
		expect_equal(area.body_entered.get_connections().size(), 1)
		expect(chunk.load_content())
		root.remove_child(chunk)
		expect_not(chunk.is_loaded())
		expect_empty(chunk.tile_map_layers)
		expect_not(area.body_entered.has_connections())
		expect_not(area.tree_exiting.has_connections())
		expect_equal(events.size(), cycle + 1)
	expect_equal(events, [false, false, false])
	chunk.free()
	area.free()


func test_freeing_off_tree_content_notifies_while_layers_are_still_available() -> void:
	var chunk := EdgarLoadableRenderer2D.new()
	chunk.payload_scene = _scene()
	var events := []
	chunk.content_unloading.connect(func(scene):
		events.append(chunk.payload == scene and chunk.is_loaded() and chunk.tile_map_layers.size() == 1))
	chunk.content_unloaded.connect(func(): events.append(chunk.load_content()))
	expect(chunk.load_content())
	chunk.free()
	expect_equal(events, [true, false])
