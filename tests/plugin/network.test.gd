# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

extends VestTest

const Guide := preload("res://examples/shared/guide.gd")


func _viewport(label: String) -> SubViewport:
	var tree := Vest.get_tree()
	# Independent peers need separate canvases and physics worlds as well as
	# separate multiplayer APIs. Never composite both games into the test window.
	var branch := SubViewport.new()
	branch.name = label
	branch.size = Vector2i(1280, 720)
	branch.world_2d = World2D.new()
	branch.disable_3d = true
	branch.render_target_update_mode = SubViewport.UPDATE_DISABLED
	tree.root.add_child(branch)
	return branch


func _peer(label: String, page: int) -> Node:
	var branch := _viewport(label)
	Vest.get_tree().set_multiplayer(SceneMultiplayer.new(), branch.get_path())
	var game: Node = load(Guide.SCENES[page]).instantiate()
	branch.add_child(game)
	return game


func _release_peers(host: Node, guest: Node) -> void:
	for game in [guest, host]:
		var branch: Node = game.get_parent()
		game.free()
		Vest.get_tree().set_multiplayer(null, branch.get_path())
		branch.free()


func _wait_for(check: Callable) -> bool:
	var end := Time.get_ticks_msec() + 4000
	while not check.call():
		if Time.get_ticks_msec() >= end:
			return false
		await Vest.get_tree().process_frame
	return true


func _join(host: Node, guest: Node) -> bool:
	if not host.party.peer:
		host.party.port = 0
		host._start(true)
	if not host.party.peer:
		return false
	guest.party.port = host.party.peer.host.get_local_port()
	guest._start(false)
	return await _wait_for(func(): return guest.party.paired and host.party.paired)


func _equal_fog(host: Node, guest: Node) -> bool:
	var codec := EdgarFogCodec.new()
	return codec.encode(host.fog.field) == codec.encode(guest.fog.field)


func _walk(game: Node, target: Vector2i) -> void:
	for cell in game.vault.route(game.cell, target):
		game._step(cell - game.cell)


func test_project_host_can_pair_with_a_standalone_scene_and_leave_by_switching() -> void:
	var branch := _viewport("Project")
	var examples := preload("res://examples/examples.tscn").instantiate()
	examples.start_page = 6
	branch.add_child(examples)
	var guest := _peer("Standalone", 6)
	var joined := await _join(examples.active, guest)
	expect_equal(joined, true)
	if joined:
		expect_equal(examples.active.cell, guest.remote_cell)
		examples.select(0)
		await Vest.get_tree().process_frame
		expect_equal(examples.active.hud.page, 0)
		expect_equal(await _wait_for(func(): return not guest.party.peer), true)
	branch.free()
	var standalone: Node = guest.get_parent()
	guest.free()
	Vest.get_tree().set_multiplayer(null, standalone.get_path())
	standalone.free()


