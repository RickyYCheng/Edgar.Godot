# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

@tool
extends Node
## A single authoritative field and its readers. Route packet_ready over an
## ordered, reliable channel to authorized peers. Bind a separate field per team.

enum Timing { ON_CHANGE, INTERVAL, MANUAL }

signal packet_ready(packet: PackedByteArray)
## One notification per flush, after the last packet. Excludes transport overhead.
signal published(revision: int, packet_count: int, byte_count: int)
signal applied(revision: int)
## Emitted when the publication mode, interval or byte budget changes.
signal schedule_changed
## A missing baseline or gap requires a fresh snapshot from the publisher.
signal snapshot_needed

const _FogBaseline := preload("fog_baseline.gd")
const FogPackets := preload("fog_packets.gd")
const Outgoing := FogPackets.Outgoing
const MAGIC := FogPackets.MAGIC
const HEADER := FogPackets.HEADER
const FULL := FogPackets.FULL
const MAX_FRAME := FogPackets.MAX_FRAME

## Format used to write and read fog data. Use matching formats on both peers.
@export var data_format := EdgarFogDataFormat.new():
	set(value):
		if data_format == value:
			return
		_unwatch()
		data_format = value if value else EdgarFogDataFormat.new()
		_watch()
		_restart_transfer()
@export var timing := Timing.ON_CHANGE:
	set(value):
		if timing == value:
			return
		timing = value
		notify_property_list_changed()
		_elapsed = 0.0
		_update_clock()
		schedule_changed.emit()
@export_range(0.01, 60, 0.01, "or_greater", "suffix:s") var interval := 0.25:
	set(value):
		value = maxf(0.01, value)
		if interval != value:
			interval = value
			schedule_changed.emit()
## Retain a packed copy of the last published planes to skip unchanged cells.
@export var send_deltas := true:
	set(value):
		if send_deltas != value:
			send_deltas = value
			_request_full()
## Includes this node's fragment header. Reserve space for your transport.
@export_range(64, 60000, 1, "suffix:B") var max_packet_bytes := 1000:
	set(value):
		max_packet_bytes = clampi(value, 64, FogPackets.MAX_PACKET)

## Budget for all fragments emitted by packet_ready, including headers.
## Zero sends immediately. Positive values use monotonic elapsed time.
@export_range(0, 1048576, 1, "or_greater", "suffix:B/s") var max_bytes_per_second := 0:
	set(value):
		value = maxi(0, value)
		if max_bytes_per_second == value:
			return
		if not value or not max_bytes_per_second:
			_last_refill = -1
		max_bytes_per_second = value
		schedule_changed.emit()

var field: EdgarFogGrid:
	get: return _field
var revision: int:
	get: return _revision
var pending: bool:
	get: return _outgoing != null or _full or not _dirty.is_empty()
## True until the final packet in the current revision has been dispatched.
var transmitting: bool:
	get: return _outgoing != null

# A newly constructed sync can be driven manually without a SceneTree.
var _suspended := false
var _binding := 0
var _field: EdgarFogGrid
var _stream := 0
var _publishing := false
var _source_version := 0
var _encoding := false
var _sending := false
var _requested := false
var _outgoing: Outgoing
var _credit := 0.0
var _last_refill := -1
var _revision := 0
var _field_reset := 0
var _full := false
var _dirty: Dictionary[Vector2i, Rect2i] = {}
var _elapsed := 0.0
var _sent: _FogBaseline
var _reader: FogPackets.Incoming
var _receiving := false
var _queued: Array[PackedByteArray] = []


func _watch() -> void:
	if _field and not _suspended:
		data_format.changed.connect(_format_updated.bind(_binding))
		if _publishing:
			_field.regions_changed.connect(_mark.bind(_binding))


func _unwatch() -> void:
	if _field and not _suspended:
		data_format.changed.disconnect(_format_updated.bind(_binding))
		if _publishing:
			_field.regions_changed.disconnect(_mark.bind(_binding))
	# An old signal may already be in flight, even after a round trip to the same grid.
	_binding += 1


