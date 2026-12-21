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

const REGION_SIDE := 128
const Sight := preload("edgar_fog_sight.gd")

var size: Vector2i:
	get: return _size

## Cells outside modified_regions() are guaranteed to have this state.
var base_state: State:
	get: return _base

## Uniform grids can be rendered as one solid rectangle without a texture.
## -1 means that the field may contain a mixture of states.
var uniform_state: int:
	get: return _base if _coverage.is_empty() else -1

var _size := Vector2i.ZERO
var _explored := PackedByteArray()
var _visible := PackedByteArray()
var _base := State.HIDDEN
var _coverage: Dictionary[Vector2i, Rect2i] = {}
var _sight: Dictionary[Vector2i, Rect2i] = {}


func _init(dimensions := Vector2i.ONE) -> void:
	resize(dimensions.clampi(1, 16384))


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


## Read eight cells starting at x = column * 8. Bits 0..7 hold exploration,
## bits 8..15 hold visibility. Repeat border values for filter samples.
func read_mask_word(column: int, y: int) -> int:
	y = clampi(y, 0, _size.y - 1)
	if column < 0 or column > (_size.x - 1) / 8:
		var cell := Vector2i(0 if column < 0 else _size.x - 1, y)
		return [0, 0xff, 0xffff][state_at(cell)]
	var x := column * 8
	var index := y * _size.x + x
	var byte := index >> 3
	var shift := index & 7
	var explored := _explored[byte]
	var visible := _visible[byte]
	if shift:
		if byte + 1 < _explored.size():
			explored |= _explored[byte + 1] << 8
			visible |= _visible[byte + 1] << 8
		explored = (explored >> shift) & 255
		visible = (visible >> shift) & 255
	if x + 8 > _size.x:
		var last := 1 << (_size.x - x - 1)
		var pad := 256 - last
		explored = (explored & (last - 1)) | (pad if explored & last else 0)
		visible = (visible & (last - 1)) | (pad if visible & last else 0)
	return explored | (visible << 8)


func reset(revealed := false) -> void:
	_base = State.VISIBLE if revealed else State.HIDDEN
	_coverage.clear()
	_sight.clear()
	var value := 255 if revealed else 0
	_explored.fill(value)
	_visible.fill(value)
	changed.emit(Rect2i(Vector2i.ZERO, _size))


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
	for area in dirty.values():
		merge_region(_coverage, area)
	for area in dirty.values():
		changed.emit(area)
	return true


func _contains_region(area: Rect2i) -> bool:
	# Avoid adding two potentially large signed Vector2i components.
	return area.has_area() and contains(area.position) \
		and area.size.x <= _size.x - area.position.x and area.size.y <= _size.y - area.position.y


## Return a tightly packed, independent copy even for non-byte-aligned rows.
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


func restore_region(area: Rect2i, explored: PackedByteArray, visible := PackedByteArray()) -> bool:
	if not valid_region(area, explored, visible):
		return false
	if area.size == _size:
		_explored = explored.duplicate()
		if visible.is_empty():
			_visible.fill(0)
		else:
			_visible = visible.duplicate()
		_reindex()
		changed.emit(area)
		return true
	_copy_rows(explored, area.size.x, Vector2i.ZERO, _explored, _size.x, area.position, area.size)
	_copy_rows(visible, area.size.x, Vector2i.ZERO, _visible, _size.x, area.position, area.size)
	_notify(area, not visible.is_empty())
	return true


static func _copy_rows(source: PackedByteArray, width: int, from: Vector2i,
		target: PackedByteArray, stride: int, to: Vector2i, extent: Vector2i) -> void:
	for row in extent.y:
		var src := (from.y + row) * width + from.x
		var dest := (to.y + row) * stride + to.x
		var remaining := extent.x
		while remaining > 0:
			var count := mini(remaining, 8 - (dest & 7))
			var mask := (1 << count) - 1
			var value := 0
			if not source.is_empty():
				value = source[src >> 3] >> (src & 7)
				if (src & 7) + count > 8:
					value |= source[(src >> 3) + 1] << (8 - (src & 7))
			var old := target[dest >> 3] & ~(mask << (dest & 7))
			target[dest >> 3] = old | ((value & mask) << (dest & 7))
			src += count
			dest += count
			remaining -= count


func _reindex() -> void:
	_coverage.clear()
	_sight.clear()
	_base = State.HIDDEN
	if _explored.count(255) > _explored.size() / 2:
		_base = State.VISIBLE if _visible.count(255) > _visible.size() / 2 else State.EXPLORED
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
		changed.emit(Rect2i(Vector2i.ZERO, _size))
		return
	if _sight.is_empty():
		return
	var previous := _sight.values()
	_sight.clear()
	_clear_visibility(previous)
	for cells in previous:
		changed.emit(cells)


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
	var bounds := Sight.new(size, center, reach, opaque, _reveal_cell).cast()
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
	for y in range(bounds.position.y, bounds.end.y):
		var dy := y - center.y
		for x in range(bounds.position.x, bounds.end.x):
			var dx := x - center.x
			if dx * dx <= squared - dy * dy:
				dirty = _paint(y * size.x + x, reveal) or dirty
	if dirty:
		_notify(bounds, reveal)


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


func _notify(bounds: Rect2i, reveal: bool) -> void:
	merge_region(_coverage, bounds)
	if reveal and _base != State.VISIBLE:
		merge_region(_sight, bounds)
	changed.emit(bounds)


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
