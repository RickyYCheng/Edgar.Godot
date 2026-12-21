# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

class_name EdgarFogSync
extends Node
## A single authoritative field and its readers. Route packet_ready over an
## ordered, reliable channel to authorized peers. Bind a separate field per team.

enum Timing { ON_CHANGE, INTERVAL, MANUAL }

signal packet_ready(packet: PackedByteArray)
## One notification per flush, after the last packet. Excludes transport overhead.
signal published(revision: int, packet_count: int, byte_count: int)
signal applied(revision: int)
## Emitted when the publication mode or its interval changes.
signal schedule_changed
## A missing baseline or gap requires a fresh snapshot from the publisher.
signal snapshot_needed

const MAGIC := 0x31534645 # EFS1
const HEADER := 20
const FULL := 1 << 31
const MAX_FRAME := 72 * 1024 * 1024

@export var codec: EdgarFogCodec = EdgarFogCodec.new():
	set(value):
		if codec and codec.changed.is_connected(_request_full):
			codec.changed.disconnect(_request_full)
		codec = value if value else EdgarFogCodec.new()
		codec.changed.connect(_request_full)
		_request_full()
@export var timing := Timing.ON_CHANGE:
	set(value):
		if timing == value:
			return
		timing = value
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
		max_packet_bytes = clampi(value, 64, 60000)

var field: EdgarFogGrid:
	get: return _field
var revision: int:
	get: return _revision
var pending: bool:
	get: return _full or not _dirty.is_empty()

var _field: EdgarFogGrid
var _stream := 0
var _publishing := false
var _sending := false
var _revision := 0
var _full := false
var _dirty: Dictionary[Vector2i, Rect2i] = {}
var _elapsed := 0.0
var _sent: EdgarFogGrid.Baseline
var _has_baseline := false
var _awaiting_snapshot := false
var _incoming := PackedByteArray()
var _incoming_revision := 0
var _incoming_size := 0


func _init() -> void:
	if not codec.changed.is_connected(_request_full):
		codec.changed.connect(_request_full)


func _ready() -> void:
	_update_clock()


## Give a new generation a distinct id on both sides, even for equal sizes.
## Passing null releases the field. No view or MultiplayerAPI is required.
func bind_field(value: EdgarFogGrid, stream_id := 0, publish := true) -> void:
	if _field and _field.changed.is_connected(_mark):
		_field.changed.disconnect(_mark)
	_field = value
	_stream = stream_id & 0xffffffff
	_publishing = publish and value != null
	_has_baseline = false
	_awaiting_snapshot = false
	_revision = 0
	_incoming.clear()
	_incoming_size = 0
	_elapsed = 0.0
	if _publishing:
		_field.changed.connect(_mark)
	_request_full()


func _request_full() -> void:
	_sent = null
	_dirty.clear()
	_full = _publishing
	_update_clock()


func _mark(area: Rect2i) -> void:
	if _full:
		return
	if area.size == field.size or not send_deltas:
		_dirty.clear()
		_full = true
	else:
		EdgarFogGrid.merge_region(_dirty, area)
	_update_clock()


func _update_clock() -> void:
	set_process(pending and timing != Timing.MANUAL)


func _process(delta: float) -> void:
	_elapsed += delta
	if timing == Timing.ON_CHANGE or (timing == Timing.INTERVAL and _elapsed >= interval):
		flush()


## Use from end-of-turn logic, a fixed network tick or a save checkpoint.
## Returns wire bytes, including fragment headers but excluding RPC overhead.
func flush(force_full := false) -> int:
	if _sending or not _publishing or (not pending and not force_full):
		return 0
	var full := force_full or _full or not send_deltas
	if full and not force_full and _sent and _sent.matches(field):
		_clear_pending()
		return 0
	var areas: Array[Rect2i] = []
	if not full:
		areas = _dirty.values()
	var payload: PackedByteArray
	if full or not _sent:
		payload = codec.encode(field, areas)
	else:
		var edits := _sent.changes(field, areas, EdgarFogCodec.MAX_EDITS if codec.compress else 0)
		if edits.is_empty():
			_clear_pending()
			return 0
		payload = codec.encode_delta(field, areas, edits)
	var packets := _fragment(payload, _revision + 1, full)
	if packets.is_empty():
		return 0
	if send_deltas:
		if full or not _sent:
			_sent = EdgarFogGrid.Baseline.new(field, codec.include_visibility)
		else:
			_sent.update(field, areas)
	_sending = true
	_revision += 1
	_clear_pending()
	var total := 0
	for packet in packets:
		total += packet.size()
		packet_ready.emit(packet)
		# A listener can leave a map while packets are being dispatched.
		if _revision == 0:
			_sending = false
			return total
	published.emit(_revision, packets.size(), total)
	_sending = false
	return total


func _clear_pending() -> void:
	_full = false
	_dirty.clear()
	_elapsed = 0.0
	_update_clock()


## Send only to a new or reconnecting reader. Existing readers retain their
## sequence and any local edits waiting for the next scheduled flush.
func snapshot_packets() -> Array[PackedByteArray]:
	if not _publishing:
		return []
	if pending:
		# A joining reader sees the current pass. Include all pending cells
		# next time, even those restored to their previously published state.
		_sent = null
	return _fragment(codec.encode(field), _revision, true)


func _fragment(data: PackedByteArray, serial: int, full: bool) -> Array[PackedByteArray]:
	var packets: Array[PackedByteArray] = []
	if data.is_empty() or data.size() > MAX_FRAME:
		return packets
	var step := max_packet_bytes - HEADER
	for offset in range(0, data.size(), step):
		var packet := PackedByteArray()
		packet.resize(HEADER)
		packet.encode_u32(0, MAGIC)
		packet.encode_u32(4, _stream)
		packet.encode_u32(8, serial)
		packet.encode_u32(12, data.size() | (FULL if full else 0))
		packet.encode_u32(16, offset)
		packet.append_array(data.slice(offset, offset + step))
		packets.append(packet)
	return packets


## No changes are visible until the entire revision is received and validated.
func receive_packet(packet: PackedByteArray) -> bool:
	if not field or _publishing or packet.size() <= HEADER or packet.size() > 60000:
		return false
	if packet.decode_u32(0) != MAGIC or packet.decode_u32(4) != _stream:
		return false
	var serial := packet.decode_u32(8)
	var size_flags := packet.decode_u32(12)
	var length := size_flags & ~FULL
	var offset := packet.decode_u32(16)
	if length > MAX_FRAME or offset + packet.size() - HEADER > length:
		return false
	if serial < _revision or (_has_baseline and serial == _revision):
		return false
	if not (size_flags & FULL) and (not _has_baseline or serial != _revision + 1):
		return _resync()
	if offset == 0:
		_awaiting_snapshot = false
		_incoming.clear()
		_incoming_revision = serial
		_incoming_size = size_flags
	if serial != _incoming_revision or size_flags != _incoming_size or offset != _incoming.size():
		return _resync()
	_incoming.append_array(packet.slice(HEADER))
	if _incoming.size() == length:
		var data := _incoming
		_incoming = PackedByteArray()
		if not codec.apply(field, data):
			return _resync()
		_revision = serial
		_has_baseline = true
		applied.emit(_revision)
	return true


func _resync() -> bool:
	_incoming.clear()
	_incoming_size = 0
	_has_baseline = false
	# All remaining fragments of a broken frame require the same snapshot.
	if not _awaiting_snapshot:
		_awaiting_snapshot = true
		snapshot_needed.emit()
	return false
