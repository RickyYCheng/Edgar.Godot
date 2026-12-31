# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

extends VestTest

const _FogSync := preload("res://examples/shared/network/fog/fog_sync.gd")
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


func _peer(label: String, page: int, omit: Array[NodePath] = []) -> Node:
	var branch := _viewport(label)
	var game: Node = load(Guide.SCENES[page]).instantiate()
	for path in omit:
		game.get_node(path).free()
	branch.add_child(game)
	return game


func _release_peers(host: Node, guest: Node) -> void:
	for game in [guest, host]:
		var branch: Node = game.get_parent()
		game.free()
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
	return await _wait_for(func(): return guest.party.map_ready and host.party.map_ready)


func _equal_fog(host: Node, guest: Node) -> bool:
	var data_format := EdgarFogDataFormat.new()
	return data_format.encode(host.fog.field) == data_format.encode(guest.fog.field)


func _walk(game: Node, target: Vector2i) -> void:
	for cell in game.vault.route(game.cell, target):
		game._step(cell - game.cell)


func test_gallery_preserves_an_existing_multiplayer_context_across_switches() -> void:
	var branch := _viewport("CustomSession")
	var api := SceneMultiplayer.new()
	Vest.get_tree().set_multiplayer(api, branch.get_path())
	var gallery := preload("res://examples/examples.tscn").instantiate()
	branch.add_child(gallery)
	for index in [0, 2, 6, 1, 0]:
		gallery.select(index)
		await Vest.get_tree().process_frame
		expect_equal(gallery.active.multiplayer, api)
	gallery.free()
	expect_equal(branch.multiplayer, api)
	Vest.get_tree().set_multiplayer(null, branch.get_path())
	branch.free()


func test_a_demo_cannot_take_over_or_close_an_existing_session() -> void:
	var tree := Vest.get_tree()
	var branch := _viewport("CustomConnection")
	var api := SceneMultiplayer.new()
	var application := ENetMultiplayerPeer.new()
	expect_equal(application.create_server(0, 1), OK)
	api.multiplayer_peer = application
	tree.set_multiplayer(api, branch.get_path())
	var demo: Node = load(Guide.SCENES[1]).instantiate()
	branch.add_child(demo)
	demo.party.port = 0
	expect_equal(demo.party.start(true), ERR_ALREADY_IN_USE)
	expect_equal(demo.party.attach(application), ERR_ALREADY_IN_USE)
	demo.free()
	expect_equal(api.multiplayer_peer, application)
	expect_equal(application.get_connection_status(), MultiplayerPeer.CONNECTION_CONNECTED)
	api.multiplayer_peer = null
	tree.set_multiplayer(null, branch.get_path())
	application.close()
	branch.free()


func test_leaving_after_the_application_switches_sessions_keeps_the_new_peer() -> void:
	var game := _peer("ReplacedSession", 1)
	game.party.port = 0
	expect_equal(game.party.start(true), OK)
	var old: MultiplayerPeer = game.party.peer
	var replacement := OfflineMultiplayerPeer.new()
	game.multiplayer.multiplayer_peer = replacement
	game.party.close()
	expect_equal(game.multiplayer.multiplayer_peer, replacement)
	expect_equal(old.get_connection_status(), MultiplayerPeer.CONNECTION_DISCONNECTED)
	game.get_parent().free()


func test_a_replacement_multiplayer_api_survives_the_scene_that_opened_the_old_one() -> void:
	var tree := Vest.get_tree()
	var game := _peer("SwappedAPI", 1)
	var branch := game.get_parent()
	var original := game.multiplayer
	var previous := original.multiplayer_peer
	game.party.port = 0
	expect_equal(game.party.start(true), OK)
	var replacement := SceneMultiplayer.new()
	var scope := game.get_path()
	# Native synchronizers must unregister from the API they started on
	# before the application can replace its replication adapter.
	game.get_node("Party/Round/Sync").free()
	tree.set_multiplayer(replacement, scope)
	game.free()
	expect_equal(tree.get_multiplayer(scope), replacement)
	expect_equal(original.multiplayer_peer, previous)
	tree.set_multiplayer(null, scope)
	branch.free()


