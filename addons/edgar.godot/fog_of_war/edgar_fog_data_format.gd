# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

class_name EdgarFogDataFormat
extends Resource
## Serializes fog exploration and visibility as a whole field or selected regions.
## Override encode() and apply() together to write and read a different format.

## Exploration alone costs one bit per cell. Current visibility adds a second.
@export var include_visibility := true:
	set(value):
		if include_visibility != value:
			include_visibility = value
			emit_changed()
## Use compact cell updates or Zstandard when they save space.
@export var compress := true

const MAGIC := 0x31474645 # EFG1
const HEADER := 16
const VISIBILITY := 1
const COMPRESSED := 2
const CELLS := 4
const MAX_EDITS := 512
const REGION_HEADER := 8


## Maximum number of individual cell edits to encode before using rectangles.
## Return zero to work with rectangles only. Empty changes are always skipped.
func sparse_edit_limit() -> int:
	return MAX_EDITS if compress else 0


## Empty regions select a complete save. Supply disjoint rectangles in grid coordinates.
func encode(field: EdgarFogGrid, regions: Array[Rect2i] = []) -> PackedByteArray:
	if not field:
		return PackedByteArray()
	var areas: Array[Rect2i] = regions.duplicate()
	if areas.is_empty():
		areas.append(Rect2i(Vector2i.ZERO, field.size))
	elif compress and areas.size() <= MAX_EDITS and areas.all(_single_cell):
		return _encode_cells(field, areas)
	if areas.size() > 65535:
		return PackedByteArray()
	var payload := PackedByteArray()
	var cells := 0
	for area in areas:
		cells += area.get_area()
		if cells > field.size.x * field.size.y:
			return PackedByteArray()
		var data := field.read_region(area)
		if data.is_empty():
			return PackedByteArray()
		var start := payload.size()
		payload.resize(start + REGION_HEADER)
		payload.encode_u16(start, area.position.x)
		payload.encode_u16(start + 2, area.position.y)
		payload.encode_u16(start + 4, area.size.x)
		payload.encode_u16(start + 6, area.size.y)
		payload.append_array(data)
		if include_visibility:
			payload.append_array(field.read_region(area, true))
	if not _disjoint(areas, field.size.y):
		return PackedByteArray()
	return _frame(field.size, areas.size(), payload, VISIBILITY if include_visibility else 0)


## Choose between complete dirty rectangles and their net cell edits.
## Both candidates go through encode, including for a custom data format.
func encode_delta(field: EdgarFogGrid, areas: Array[Rect2i], edits: Array[Rect2i]) -> PackedByteArray:
	if not compress or is_same(areas, edits):
		return encode(field, areas)
	var cells := encode(field, edits)
	if not cells.is_empty() and cells.size() <= HEADER + REGION_HEADER + 4:
		return cells
	var rectangles := encode(field, areas)
	if cells.is_empty() or (not rectangles.is_empty() and rectangles.size() < cells.size()):
		return rectangles
	return cells


func _frame(size: Vector2i, count: int, payload: PackedByteArray, flags: int) -> PackedByteArray:
	var output := PackedByteArray()
	output.resize(HEADER)
	output.encode_u32(0, MAGIC)
	output.encode_u16(4, size.x)
	output.encode_u16(6, size.y)
	output.encode_u16(10, count)
	output.encode_u32(12, payload.size())
	if compress and (flags & CELLS) == 0 and payload.size() >= 32:
		var packed := payload.compress(FileAccess.COMPRESSION_ZSTD)
		if not packed.is_empty() and packed.size() < payload.size():
			flags |= COMPRESSED
			payload = packed
	output.encode_u16(8, flags)
	output.append_array(payload)
	return output


func _single_cell(area: Rect2i) -> bool:
	return area.size == Vector2i.ONE


# Each unsigned varint holds a gap from the previous index and two state bits.
# States are absolute, so the reader never has to replay a visibility pass.
func _encode_cells(field: EdgarFogGrid, areas: Array[Rect2i]) -> PackedByteArray:
	var edits := PackedInt32Array()
	for area in areas:
		var cell := area.position
		if not field.contains(cell):
			return PackedByteArray()
		var state := field.state_at(cell)
		if not include_visibility and state == EdgarFogGrid.State.VISIBLE:
			state = EdgarFogGrid.State.EXPLORED
		edits.append(((cell.y * field.size.x + cell.x) << 2) | state)
	edits.sort()
	var payload := PackedByteArray()
	var cursor := 0
	for edit in edits:
		var value := edit - (cursor << 2)
		if value < 0:
			return PackedByteArray()
		cursor = (edit >> 2) + 1
		while value >= 128:
			payload.append(128 | (value & 127))
			value >>= 7
		payload.append(value)
	return _frame(field.size, edits.size(), payload, CELLS | (VISIBILITY if include_visibility else 0))


