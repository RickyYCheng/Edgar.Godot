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
## Emitted when the publication mode, interval or byte budget changes.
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

var _field: EdgarFogGrid
var _stream := 0
var _binding := 0
var _publishing := false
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
	_binding += 1
	_field = value
	_stream = stream_id & 0xffffffff
	_publishing = publish and value != null
	_has_baseline = false
	_awaiting_snapshot = false
	_revision = 0
	_requested = false
	_outgoing = null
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
	if _field_reset != field.reset_revision or not send_deltas:
		_dirty.clear()
		_full = true
	else:
		EdgarFogGrid.merge_region(_dirty, area)
	_update_clock()


func _update_clock() -> void:
	set_process(_outgoing != null or _requested or (pending and timing != Timing.MANUAL))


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
func flush(force_full := false) -> int:
	if not _publishing:
		return 0
	if _sending or _outgoing:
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
	var payload: PackedByteArray
	if full or not _sent:
		payload = codec.encode(field, areas)
	else:
		var edits := _sent.changes(field, areas, EdgarFogCodec.MAX_EDITS if codec.compress else 0)
		if edits.is_empty():
			_clear_pending()
			return 0
		payload = codec.encode_delta(field, areas, edits)
	if payload.is_empty() or payload.size() > MAX_FRAME:
		_update_clock()
		return 0
	if send_deltas:
		if full or not _sent:
			_sent = EdgarFogGrid.Baseline.new(field, codec.include_visibility)
		else:
			_sent.update(field, areas)
	_revision = (_revision + 1) & 0xffffffff
	_outgoing = Outgoing.new(payload, _stream, _revision, full, max_packet_bytes)
	var total := _outgoing.wire_bytes
	_clear_pending()
	_drain()
	return total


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
	if not _publishing:
		return packets
	var data := codec.encode(field)
	if data.is_empty() or data.size() > MAX_FRAME:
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
	# Compare on the same 32-bit ring used by the wire header. A new
	# reader may start from a snapshot at any revision, including zero.
	var distance := (serial - _revision) & 0xffffffff
	if (_has_baseline and distance == 0) or ((_has_baseline or _revision != 0) and distance >= 0x80000000):
		return false
	if not (size_flags & FULL) and (not _has_baseline or distance != 1):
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
		var binding := _binding
		var valid := codec.apply(field, data)
		# A field change listener may bind another map during the restore.
		if binding != _binding:
			return false
		if not valid:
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


# Encode once and materialize one packet at a time. The next revision
# accumulates in the grid and dirty rectangles while this one is in flight.
class Outgoing:
	var data: PackedByteArray
	var offset := 0
	var step: int
	var count: int
	var wire_bytes: int
	var header := PackedByteArray()

	func _init(payload: PackedByteArray, stream: int, serial: int, full: bool, limit: int) -> void:
		data = payload
		step = limit - HEADER
		count = (data.size() + step - 1) / step
		wire_bytes = data.size() + count * HEADER
		header.resize(HEADER)
		header.encode_u32(0, MAGIC)
		header.encode_u32(4, stream)
		header.encode_u32(8, serial)
		header.encode_u32(12, data.size() | (FULL if full else 0))

	func next_size() -> int:
		return HEADER + mini(step, data.size() - offset)

	func take() -> PackedByteArray:
		var packet := header.duplicate()
		packet.encode_u32(16, offset)
		packet.append_array(data.slice(offset, offset + step))
		offset += packet.size() - HEADER
		return packet