func test_cancelling_a_join_before_authority_changes_keeps_the_application_offline() -> void:
	var game := _peer("CancelJoin", 6)
	var previous := game.multiplayer.multiplayer_peer
	var server := ENetMultiplayerPeer.new()
	var client := ENetMultiplayerPeer.new()
	expect_equal(server.create_server(0, 1), OK)
	expect_equal(client.create_client("127.0.0.1", server.host.get_local_port()), OK)
	game.party.joining.connect(game.party.close.bind("CANCELLED"), CONNECT_ONE_SHOT)
	expect_equal(game.party.attach(client), ERR_SKIP)
	expect_equal(game.party.peer, null)
	expect_equal(game.multiplayer.multiplayer_peer, previous)
	expect_equal(client.get_connection_status(), MultiplayerPeer.CONNECTION_DISCONNECTED)
	expect_equal(game.bats.get_child_count(), 3)
	server.close()
	game.get_parent().free()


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


func test_a_host_without_views_can_publish_to_a_map_only_guest() -> void:
	var host := _peer("Server", 1, [^"World/Fog", ^"Minimap/Veil"])
	var guest := _peer("Client", 1, [^"World/Fog"])
	expect_not(host.chart.fogged)
	expect(guest.chart.fogged)
	expect_not("F BRUSH" in guest.hud.hints)
	var joined := await _join(host, guest)
	expect(joined)
	if joined:
		expect(await _wait_for(func(): return _equal_fog(host, guest)))
		expect_equal(guest.chart.veil.field, guest.fog.field)
		expect_equal(host.sync.field, host.fog.field)
		host._generate(7)
		expect(await _wait_for(func(): return host.party.map_ready and _equal_fog(host, guest)))
		expect_equal(guest.chart.veil.field, guest.fog.field)
		expect_equal(guest.fog.state_at(guest.cell), EdgarFogGrid.State.VISIBLE)
	_release_peers(host, guest)


func test_replication_of_player_cells_can_drive_local_sight_without_a_fog_transport() -> void:
	var host := _peer("Server", 1, [^"FogSync"])
	var guest := _peer("Client", 1, [^"FogSync", ^"Minimap/Veil"])
	_walk(host, host.vault.centers.Gallery)
	host.fog.field.paint_circle(Vector2i.ZERO)
	var joined := await _join(host, guest)
	expect(joined)
	if joined:
		expect_equal(guest.fog.world_view.field, guest.fog.field)
		expect_equal(guest.fog.state_at(host.cell), EdgarFogGrid.State.VISIBLE)
		expect_equal(guest.fog.state_at(guest.cell), EdgarFogGrid.State.VISIBLE)
		expect_equal(guest.fog.field.state_at(Vector2i.ZERO), EdgarFogGrid.State.HIDDEN)
		expect_not(_equal_fog(host, guest))
		expect_not(guest.chart.fogged)
		guest._step(Vector2i.RIGHT)
		expect(await _wait_for(func(): return not guest.party.waiting))
		expect_equal(guest.fog.state_at(host.remote_cell), EdgarFogGrid.State.VISIBLE)
	_release_peers(host, guest)


func test_manual_fog_does_not_delay_movement_and_rejects_invalid_commands() -> void:
	var host := _peer("Server", 1)
	var guest := _peer("Client", 1)
	host.sync.timing = _FogSync.Timing.MANUAL
	host.sync.max_packet_bytes = 64
	host.sync.data_format.compress = false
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
		host.sync.timing = _FogSync.Timing.INTERVAL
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
	expect_not_equal(host.stream_config, guest.stream_config)
	host.stream_config.unload_delay = 0.4
	expect_equal(guest.stream_config.unload_delay, 0.0)
	var joined := await _join(host, guest)
	expect(joined)
	if joined:
		expect(await _wait_for(func(): return host.rooms.chunks.Entry.is_loaded()))
		expect(host.rooms.chunks.Shrine.is_loaded())
		expect(guest.rooms.chunks.Entry.is_loaded())
		expect_not(guest.rooms.chunks.Shrine.is_loaded())
		guest.stream_config.room_hops = 1
		expect(guest.rooms.chunks.Gallery.is_loaded())
		expect_not(guest.rooms.chunks.Library.is_loaded())
		expect_equal(host.stream_config.room_hops, 0)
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
	host.sync.timing = _FogSync.Timing.MANUAL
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
		expect_equal(guest.fog.field.state_at(guest.cell - guest.fog.origin), EdgarFogGrid.State.VISIBLE)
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


