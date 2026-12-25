# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

extends Node
## The control node stays at the same path, including during map changes.
## Round properties replicate separately so a new peer can always send hello.

signal joining
signal connected
signal disconnected(message: String)
signal map_received(map_seed: int, generation: int, stamp: int)
signal map_accepted
signal move_requested(direction: Vector2i)
signal state_received(host: Vector2i, guest: Vector2i, keys: int, won: bool, timing: int, acknowledged: bool)
signal fog_received(packet: PackedByteArray)
signal snapshot_requested
signal rooms_requested(rooms: PackedStringArray)
signal hit_requested

const RoundState := preload("round_state.gd")

@export var address := "127.0.0.1"
@export_range(0, 65535) var port := 12345

@onready var state: RoundState = $Round

var page := 0
var peer: MultiplayerPeer
var hosting := false
var remote_id := 0
var waiting := false
var paired: bool:
	get: return remote_id != 0
var guest: bool:
	get: return peer != null and not hosting
var generation: int:
	get: return state.generation
var map_ready := false

var _previous: MultiplayerPeer
var _received_generation := 0
var _confirmed_moves := 0


func start(as_host: bool) -> Error:
	if peer:
		return ERR_ALREADY_IN_USE
	var connection := ENetMultiplayerPeer.new()
	var error := connection.create_server(port, 1) if as_host else connection.create_client(address, port)
	if error != OK:
		return error
	return attach(connection)


## Supply any server or client MultiplayerPeer to replace the demo connection.
func attach(connection: MultiplayerPeer) -> Error:
	if peer:
		return ERR_ALREADY_IN_USE
	if not connection or connection.get_connection_status() == MultiplayerPeer.CONNECTION_DISCONNECTED:
		return ERR_INVALID_PARAMETER
	peer = connection
	hosting = peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED \
			and peer.get_unique_id() == MultiplayerPeer.TARGET_PEER_SERVER
	if not hosting:
		# Remove offline spawns before the multiplayer authority changes.
		joining.emit()
	_previous = multiplayer.multiplayer_peer
	multiplayer.peer_disconnected.connect(_on_peer_left)
	multiplayer.connected_to_server.connect(_greet)
	multiplayer.connection_failed.connect(_failed)
	multiplayer.server_disconnected.connect(_failed)
	multiplayer.multiplayer_peer = peer
	if guest and peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED:
		_greet()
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
	map_ready = false
	_received_generation = 0
	if not message.is_empty() and not is_queued_for_deletion():
		disconnected.emit(message)


func _exit_tree() -> void:
	close("")


func _failed() -> void:
	close("HOST UNAVAILABLE")


func _greet() -> void:
	_hello.rpc_id(1, page)


func _on_peer_left(id: int) -> void:
	if hosting and id == remote_id:
		remote_id = 0
		map_ready = false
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


func send_map(map_seed: int, epoch: int, stamp: int, host: Vector2i, other: Vector2i,
		keys: int, won: bool, timing: int) -> void:
	map_ready = false
	state.generation = epoch
	state.map_seed = map_seed
	state.layout_stamp = stamp
	state.moves_processed = 0
	send_state(host, other, keys, won, timing, false)


func send_state(host: Vector2i, other: Vector2i, keys: int, won: bool, timing: int, ack: bool) -> void:
	if not hosting or not paired:
		return
	state.host_cell = host
	state.guest_cell = other
	state.keys = keys
	state.won = won
	state.timing = timing
	if ack:
		state.moves_processed += 1


func apply_round() -> void:
	if not guest or generation <= 0:
		return
	var new_map := generation != _received_generation
	if new_map:
		remote_id = 1
		waiting = false
		_received_generation = generation
		_confirmed_moves = state.moves_processed
		map_received.emit(state.map_seed, generation, state.layout_stamp)
		# The local generator can reject a mismatching layout.
		if not guest:
			return
		map_ready = true
		_accept_map.rpc_id(1, generation)
	var ack := _confirmed_moves != state.moves_processed
	_confirmed_moves = state.moves_processed
	if ack:
		waiting = false
	state_received.emit(state.host_cell, state.guest_cell, state.keys, state.won, state.timing, ack)


@rpc("any_peer", "call_remote", "reliable")
func _accept_map(epoch: int) -> void:
	if hosting and not map_ready and remote_id == multiplayer.get_remote_sender_id() and generation == epoch:
		map_ready = true
		map_accepted.emit()


func _accepts_input(epoch: int) -> bool:
	return hosting and map_ready and epoch == generation and remote_id == multiplayer.get_remote_sender_id()


func request_move(dir: Vector2i) -> void:
	if guest and map_ready and not waiting and dir in EdgarLayoutGrid.STEPS:
		waiting = true
		_request_step.rpc_id(1, generation, dir)


@rpc("any_peer", "call_remote", "reliable")
func _request_step(epoch: int, dir: Vector2i) -> void:
	if _accepts_input(epoch) and dir in EdgarLayoutGrid.STEPS:
		move_requested.emit(dir)


func send_fog(bytes: PackedByteArray) -> void:
	if hosting and map_ready:
		_fog.rpc_id(remote_id, bytes)


@rpc("authority", "call_remote", "reliable")
func _fog(bytes: PackedByteArray) -> void:
	if guest and map_ready:
		fog_received.emit(bytes)


func request_snapshot() -> void:
	if guest and map_ready:
		_snapshot.rpc_id(1, generation)


@rpc("any_peer", "call_remote", "reliable")
func _snapshot(epoch: int) -> void:
	if _accepts_input(epoch):
		snapshot_requested.emit()


func request_rooms(rooms: PackedStringArray) -> void:
	if guest and map_ready:
		_request_rooms.rpc_id(1, generation, rooms)


@rpc("any_peer", "call_remote", "reliable")
func _request_rooms(epoch: int, requested: PackedStringArray) -> void:
	if _accepts_input(epoch):
		rooms_requested.emit(requested)


func request_hit() -> void:
	if guest and map_ready:
		_request_hit.rpc_id(1, generation)


@rpc("any_peer", "call_remote", "reliable")
func _request_hit(epoch: int) -> void:
	if _accepts_input(epoch):
		hit_requested.emit()