func test_late_join_masks_positions_keys_and_authority_on_reroll() -> void:
	var host := _peer("Server", 6)
	var guest := _peer("Client", 6)
	expect_not_equal(host.get_viewport(), guest.get_viewport())
	expect_not_equal(host.get_world_2d(), guest.get_world_2d())
	expect_not_equal(host.get_viewport(), Vest.get_tree().root)
	var transfers := []
	host.sync.published.connect(func(serial, _count, _bytes): transfers.append(serial))
	host._generate(8)
	_walk(host, host.vault.keys[0])
	expect_equal(host.hud.count, 1)
	expect_equal(host.sync.field, null)
	expect_equal(host.sync.flush(true), 0)
	var joined := await _join(host, guest)
	expect(joined)
	if joined:
		expect(await _wait_for(func(): return _equal_fog(host, guest)))
		await Vest.get_tree().process_frame
		expect_equal(transfers, [1])
		expect_not(host.sync.pending)
		expect_equal(host.chart.veil.field, host.fog.field)
		expect_equal(guest.chart.veil.field, guest.fog.field)
		expect_equal(host.chart.veil.field.snapshot(), guest.chart.veil.field.snapshot())
		expect("PKT" in host.hud.detail)
		expect_equal(host.edgar_renderer.layout, guest.edgar_renderer.layout)
		expect_equal(guest.hud.count, 1)
		expect_equal(host.remote_cell, guest.cell)
		expect_equal(guest.remote_cell, host.cell)
		expect(guest.player.guest)
		expect_not(host.player.guest)
		guest._generate(22)
		expect_equal(guest.edgar_renderer.seed, 8)
		host._generate(7)
		expect(await _wait_for(func(): return guest.edgar_renderer.seed == 7 and _equal_fog(host, guest)))
		expect_equal(guest.vault.collected, 0)
		var from: Vector2i = guest.cell
		guest._step(Vector2i.RIGHT)
		expect(await _wait_for(func(): return not guest.party.waiting and guest.cell != from))
		expect_equal(host.remote_cell, guest.cell)
		expect_equal(guest.cell, from + Vector2i.RIGHT)
		expect(await _wait_for(func(): return _equal_fog(host, guest)))
		guest.party.close()
		expect(await _wait_for(func(): return not host.companion.visible))
		expect_equal(host.sync.field, null)
		expect_equal(guest.sync.field, null)
		expect_not(guest.player.guest)
		expect(await _join(host, guest))
		expect(await _wait_for(func(): return _equal_fog(host, guest)))
	_release_peers(host, guest)


func test_manual_fog_does_not_delay_movement_and_rejects_invalid_commands() -> void:
	var host := _peer("Server", 1)
	var guest := _peer("Client", 1)
	host.sync.timing = EdgarFogSync.Timing.MANUAL
	host.sync.max_packet_bytes = 64
	host.sync.codec.compress = false
	var joined := await _join(host, guest)
	expect(joined)
	if joined:
		expect(await _wait_for(func(): return _equal_fog(host, guest)))
		var before: Vector2i = host.remote_cell
		var seen: PackedByteArray = guest.chart.veil.field.snapshot()
		guest.party._request_step.rpc_id(1, host.generation, Vector2i(30, 0))
		guest.party._request_step.rpc_id(1, host.generation - 1, Vector2i.UP)
		guest._step(Vector2i.RIGHT)
		expect(await _wait_for(func(): return not guest.party.waiting))
		expect_equal(host.remote_cell, before + Vector2i.RIGHT)
		expect_equal(guest.cell, host.remote_cell)
		expect_not(_equal_fog(host, guest))
		expect_equal(guest.chart.veil.field.snapshot(), seen)
		var bytes: int = host.sync.flush()
		expect(bytes > 64)
		expect(await _wait_for(func(): return _equal_fog(host, guest)))
		expect("FOG %d B" % bytes in host.hud.detail)
		expect_equal(guest.sync.revision, host.sync.revision)
		expect("FOG REV %d" % host.sync.revision in guest.hud.detail)
		expect_equal(host.chart.veil.field, host.fog.field)
		expect_equal(guest.chart.veil.field, guest.fog.field)
		expect_equal(host.chart.veil.field.snapshot(), guest.chart.veil.field.snapshot())
		host.sync.timing = EdgarFogSync.Timing.INTERVAL
		host.sync.interval = 0.06
		var next: int = host.sync.revision + 1
		host._step(Vector2i.DOWN)
		expect("0.06 S" in host.hud.status)
		# The guest still sees the same cells. Only the position should change.
		expect(await _wait_for(func(): return guest.remote_cell == host.cell and not host.sync.pending))
		expect_equal(guest.sync.revision, next - 1)
		expect(_equal_fog(host, guest))
		host._step(Vector2i.DOWN)
		expect(await _wait_for(func(): return guest.sync.revision == next and _equal_fog(host, guest)))
	_release_peers(host, guest)


