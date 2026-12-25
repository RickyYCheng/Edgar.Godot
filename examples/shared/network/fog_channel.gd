# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

extends Node
## Reliable transport for one shared fog field. This scene has one guest.
## Every snapshot and retry goes through the normal EdgarFogSync byte budget.

signal status_changed

const Party := preload("party.gd")
const RETRY_MS := 500

@export var party: Party
@export var source: EdgarFogOfWar2D
@onready var sync: EdgarFogSync = get_parent()

var pending_request := false
var transfer := ""
var _next_retry := 0
var _last_timing := -1


func _ready() -> void:
	set_physics_process(false)
	party.map_offered.connect(_reset)
	party.map_accepted.connect(_begin)
	party.disconnected.connect(_reset.unbind(1))
	sync.packet_ready.connect(_send)
	sync.published.connect(_published)
	sync.snapshot_needed.connect(request_snapshot)
	sync.applied.connect(status_changed.emit.unbind(1))
	sync.schedule_changed.connect(_schedule)


func _reset() -> void:
	set_physics_process(false)
	pending_request = false
	_next_retry = 0
	_last_timing = -1
	transfer = ""
	sync.bind_field(null)


func _begin() -> void:
	# Both sides have verified the same walkable map. Even manual mode
	# starts with a complete snapshot before sending any deltas.
	sync.bind_field(source.field, party.generation, party.hosting)
	_schedule()
	if party.hosting:
		sync.flush()


func _schedule() -> void:
	if party.hosting and party.map_ready and _last_timing != sync.timing:
		_last_timing = sync.timing
		_set_timing.rpc_id(party.remote_id, party.generation, sync.timing)
	status_changed.emit()


@rpc("authority", "call_remote", "reliable")
func _set_timing(epoch: int, timing: int) -> void:
	if party.guest and party.map_ready and epoch == party.generation and timing in EdgarFogSync.Timing.values():
		sync.timing = timing as EdgarFogSync.Timing


func _send(bytes: PackedByteArray) -> void:
	if party.hosting and party.map_ready:
		_fog.rpc_id(party.remote_id, bytes)


@rpc("authority", "call_remote", "reliable")
func _fog(bytes: PackedByteArray) -> void:
	if party.guest and party.map_ready:
		sync.receive_packet(bytes)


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
	if sync.transmitting or now < _next_retry:
		return
	set_physics_process(false)
	pending_request = false
	_next_retry = now + RETRY_MS
	sync.flush(true)


func _published(_revision: int, packet_count: int, byte_count: int) -> void:
	transfer = "FOG %d B / %d PKT" % [byte_count, packet_count]
	status_changed.emit()