func test_first_input_from_a_map_accepted_listener_cannot_overtake_the_handshake() -> void:
	var host := _peer("Server", 1)
	var guest := _peer("Client", 1)
	var commands := []
	host.party.move_requested.connect(func(dir): commands.append(dir))
	guest.party.map_accepted.connect(guest.party.request_move.bind(Vector2i.RIGHT), CONNECT_ONE_SHOT)
	var joined := await _join(host, guest)
	expect(joined)
	if joined:
		expect(await _wait_for(func(): return not guest.party.waiting))
		expect_equal(commands, [Vector2i.RIGHT])
		expect_equal(guest.cell, host.remote_cell)
	_release_peers(host, guest)


func test_delayed_round_cannot_restore_the_previous_map_after_a_reroll() -> void:
	var host := _peer("Server", 1)
	var guest := _peer("Client", 1)
	var joined := await _join(host, guest)
	expect(joined)
	if joined:
		var old: int = host.generation
		host._generate(host.edgar_renderer.seed)
		expect(await _wait_for(func(): return host.party.map_ready and guest.generation > old))
		var history: EdgarFogGrid = guest.fog.field
		guest.party.state.generation = old
		guest.party.apply_round()
		expect_equal(guest.generation, host.generation)
		expect_equal(guest.party.generation, host.generation)
		expect_equal(guest.fog.field, history)
	_release_peers(host, guest)


func test_a_tick_based_adapter_cannot_rewind_or_acknowledge_an_unrelated_input() -> void:
	var host := _peer("Server", 1)
	var guest := _peer("Client", 1)
	var joined := await _join(host, guest)
	expect(joined)
	if joined:
		var updates := []
		var party: Node = guest.party
		party.state_received.connect(func(_a, _b, _keys, _won, ack): updates.append(ack))
		party.waiting = true
		party.apply_round(100)
		party.state.moves_processed = 1
		party.state.guest_cell += Vector2i.RIGHT
		party.apply_round(99)
		party.apply_round(100)
		expect(party.waiting)
		expect_equal(guest.cell, host.remote_cell)
		party.apply_round(101)
		expect_not(party.waiting)
		expect_equal(guest.cell, host.remote_cell + Vector2i.RIGHT)
		party.state.moves_processed = 0
		party.apply_round(102)
		expect_equal(updates, [false, true])
	_release_peers(host, guest)


func test_movement_batch_preserves_acks_and_suppresses_blocked_host_steps() -> void:
	var host := _peer("Server", 6)
	var guest := _peer("Client", 6)
	var states := []
	guest.party.state_received.connect(func(a, b, _keys, _won, ack): states.append([a, b, ack]))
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
	var spawned := []
	guest.get_node("Spawner").spawned.connect(func(actor): spawned.append(actor.name))
	guest.party.state_received.connect(func(_a, _b, _keys, _won, _ack): states.append(true))
	host.vault.obstacles[host.cell + Vector2i.LEFT] = true
	expect_not_equal(host.vault.layout_stamp(), guest.vault.layout_stamp())
	host.party.port = 0
	host._start(true)
	guest.party.port = host.party.peer.host.get_local_port()
	guest._start(false)
	expect(await _wait_for(func(): return guest.party.peer == null))
	expect("MAP MISMATCH" in guest.hud.status)
	expect_empty(states)
	expect_empty(spawned)
	expect_not(guest.companion.visible)
	expect_equal(guest.sync.field, null)
	expect(await _wait_for(func(): return not host.party.paired))
	_release_peers(host, guest)


func test_slow_snapshot_does_not_block_steps_or_survive_a_reroll() -> void:
	var host := _peer("Server", 6)
	var guest := _peer("Client", 6)
	host.sync.max_packet_bytes = 64
	host.sync.max_bytes_per_second = 64
	host.sync.timing = _FogSync.Timing.MANUAL
	host.sync.data_format.compress = false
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
	host.sync.timing = _FogSync.Timing.MANUAL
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
			guest.sync.request_snapshot()
		expect(await _wait_for(func(): return guest.sync.revision == 4))
		expect_not(host.sync.pending)
		expect_not(host.sync.pending_request)
		expect(_equal_fog(host, guest))
	_release_peers(host, guest)


