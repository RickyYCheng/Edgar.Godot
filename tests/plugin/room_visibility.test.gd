# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

extends VestTest

class Stats extends RefCounted:
	var hp := 3


class Actor extends Node:
	var stats := Stats.new()
	var sync := MultiplayerSynchronizer.new()
	var received := 0

	func _init() -> void:
		sync.name = "Sync"
		sync.visibility_update_mode = MultiplayerSynchronizer.VISIBILITY_PROCESS_NONE
		var config := SceneReplicationConfig.new()
		var path := ^".:stats:hp"
		config.add_property(path)
		config.property_set_replication_mode(path, SceneReplicationConfig.REPLICATION_MODE_ON_CHANGE)
		sync.replication_config = config
		sync.delta_synchronized.connect(func(): received += 1)
		add_child(sync)


func _peer(label: String) -> Node:
	var tree := Vest.get_tree()
	var branch := Node.new()
	branch.name = label
	tree.root.add_child(branch)
	tree.set_multiplayer(SceneMultiplayer.new(), branch.get_path())
	for room in ["Crypt", "Shrine"]:
		var actor := Actor.new()
		actor.name = room
		branch.add_child(actor)
	return branch


func _close(branch: Node) -> void:
	branch.multiplayer.multiplayer_peer.close()
	for child in branch.get_children():
		child.free()
	Vest.get_tree().set_multiplayer(null, branch.get_path())
	branch.free()


func _wait_for(check: Callable) -> bool:
	var end := Time.get_ticks_msec() + 3000
	while not check.call():
		if Time.get_ticks_msec() >= end:
			return false
		await Vest.get_tree().process_frame
	return true


func test_membership_is_local_to_a_world_and_ignores_public_or_empty_ids() -> void:
	var first := EdgarRoomVisibility.new()
	var other := EdgarRoomVisibility.new()
	var rooms := PackedStringArray(["Crypt", "Crypt", "", "Shrine"])
	first.set_peer_rooms(0, rooms)
	first.set_peer_rooms(-1, rooms)
	first.set_peer_rooms(7, rooms)
	rooms.clear()
	expect_not(first.has_room(0, "Crypt"))
	expect_not(first.has_room(-1, "Crypt"))
	expect_not(first.has_room(7, ""))
	expect(first.has_room(7, "Crypt") and first.has_room(7, "Shrine"))
	expect_not(other.has_room(7, "Crypt"))
	first.set_peer_rooms(7, [])
	expect_not(first.has_room(7, "Crypt"))
	first.free()
	other.free()


func test_aborted_spawn_and_tree_exit_leave_no_room_bindings() -> void:
	var visibility := EdgarRoomVisibility.new()
	Vest.get_tree().root.add_child(visibility)
	var aborted := Actor.new()
	visibility.track(aborted.sync, "Crypt")
	aborted.free()
	var resident := Actor.new()
	visibility.track(resident.sync, "Crypt")
	visibility.set_peer_rooms(7, ["Crypt"])
	visibility.add_child(resident)
	visibility.remove_child(resident)
	visibility.clear_peers()
	expect_empty(visibility._rooms)
	expect_empty(visibility._members)
	visibility.free()
	expect(resident.sync.public_visibility)
	resident.free()


func test_high_level_replication_filters_two_peers_and_sends_only_the_nested_value() -> void:
	var server := _peer("RoomServer")
	var a := _peer("RoomA")
	var b := _peer("RoomB")
	var visibility := EdgarRoomVisibility.new()
	server.add_child(visibility)
	var crypt: Actor = server.get_node("Crypt")
	var shrine: Actor = server.get_node("Shrine")
	var ac: Actor = a.get_node("Crypt")
	var bc: Actor = b.get_node("Crypt")
	var bs: Actor = b.get_node("Shrine")
	var local_stats := ac.stats
	visibility.track(crypt.sync, "Crypt")
	visibility.track(shrine.sync, "Shrine")
	var host := ENetMultiplayerPeer.new()
	expect_equal(host.create_server(0, 2), OK)
	server.multiplayer.multiplayer_peer = host
	for client in [a, b]:
		var peer := ENetMultiplayerPeer.new()
		expect_equal(peer.create_client("127.0.0.1", host.host.get_local_port()), OK)
		client.multiplayer.multiplayer_peer = peer
	var joined := await _wait_for(func(): return server.multiplayer.get_peers().size() == 2)
	expect(joined)
	if joined:
		var first := a.multiplayer.get_unique_id()
		var second := b.multiplayer.get_unique_id()
		crypt.stats.hp = 2
		shrine.stats.hp = 1
		var changes := []
		crypt.sync.visibility_changed.connect(func(id): changes.append(id))
		visibility.set_peer_rooms(first, ["Crypt"])
		visibility.set_peer_rooms(first, ["Crypt", "Crypt"])
		visibility.set_peer_rooms(second, ["Shrine"])
		expect_equal(changes, [first])
		expect(await _wait_for(func(): return ac.stats.hp == 2 and bs.stats.hp == 1))
		expect_equal(bc.received, 0)
		expect_equal(a.get_node("Shrine").received, 0)
		expect_equal(ac.stats, local_stats)
		expect_not_equal(ac.stats, crypt.stats)
		# Room interest must compose with a game's own visibility filter.
		var blocked := func(id: int) -> bool: return id != first
		crypt.sync.add_visibility_filter(blocked)
		crypt.sync.update_visibility(first)
		crypt.stats.hp = 1
		shrine.stats.hp = 2
		expect(await _wait_for(func(): return bs.stats.hp == 2))
		expect_equal(ac.stats.hp, 2)
		crypt.sync.remove_visibility_filter(blocked)
		crypt.sync.update_visibility(first)
		expect(await _wait_for(func(): return ac.stats.hp == 1))
		# Crossing a door changes the affected peers even if hp is unchanged.
		visibility.track_rooms(crypt.sync, ["Crypt", "Shrine"])
		expect(await _wait_for(func(): return bc.stats.hp == 1))
		changes.clear()
		visibility.track_rooms(crypt.sync, ["Shrine", "Crypt", "Crypt"])
		expect_empty(changes)
		visibility.set_peer_rooms(first, ["Shrine"])
		expect_equal(changes, [first])
		crypt.stats.hp = 5
		expect(await _wait_for(func(): return ac.stats.hp == 5 and bc.stats.hp == 5))
		visibility.set_peer_rooms(first, ["Crypt"])
		visibility.track(crypt.sync, "Shrine")
		crypt.stats.hp = 0
		expect(await _wait_for(func(): return bc.stats.hp == 0))
		expect_equal(ac.stats.hp, 5)
		b.multiplayer.multiplayer_peer.close()
		expect(await _wait_for(func(): return not visibility.has_room(second, "Shrine")))
		visibility.clear_peers()
		expect_not(visibility.has_room(first, "Crypt"))
		visibility.untrack(crypt.sync)
		expect(await _wait_for(func(): return ac.stats.hp == 0))
		visibility.track(crypt.sync, "Crypt")
		visibility.free()
		expect_not(crypt.sync.public_visibility)
	_close(b)
	_close(a)
	_close(server)
