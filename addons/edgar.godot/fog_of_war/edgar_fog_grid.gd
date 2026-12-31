# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

@tool
class_name EdgarFogGrid
extends RefCounted
## Exploration data independent of scene, world scale and rendering.
## Call begin_visibility_pass once before revealing all observers for a turn.
## Skip it for a permanent reveal brush.

enum State { HIDDEN, EXPLORED, VISIBLE }

signal changed(cells: Rect2i)
# Dependent fields and delta publishers need the entire set before any
# per-region listener can read a projection or flush a snapshot.
signal _regions_committed(areas: Array[Rect2i], generation: int)

const REGION_SIDE := 128
const MASK_WORDS := [0, 0xff, 0xffff]
const FogSight := preload("internal/fog_sight.gd")

var size: Vector2i:
	get: return _size

## True while batch_update is still collecting edits for the current pass.
var updating: bool:
	get: return _batch_generation >= 0

## Changes when resize, restore or a new background invalidates the region
## index. A normal edit can touch the entire field without changing this value.
var reset_revision: int:
	get: return _reset_revision

## Cells outside modified_regions() are guaranteed to have this state.
var base_state: State:
	get: return _base

## Uniform grids can be rendered as one solid rectangle without a texture.
## -1 means that the field may contain a mixture of states.
var uniform_state: int:
	get: return _base if _coverage.is_empty() else -1

var _size := Vector2i.ZERO
var _reset_revision := 0
# A pass can be superseded by edits inside a batch or from a listener.
# Count the writes themselves, independently of notification and wire revisions.
var _edit_revision := 0
var _explored := PackedByteArray()
var _visible := PackedByteArray()
var _base := State.HIDDEN
var _coverage: Dictionary[Vector2i, Rect2i] = {}
var _sight: Dictionary[Vector2i, Rect2i] = {}
var _batch_generation := -1
var _batch_areas: Dictionary[Vector2i, Rect2i] = {}


func _init(dimensions := Vector2i.ONE) -> void:
	resize(dimensions.clampi(1, 16384))


## Run update(field) synchronously. Edits take effect immediately, but
## observers see only the final pass. Nested batches join the outer one.
func batch_update(update: Callable) -> void:
	if not update.is_valid():
		return
	if updating:
		update.call(self)
		return
	_batch_generation = _reset_revision
	update.call(self)
	var reset := _batch_generation != _reset_revision
	_batch_generation = -1
	var areas := _batch_areas.values()
	_batch_areas.clear()
	if reset:
		areas.assign([Rect2i(Vector2i.ZERO, _size)])
	if not areas.is_empty():
		_emit_regions(areas)


## Changing dimensions clears both masks. Reapplying the same size preserves them.
func resize(dimensions: Vector2i) -> void:
	if dimensions == _size or dimensions != dimensions.clampi(1, 16384):
		return
	_size = dimensions
	# Preserve the original 32-bit aligned, row-major save format.
	var bytes := mask_bytes(_size)
	_explored.resize(bytes)
	_visible.resize(bytes)
	reset()


func contains(cell: Vector2i) -> bool:
	return cell.x >= 0 and cell.y >= 0 and cell.x < _size.x and cell.y < _size.y


func state_at(cell: Vector2i) -> State:
	if not contains(cell):
		return State.HIDDEN
	var index := cell.y * _size.x + cell.x
	var bit := 1 << (index & 7)
	if _visible[index >> 3] & bit:
		return State.VISIBLE
	return State.EXPLORED if _explored[index >> 3] & bit else State.HIDDEN


## A block is visible if any sample is visible, otherwise explored if any
## sample is explored. Test both packed planes without copying the block.
func strongest_state(cells: Rect2i) -> State:
	var area := cells.intersection(Rect2i(Vector2i.ZERO, size))
	if not area.has_area():
		return State.HIDDEN
	if _coverage.is_empty():
		return _base
	var explored := false
	for y in range(area.position.y, area.end.y):
		var first := y * size.x + area.position.x
		var last := first + area.size.x - 1
		for byte in range(first >> 3, (last >> 3) + 1):
			var mask := 255
			if byte == (first >> 3):
				mask &= 255 << (first & 7)
			if byte == (last >> 3):
				mask &= (2 << (last & 7)) - 1
			if _visible[byte] & mask:
				return State.VISIBLE
			if _explored[byte] & mask:
				explored = true
	return State.EXPLORED if explored else State.HIDDEN