func _only_current_room(game: Node) -> void:
	game.include_companion = false
	game.stream_config.unload_delay = 0.0
	game.stream_config.preload_margin = 0.0
	game.stream_config.unload_margin = 0.0
	game.stream_config.include_viewport = false
	game._refresh_rooms()


func test_patrol_and_room_interest_run_without_scene_replication() -> void:
	var branch := _viewport("Local")
	var game: Node = load(Guide.SCENES[6]).instantiate()
	game.get_node("Spawner").free()
	game.get_node("Party/Round/Sync").free()
	branch.add_child(game)
	expect_empty(game.find_children("*", "MultiplayerSynchronizer", true, false))
	expect_empty(game.find_children("*", "MultiplayerSpawner", true, false))
	var bat: Node = game.bats.get_node("EntryBat")
	var check: Callable = game.bats.interest.is_visible.bind(bat.name)
	game.bats.interest.set_observer_rooms(0, ["Entry"])
	expect(check.call(0))
	bat.cell = game.vault.centers.Gallery
	expect_not(check.call(0))
	game.bats.interest.set_observer_rooms(0, ["Gallery"])
	expect(check.call(0))
	game.bats.remove_child(bat)
	expect_not(check.call(0))
	bat.cell = game.vault.centers.Entry
	bat.cell = game.vault.centers.Gallery
	expect_not(check.call(0))
	bat.free()
	branch.free()


func test_bats_follow_guest_rooms_while_the_server_renders_a_different_room() -> void:
	var host := _peer("Server", 6)
	var guest := _peer("Client", 6)
	_only_current_room(host)
	_only_current_room(guest)
	for actor in host.bats.get_children():
		actor.set_physics_process(false)
	var bat: Node = host.bats.get_node("EntryBat")
	bat.health = 1
	_walk(host, host.vault.centers.Shrine)
	var joined := await _join(host, guest)
	expect(joined)
	if joined:
		expect_not(host.rooms.chunks.Entry.is_loaded())
		expect(guest.rooms.chunks.Entry.is_loaded())
		expect_not(guest.rooms.chunks.Shrine.is_loaded())
		var present := await _wait_for(func(): return guest.bats.has_node("EntryBat"))
		expect(present)
		if present:
			expect_equal(guest.bats.get_child_count(), 1)
			var copy: Node = guest.bats.get_node("EntryBat")
			expect_equal(copy.health, 1)
			expect_equal(copy.cell, bat.cell)
			expect_not(bat.visible)
			expect_equal(copy.get_multiplayer_authority(), 1)
			bat.cell = host.vault.entry + Vector2i(2, 0)
			expect(await _wait_for(func(): return copy.cell == bat.cell))
			# Change the loaded set independently of the host's presentation.
			guest.include_companion = true
			guest._refresh_rooms()
			expect(await _wait_for(func(): return guest.bats.has_node("ShrineBat")))
			guest.include_companion = false
			guest._refresh_rooms()
			expect(await _wait_for(func(): return not guest.bats.has_node("ShrineBat")))
			# The same authority keeps simulating across a despawn and re-entry.
			bat.cell = host.vault.centers.Gallery
			expect(await _wait_for(func(): return not guest.bats.has_node("EntryBat")))
			expect_equal(host.bats.get_node("EntryBat"), bat)
			bat.cell = host.vault.entry
			expect(await _wait_for(func(): return guest.bats.has_node("EntryBat")))
			expect_equal(guest.bats.get_node("EntryBat").health, 1)
			expect_equal(guest.bats.get_node("EntryBat").cell, host.vault.entry)
	_release_peers(host, guest)


