# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

extends Node
## The control node stays at the same path, including during map changes.
## Round properties replicate separately so a new peer can always send hello.

signal joining
signal connected
signal disconnected(message: String)
signal map_received(map_seed: int, generation: int, stamp: int)
signal map_offered
signal map_accepted
signal move_requested(direction: Vector2i)
signal state_received(host: Vector2i, guest: Vector2i, keys: int, won: bool, acknowledged: bool)

const RoundState := preload("round_state.gd")

@export var address := "127.0.0.1"
@export_range(0, 65535) var port := 12345

@onready var state: RoundState = $Round

var example := ""
var peer: MultiplayerPeer
var hosting := false
var remote_id := 0
var waiting := false
var paired: bool:
	get: return remote_id != 0
var guest: bool:
	get: return peer != null and not hosting
## Only the accepted round drives commands. A replication adapter may still
## write a delayed sample to the Round node.
var generation := 0
var map_ready := false

var _session := 0
var _api: MultiplayerAPI
var _previous: MultiplayerPeer
var _last_tick := -1
var _confirmed_moves := 0


func _in_use() -> bool:
	var active := multiplayer.multiplayer_peer
	return peer != null or (active != null and not active is OfflineMultiplayerPeer)


func start(as_host: bool) -> Error:
	if not is_inside_tree():
		return ERR_UNCONFIGURED
	if _in_use():
		return ERR_ALREADY_IN_USE
	var connection := ENetMultiplayerPeer.new()
	var error := connection.create_server(port, 1) if as_host else connection.create_client(address, port)
	if error != OK:
		return error
	return attach(connection)


## Hand a server or client MultiplayerPeer to the demo. The demo will close it
## on exit. A session already running on the application's API stays untouched.
func attach(connection: MultiplayerPeer) -> Error:
	if not is_inside_tree():
		return ERR_UNCONFIGURED
	if _in_use():
		return ERR_ALREADY_IN_USE
	if not connection or connection.get_connection_status() == MultiplayerPeer.CONNECTION_DISCONNECTED:
		return ERR_INVALID_PARAMETER
	_session += 1
	var session := _session
	peer = connection
	hosting = peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED \
			and peer.get_unique_id() == MultiplayerPeer.TARGET_PEER_SERVER
	_api = multiplayer
	_previous = _api.multiplayer_peer
	_api.peer_disconnected.connect(_on_peer_left.bind(_session))
	_api.connected_to_server.connect(_greet.bind(_session))
	_api.connection_failed.connect(_failed.bind(_session))
	_api.server_disconnected.connect(_failed.bind(_session))
	if not hosting:
		# Remove offline spawns before the multiplayer authority changes.
		state.generation = 0
		joining.emit()
		if session != _session or peer != connection:
			return ERR_SKIP
		if multiplayer != _api or _api.multiplayer_peer != _previous:
			close()
			return ERR_ALREADY_IN_USE
	_api.multiplayer_peer = peer
	if session == _session and guest and peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED:
		_greet(session)
	return OK


func close(message := "OFFLINE") -> void:
	if not peer:
		return
	_api.peer_disconnected.disconnect(_on_peer_left.bind(_session))
	_api.connected_to_server.disconnect(_greet.bind(_session))
	_api.connection_failed.disconnect(_failed.bind(_session))
	_api.server_disconnected.disconnect(_failed.bind(_session))
	if _api.multiplayer_peer == peer:
		_api.multiplayer_peer = _previous
	peer.close()
	_api = null
	_previous = null
	peer = null
	hosting = false
	remote_id = 0
	waiting = false
	map_ready = false
	generation = 0
	_last_tick = -1
	_confirmed_moves = 0
	if not message.is_empty() and not is_queued_for_deletion():
		disconnected.emit(message)


func _exit_tree() -> void:
	close("")


func _current(session: int) -> bool:
	return session == _session and peer != null and is_inside_tree() \
			and _api == multiplayer and _api.multiplayer_peer == peer


