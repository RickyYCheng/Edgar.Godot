# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

class_name EdgarRoomVisibility
extends Node
## Authority-side room filters for Godot's MultiplayerSynchronizer. Each peer
## has its own room set, independent of which scenes the authority renders.
## Call track() before adding a spawned actor to the tree, then on room changes.

var _peers: Dictionary[int, Dictionary] = {}
# A typed Object key cannot be erased once its synchronizer has been freed.
var _rooms: Dictionary[Variant, Dictionary] = {}
var _members: Dictionary[String, Dictionary] = {}


func _enter_tree() -> void:
	multiplayer.peer_disconnected.connect(_peer_left)


func _exit_tree() -> void:
	multiplayer.peer_disconnected.disconnect(_peer_left)
	clear_peers()
	for sync in _rooms.keys():
		if is_instance_valid(sync):
			# Losing the controller must never make a private actor public.
			sync.public_visibility = false
			untrack(sync)


func _peer_left(peer_id: int) -> void:
	# Godot has already discarded this peer. Sending it a visibility update
	# here would target an invalid peer ID.
	_peers.erase(peer_id)


static func _room_set(rooms: PackedStringArray) -> Dictionary:
	var result := {}
	for room in rooms:
		if not room.is_empty():
			result[room] = true
	return result


## Replace one peer's approved rooms. An empty set hides all tracked actors.
## Reserve peer 0 for Godot's public visibility query.
func set_peer_rooms(peer_id: int, rooms: PackedStringArray) -> void:
	if peer_id <= 0:
		return
	var previous: Dictionary = _peers.get(peer_id, {})
	var next := _room_set(rooms)
	if previous == next:
		return
	if next.is_empty():
		_peers.erase(peer_id)
	else:
		_peers[peer_id] = next
	if not is_inside_tree() or not multiplayer.has_multiplayer_peer() or not multiplayer.get_peers().has(peer_id):
		return
	# Apply the entire change before notifying Godot. A body spanning the
	# doorway is considered once, including when a peer swaps A for B.
	var affected := {}
	for room in previous:
		if not next.has(room) and _members.has(room):
			affected.merge(_members[room])
	for room in next:
		if not previous.has(room) and _members.has(room):
			affected.merge(_members[room])
	for sync in affected:
		if not is_instance_valid(sync):
			_remove_member(sync)
		elif sync.is_inside_tree() and sync.multiplayer == multiplayer:
			sync.update_visibility(peer_id)


func has_room(peer_id: int, room: String) -> bool:
	return _peers.has(peer_id) and _peers[peer_id].has(room)


## Keep actor bindings while revoking all peers, e.g. before a map change.
func clear_peers() -> void:
	var changed := not _peers.is_empty()
	_peers.clear()
	for sync in _rooms.keys():
		if not is_instance_valid(sync):
			_remove_member(sync)
		elif changed:
			sync.update_visibility()


## The room filter composes with existing visibility filters. For event-driven
## updates set the synchronizer's Visibility Update Mode to None.
func track(sync: MultiplayerSynchronizer, room: String) -> void:
	if is_instance_valid(sync) and _rooms.has(sync) and _rooms[sync].size() == 1 and _rooms[sync].has(room):
		return
	track_rooms(sync, [room])


## A peer interested in any of these rooms can receive the actor. Use both
## sides while a body spans a door. An empty set keeps it private.
func track_rooms(sync: MultiplayerSynchronizer, rooms: PackedStringArray) -> void:
	if not is_instance_valid(sync):
		return
	var next := _room_set(rooms)
	if _rooms.has(sync):
		if _rooms[sync] == next:
			return
		_remove_member(sync)
	else:
		sync.add_visibility_filter(_allows.bind(sync))
		sync.tree_exited.connect(untrack.bind(sync), CONNECT_ONE_SHOT)
	_rooms[sync] = next
	for room in next:
		if not _members.has(room):
			_members[room] = {}
		_members[room][sync] = true
	sync.update_visibility()


func _allows(peer_id: int, sync: MultiplayerSynchronizer) -> bool:
	if not _peers.has(peer_id) or not _rooms.has(sync) or not is_inside_tree() or multiplayer != sync.multiplayer:
		return false
	for room in _rooms[sync]:
		if has_room(peer_id, room):
			return true
	return false


func _remove_member(sync: Variant) -> void:
	# A spawn cancelled before add_child() never emits tree_exited.
	for room in _rooms[sync]:
		_members[room].erase(sync)
		if _members[room].is_empty():
			_members.erase(room)
	_rooms.erase(sync)


## Return to the synchronizer's ordinary visibility rules. This happens
## automatically when the synchronizer leaves the tree.
func untrack(sync: MultiplayerSynchronizer) -> void:
	if not _rooms.has(sync):
		return
	_remove_member(sync)
	sync.remove_visibility_filter(_allows.bind(sync))
	if sync.tree_exited.is_connected(untrack.bind(sync)):
		sync.tree_exited.disconnect(untrack.bind(sync))
	sync.update_visibility()