func test_guest_strikes_are_authoritative_and_death_persists_until_the_next_map() -> void:
	var host := _peer("Server", 6)
	var guest := _peer("Client", 6)
	var bat: Node = host.bats.get_node("EntryBat")
	bat.set_physics_process(false)
	var joined := await _join(host, guest)
	expect(joined)
	if joined and await _wait_for(func(): return guest.bats.has_node("EntryBat")):
		var epoch: int = host.generation
		guest.actions._request_hit.rpc_id(1, epoch - 1)
		guest._step(Vector2i.RIGHT)
		expect(await _wait_for(func(): return not guest.party.waiting))
		expect_equal(bat.health, 2)
		guest.actions._request_hit.rpc_id(1, epoch)
		guest.actions._request_hit.rpc_id(1, epoch)
		expect(await _wait_for(func(): return guest.bats.get_node("EntryBat").health == 1))
		expect_equal(bat.health, 1)
		expect_equal(host.bats.get_node("ShrineBat").health, 2)
		host._strike(false)
		expect(await _wait_for(func(): return not guest.bats.has_node("EntryBat")))
		expect_not(host.bats.has_node("EntryBat"))
		guest.party.close()
		expect(await _wait_for(func(): return not host.party.paired))
		expect_equal(guest.bats.get_child_count(), 3)
		expect(await _join(host, guest))
		expect(await _wait_for(func(): return host.bats.interest.has_room(host.party.remote_id, "Entry")))
		expect_not(guest.bats.has_node("EntryBat"))
		host._generate(16)
		expect(await _wait_for(func(): return guest.generation != epoch and guest.bats.has_node("EntryBat")))
		var fresh: Node = guest.bats.get_node("EntryBat")
		expect_equal(fresh.generation, host.generation)
		expect_equal(fresh.health, 2)
		expect_equal(guest.bats.get_child_count(), 1)
	else:
		fail("The guest did not receive the initial bat.")
	_release_peers(host, guest)


func test_a_patrol_crosses_two_doors_without_respawning_for_a_continuous_observer() -> void:
	var host := _peer("Server", 6)
	var guest := _peer("Client", 6)
	_only_current_room(guest)
	guest.stream_config.room_hops = 1
	var bat: Node = host.bats.get_node("EntryBat")
	bat.set_physics_process(false)
	var events := []
	guest.get_node("Spawner").spawned.connect(func(actor): events.append(actor.name))
	guest.get_node("Spawner").despawned.connect(func(actor): events.append(actor.name))
	var joined := await _join(host, guest)
	expect(joined)
	if joined and await _wait_for(func(): return guest.bats.has_node("EntryBat")):
		var replica: Node = guest.bats.get_node("EntryBat")
		# A corrected position within the same frame must not despawn the bat.
		var initial: Vector2i = bat.cell
		bat.cell = host.vault.centers.Library
		bat.cell = initial
		bat.health = 1
		expect(await _wait_for(func():
			return guest.bats.has_node("EntryBat") and guest.bats.get_node("EntryBat").health == 1
		))
		expect_equal(events, [&"EntryBat"])
		expect_equal(guest.bats.get_node("EntryBat"), replica)
		if not is_instance_valid(replica):
			_release_peers(host, guest)
			return
		var visited := {}
		for i in bat.route.size() - 1:
			bat._physics_process(bat.STEP)
			visited[host.vault.floor_map.room_at(bat.cell)] = true
			if not await _wait_for(func(): return is_instance_valid(replica) and replica.cell == bat.cell):
				fail("The replica was replaced or stopped receiving patrol positions.")
				break
		expect_equal(visited.size(), 3)
		expect_equal(events, [&"EntryBat"])
		expect_equal(guest.bats.get_node("EntryBat"), replica)
		# The client has Gallery loaded but the host may restrict its reach.
		host.replication_hops = 0
		expect(await _wait_for(func(): return not guest.bats.has_node("EntryBat")))
		expect(guest.rooms.chunks.Gallery.is_loaded())
		guest.actions._request_rooms.rpc_id(1, host.generation, PackedStringArray(["Gallery", "Invalid"]))
		guest.actions._request_rooms.rpc_id(1, host.generation - 1, PackedStringArray(["Entry"]))
		guest._step(Vector2i.RIGHT)
		expect(await _wait_for(func(): return not guest.party.waiting))
		expect_not(host.bats.interest.has_room(host.party.remote_id, "Gallery"))
		expect_not(host.bats.interest.has_room(host.party.remote_id, "Invalid"))
		expect_not(host.bats.interest.has_room(host.party.remote_id, "Entry"))
		host.replication_hops = 1
		expect(await _wait_for(func(): return guest.bats.has_node("EntryBat")))
		expect_equal(guest.bats.get_node("EntryBat").cell, bat.cell)
		expect_equal(events.size(), 3)
	else:
		fail("Missing patrol.")
	_release_peers(host, guest)


