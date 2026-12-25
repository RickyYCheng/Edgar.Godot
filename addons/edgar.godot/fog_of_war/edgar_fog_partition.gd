# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

@tool
class_name EdgarFogPartition
extends RefCounted
## A live, lower-resolution projection of an EdgarFogGrid. Keep this object
## alive while using its field. Edits and gameplay queries belong to source.

const _CACHE := &"_edgar_fog_partitions"

var source: EdgarFogGrid:
	get: return _source
var field: EdgarFogGrid:
	get: return _field
var span: Vector2i:
	get: return _span

var _source: EdgarFogGrid
var _field: EdgarFogGrid
var _span: Vector2i
var _fold := PackedByteArray()
var _sample: Callable
var _source_reset := 0


## Views with matching spans share one projection and one GPU mask.
static func shared(grid: EdgarFogGrid, block: Vector2i) -> EdgarFogPartition:
	block = block.clampi(1, 16384)
	var cache: Dictionary = grid.get_meta(_CACHE, {})
	var ref: WeakRef = cache.get(block)
	if ref:
		var existing: EdgarFogPartition = ref.get_ref()
		if existing:
			return existing
	for key in cache.keys():
		if cache[key].get_ref() == null:
			cache.erase(key)
	var result := EdgarFogPartition.new(grid, block)
	cache[block] = weakref(result)
	grid.set_meta(_CACHE, cache)
	return result


## Optionally pass a reducer (source, rect) -> State for mixed blocks.
## Uniform input retains its state without visiting empty regions.
func _init(grid: EdgarFogGrid, block: Vector2i, reducer := Callable()) -> void:
	_source = grid
	_span = block.clampi(1, 16384)
	_sample = reducer
	if span == Vector2i.ONE:
		_field = source
		return
	if 8 % _span.x == 0 and not _sample.is_valid():
		_fold.resize(256)
		for value in 256:
			for bit in 8:
				if value & (1 << bit):
					_fold[value] |= 1 << (bit / _span.x)
	_field = EdgarFogGrid.new(_dimensions())
	source._regions_committed.connect(_on_changed)
	_rebuild()


func _dimensions() -> Vector2i:
	return (source.size + span - Vector2i.ONE) / span


## Convert a source address to a partition address. Outside cells stay outside.
func project(cell: Vector2i) -> Vector2i:
	if not source.contains(cell):
		return Vector2i(-1, -1)
	return cell / span


func source_rect(cell: Vector2i) -> Rect2i:
	if not field.contains(cell):
		return Rect2i()
	var start := cell * span
	return Rect2i(start, (source.size - start).min(span))


func _rebuild() -> void:
	_source_reset = source.reset_revision
	_field.resize(_dimensions())
	_field.fill(source.base_state)
	for area in source.modified_regions():
		_update(area)


func _on_changed(areas: Array[Rect2i], generation: int) -> void:
	if generation != source.reset_revision:
		return
	if _source_reset == generation and areas.size() == 1 and not _sample.is_valid():
		_update(areas[0])
		return
	_field.batch_update(_project_regions.bind(areas, generation))


func _project_regions(_destination: EdgarFogGrid, areas: Array[Rect2i], generation: int) -> void:
	if _source_reset != generation:
		_rebuild()
		return
	for area in areas:
		if generation != source.reset_revision:
			return
		_update(area)


func _update(area: Rect2i) -> void:
	var first := area.position / _span
	var end := (area.end + _span - Vector2i.ONE) / _span
	if _sample.is_valid():
		_custom(first, end)
		return
	# Round out to complete destination bytes. At most seven neighboring
	# samples per side are reconsidered, even on a very large field.
	first.x &= ~7
	end.x = mini((end.x + 7) & ~7, _field.size.x)
	var width := (end.x - first.x + 7) / 8
	var left := first.x * _span.x / 8
	var right := mini(left + width * _span.x, (_source.size.x + 7) / 8)
	var row := PackedByteArray()
	row.resize(((right - left) * 2 + 7) & ~7)
	var other := row.duplicate()
	var explored := PackedByteArray()
	explored.resize(width * (end.y - first.y))
	var visible := explored.duplicate()
	var start := 0
	for y in range(first.y, end.y):
		var top := y * _span.y
		_source.copy_mask_row(left, right, top, row, 0)
		for j in range(top + 1, mini(top + _span.y, _source.size.y)):
			_source.copy_mask_row(left, right, j, other, 0)
			for i in range(0, row.size(), 8):
				row.encode_u64(i, row.decode_u64(i) | other.decode_u64(i))
		if not _fold.is_empty():
			# For common widths 1, 2, 4 and 8, a lookup folds eight
			# samples of a plane at once. Each pair holds both planes.
			var step := 8 / _span.x
			for i in range(right - left):
				var dest := start + i / _span.x
				var shift := (i % _span.x) * step
				explored[dest] |= _fold[row[2 * i]] << shift
				visible[dest] |= _fold[row[2 * i + 1]] << shift
		else:
			_fold_spans(row, first.x, end.x, explored, visible, start)
		start += width
	_field._replace_rows(Rect2i(first, end - first), width * 8, explored, visible)


func _fold_spans(row: PackedByteArray, left: int, end: int,
		explored: PackedByteArray, visible: PackedByteArray, start: int) -> void:
	for x in range(end - left):
		var first := x * _span.x
		var last := mini(first + _span.x, _source.size.x - left * _span.x) - 1
		var pair := 0
		for byte in range(first >> 3, (last >> 3) + 1):
			var mask := 255
			if byte == (first >> 3):
				mask &= 255 << (first & 7)
			if byte == (last >> 3):
				mask &= (2 << (last & 7)) - 1
			pair |= row.decode_u16(2 * byte) & (mask * 0x101)
			if pair & 0xff00:
				break
		if pair:
			var dest := start + (x >> 3)
			explored[dest] |= 1 << (x & 7)
			if pair & 0xff00:
				visible[dest] |= 1 << (x & 7)


func _custom(first: Vector2i, end: Vector2i) -> void:
	var edits: Dictionary[Vector2i, EdgarFogGrid.State] = {}
	for y in range(first.y, end.y):
		for x in range(first.x, end.x):
			var cell := Vector2i(x, y)
			var state: EdgarFogGrid.State = _sample.call(_source, source_rect(cell))
			if state != field.state_at(cell):
				edits[cell] = state
		if edits.size() >= 4096:
			field.set_cells(edits)
			edits.clear()
	if not edits.is_empty():
		field.set_cells(edits)
