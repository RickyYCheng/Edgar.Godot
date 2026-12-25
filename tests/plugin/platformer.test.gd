# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

extends VestTest

const Guide := preload("res://examples/shared/guide.gd")
const Actor := preload("res://examples/shared/actor.gd")
const TILE := 64
# Expected landings in authored coordinates. All movement between them uses
# keyboard-equivalent inputs with the real CharacterBody2D and TileSet.
const ROUTES := {
	"choir": [[1, 14], [6, 14], [6, 12], [6, 14], [11, 14], [11, 8], [14, 8], [18, 8], [22, 8]],
	"transept": [[1, 13], [5, 13], [9, 11], [11, 11], [14, 9], [16, 9], [18, 11], [20, 13], [24, 13]],
	"bell": [[1, 12], [7, 12], [10, 10], [12, 10], [14, 8], [16, 8], [18, 6], [20, 8], [22, 8]],
	"shaft": [[1, 15], [5, 15], [5, 13], [8, 11], [5, 13], [5, 15], [11, 15], [11, 8], [15, 8], [19, 8], [24, 8]],
	"gallery": [[1, 13], [5, 13], [9, 11], [10, 11], [12, 9], [13, 9], [16, 10], [19, 12], [20, 12]]
}


func _stage(page: int) -> Node:
	var game: Node = load(Guide.SCENES[page]).instantiate()
	Vest.get_tree().root.add_child(game)
	game.set_physics_process(false)
	return game


func _route(game: Node) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	for room in game.edgar_renderer.layout.rooms:
		var name: String = room.template.get_file().get_basename()
		var rect := EdgarRoomTransform2D.bounds(room.outline, room.position)
		var origin: Vector2i = rect.position + game.edgar_renderer.cell_offset()
		var steps: Array = ROUTES[name].duplicate()
		if room.transformation == 5:
			steps.reverse()
		var leg: Array[Vector2i] = []
		for step in steps:
			var x: int = rect.size.x - 1 - step[0] if room.transformation == 5 else step[0]
			leg.append(origin + Vector2i(x, step[1]))
		var index := 0
		while index < result.size() and result[index].x < origin.x:
			index += 1
		for point in leg:
			result.insert(index, point)
			index += 1
	return result


func _move(game: Node, from: Vector2i, to: Vector2i) -> bool:
	var body: CharacterBody2D = game.player
	var target := Vector2(to.x + 0.5, to.y) * TILE
	var climb := from.x == to.x and absi(from.y - to.y) > 3
	var drop := from.x == to.x and to.y > from.y and not climb
	var jump := to.y < from.y and not climb
	if from.y == to.y:
		for i in range(mini(from.x, to.x), maxi(from.x, to.x)):
			if game.terrain.get_cell_source_id(Vector2i(i, to.y)) < 0:
				jump = true
	var delta := 1.0 / Engine.physics_ticks_per_second
	for frame in 180:
		var dx := target.x - body.position.x
		var vx := body.velocity.x
		var brake := vx * vx / (8400.0 if body.is_on_floor() else 6000.0)
		var input := Vector2.ZERO
		if climb:
			input.y = signi(to.y - from.y)
		elif drop and frame == 0:
			input.y = 1
		elif absf(dx) > 7 and (vx * dx <= 0 or absf(dx) > brake + absf(vx) * delta * 0.5):
			input.x = signf(dx)
		game.drive(delta, input, frame == 0 and (jump or drop), jump)
		if frame > 1 and absf(dx) < 15 and absf(body.velocity.x) < 1 and body.is_on_floor() \
				and absf(body.position.y - target.y) < 3:
			return true
	fail("Seed %d, %s to %s stopped at %s" % [game.edgar_renderer.seed, from, to, body.position / TILE])
	return false


func _traverse(page: int, seeds: Array) -> void:
	var game := _stage(page)
	for seed in seeds:
		game._generate(seed)
		await Vest.get_tree().physics_frame
		await Vest.get_tree().physics_frame
		var path := _route(game)
		for step in 3:
			game.drive(1.0 / Engine.physics_ticks_per_second, Vector2.ZERO, false, false)
		for direction in 2:
			for i in range(1, path.size()):
				if not _move(game, path[i-1], path[i]):
					game.free()
					return
			expect(game.hud.won)
			expect_equal(game.hud.count, game.keys.size())
			path.reverse()
	game.free()