## Interleave exploration and visibility bytes for columns [first, end).
## Column i starts at cell x = i * 8. Offset is in bytes.
## Repeat the nearest border cell outside the grid so filters can sample edges.
func copy_mask_row(first: int, end: int, y: int, target: PackedByteArray, offset: int) -> void:
	var count := end - first
	if first >= end or count <= 0 or offset < 0 or count > (target.size() - offset) / 2:
		return
	y = clampi(y, 0, _size.y - 1)
	while first < 0 and first < end:
		target.encode_u16(offset, MASK_WORDS[state_at(Vector2i(0, y))])
		offset += 2
		first += 1
	var row := y * _size.x
	var shift := row & 7
	var full := mini(end, _size.x / 8)
	var start := (row >> 3) + mini(first, full)
	var stop := (row >> 3) + full
	# A row may start in the middle of the preceding row's final byte.
	if not shift:
		for i in range(start, stop):
			target[offset] = _explored[i]
			target[offset + 1] = _visible[i]
			offset += 2
	else:
		for i in range(start, stop):
			target[offset] = (_explored.decode_u16(i) >> shift) & 255
			target[offset + 1] = (_visible.decode_u16(i) >> shift) & 255
			offset += 2
	if full >= end:
		return
	var edge: int = MASK_WORDS[state_at(Vector2i(_size.x - 1, y))]
	var column := maxi(first, full)
	# A partial byte can also contain the next row. Keep only this row's bits.
	if column == full and (_size.x & 7):
		var tail := _size.x & 7
		var keep := (1 << tail) - 1
		var explored := _explored.decode_u16(stop) if tail + shift > 8 else _explored[stop]
		var visible := _visible.decode_u16(stop) if tail + shift > 8 else _visible[stop]
		var pair := ((explored >> shift) & keep) | (((visible >> shift) & keep) << 8)
		target.encode_u16(offset, pair | (edge & ~(keep * 0x101)))
		offset += 2
		column += 1
	while column < end:
		target.encode_u16(offset, edge)
		offset += 2
		column += 1


func reset(revealed := false) -> void:
	fill(State.VISIBLE if revealed else State.HIDDEN)


func fill(state: State) -> void:
	if state < State.HIDDEN or state > State.VISIBLE:
		return
	_base = state
	_coverage.clear()
	_sight.clear()
	_explored.fill(0 if state == State.HIDDEN else 255)
	_visible.fill(255 if state == State.VISIBLE else 0)
	if state != State.HIDDEN:
		_clear_padding()
	_notify_reset()


## Conservative coverage for a newly attached view. Empty on uniform resets.
func modified_regions() -> Array[Rect2i]:
	return _coverage.values()


## One bit per cell in row-major order, padded to 32 bits for old saves.
static func mask_bytes(dimensions: Vector2i) -> int:
	return ((dimensions.x * dimensions.y + 31) >> 5) * 4


func snapshot() -> PackedByteArray:
	return _explored.duplicate()


## Restore a saved exploration mask. Pass false to start with no active observers.
func restore(data: PackedByteArray, visible := true) -> bool:
	return restore_region(Rect2i(Vector2i.ZERO, _size), data, data if visible else PackedByteArray())


## Apply sparse absolute states atomically and notify each affected region once.
func set_cells(edits: Dictionary[Vector2i, State]) -> bool:
	for cell in edits:
		if not contains(cell) or edits[cell] < State.HIDDEN or edits[cell] > State.VISIBLE:
			return false
	var dirty: Dictionary[Vector2i, Rect2i] = {}
	for cell in edits:
		var state := edits[cell]
		if state == state_at(cell):
			continue
		var index := cell.y * _size.x + cell.x
		var tile := Rect2i(cell, Vector2i.ONE)
		_paint(index, state != State.HIDDEN)
		if state == State.EXPLORED:
			_visible[index >> 3] &= ~(1 << (index & 7))
		elif state == State.VISIBLE and _base != State.VISIBLE:
			merge_region(_sight, tile)
		merge_region(dirty, tile)
	var areas := dirty.values()
	for area in areas:
		merge_region(_coverage, area)
	_record_changes(areas)
	return true