func _apply_cells(field: EdgarFogGrid, data: PackedByteArray, count: int, visibility: bool) -> bool:
	if count <= 0 or count > MAX_EDITS or data.size() > HEADER + 5 * count:
		return false
	var edits: Dictionary[Vector2i, EdgarFogGrid.State] = {}
	var cursor := 0
	var offset := HEADER
	for i in count:
		var value := 0
		var shift := 0
		while true:
			if offset >= data.size() or shift > 28:
				return false
			var byte := data[offset]
			offset += 1
			value |= (byte & 127) << shift
			if byte < 128:
				if shift > 0 and byte == 0:
					return false
				break
			shift += 7
		cursor += value >> 2
		var state := value & 3
		if cursor >= field.size.x * field.size.y or state > EdgarFogGrid.State.VISIBLE:
			return false
		if not visibility and state == EdgarFogGrid.State.VISIBLE:
			return false
		edits[Vector2i(cursor % field.size.x, cursor / field.size.x)] = state as EdgarFogGrid.State
		cursor += 1
	return offset == data.size() and field.set_cells(edits)


## Reject an incompatible size, bad bit mask or truncated batch before mutation.
func apply(field: EdgarFogGrid, data: PackedByteArray) -> bool:
	if not field or data.size() <= HEADER or data.decode_u32(0) != MAGIC:
		return false
	if Vector2i(data.decode_u16(4), data.decode_u16(6)) != field.size:
		return false
	var flags := data.decode_u16(8)
	var count := data.decode_u16(10)
	var length := data.decode_u32(12)
	if flags == CELLS or flags == (CELLS | VISIBILITY):
		return length == data.size() - HEADER and _apply_cells(field, data, count, bool(flags & VISIBILITY))
	var planes := 2 if flags & VISIBILITY else 1
	var capacity := EdgarFogGrid.mask_bytes(field.size) * planes + count * (REGION_HEADER + 4 * planes)
	if flags & ~(VISIBILITY | COMPRESSED) or not count or length > capacity \
			or length < count * (REGION_HEADER + 4 * planes):
		return false
	var payload := data.slice(HEADER)
	if flags & COMPRESSED:
		if length <= payload.size():
			return false
		payload = payload.decompress(length, FileAccess.COMPRESSION_ZSTD)
	if payload.size() != length:
		return false
	var offset := 0
	var changes: Array[Dictionary] = []
	var areas: Array[Rect2i] = []
	var cells := 0
	for i in count:
		if offset + REGION_HEADER > length:
			return false
		var area := Rect2i(payload.decode_u16(offset), payload.decode_u16(offset + 2),
			payload.decode_u16(offset + 4), payload.decode_u16(offset + 6))
		offset += REGION_HEADER
		cells += area.size.x * area.size.y
		if cells > field.size.x * field.size.y:
			return false
		var size := EdgarFogGrid.mask_bytes(area.size)
		if offset + size * planes > length:
			return false
		var explored := payload.slice(offset, offset + size)
		offset += size
		var visible := PackedByteArray()
		if planes == 2:
			visible = payload.slice(offset, offset + size)
			offset += size
		if count == 1:
			return offset == length and field.restore_region(area, explored, visible)
		if not field.valid_region(area, explored, visible):
			return false
		areas.append(area)
		changes.append({"area": area, "explored": explored, "visible": visible})
	if offset != length or not _disjoint(areas, field.size.y):
		return false
	field._restore_regions(changes)
	return true


# Scan validated rectangles left to right. One end per row suffices, including
# when two regions touch along an edge. Avoid quadratic pairwise comparisons.
static func _disjoint(areas: Array[Rect2i], height: int) -> bool:
	if areas.size() < 2:
		return true
	if areas.size() == 2:
		return not areas[0].intersects(areas[1])
	areas.sort_custom(func(a: Rect2i, b: Rect2i): return a.position.x < b.position.x)
	var ends := PackedInt32Array()
	ends.resize(height)
	for area in areas:
		for y in range(area.position.y, area.end.y):
			if ends[y] > area.position.x:
				return false
			ends[y] = area.end.x
	return true