func test_tiled_platforms_keys_doors_and_return_with_physics() -> void:
	await _traverse(3, [1, 0, 2, 10])


func test_beetle_crosses_a_real_door_with_only_its_floor_resident() -> void:
	var game := _stage(3)
	var delta := 1.0 / Engine.physics_ticks_per_second
	for seed in [1, 0, 2, 10]:
		game._generate(seed)
		await Vest.get_tree().physics_frame
		await Vest.get_tree().physics_frame
		expect_not(game.terrain.enabled)
		expect_not(game.terrain.collision_enabled)
		expect_equal(game.beetles.size(), 2)
		var left: Node = game.rooms[0]
		var middle: Node = game.rooms[1]
		var right: Node = game.rooms[2]
		var bug: CharacterBody2D = game.beetles[1]
		var seam: Vector2 = bug.doorway
		expect(left.scenery.is_loaded() and left.solids.is_loaded())
		expect_not(left.scenery.payload.get_node("Terrain").collision_enabled)
		expect_not(right.scenery.is_loaded())
		var initial: Node = right.solids.payload
		expect(is_instance_valid(initial))
		var crossed := false
		var released := false
		var returned := false
		for tick in 420:
			game.drive(delta, Vector2.ZERO, false, false)
			if not bug.is_on_floor() or absf(bug.position.y - seam.y) > 1:
				fail("The beetle lost the floor at seed %d, tick %d" % [seed, tick])
				break
			if absf(bug.position.x - seam.x) < 26:
				if not middle.solids.is_loaded() or not right.solids.is_loaded():
					fail("Both sides must remain solid under the body.")
					break
			if bug.position.x < seam.x:
				crossed = true
			if crossed and not right.solids.is_loaded():
				released = true
			if released and bug.position.x > seam.x + 25:
				returned = true
				break
		expect(crossed and released and returned)
		expect_not_equal(right.solids.payload, initial)
		expect_not(right.scenery.is_loaded())
		expect_equal(game.beetles[1], bug)
	game.free()


func test_camera_can_observe_without_activating_art_or_holding_collision() -> void:
	var game := _stage(3)
	await Vest.get_tree().physics_frame
	var last: Node = game.rooms.back()
	expect(game.overview)
	expect_not(last.scenery.is_loaded())
	_press(game, KEY_F)
	_press(game, KEY_F)
	game._frame(1.0)
	expect_not(game.overview)
	expect_equal(game.camera.position.x, game.beetles[1].position.x)
	var delta := 1.0 / Engine.physics_ticks_per_second
	for tick in 125:
		game.drive(delta, Vector2.ZERO, false, false)
	expect_not(last.scenery.is_loaded())
	expect_not(last.solids.is_loaded())
	_press(game, KEY_M)
	game._frame(1.0)
	expect(game.overview)
	expect_not(last.scenery.is_loaded())
	# A player needs art, even when the camera is looking at the whole map.
	game.player.place(game.gate.position, game.edgar_renderer.ladders)
	game.drive(delta, Vector2.ZERO, false, false)
	expect(last.scenery.is_loaded() and last.solids.is_loaded())
	expect(game.gate.is_visible_in_tree())
	expect(game.player.is_on_floor())
	game.free()


func test_scene_rooms_and_mirrored_ladders_both_directions() -> void:
	await _traverse(5, [11, 0, 3, 4])


func _stand(game: Node, position: Vector2) -> void:
	game.player.place(position, game.edgar_renderer.ladders)
	for frame in 3:
		game.drive(1.0 / Engine.physics_ticks_per_second, Vector2.ZERO, false, false)
	expect(game.player.is_on_floor())