func test_delayed_disconnect_cannot_close_a_replacement_connection() -> void:
	var game := _peer("Replacement", 1)
	var party: Node = game.party
	var server := ENetMultiplayerPeer.new()
	expect_equal(server.create_server(0, 1), OK)
	party.port = server.host.get_local_port()
	var api := game.multiplayer
	# Godot can still deliver the remaining slots after the first listener
	# has disconnected them and opened another session on the same API.
	api.server_disconnected.connect(func():
		party.close("")
		party.port = 0
		expect_equal(party.start(true), OK)
	, CONNECT_ONE_SHOT)
	expect_equal(party.start(false), OK)
	var old: MultiplayerPeer = party.peer
	api.server_disconnected.emit()
	server.close()
	expect(party.hosting)
	expect_not_equal(party.peer, old)
	expect_equal(api.multiplayer_peer, party.peer)
	game.get_parent().free()


func test_two_wicks_reenters_with_a_fresh_session_and_live_patrols() -> void:
	var host := _peer("Remount", 6)
	var guest := _peer("Partner", 6)
	_only_current_room(host)
	_only_current_room(guest)
	var branch := host.get_parent()
	var bat: Node = host.bats.get_node("EntryBat")
	bat.set_physics_process(false)
	bat.health = 1
	var adapter: Node = host.party.get_node("Round/Sync")
	var properties := adapter.get_node("Properties")
	var old_api: WeakRef = weakref(host.multiplayer)
	branch.remove_child(host)
	expect_not(properties.delta_synchronized.is_connected(host.party.apply_round))
	expect_not(properties.public_visibility)
	expect_not(host.party.map_accepted.has_connections())
	expect_not(host.sync.packet_ready.has_connections())
	expect_not(host.bats.interest.visibility_changed.has_connections())
	expect_not(host.stream_config.changed.has_connections())
	expect_not(bat.moved.has_connections())
	expect_equal(old_api.get_ref(), null)
	branch.add_child(host)
	bat.set_physics_process(false)
	expect_equal(bat.moved.get_connections().size(), 1)
	expect_equal(host.party.map_accepted.get_connections().size(), 1)
	expect_equal(host.sync.packet_ready.get_connections().size(), 1)
	expect_equal(host.get_node("Spawner").get_spawnable_scene_count(), 1)
	var joined := await _join(host, guest)
	expect(joined)
	if joined:
		expect(await _wait_for(func(): return guest.bats.has_node("EntryBat") and _equal_fog(host, guest)))
		if guest.bats.has_node("EntryBat"):
			expect_equal(guest.bats.get_node("EntryBat").health, 1)
	_release_peers(host, guest)


func test_reentering_a_connected_scene_restores_solo_play_before_reconnecting() -> void:
	var host := _peer("LiveHost", 6)
	var guest := _peer("LiveGuest", 6)
	var joined := await _join(host, guest)
	expect(joined)
	for game: Node in [guest, host]:
		if not joined:
			break
		expect(await _wait_for(func(): return guest.sync.revision > 0 and guest.bats.get_child_count() > 0))
		var parent := game.get_parent()
		var old_peer: MultiplayerPeer = game.party.peer
		parent.remove_child(game)
		expect_equal(old_peer.get_connection_status(), MultiplayerPeer.CONNECTION_DISCONNECTED)
		expect_equal(game.sync.field, null)
		parent.add_child(game)
		expect_not(game.companion.visible)
		expect_not(game.player.guest)
		expect_equal(game.bats.get_child_count(), 3)
		expect(await _wait_for(func(): return not host.party.paired and not guest.party.paired))
		joined = await _join(host, guest)
		expect(joined)
	_release_peers(host, guest)


