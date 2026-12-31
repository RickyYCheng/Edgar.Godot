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


func test_high_level_replication_filters_two_peers_and_sends_only_the_nested_value() -> void:
	var server := _peer("RoomServer")
	var a := _peer("RoomA")
	var b := _peer("RoomB")
	var interest := EdgarRoomInterest.new()
	var crypt: Actor = server.get_node("Crypt")
	var shrine: Actor = server.get_node("Shrine")
	var ac: Actor = a.get_node("Crypt")
	var bc: Actor = b.get_node("Crypt")
	var bs: Actor = b.get_node("Shrine")
	var local_stats := ac.stats
	for actor: Actor in [crypt, shrine]:
		interest.set_actor_rooms(actor.name, [String(actor.name)])
		actor.sync.add_visibility_filter(interest.is_visible.bind(actor.name))
	interest.visibility_changed.connect(func(id: int, actor_id: StringName, _visible: bool):
		if server.multiplayer.get_peers().has(id):
			server.get_node(NodePath(actor_id)).sync.update_visibility(id)
	)
	server.multiplayer.peer_disconnected.connect(func(id: int): interest.set_observer_rooms(id, []))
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
		interest.set_observer_rooms(first, ["Crypt"])
		interest.set_observer_rooms(first, ["Crypt", "Crypt"])
		interest.set_observer_rooms(second, ["Shrine"])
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
		interest.set_actor_rooms(crypt.name, ["Crypt", "Shrine"])
		expect(await _wait_for(func(): return bc.stats.hp == 1))
		changes.clear()
		interest.set_actor_rooms(crypt.name, ["Shrine", "Crypt", "Crypt"])
		expect_empty(changes)
		interest.set_observer_rooms(first, ["Shrine"])
		expect_empty(changes)
		crypt.stats.hp = 5
		expect(await _wait_for(func(): return ac.stats.hp == 5 and bc.stats.hp == 5))
		interest.set_observer_rooms(first, ["Crypt"])
		interest.set_actor_rooms(crypt.name, ["Shrine"])
		crypt.stats.hp = 0
		expect(await _wait_for(func(): return bc.stats.hp == 0))
		expect_equal(ac.stats.hp, 5)
		b.multiplayer.multiplayer_peer.close()
		expect(await _wait_for(func(): return not interest.has_room(second, "Shrine")))
		interest.clear_observers()
		expect_not(interest.has_room(first, "Crypt"))
		crypt.sync.remove_visibility_filter(interest.is_visible.bind(crypt.name))
		crypt.sync.update_visibility(first)
		expect(await _wait_for(func(): return ac.stats.hp == 0))
	_close(b)
	_close(a)
	_close(server)
