# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

extends Node
## The only transport in the dungeon examples. Server and client use the
## same node path. No gameplay node, resource, or fog object crosses the wire.

signal connected
signal disconnected(message: String)
signal map_received(map_seed: int, generation: int)
signal move_requested(direction: Vector2i)
signal state_received(host: Vector2i, guest: Vector2i, keys: int, won: bool, timing: int, acknowledged: bool)
signal fog_received(packet: PackedByteArray)
signal snapshot_requested

@export var address := "127.0.0.1"
@export_range(0, 65535) var port := 12345

var page := 0
var peer: ENetMultiplayerPeer
var hosting := false
var remote_id := 0
var generation := 0
var waiting := false
var paired: bool:
	get: return remote_id != 0
var guest: bool:
	get: return peer != null and not hosting

var _previous: MultiplayerPeer


func start(as_host: bool) -> Error:
	if peer:
		return ERR_ALREADY_IN_USE
	var candidate := ENetMultiplayerPeer.new()
	var error := candidate.create_server(port, 1) if as_host else candidate.create_client(address, port)
	if error != OK:
		return error
	hosting = as_host
	peer = candidate
	_previous = multiplayer.multiplayer_peer
	multiplayer.peer_disconnected.connect(_on_peer_left)
	multiplayer.connected_to_server.connect(_greet)
	multiplayer.connection_failed.connect(_failed)
	multiplayer.server_disconnected.connect(_failed)
	multiplayer.multiplayer_peer = peer
	return OK


func close(message := "OFFLINE") -> void:
	if not peer:
		return
	multiplayer.peer_disconnected.disconnect(_on_peer_left)
	multiplayer.connected_to_server.disconnect(_greet)
	multiplayer.connection_failed.disconnect(_failed)
	multiplayer.server_disconnected.disconnect(_failed)
	peer.close()
	multiplayer.multiplayer_peer = _previous
	_previous = null
	peer = null
	hosting = false
	remote_id = 0
	waiting = false
	if not message.is_empty() and not is_queued_for_deletion():
		disconnected.emit(message)


func _exit_tree() -> void:
	if peer:
		close("")


func _failed() -> void:
	close("HOST UNAVAILABLE")


func _greet() -> void:
	_hello.rpc_id(1, page)


func _on_peer_left(id: int) -> void:
	if hosting and id == remote_id:
		remote_id = 0
		disconnected.emit("GUEST LEFT")


@rpc("any_peer", "call_remote", "reliable")
func _hello(remote_page: int) -> void:
	if not hosting or paired:
		return
	var id := multiplayer.get_remote_sender_id()
	if remote_page != page:
		_wrong_page.rpc_id(id)
		return
	remote_id = id
	connected.emit()


@rpc("authority", "call_remote", "reliable")
func _wrong_page() -> void:
	close("OPEN THE SAME EXAMPLE ON BOTH SIDES")


func send_map(map_seed: int, epoch: int) -> void:
	generation = epoch
	_begin.rpc_id(remote_id, map_seed, generation)


@rpc("authority", "call_remote", "reliable")
func _begin(map_seed: int, epoch: int) -> void:
	if not guest:
		return
	remote_id = 1
	generation = epoch
	waiting = false
	map_received.emit(map_seed, generation)


func request_move(dir: Vector2i) -> void:
	if guest and paired and not waiting:
		waiting = true
		_request_step.rpc_id(1, generation, dir)


@rpc("any_peer", "call_remote", "reliable")
func _request_step(epoch: int, dir: Vector2i) -> void:
	if hosting and remote_id == multiplayer.get_remote_sender_id() and epoch == generation:
		if dir in EdgarLayoutGrid.STEPS:
			move_requested.emit(dir)


func send_state(host: Vector2i, other: Vector2i, keys: int, won: bool, timing: int, ack: bool) -> void:
	_state.rpc_id(remote_id, generation, host, other, keys, won, timing, ack)


@rpc("authority", "call_remote", "reliable")
func _state(epoch: int, host: Vector2i, other: Vector2i, keys: int, won: bool, timing: int, ack: bool) -> void:
	if not guest or not paired or generation != epoch:
		return
	if ack:
		waiting = false
	state_received.emit(host, other, keys, won, timing, ack)


func send_fog(bytes: PackedByteArray) -> void:
	if hosting and paired:
		_fog.rpc_id(remote_id, bytes)


@rpc("authority", "call_remote", "reliable")
func _fog(bytes: PackedByteArray) -> void:
	if guest and paired:
		fog_received.emit(bytes)


func request_snapshot() -> void:
	if guest and paired:
		_snapshot.rpc_id(1, generation)


@rpc("any_peer", "call_remote", "reliable")
func _snapshot(epoch: int) -> void:
	if hosting and remote_id == multiplayer.get_remote_sender_id() and generation == epoch:
		snapshot_requested.emit()