func test_removing_the_spawn_adapter_cannot_publish_a_despawned_actors_properties() -> void:
	var host := _peer("ScopedHost", 6)
	var guest := _peer("ScopedGuest", 6)
	_only_current_room(host)
	_only_current_room(guest)
	for bat in host.bats.get_children():
		bat.set_physics_process(false)
	var joined := await _join(host, guest)
	expect(joined)
	if joined:
		expect(await _wait_for(func(): return guest.bats.has_node("EntryBat")))
		var adapter := host.get_node("Spawner")
		var authority := host.get_node("World/Bats/EntryBat")
		var sync := authority.get_node("Sync") as MultiplayerSynchronizer
		host.remove_child(adapter)
		expect_not(sync.public_visibility)
		expect_not(host.bats.interest.visibility_changed.has_connections())
		expect(await _wait_for(func(): return guest.bats.get_child_count() == 0))
		authority.health = 1
		# A wrongly retained synchronizer would still send a property delta.
		host.party.send_state(host.cell, host.remote_cell, 1, false, false)
		expect(await _wait_for(func(): return guest.vault.collected == 1))
		expect_equal(guest.bats.get_child_count(), 0)
		host.add_child(adapter)
		expect(await _wait_for(func():
			return guest.bats.has_node("EntryBat") and guest.bats.get_node("EntryBat").health == 1
		))
	_release_peers(host, guest)


class _RemoteRenderer extends EdgarRenderer2D:
	const MINE := preload("res://examples/scene_rooms/mine.edgar-graph")

	@rpc("authority", "call_remote", "reliable")
	func receive_seed(value: int) -> void:
		level = MINE
		seed = value
		generate_and_render()

	@rpc("authority", "call_remote", "reliable")
	func apply_layout(value: Dictionary) -> bool:
		# Only templates from this project can be used, even by the host.
		if not value.get("rooms") is Array or value.rooms.size() != MINE.nodes.size():
			return false
		for room in value.rooms:
			if not room is Dictionary or room.get("room") not in MINE.nodes or room.get("template") not in MINE.layers[0]:
				return false
		if not super(value):
			return false
		if is_multiplayer_authority():
			apply_layout.rpc(value)
		return true


func test_extending_the_renderer_supports_both_seed_and_layout_rpcs() -> void:
	var host := _peer("Server", 1)
	var guest := _peer("Client", 1)
	var sender := _RemoteRenderer.new()
	var receiver := _RemoteRenderer.new()
	sender.name = "SharedMap"
	receiver.name = "SharedMap"
	host.add_child(sender)
	guest.add_child(receiver)
	sender.level = _RemoteRenderer.MINE
	sender.seed = 42
	var events := []
	receiver.layout_generated.connect(func(_layout): events.append("layout"))
	receiver.render_completed.connect(func(): events.append("draw"))
	var joined := await _join(host, guest)
	expect(joined)
	if joined:
		var peer: int = host.party.remote_id
		# A regular local search enters the override, which forwards only the accepted layout.
		receiver.layout_generated.connect(receiver.render.unbind(1), CONNECT_ONE_SHOT)
		var data := sender.generate_layout()
		expect_not(data.is_empty())
		expect(await _wait_for(func(): return events.size() >= 2))
		expect_equal(events, ["layout", "draw"])
		expect_equal(receiver.level, null)
		expect_equal(receiver.generator, null)
		expect_equal(receiver.layout, data)
		expect_equal(receiver.anchor_offset, sender.anchor_offset)
		var unknown := data.duplicate(true)
		unknown.rooms[0].template = "res://unknown.tscn"
		expect_equal(sender.rpc_id(peer, &"apply_layout", unknown), OK)
		sender.seed = 17
		expect_equal(sender.rpc_id(peer, &"receive_seed", sender.seed), OK)
		expect(await _wait_for(func(): return events.size() >= 4))
		expect_equal(events, ["layout", "draw", "layout", "draw"])
		expect_equal(receiver.seed, 17)
		var local := EdgarRenderer2D.new()
		local.level = sender.level
		local.seed = sender.seed
		expect_equal(receiver.layout, local.generate_layout())
		local.free()
	_release_peers(host, guest)


class _MapView extends EdgarFogOfWar2D:
	var data_format := EdgarFogDataFormat.new()

	@rpc("authority", "call_remote", "reliable")
	func restore_map(bytes: PackedByteArray) -> void:
		data_format.apply(field, bytes)