func _contains_region(area: Rect2i) -> bool:
	# Avoid adding two potentially large signed Vector2i components.
	return area.has_area() and contains(area.position) \
		and area.size.x <= _size.x - area.position.x and area.size.y <= _size.y - area.position.y


## Copy exploration or current visibility in row-major order. Rows share bytes.
## Only the end of the mask is padded, to mask_bytes(area.size).
func read_region(area: Rect2i, visibility := false) -> PackedByteArray:
	var result := PackedByteArray()
	if not _contains_region(area):
		return result
	var source := _visible if visibility else _explored
	if area.size == _size:
		return source.duplicate()
	result.resize(mask_bytes(area.size))
	_copy_rows(source, _size.x, area.position, result, area.size.x, Vector2i.ZERO, area.size)
	return result


## An absent visibility mask makes the restored cells explored or hidden.
## Callers can validate a batch with valid_region before applying any part.
func valid_region(area: Rect2i, explored: PackedByteArray, visible := PackedByteArray()) -> bool:
	if not _contains_region(area):
		return false
	if explored.size() != mask_bytes(area.size):
		return false
	if visible.is_empty() or visible == explored:
		return true
	if visible.size() != explored.size():
		return false
	for i in visible.size():
		if visible[i] & ~explored[i]:
			return false
	return true


## Pass read_region(area) and optionally read_region(area, true) from the source.
## Omitting the second mask clears current visibility inside the restored area.
func restore_region(area: Rect2i, explored: PackedByteArray, visible := PackedByteArray()) -> bool:
	if not valid_region(area, explored, visible):
		return false
	if area.size == _size:
		_explored = explored.duplicate()
		if visible.is_empty():
			_visible.fill(0)
		else:
			_visible = visible.duplicate()
		_clear_padding()
		_reindex()
		_notify_reset()
		return true
	if _write_region(area, explored, visible):
		_notify(area, not visible.is_empty())
	return true


func _write_region(area: Rect2i, explored: PackedByteArray, visible: PackedByteArray) -> bool:
	var memory := _copy_rows(explored, area.size.x, Vector2i.ZERO, _explored, _size.x, area.position, area.size)
	var sight := _copy_rows(visible, area.size.x, Vector2i.ZERO, _visible, _size.x, area.position, area.size)
	return memory or sight


# The data format validates every disjoint region before this commit. Complete both
# planes and indexes before a listener can query, save or reset the field.
func _restore_regions(changes: Array[Dictionary]) -> void:
	var dirty: Dictionary[Vector2i, Rect2i] = {}
	for change in changes:
		var area: Rect2i = change.area
		if not _write_region(area, change.explored, change.visible):
			continue
		merge_region(_coverage, area)
		if _base != State.VISIBLE and not change.visible.is_empty():
			merge_region(_sight, area)
		merge_region(dirty, area)
	_record_changes(dirty.values())


func _record_changes(areas: Array[Rect2i]) -> void:
	if areas.is_empty():
		return
	_edit_revision += 1
	if not updating:
		_emit_regions(areas)
	elif _batch_generation == _reset_revision:
		for area in areas:
			merge_region(_batch_areas, area)


func _emit_regions(areas: Array[Rect2i]) -> void:
	var generation := _reset_revision
	if _regions_committed.has_connections():
		areas.make_read_only()
		_regions_committed.emit(areas, generation)
	for area in areas:
		if generation != _reset_revision:
			break
		changed.emit(area)


# Internal projections supply byte-aligned rows with known valid plane pairs.
func _replace_rows(area: Rect2i, stride: int, explored: PackedByteArray, visible: PackedByteArray) -> void:
	var memory := _copy_rows(explored, stride, Vector2i.ZERO, _explored, _size.x, area.position, area.size)
	var sight := _copy_rows(visible, stride, Vector2i.ZERO, _visible, _size.x, area.position, area.size)
	if memory or sight:
		_notify(area, sight)