func test_every_ladder_recovers_a_drop_through_its_one_way_landing() -> void:
	var delta := 1.0 / Engine.physics_ticks_per_second
	for page in [3, 5]:
		var game := _stage(page)
		for seed in [1, 0, 11]:
			game._generate(seed)
			await Vest.get_tree().physics_frame
			await Vest.get_tree().physics_frame
			var rails: Array = game.edgar_renderer.ladders
			expect_equal(rails.size(), 5 if page == 3 else 4)
			for rail: Vector3i in rails:
				var top := Vector2(rail.x + 0.5, rail.y) * TILE
				_stand(game, top)
				game.drive(delta, Vector2.DOWN, true, true)
				for tick in Engine.physics_ticks_per_second:
					game.drive(delta, Vector2.ZERO, false, false)
					if game.player.is_on_floor():
						break
				expect(game.player.is_on_floor())
				expect(absf(game.player.position.y - rail.z * TILE) < 2)
				for tick in Engine.physics_ticks_per_second * 2:
					game.drive(delta, Vector2.UP, false, false)
					if not game.player.climbing and game.player.is_on_floor():
						break
				expect(game.player.position.distance_to(top) < 2)
				expect(game.player.is_on_floor())
				expect(game.player.get_collision_mask_value(2))
		game.free()


func _leave_ledge(game: Node, page: int) -> void:
	# The last plank on the upper landing in Choir and Scene Room.
	_stand(game, game.spawn + (Vector2(13, -6) if page == 3 else Vector2(14, -7)) * TILE)
	for tick in Engine.physics_ticks_per_second:
		game.drive(1.0 / Engine.physics_ticks_per_second, Vector2.RIGHT, false, false)
		if not game.player.is_on_floor():
			return
	fail("Did not leave the platform")


func test_platform_and_dungeon_actors_measure_the_same_step() -> void:
	var game := _stage(3)
	var dungeon := _stage(0)
	# Only the stride measurement is needed from the second scene.
	dungeon.hide()
	dungeon.set_process(false)
	await Vest.get_tree().physics_frame
	await Vest.get_tree().physics_frame
	var delta := 1.0 / Engine.physics_ticks_per_second
	_stand(game, game.spawn)
	var runner: Actor = game.player.actor
	var walker: Actor = dungeon.player
	var start := walker.position
	dungeon.walk_to(dungeon.vault.centers.Gallery)
	for tick in roundi(0.4 / delta):
		game.drive(delta, Vector2.RIGHT, false, false)
		dungeon._physics_process(delta)
		dungeon._process(delta)
	expect_equal(runner.motion, Actor.Motion.GROUND)
	expect(runner.gait > 0.9 and walker.gait > 0.9)
	var first: float = (game.player.position.x - game.spawn.x) / runner.stride
	var second := walker.position.distance_to(start) / walker.stride
	expect(absf(first - second) < 0.1)
	game.drive(delta, Vector2.RIGHT, true, true)
	expect_equal(runner.motion, Actor.Motion.AIR)
	expect_equal(walker.motion, Actor.Motion.GROUND)
	var rail: Vector3i = game.edgar_renderer.ladders[0]
	_stand(game, Vector2(rail.x + 0.5, rail.z) * TILE)
	game.drive(delta, Vector2.UP, false, false)
	expect_equal(runner.motion, Actor.Motion.LADDER)
	game.free()
	dungeon.free()


func _tap_jump(game: Node, delta: float) -> void:
	var event := InputEventKey.new()
	event.keycode = KEY_SPACE
	for pressed in [true, false]:
		event.pressed = pressed
		Vest.get_tree().root.push_input(event, true)
	game._physics_process(delta)