func _validate_property(property: Dictionary) -> void:
	if property.name == &"interval" and timing != Timing.INTERVAL:
		property.usage &= ~PROPERTY_USAGE_EDITOR


func _enter_tree() -> void:
	if _suspended:
		_suspended = false
		_watch()
		_update_clock()


func _ready() -> void:
	_update_clock()


func _exit_tree() -> void:
	_unwatch()
	_suspended = true
	_requested = false
	_elapsed = 0.0
	_restart_transfer()


## Give a new generation a distinct id on both sides, even for equal sizes.
## Passing null releases the field. No view or MultiplayerAPI is required.
func bind_field(value: EdgarFogGrid, stream_id := 0, publish := true) -> void:
	_unwatch()
	_field = value
	_stream = stream_id & 0xffffffff
	_publishing = publish and value != null
	_reader = FogPackets.Incoming.new(_stream) if value and not publish else null
	_queued.clear()
	_revision = 0
	_requested = false
	_outgoing = null
	_elapsed = 0.0
	_watch()
	_request_full()


func _format_updated(binding: int) -> void:
	if binding == _binding:
		_restart_transfer()


func _restart_transfer() -> void:
	# A partial frame cannot be completed by a reader using the new format.
	# Keep the revision so the next full snapshot supersedes its fragments.
	_outgoing = null
	if _reader:
		_reader = _reader.restart()
		_queued.clear()
	_request_full()


func _request_full() -> void:
	_source_version += 1
	_sent = null
	_dirty.clear()
	_full = _publishing
	_update_clock()


func _mark(areas: Array[Rect2i], generation: int, binding: int) -> void:
	if binding != _binding or not _publishing or generation != _field.reset_revision:
		return
	_source_version += 1
	if _full:
		return
	if _field_reset != field.reset_revision or not send_deltas:
		_dirty.clear()
		_full = true
	else:
		for area in areas:
			EdgarFogGrid.merge_region(_dirty, area)
	_update_clock()


func _update_clock() -> void:
	var active := _outgoing != null or _requested or (pending and timing != Timing.MANUAL)
	set_process(not _suspended and not Engine.is_editor_hint() and active)


func _process(delta: float) -> void:
	if _full or not _dirty.is_empty():
		_elapsed += delta
	if _outgoing:
		_drain()
		if _outgoing:
			return
	if _requested or timing == Timing.ON_CHANGE or (timing == Timing.INTERVAL and _elapsed >= interval):
		flush()


## Use from end-of-turn logic, a fixed network tick or a save checkpoint.
## Returns the total framed bytes accepted for a new revision. A busy sender
## coalesces further requests and returns zero. published marks completion.
## Call after batch_update returns. No packets are built from a partial pass.
func flush(force_full := false) -> int:
	if _suspended or not _publishing or _field.updating:
		return 0
	if _sending or _outgoing or _encoding:
		if force_full:
			_request_full()
		_requested = _full or not _dirty.is_empty()
		_update_clock()
		return 0
	_requested = false
	if not pending and not force_full:
		_update_clock()
		return 0
	var full := force_full or _full or not send_deltas
	if full and not force_full and _sent and _sent.matches(field):
		_clear_pending()
		return 0
	var areas: Array[Rect2i] = []
	if not full:
		areas = _dirty.values()
	var payload := _encode(areas, null if full else _sent)
	if payload.is_empty():
		_update_clock()
		return 0
	if send_deltas:
		if full or not _sent:
			_sent = _FogBaseline.new(field, data_format.include_visibility)
		else:
			_sent.update(field, areas)
	_revision = (_revision + 1) & 0xffffffff
	_outgoing = Outgoing.new(payload, _stream, _revision, full, max_packet_bytes)
	var total := _outgoing.wire_bytes
	_clear_pending()
	_drain()
	return total