static func _copy_rows(source: PackedByteArray, width: int, from: Vector2i,
		target: PackedByteArray, stride: int, to: Vector2i, extent: Vector2i) -> bool:
	var modified := false
	var empty := source.is_empty()
	for row in extent.y:
		var src := (from.y + row) * width + from.x
		var dest := (to.y + row) * stride + to.x
		var remaining := extent.x
		if (src & 7) == 0 and (dest & 7) == 0:
			while remaining >= 64:
				var bits := 0 if empty else source.decode_u64(src >> 3)
				if bits != target.decode_u64(dest >> 3):
					target.encode_u64(dest >> 3, bits)
					modified = true
				remaining -= 64
				src += 64
				dest += 64
		while remaining > 0:
			var count := mini(remaining, 8 - (dest & 7))
			var mask := (1 << count) - 1
			var value := 0
			if not empty:
				value = source[src >> 3] >> (src & 7)
				if (src & 7) + count > 8:
					value |= source[(src >> 3) + 1] << (8 - (src & 7))
			var old := target[dest >> 3]
			var next := (old & ~(mask << (dest & 7))) | ((value & mask) << (dest & 7))
			if old != next:
				target[dest >> 3] = next
				modified = true
			src += count
			dest += count
			remaining -= count
	return modified


# Incremental edits never touch unused bits. Keep fills and old saves in
# the same representation so a byte comparison also compares cell state.
func _clear_padding() -> void:
	var used := (_size.x * _size.y) & 31
	if used == 0:
		return
	var offset := _explored.size() - 4
	var mask := (1 << used) - 1
	_explored.encode_u32(offset, _explored.decode_u32(offset) & mask)
	_visible.encode_u32(offset, _visible.decode_u32(offset) & mask)


func _reindex() -> void:
	_coverage.clear()
	_sight.clear()
	_base = State.HIDDEN
	var bits := _size.x * _size.y
	var full_bytes := _explored.count(255)
	var all_explored := full_bytes == (bits >> 3) \
			and ((bits & 7) == 0 or _explored[full_bytes] == (1 << (bits & 7)) - 1)
	if all_explored and _visible == _explored:
		_base = State.VISIBLE
		return
	if all_explored or full_bytes > _explored.size() / 2:
		_base = State.VISIBLE if _visible.count(255) > _visible.size() / 2 else State.EXPLORED
	if not all_explored:
		_index_mask(_explored, 0 if _base == State.HIDDEN else 255, _coverage)
	if _base == State.VISIBLE:
		_index_mask(_visible, 255, _coverage)
	elif _visible == _explored:
		_sight.assign(_coverage)
	else:
		_index_mask(_visible, 0, _sight)
		for cells in _sight.values():
			merge_region(_coverage, cells)


func _index_mask(mask: PackedByteArray, background: int, regions: Dictionary[Vector2i, Rect2i]) -> void:
	if mask.count(background) == mask.size():
		return
	# Adjacent rows can share an edge byte. Clip each candidate run to this row.
	for y in _size.y:
		var start := y * _size.x
		var row := mask.slice(start >> 3, (start + _size.x + 7) >> 3)
		if row.count(background) == row.size():
			continue
		var i := 0
		while i < row.size():
			if row[i] == background:
				i += 1
				continue
			var first := maxi(0, i * 8 - (start & 7))
			var end := row.find(background, i)
			i = end if end >= 0 else row.size()
			var last := mini(_size.x, i * 8 - (start & 7))
			merge_region(regions, Rect2i(first, y, last - first, 1))


func begin_visibility_pass() -> void:
	if _base == State.VISIBLE:
		_base = State.EXPLORED
		_visible.fill(0)
		_sight.clear()
		_notify_reset()
		return
	if _sight.is_empty():
		return
	var previous := _sight.values()
	_sight.clear()
	_clear_visibility(previous)
	_record_changes(previous)


func _clear_visibility(previous: Array[Rect2i]) -> void:
	# A native fill wins on small or dense grids. On very large sparse maps,
	# touch only the rows seen last turn. Every bit in a shared byte expires.
	var budget := _visible.size() / 64
	for area in previous:
		budget -= (area.size.x / 8 + 2) * area.size.y
		if budget <= 0:
			_visible.fill(0)
			return
	for area in previous:
		for y in range(area.position.y, area.end.y):
			var start := y * _size.x + area.position.x
			for byte in range(start >> 3, (start + area.size.x + 7) >> 3):
				_visible[byte] = 0