func test_a_fog_view_subclass_can_share_exploration_without_the_example_channel() -> void:
	var host := _peer("Server", 1, [^"FogSync"])
	var guest := _peer("Client", 1, [^"FogSync"])
	var sender := _MapView.new()
	var receiver := _MapView.new()
	for view in [sender, receiver]:
		view.name = "Exploration"
		view.field = EdgarFogGrid.new(Vector2i(11, 7))
	host.add_child(sender)
	guest.add_child(receiver)
	var joined := await _join(host, guest)
	expect(joined)
	if joined:
		sender.field.paint_circle(Vector2i.ONE)
		sender.data_format.include_visibility = false
		var data := sender.data_format.encode(sender.field)
		expect_equal(sender.rpc_id(host.party.remote_id, &"restore_map", data), OK)
		expect(await _wait_for(func(): return sender.field.snapshot() == receiver.field.snapshot()))
		expect_equal(receiver.field.state_at(Vector2i.ONE), EdgarFogGrid.State.EXPLORED)
		expect_equal(sender.field.state_at(Vector2i.ONE), EdgarFogGrid.State.VISIBLE)
	_release_peers(host, guest)


class _SharedRenderer extends EdgarRenderer2D:
	@rpc("authority", "call_local", "reliable")
	func generate_and_render(map_seed: int = seed) -> bool:
		return super(map_seed)

	@rpc("authority", "call_local", "reliable")
	func apply_layout(value: Dictionary) -> bool:
		return super(value)


class _SharedFog extends EdgarFogOfWar2D:
	@rpc("authority", "call_local", "reliable")
	func unfog(coord: Vector2i, radius: int = 0) -> void:
		super(coord, radius)


func test_rpc_overrides_can_forward_directly_to_super_on_both_peers() -> void:
	var host := _peer("Server", 1, [^"FogSync"])
	var guest := _peer("Client", 1, [^"FogSync"])
	var maps: Array[_SharedRenderer] = []
	var views: Array[_SharedFog] = []
	var events := [[], []]
	for i in 2:
		var game := host if i == 0 else guest
		var map := _SharedRenderer.new()
		map.name = "Dungeon"
		map.level = preload("res://examples/scene_rooms/mine.edgar-graph")
		map.seed = 42 + i
		game.add_child(map)
		maps.append(map)
		var view := _SharedFog.new()
		view.name = "Sight"
		view.field = EdgarFogGrid.new(Vector2i(11, 7))
		game.add_child(view)
		views.append(view)
		var log: Array = events[i]
		map.layout_generated.connect(func(_layout): log.append("layout"))
		map.render_completed.connect(func(): log.append("render"))
		view.field.regions_changed.connect(func(_regions, _generation): log.append("sight"))
	var joined := await _join(host, guest)
	expect(joined)
	if joined:
		maps[0].generate_and_render.rpc(17)
		expect(await _wait_for(func(): return events[1].size() >= 2))
		expect_equal(maps[1].layout, maps[0].layout)
		expect_not(maps[1].layout.is_empty())
		expect_equal([maps[0].seed, maps[1].seed], [42, 43])
		maps[1].level = null
		var supplied := maps[0].layout.duplicate(true)
		supplied.rooms[0].position += Vector2(2, 1)
		maps[0].apply_layout.rpc(supplied)
		views[0].unfog.rpc(Vector2i(4, 3), 2)
		expect(await _wait_for(func(): return events[1].size() >= 4))
		for i in 2:
			expect_equal(events[i], ["layout", "render", "layout", "sight"])
			expect_equal(maps[i].layout, supplied)
			expect_equal(views[i].field.state_at(Vector2i(6, 3)), EdgarFogGrid.State.VISIBLE)
		expect_equal(maps[1].generator, null)
	_release_peers(host, guest)


func test_streaming_example_rebinds_its_current_preset_once_after_exit_callbacks() -> void:
	var game := _peer("SwitchConfig", 2)
	var branch := game.get_parent()
	var original: Resource = game.stream_config
	var next: Resource = original.duplicate()
	var replacement: Resource = original.duplicate()
	game.tuner.tree_exiting.connect(func(): game.stream_config = next, CONNECT_ONE_SHOT)
	game.rooms.tree_exiting.connect(func(): game.stream_config = replacement, CONNECT_ONE_SHOT)
	branch.remove_child(game)
	for config in [original, next, replacement]:
		expect_not(config.changed.has_connections())
	branch.add_child(game)
	expect_equal(game.stream_config, replacement)
	expect_equal(replacement.changed.get_connections().size(), 2)
	expect_not(original.changed.has_connections())
	expect_not(next.changed.has_connections())
	branch.free()