func test_per_peer_loaded_sets_and_disconnect_unloads_remote_rooms() -> void:
	var host := _peer("Server", 2)
	var guest := _peer("Client", 2)
	_walk(host, host.vault.centers.Shrine)
	expect_not(host.rooms.chunks.Entry.is_loaded())
	# The host can choose a grace period without changing the guest's settings.
	expect_not_equal(host.streaming, guest.streaming)
	host.streaming.unload_delay = 0.4
	expect_equal(guest.streaming.unload_delay, 0.0)
	var joined := await _join(host, guest)
	expect(joined)
	if joined:
		expect(await _wait_for(func(): return host.rooms.chunks.Entry.is_loaded()))
		expect(host.rooms.chunks.Shrine.is_loaded())
		expect(guest.rooms.chunks.Entry.is_loaded())
		expect_not(guest.rooms.chunks.Shrine.is_loaded())
		guest.streaming.room_hops = 1
		expect(guest.rooms.chunks.Gallery.is_loaded())
		expect_not(guest.rooms.chunks.Library.is_loaded())
		expect_equal(host.streaming.room_hops, 0)
		guest.tuner.toggle()
		expect("U LOCAL" in guest.hud.status)
		var key := InputEventKey.new()
		key.keycode = KEY_U
		key.pressed = true
		guest._unhandled_input(key)
		expect("U TEAM" in guest.hud.status)
		expect(guest.rooms.chunks.Shrine.is_loaded())
		expect(guest.rooms.chunks.Library.is_loaded())
		guest._unhandled_input(key)
		expect_not(guest.rooms.chunks.Library.is_loaded())
		expect_not(guest.rooms.chunks.Shrine.is_loaded())
		guest.party.close()
		expect(await _wait_for(func(): return host.rooms.chunks.Entry.unload_pending))
		expect(host.rooms.chunks.Entry.is_loaded())
		expect(await _wait_for(func(): return not host.rooms.chunks.Entry.is_loaded()))
		expect(host.rooms.chunks.Shrine.is_loaded())
	_release_peers(host, guest)


func test_guest_can_continue_offline_and_host_after_server_disconnects() -> void:
	var host := _peer("Server", 6)
	var guest := _peer("Client", 6)
	host.sync.timing = EdgarFogSync.Timing.MANUAL
	var joined := await _join(host, guest)
	expect(joined)
	if joined:
		expect(await _wait_for(func(): return guest.sync.revision == 1))
		guest._step(Vector2i.RIGHT)
		host.party.close()
		expect(await _wait_for(func(): return not guest.party.peer))
		expect_not(guest.party.waiting)
		expect_not(guest.companion.visible)
		expect_equal(guest.sync.field, null)
		var position: Vector2i = guest.cell
		guest._step(Vector2i.DOWN)
		expect_equal(guest.cell, position + Vector2i.DOWN)
		expect_equal(guest.fog.field.state_at(guest.cell - guest.fog_origin), EdgarFogGrid.State.VISIBLE)
		guest._generate(16)
		expect(await _join(guest, host))
		expect(await _wait_for(func(): return _equal_fog(guest, host)))
		expect_equal(host.edgar_renderer.seed, 16)
		expect(guest.party.hosting and host.party.guest)
	_release_peers(host, guest)


func test_mismatched_example_does_not_share_a_map() -> void:
	var host := _peer("Server", 1)
	var guest := _peer("Client", 2)
	host.party.port = 0
	host._start(true)
	guest.party.port = host.party.peer.host.get_local_port()
	guest._start(false)
	expect(await _wait_for(func(): return guest.party.peer == null))
	expect_not(host.party.paired)
	expect_not(guest.companion.visible)
	_release_peers(host, guest)


