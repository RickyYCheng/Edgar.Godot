# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

@tool
extends "fog/fog_sync.gd"
## Reliable transport for one shared fog field. This scene has one guest.
## Every snapshot and retry goes through the same byte budget.

signal status_changed

const Party := preload("party.gd")
const RETRY_MS := 500

@export var party: Party

var shared_field: EdgarFogGrid
var pending_request := false
var transfer := ""
var _next_retry := 0
var _last_timing := -1


func _ready() -> void:
	super()
	set_physics_process(false)
	if Engine.is_editor_hint():
		return
	party.map_offered.connect(reset)
	party.map_accepted.connect(_begin)
	party.disconnected.connect(reset.unbind(1))
	packet_ready.connect(_send)
	published.connect(_published)
	snapshot_needed.connect(request_snapshot)
	applied.connect(status_changed.emit.unbind(1))
	schedule_changed.connect(_schedule)
	if party.map_ready:
		_begin()
		if party.guest:
			request_snapshot()


func _exit_tree() -> void:
	super()
	if Engine.is_editor_hint():
		return
	if is_instance_valid(party):
		party.map_offered.disconnect(reset)
		party.map_accepted.disconnect(_begin)
		party.disconnected.disconnect(reset.unbind(1))
	packet_ready.disconnect(_send)
	published.disconnect(_published)
	snapshot_needed.disconnect(request_snapshot)
	applied.disconnect(status_changed.emit.unbind(1))
	schedule_changed.disconnect(_schedule)
	set_physics_process(false)
	pending_request = false
	_last_timing = -1
	request_ready()


func reset() -> void:
	set_physics_process(false)
	pending_request = false
	_next_retry = 0
	_last_timing = -1
	transfer = ""
	bind_field(null)


func _begin() -> void:
	# Both sides have verified the same walkable map. Even manual mode
	# starts with a complete snapshot before sending any deltas.
	# A temporarily detached transport can resume the same stream.
	if field != shared_field or _stream != party.generation or _publishing != party.hosting:
		bind_field(shared_field, party.generation, party.hosting)
	_schedule()
	if party.hosting:
		flush(true)


func _schedule() -> void:
	if party.hosting and party.map_ready and _last_timing != timing:
		_last_timing = timing
		_set_timing.rpc_id(party.remote_id, party.generation, timing)
	status_changed.emit()


@rpc("authority", "call_remote", "reliable")
func _set_timing(epoch: int, value: int) -> void:
	if party.guest and party.map_ready and epoch == party.generation and value in Timing.values():
		timing = value as Timing


func _send(bytes: PackedByteArray) -> void:
	if party.hosting and party.map_ready:
		_fog.rpc_id(party.remote_id, bytes)


@rpc("authority", "call_remote", "reliable")
func _fog(bytes: PackedByteArray) -> void:
	if party.guest and party.map_ready:
		receive_packet(bytes)


func request_snapshot() -> void:
	if party.guest and party.map_ready:
		_snapshot.rpc_id(1, party.generation)


@rpc("any_peer", "call_remote", "reliable")
func _snapshot(epoch: int) -> void:
	if party.accepts_input(epoch):
		pending_request = true
		set_physics_process(true)


func _physics_process(_delta: float) -> void:
	# Keep one outstanding request through cooldown or a slow transfer.
	var now := Time.get_ticks_msec()
	if transmitting or now < _next_retry:
		return
	set_physics_process(false)
	pending_request = false
	_next_retry = now + RETRY_MS
	flush(true)


func _published(_serial: int, packet_count: int, byte_count: int) -> void:
	transfer = "FOG %d B / %d PKT" % [byte_count, packet_count]
	status_changed.emit()