func _failed(session: int) -> void:
	if _current(session):
		close("HOST UNAVAILABLE")


func _greet(session: int) -> void:
	if _current(session) and guest:
		_hello.rpc_id(1, example)


func _on_peer_left(id: int, session: int) -> void:
	if _current(session) and hosting and id == remote_id:
		remote_id = 0
		map_ready = false
		disconnected.emit("GUEST LEFT")


@rpc("any_peer", "call_remote", "reliable")
func _hello(remote_example: String) -> void:
	if not hosting or paired:
		return
	var id := multiplayer.get_remote_sender_id()
	if id <= MultiplayerPeer.TARGET_PEER_SERVER:
		return
	if remote_example != example:
		_wrong_example.rpc_id(id)
		return
	remote_id = id
	connected.emit()


@rpc("authority", "call_remote", "reliable")
func _wrong_example() -> void:
	close("OPEN THE SAME EXAMPLE ON BOTH SIDES")


func send_map(map_seed: int, epoch: int, stamp: int, host: Vector2i, other: Vector2i,
		keys: int, won: bool) -> void:
	if not hosting or not paired:
		return
	map_ready = false
	generation = epoch
	state.generation = epoch
	state.map_seed = map_seed
	state.layout_stamp = stamp
	state.moves_processed = 0
	send_state(host, other, keys, won, false)
	map_offered.emit()


func send_state(host: Vector2i, other: Vector2i, keys: int, won: bool, ack: bool) -> void:
	if not hosting or not paired:
		return
	state.host_cell = host
	state.guest_cell = other
	state.keys = keys
	state.won = won
	if ack:
		state.moves_processed += 1


## Call after writing a complete sample. Unordered adapters can pass a
## monotonic tick per map. Reliable ordered delivery needs no extra property.
func apply_round(tick := -1) -> void:
	var session := _session
	var epoch := state.generation
	if not guest or epoch <= 0 or epoch < generation:
		return
	var new_map := epoch > generation
	if not new_map:
		if not map_ready or state.moves_processed < _confirmed_moves:
			return
		if tick >= 0 and tick <= _last_tick:
			return
	# Map generation runs user code. Keep the cells and rewards from this sample.
	var host := state.host_cell
	var other := state.guest_cell
	var keys := state.keys
	var won := state.won
	var ack := not new_map and state.moves_processed > _confirmed_moves
	if new_map or tick >= 0:
		_last_tick = tick
	_confirmed_moves = state.moves_processed
	if new_map or ack:
		waiting = false
	if new_map:
		remote_id = MultiplayerPeer.TARGET_PEER_SERVER
		generation = epoch
		map_ready = false
		map_received.emit(state.map_seed, epoch, state.layout_stamp)
		# The local generator can reject a mismatching layout.
		if session != _session or not guest or generation != epoch:
			return
		map_ready = true
		# Queue the handshake before a listener can send its first command.
		_accept_map.rpc_id(remote_id, epoch)
	state_received.emit(host, other, keys, won, ack)
	if new_map and session == _session and guest and generation == epoch:
		map_accepted.emit()


@rpc("any_peer", "call_remote", "reliable")
func _accept_map(epoch: int) -> void:
	if hosting and paired and not map_ready and remote_id == multiplayer.get_remote_sender_id() and generation == epoch:
		map_ready = true
		map_accepted.emit()


func accepts_input(epoch: int) -> bool:
	return hosting and paired and map_ready and epoch == generation and remote_id == multiplayer.get_remote_sender_id()


func request_move(dir: Vector2i) -> void:
	if guest and map_ready and not waiting and dir in EdgarLayoutGrid.STEPS:
		waiting = true
		_request_step.rpc_id(1, generation, dir)


@rpc("any_peer", "call_remote", "reliable")
func _request_step(epoch: int, dir: Vector2i) -> void:
	if accepts_input(epoch) and dir in EdgarLayoutGrid.STEPS:
		move_requested.emit(dir)