func test_movement_batch_preserves_acks_and_suppresses_blocked_host_steps() -> void:
	var host := _peer("Server", 6)
	var guest := _peer("Client", 6)
	var states := []
	guest.party.state_received.connect(func(a, b, _keys, _won, _timing, ack): states.append([a, b, ack]))
	var joined := await _join(host, guest)
	expect(joined)
	if joined:
		expect(await _wait_for(func(): return guest.sync.revision == 1))
		expect_equal(states.size(), 1)
		var revision: int = host.sync.revision
		host._step(Vector2i.ZERO)
		expect_not(host.party.is_processing())
		expect_equal(host.sync.revision, revision)
		host._request(Vector2i.RIGHT)
		host._physics_process(0.2)
		host._step(Vector2i.DOWN)
		expect(await _wait_for(func(): return guest.cell == host.remote_cell and guest.remote_cell == host.cell))
		expect_equal(states.size(), 2)
		expect_equal(states.back(), [host.cell, host.remote_cell, true])
		expect(await _wait_for(func(): return _equal_fog(host, guest)))
		# Reach the top wall of the chamber. A refused input still needs an ack.
		var up := Vector2i.UP
		for i in 8:
			var cell: Vector2i = guest.cell
			guest._step(up)
			expect(await _wait_for(func(): return not guest.party.waiting))
			if guest.cell == cell:
				break
		expect_not(guest.vault.floor_map.can_step(guest.cell, guest.cell + up) and not guest.vault.blocked(guest.cell + up))
		expect(states.back()[2])
		var old: Vector2i = guest.cell
		guest._step(Vector2i.DOWN)
		expect(await _wait_for(func(): return guest.cell != old and not guest.party.waiting))
	_release_peers(host, guest)


func test_distinct_walkable_maps_reject_the_same_seed_before_applying_state() -> void:
	var host := _peer("Server", 6)
	var guest := _peer("Client", 6)
	var states := []
	guest.party.state_received.connect(func(_a, _b, _keys, _won, _timing, _ack): states.append(true))
	host.vault.obstacles[host.cell + Vector2i.LEFT] = true
	expect_not_equal(host.vault.layout_stamp(), guest.vault.layout_stamp())
	host.party.port = 0
	host._start(true)
	guest.party.port = host.party.peer.host.get_local_port()
	guest._start(false)
	expect(await _wait_for(func(): return guest.party.peer == null))
	expect("MAP MISMATCH" in guest.hud.status)
	expect_empty(states)
	expect_not(guest.companion.visible)
	expect_equal(guest.sync.field, null)
	expect(await _wait_for(func(): return not host.party.paired))
	_release_peers(host, guest)


func test_slow_snapshot_does_not_block_steps_or_survive_a_reroll() -> void:
	var host := _peer("Server", 6)
	var guest := _peer("Client", 6)
	host.sync.max_packet_bytes = 64
	host.sync.max_bytes_per_second = 64
	host.sync.timing = EdgarFogSync.Timing.MANUAL
	host.sync.codec.compress = false
	var joined := await _join(host, guest)
	expect(joined)
	if joined:
		expect(host.sync.transmitting)
		var start: Vector2i = guest.cell
		guest._step(Vector2i.RIGHT)
		expect(await _wait_for(func(): return guest.cell != start and not guest.party.waiting))
		expect_equal(guest.sync.revision, 0)
		expect_equal(host.remote_cell, guest.cell)
		host._generate(16)
		host.sync.max_bytes_per_second = 16384
		expect(await _wait_for(func(): return guest.edgar_renderer.seed == 16 and guest.sync.revision == 1))
		expect(_equal_fog(host, guest))
		expect_equal(host.remote_cell, guest.cell)
		expect_not(host.sync.pending)
	_release_peers(host, guest)


func test_reader_recovery_uses_a_coalesced_snapshot_even_in_manual_mode() -> void:
	var host := _peer("Server", 1)
	var guest := _peer("Client", 1)
	host.sync.timing = EdgarFogSync.Timing.MANUAL
	var joined := await _join(host, guest)
	expect(joined)
	if joined:
		expect(await _wait_for(func(): return guest.sync.revision == 1))
		# Drop the baseline locally. The delta must trigger one repair over RPC.
		guest.sync.bind_field(guest.fog.field, guest.generation, false)
		host.fog.field.paint_circle(Vector2i.ZERO)
		host.sync.flush()
		expect(await _wait_for(func(): return guest.sync.revision == 3))
		expect(_equal_fog(host, guest))
		for i in 12:
			guest.party.request_snapshot()
		expect(await _wait_for(func(): return guest.sync.revision == 4))
		expect_not(host.sync.pending)
		expect_not(host._resync_requested)
		expect(_equal_fog(host, guest))
	_release_peers(host, guest)