## Reveal the first wall on each sight line and hide cells behind it.
## The predicate must return true for opaque cells and may be called repeatedly.
func reveal_sight(center: Vector2i, radius: int, opaque: Callable) -> void:
	if radius < 0 or not contains(center) or not opaque.is_valid():
		return
	var reach := mini(radius, size.x + size.y)
	var bounds := FogSight.new(size, center, reach, opaque, _reveal_cell).cast()
	if bounds.has_area():
		_notify(bounds, true)


func _reveal_cell(cell: Vector2i) -> bool:
	return _paint(cell.y * size.x + cell.x, true)


func paint_circle(center: Vector2i, radius := 0, reveal := true) -> void:
	if radius < 0:
		return
	# Avoid overflowing a signed 64-bit sum for coordinates near Vector2i.MIN.
	var squared := float(radius) * radius
	var far_x := maxf(absf(center.x), absf(size.x - 1 - center.x))
	var far_y := maxf(absf(center.y), absf(size.y - 1 - center.y))
	if far_x * far_x + far_y * far_y <= squared:
		if uniform_state != (State.VISIBLE if reveal else State.HIDDEN):
			reset(reveal)
		return
	var bounds := Rect2i(
		clampi(center.x - radius, 0, size.x), clampi(center.y - radius, 0, size.y), 0, 0)
	bounds.end = Vector2i(clampi(center.x + radius + 1, 0, size.x),
		clampi(center.y + radius + 1, 0, size.y))
	var dirty := false
	var state := State.VISIBLE if reveal else State.HIDDEN
	for y in range(bounds.position.y, bounds.end.y):
		var dy := y - center.y
		var span := floori(sqrt(maxf(0.0, squared - dy * dy)))
		var left := maxi(0, center.x - span)
		var right := mini(size.x, center.x + span + 1)
		if left < right and _paint_row(y, left, right, state):
			dirty = true
	if dirty:
		_notify(bounds, reveal)


## An inclusive start and exclusive end for each consecutive row, clipped to
## this field. EXPLORED adds memory while preserving any current visibility.
## Use set_cells() for absolute states, including dimming visible cells.
func paint_rows(first_y: int, spans: PackedInt32Array, state := State.VISIBLE) -> void:
	if (spans.size() & 1) or state < State.HIDDEN or state > State.VISIBLE:
		return
	var count := spans.size() / 2
	if first_y >= size.y or first_y <= -count:
		return
	var start := size
	var end := Vector2i.ZERO
	for i in range(maxi(0, -first_y), mini(count, size.y - first_y)):
		var left := maxi(0, spans[i * 2])
		var right := mini(size.x, spans[i * 2 + 1])
		var y := first_y + i
		if left < right and _paint_row(y, left, right, state):
			start = start.min(Vector2i(left, y))
			end = end.max(Vector2i(right, y + 1))
	if end.y > start.y:
		_notify(Rect2i(start, end - start), state == State.VISIBLE)


func _paint_row(y: int, left: int, right: int, state: State) -> bool:
	var first := y * _size.x + left
	var last := y * _size.x + right - 1
	var dirty := false
	for byte in range(first >> 3, (last >> 3) + 1):
		var mask := 255
		if byte == (first >> 3):
			mask &= 255 << (first & 7)
		if byte == (last >> 3):
			mask &= (2 << (last & 7)) - 1
		if state == State.VISIBLE:
			if (_visible[byte] & mask) != mask:
				_visible[byte] |= mask
				_explored[byte] |= mask
				dirty = true
		elif state == State.EXPLORED:
			if (_explored[byte] & mask) != mask:
				_explored[byte] |= mask
				dirty = true
		elif _explored[byte] & mask:
			_visible[byte] &= ~mask
			_explored[byte] &= ~mask
			dirty = true
	return dirty


