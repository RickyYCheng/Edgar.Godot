# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

extends Node
## The only transport in the dungeon examples. Server and client use the
## same node path. No gameplay node, resource, or fog object crosses the wire.

signal connected
signal disconnected(message: String)
signal map_received(map_seed: int, generation: int, stamp: int)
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

# Generation, four signed cell coordinates, then keys / win / timing / ack.
const STATE_BYTES := 13
const WIN := 1 << 3
const ACK := 1 << 6

var _previous: MultiplayerPeer
var _pending := PackedByteArray()


func _ready() -> void:
	# Allow the fog publisher to attach its first packet before we flush.
	process_priority = 1
	set_process(false)


func _process(_delta: float) -> void:
	_flush_state()


func _discard_state() -> void:
	_pending = PackedByteArray()
	set_process(false)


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
	_discard_state()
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
		_discard_state()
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


func send_map(map_seed: int, epoch: int, stamp: int, host: Vector2i, other: Vector2i,
		keys: int, won: bool, timing: int) -> void:
	_discard_state()
	generation = epoch
	_begin.rpc_id(remote_id, map_seed, stamp, _pack_state(host, other, keys, won, timing, false))


@rpc("authority", "call_remote", "reliable")
func _begin(map_seed: int, stamp: int, initial: PackedByteArray) -> void:
	if not guest or initial.size() != STATE_BYTES:
		return
	remote_id = 1
	generation = initial.decode_u32(0)
	waiting = false
	map_received.emit(map_seed, generation, stamp)
	if guest and paired:
		_state(initial)


func request_move(dir: Vector2i) -> void:
	if guest and paired and not waiting and dir in EdgarLayoutGrid.STEPS:
		waiting = true
		_request_step.rpc_id(1, generation, dir)


@rpc("any_peer", "call_remote", "reliable")
func _request_step(epoch: int, dir: Vector2i) -> void:
	if hosting and remote_id == multiplayer.get_remote_sender_id() and epoch == generation:
		if dir in EdgarLayoutGrid.STEPS:
			move_requested.emit(dir)


func send_state(host: Vector2i, other: Vector2i, keys: int, won: bool, timing: int, ack: bool) -> void:
	if not hosting or not paired:
		return
	# A simultaneous host step must not overwrite a guest acknowledgement.
	ack = ack or (not _pending.is_empty() and bool(_pending[12] & ACK))
	_pending = _pack_state(host, other, keys, won, timing, ack)
	set_process(true)


func _pack_state(host: Vector2i, other: Vector2i, keys: int, won: bool, timing: int, ack: bool) -> PackedByteArray:
	var bytes := PackedByteArray()
	bytes.resize(STATE_BYTES)
	bytes.encode_u32(0, generation)
	bytes.encode_s16(4, host.x)
	bytes.encode_s16(6, host.y)
	bytes.encode_s16(8, other.x)
	bytes.encode_s16(10, other.y)
	bytes[12] = keys | (WIN if won else 0) | (timing << 4) | (ACK if ack else 0)
	return bytes


func _flush_state() -> void:
	if hosting and paired and not _pending.is_empty():
		_state.rpc_id(remote_id, _pending)
	_discard_state()


@rpc("authority", "call_remote", "reliable")
func _state(bytes: PackedByteArray) -> void:
	if not guest or not paired or bytes.size() < STATE_BYTES or bytes.decode_u32(0) != generation:
		return
	var flags := bytes[12]
	var timing := (flags >> 4) & 3
	if timing > 2 or flags & 128:
		return
	var host := Vector2i(bytes.decode_s16(4), bytes.decode_s16(6))
	var other := Vector2i(bytes.decode_s16(8), bytes.decode_s16(10))
	var ack := bool(flags & ACK)
	if ack:
		waiting = false
	state_received.emit(host, other, flags & 7, bool(flags & WIN), timing, ack)
	if bytes.size() > STATE_BYTES:
		fog_received.emit(bytes.slice(STATE_BYTES))


func send_fog(bytes: PackedByteArray) -> void:
	if not hosting or not paired:
		return
	if _pending.is_empty():
		_fog.rpc_id(remote_id, bytes)
	else:
		_pending.append_array(bytes)
		_flush_state()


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