# A custom data format can run callbacks. Never advance the baseline or stamp old
# bytes with a new stream ID if the source changed during encoding.
func _encode(areas: Array[Rect2i] = [], baseline: _FogBaseline = null) -> PackedByteArray:
	var version := _source_version
	_encoding = true
	var data := PackedByteArray()
	if baseline:
		var limit := data_format.sparse_edit_limit()
		if version == _source_version:
			var edits := baseline.changes(field, areas, limit)
			if edits.is_empty():
				_clear_pending()
			else:
				data = data_format.encode_delta(field, areas, edits)
	else:
		data = data_format.encode(field, areas)
	_encoding = false
	if version != _source_version or data.size() > MAX_FRAME:
		return PackedByteArray()
	return data


func _clear_pending() -> void:
	_field_reset = field.reset_revision
	_full = false
	_dirty.clear()
	_elapsed = 0.0
	_update_clock()


func _drain() -> void:
	if _sending:
		return
	_sending = true
	var frame := _outgoing
	while _outgoing == frame and _spend(frame.next_size()):
		packet_ready.emit(frame.take())
		# A listener can change maps while dispatching a packet.
		if _outgoing == frame and frame.offset == frame.data.size():
			_outgoing = null
			published.emit(_revision, frame.count, frame.wire_bytes)
	_sending = false
	_update_clock()


# Allow an initial packet and at most 100 ms of catch-up after a stall.
# Budget persists across field changes so rerolling cannot reset the limit.
func _spend(bytes: int) -> bool:
	if not max_bytes_per_second:
		return true
	var now := _clock_usec()
	var capacity := maxi(max_packet_bytes, bytes) + max_bytes_per_second * 0.1
	if _last_refill < 0:
		_credit = max_packet_bytes
	else:
		var elapsed := maxi(0, now - _last_refill) / 1000000.0
		_credit = minf(capacity, _credit + elapsed * max_bytes_per_second)
	_last_refill = now
	if _credit < bytes:
		return false
	_credit -= bytes
	return true


func _clock_usec() -> int:
	return Time.get_ticks_usec()


## An immediate, unpaced snapshot for just one late joiner. The caller
## controls delivery. To pace a snapshot for the whole group use flush(true).
func snapshot_packets() -> Array[PackedByteArray]:
	var packets: Array[PackedByteArray] = []
	if _suspended or not _publishing or _encoding or _field.updating:
		return packets
	var data := _encode()
	if data.is_empty():
		return packets
	if _full or not _dirty.is_empty():
		# A joining reader sees the current pass. Include all pending cells
		# next time, even those restored to their previously published state.
		_sent = null
	var frame := Outgoing.new(data, _stream, _revision, true, max_packet_bytes)
	while frame.offset < data.size():
		packets.append(frame.take())
	return packets


## No changes are visible until the entire revision is received and validated.
## A packet supplied by a listener is queued until the current notification ends.
func receive_packet(packet: PackedByteArray) -> bool:
	if _suspended or not _reader or not _reader.belongs(packet):
		return false
	if _receiving:
		_queued.append(packet.duplicate())
		return true
	_receiving = true
	var accepted := _receive(packet)
	while not _queued.is_empty():
		# A synchronous repair can enqueue every fragment of a large map.
		# Drain in order without moving the rest of the queue for each packet.
		var batch := _queued
		var reader := _reader
		_queued = []
		for next in batch:
			if reader != _reader:
				break
			_receive(next)
	_receiving = false
	return accepted


func _receive(packet: PackedByteArray) -> bool:
	var reader := _reader
	var result := reader.push(packet)
	if result == FogPackets.Result.COMPLETE:
		var valid := data_format.apply(field, reader.data)
		# A field listener may bind a different map during the restore.
		if reader != _reader:
			return false
		if valid:
			_revision = reader.commit()
			applied.emit(_revision)
			return true
		result = reader.reject()
	if result == FogPackets.Result.NEED_SNAPSHOT:
		snapshot_needed.emit()
	return result == FogPackets.Result.ACCEPTED