## Coordinates are expressed in cells. Coverage uses the center of each cell.
func paint_polygon(points: PackedVector2Array, reveal := true) -> void:
	if points.size() < 3:
		return
	var rect := Rect2(points[0], Vector2.ZERO)
	for point in points:
		if not point.is_finite():
			return
		rect = rect.expand(point)
	if not rect.has_area():
		return
	rect = rect.intersection(Rect2(Vector2.ZERO, Vector2(size)))
	var bounds := Rect2i(Vector2i(rect.position.floor()), Vector2i.ZERO)
	bounds.end = Vector2i(rect.end.ceil())
	var dirty := false
	for y in range(bounds.position.y, bounds.end.y):
		for x in range(bounds.position.x, bounds.end.x):
			if Geometry2D.is_point_in_polygon(Vector2(x + 0.5, y + 0.5), points):
				dirty = _paint(y * size.x + x, reveal) or dirty
	if dirty:
		_notify(bounds, reveal)


func _notify_reset() -> void:
	_reset_revision += 1
	_record_changes([Rect2i(Vector2i.ZERO, _size)])


func _notify(bounds: Rect2i, reveal: bool) -> void:
	merge_region(_coverage, bounds)
	if reveal and _base != State.VISIBLE:
		merge_region(_sight, bounds)
	_record_changes([bounds])


## Keep distant observers separate and bound memory by the number of regions.
static func merge_region(regions: Dictionary[Vector2i, Rect2i], bounds: Rect2i) -> void:
	var first := bounds.position / REGION_SIDE
	var last := (bounds.end - Vector2i.ONE) / REGION_SIDE
	for y in range(first.y, last.y + 1):
		for x in range(first.x, last.x + 1):
			var key := Vector2i(x, y)
			var area := bounds.intersection(Rect2i(key * REGION_SIDE, Vector2i.ONE * REGION_SIDE))
			regions[key] = area.merge(regions[key]) if regions.has(key) else area


func _paint(index: int, reveal: bool) -> bool:
	var byte := index >> 3
	var bit := 1 << (index & 7)
	if reveal:
		if _visible[byte] & bit:
			return false
		_visible[byte] |= bit
		_explored[byte] |= bit
	else:
		if not (_explored[byte] & bit):
			return false
		_visible[byte] &= ~bit
		_explored[byte] &= ~bit
	return true


## A bit-packed reference for comparing successive visibility passes.
## Keep one per publisher, independent of the number of readers.
class Baseline:
	var _explored: PackedByteArray
	var _visible: PackedByteArray
	var _size: Vector2i

	func _init(grid: EdgarFogGrid, visibility: bool) -> void:
		_size = grid.size
		_explored = grid._explored.duplicate()
		if visibility:
			_visible = grid._visible.duplicate()

	func matches(grid: EdgarFogGrid) -> bool:
		return _size == grid.size and _explored == grid._explored \
			and (_visible.is_empty() or _visible == grid._visible)

	## Return single-cell edits for sparse changes, retaining rectangles for
	## dense updates. Empty means the final masks match the last publication.
	func changes(grid: EdgarFogGrid, areas: Array[Rect2i], limit: int) -> Array[Rect2i]:
		var result: Array[Rect2i] = []
		for area in areas:
			for y in range(area.position.y, area.end.y):
				var row := y * _size.x
				var first := row + area.position.x
				var last := row + area.end.x
				for byte in range(first >> 3, (last + 7) >> 3):
					var changed := _explored[byte] ^ grid._explored[byte]
					if not _visible.is_empty():
						changed |= _visible[byte] ^ grid._visible[byte]
					if not changed:
						continue
					for i in 8:
						var index := 8 * byte + i
						if changed & (1 << i) and index >= first and index < last:
							result.append(Rect2i(index - row, y, 1, 1))
							if result.size() > limit:
								return areas
		return result

	func update(grid: EdgarFogGrid, areas: Array[Rect2i]) -> void:
		for area in areas:
			EdgarFogGrid._copy_rows(grid._explored, _size.x, area.position,
				_explored, _size.x, area.position, area.size)
			if not _visible.is_empty():
				EdgarFogGrid._copy_rows(grid._visible, _size.x, area.position,
					_visible, _size.x, area.position, area.size)
