# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

@abstract
extends RefCounted
## EFS1 framing only. Field encoding and delivery schedules belong to the caller.

const MAGIC := 0x31534645 # EFS1
const HEADER := 20
const FULL := 1 << 31
const MAX_FRAME := 72 * 1024 * 1024
const MAX_PACKET := 60000

enum Result { REJECTED, ACCEPTED, COMPLETE, NEED_SNAPSHOT }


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


# One ordered stream per binding. A missing baseline and a last committed
# revision of zero are distinct, even when a repair is pending.
class Incoming:
	var data := PackedByteArray()
	var serial := -1
	var _stream: int
	var _size_flags := 0
	var _last := -1
	var _has_baseline := false
	var _repair_pending := false

	func _init(stream: int) -> void:
		_stream = stream

	# Keep the replay boundary, but do not splice old fragments or apply
	# a delta to a field that has changed format or missed a publication.
	func restart() -> Incoming:
		var next := Incoming.new(_stream)
		next._last = _last
		return next

	func belongs(packet: PackedByteArray) -> bool:
		return packet.size() > HEADER and packet.size() <= MAX_PACKET \
				and packet.decode_u32(0) == MAGIC and packet.decode_u32(4) == _stream

	func push(packet: PackedByteArray) -> Result:
		var sequence := packet.decode_u32(8)
		var size_flags := packet.decode_u32(12)
		var length := size_flags & ~FULL
		var offset := packet.decode_u32(16)
		var end := offset + packet.size() - HEADER
		if length > MAX_FRAME or end > length:
			return Result.REJECTED

		var distance := (sequence - _last) & 0xffffffff
		if _last >= 0 and (distance >= FULL or (distance == 0 and _has_baseline and not _repair_pending)):
			return Result.REJECTED
		if serial >= 0 and ((sequence - serial) & 0xffffffff) >= FULL:
			return Result.REJECTED
		if not (size_flags & FULL) and (not _has_baseline or _repair_pending or distance != 1):
			return reject()

		# A retransmission of already assembled bytes cannot invalidate the
		# rest of the frame. A new snapshot can replace an interrupted delta.
		if sequence == serial and size_flags == _size_flags and end <= data.size() \
				and data.slice(offset, end) == packet.slice(HEADER):
			return Result.REJECTED
		if offset == 0:
			data.clear()
			serial = sequence
			_size_flags = size_flags
		if sequence != serial or size_flags != _size_flags or offset != data.size():
			return reject()
		data.append_array(packet.slice(HEADER))
		return Result.COMPLETE if data.size() == length else Result.ACCEPTED

	func commit() -> int:
		_last = serial
		_has_baseline = true
		_repair_pending = false
		_clear()
		return _last

	func reject() -> Result:
		_clear()
		if _repair_pending:
			return Result.REJECTED
		_repair_pending = true
		return Result.NEED_SNAPSHOT

	func _clear() -> void:
		serial = -1
		_size_flags = 0
		data = PackedByteArray()