func test_coyote_time_accepts_one_late_space_press_then_expires() -> void:
	var delta := 1.0 / Engine.physics_ticks_per_second
	for page in [3, 5]:
		var game := _stage(page)
		await Vest.get_tree().physics_frame
		await Vest.get_tree().physics_frame
		for delay in [0.14, 0.19]:
			_leave_ledge(game, page)
			for tick in roundi(delay / delta) - 1:
				game.drive(delta, Vector2.ZERO, false, false)
			expect_not(game.player.is_on_floor())
			expect(game.player.velocity.y > 0)
			_tap_jump(game, delta)
			if delay < game.player.COYOTE_TIME:
				expect(game.player.velocity.y < -700)
				_tap_jump(game, delta)
				expect(game.player.velocity.y > -700)
			else:
				expect(game.player.velocity.y > 0)
		_stand(game, game.spawn)
		game.drive(delta, Vector2.ZERO, true, true)
		for tick in 3:
			game.drive(delta, Vector2.ZERO, false, true)
		var rising: float = game.player.velocity.y
		game.drive(delta, Vector2.ZERO, true, true)
		expect(game.player.velocity.y > rising)
		game.free()


func test_dropping_through_a_plank_does_not_grant_a_second_jump() -> void:
	var game := _stage(3)
	await Vest.get_tree().physics_frame
	await Vest.get_tree().physics_frame
	var delta := 1.0 / Engine.physics_ticks_per_second
	_stand(game, game.spawn + Vector2(13, -6) * TILE)
	game.drive(delta, Vector2.DOWN, true, true)
	_tap_jump(game, delta)
	expect(game.player.velocity.y > 0)
	game.free()


func test_buffered_landing_uses_the_real_collision_floor() -> void:
	var game := _stage(3)
	await Vest.get_tree().physics_frame
	await Vest.get_tree().physics_frame
	var delta := 1.0 / Engine.physics_ticks_per_second
	# One press just above the ground must trigger a jump on landing.
	game.player.place(game.spawn - Vector2(0, 3 * TILE), game.edgar_renderer.ladders)
	for tick in 60:
		game.drive(delta, Vector2.ZERO, false, false)
		if game.player.position.y > game.spawn.y - 40:
			break
	expect_not(game.player.is_on_floor())
	game.drive(delta, Vector2.ZERO, true, true)
	expect(game.player.velocity.y > 0)
	for tick in 8:
		game.drive(delta, Vector2.ZERO, false, true)
		if game.player.velocity.y < 0:
			break
	expect(game.player.velocity.y < -700)
	game.free()


func _press(game: Node, key: Key) -> void:
	var event := InputEventKey.new()
	event.keycode = key
	event.pressed = true
	game._unhandled_input(event)
	game._process(0)


func test_mine_chart_remembers_travel_while_folded_and_starts_fresh_on_restart() -> void:
	var game := _stage(5)
	var chart: Node2D = game.survey
	var brush: EdgarFogBrush = chart.brush
	var start: Vector2 = game.spawn - Vector2(0, 39)
	var finish: Vector2 = game.gate.position - Vector2(0, 39)
	var midpoint := start.lerp(finish, 0.5)
	expect_equal(brush.state_at(start), EdgarFogGrid.State.VISIBLE)
	expect_equal(brush.state_at(finish), EdgarFogGrid.State.HIDDEN)
	expect_equal(chart.veil.field, brush.field)
	_press(game, KEY_V)
	expect_not(chart.visible)
	chart.track(finish)
	expect_equal(brush.state_at(midpoint), EdgarFogGrid.State.HIDDEN)
	var steps := ceili(finish.distance_to(start) / TILE)
	for i in range(1, steps + 1):
		chart.track(finish.lerp(start, float(i) / steps))
	_press(game, KEY_V)
	expect(chart.visible)
	expect_equal(brush.state_at(start), EdgarFogGrid.State.VISIBLE)
	expect_equal(brush.state_at(midpoint), EdgarFogGrid.State.EXPLORED)
	expect_equal(brush.state_at(finish), EdgarFogGrid.State.EXPLORED)
	_press(game, KEY_M)
	expect_not(chart.visible)
	_press(game, KEY_M)
	expect(chart.visible)
	_press(game, KEY_R)
	expect_not_equal(chart.brush, brush)
	expect_equal(chart.brush.state_at(start), EdgarFogGrid.State.VISIBLE)
	expect_equal(chart.brush.state_at(finish), EdgarFogGrid.State.HIDDEN)
	game.free()
	var belfry := _stage(3)
	expect_not(belfry.has_node("HUD/Survey"))
	belfry.free()
