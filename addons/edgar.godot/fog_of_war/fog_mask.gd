# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

@tool
extends RefCounted
## One shared upload cache. Each RG8 texel stores the exploration and
## visibility masks for eight adjacent cells, with padding for GPU filtering.

signal changed(layout_changed: bool)

const SIDE := EdgarFogGrid.REGION_SIDE
const CELL_SPAN := Vector2(8, 1)
const GUTTER := Vector2i(8, 3)
const UV_START := Vector2(GUTTER) / CELL_SPAN
const CACHE := &"_edgar_fog_mask"

var patches: Dictionary[Vector2i, Patch] = {}
var gaps: Array[Rect2i] = []
var dirty: Dictionary[Vector2i, Rect2i] = {}
var _grid: EdgarFogGrid
var _queued := false
var _grid_reset := 0


## The field owns no GPU resources. Drop the textures with the last view.
static func acquire(grid: EdgarFogGrid):
	if grid.has_meta(CACHE):
		var reference: WeakRef = grid.get_meta(CACHE)
		var existing = reference.get_ref()
		if existing:
			return existing
	var mask = new(grid)
	grid.set_meta(CACHE, weakref(mask))
	return mask


func _init(grid: EdgarFogGrid) -> void:
	_grid = grid
	grid._regions_committed.connect(_on_changed)
	_reset()


func _reset() -> void:
	_grid_reset = _grid.reset_revision
	patches.clear()
	gaps.clear()
	dirty.clear()
	for region in _grid.modified_regions():
		_mark(region)


func _on_changed(areas: Array[Rect2i], generation: int) -> void:
	if generation != _grid.reset_revision:
		return
	if _grid_reset != generation:
		_reset()
		changed.emit(true)
		return
	var layout_changed := false
	for area in areas:
		if _mark(area):
			layout_changed = true
	changed.emit(layout_changed)


func _mark(cells: Rect2i) -> bool:
	# Include the adjacent texel and three rows for the soft filter.
	var samples := Rect2i(cells.position - GUTTER, cells.size + GUTTER * 2)
	var area := samples.intersection(Rect2i(Vector2i.ZERO, _grid.size))
	if not area.has_area():
		return false
	var layout_changed := false
	var first := area.position / SIDE
	var last := (area.end - Vector2i.ONE) / SIDE
	for y in range(first.y, last.y + 1):
		for x in range(first.x, last.x + 1):
			var key := Vector2i(x, y)
			layout_changed = layout_changed or not patches.has(key)
			dirty[key] = samples.merge(dirty[key]) if dirty.has(key) else samples
	return layout_changed


func schedule_upload() -> void:
	if not _queued:
		_queued = true
		flush.call_deferred()


func flush() -> void:
	_queued = false
	var count := patches.size()
	for key in dirty:
		if not patches.has(key):
			var origin := key * SIDE
			var rect := Rect2i(origin, (_grid.size - origin).mini(SIDE))
			patches[key] = Patch.new(rect, EdgarFogGrid.MASK_WORDS[_grid.base_state])
		patches[key].update(_grid, dirty[key])
	dirty.clear()
	if count != patches.size():
		_find_gaps()


# Split the uniform background only where a texture interrupts it. Empty
# rows form a single band even if the two observers are miles apart.
func _find_gaps() -> void:
	gaps.clear()
	if _grid.base_state == EdgarFogGrid.State.VISIBLE:
		return
	var rows: Dictionary[int, Array] = {}
	for patch: Patch in patches.values():
		var at := patch.rect.position
		rows.get_or_add(at.y, []).append(at.x)
	var starts := rows.keys()
	starts.sort()
	var top := 0
	for y in starts:
		if top < y:
			gaps.append(Rect2i(0, top, _grid.size.x, y - top))
		var height := mini(SIDE, _grid.size.y - y)
		var left := 0
		rows[y].sort()
		for x: int in rows[y]:
			if left < x:
				gaps.append(Rect2i(left, y, x - left, height))
			left = x + SIDE
		if left < _grid.size.x:
			gaps.append(Rect2i(left, y, _grid.size.x - left, height))
		top = y + height
	if top < _grid.size.y:
		gaps.append(Rect2i(0, top, _grid.size.x, _grid.size.y - top))


class Patch:
	var texture: ImageTexture
	var rect: Rect2i
	var _pixels: Rect2i
	var _stride: int
	var _data := PackedByteArray()

	func _init(region: Rect2i, base: int) -> void:
		rect = region
		_stride = (region.size.x + 7) / 8 + 2
		_pixels = Rect2i(region.position - GUTTER, Vector2i(_stride * 8, rect.size.y + GUTTER.y * 2))
		_data.resize(_stride * 2 * _pixels.size.y)
		if base == 0xffff:
			_data.fill(255)
		elif base == 0xff:
			for i in range(0, _data.size(), 2):
				_data[i] = 255

	func update(grid: EdgarFogGrid, cells: Rect2i) -> void:
		var area := _pixels.intersection(cells)
		var first := (area.position.x - _pixels.position.x) / 8
		var end := (area.end.x - _pixels.position.x + 7) / 8
		var left := _pixels.position.x / 8
		for y in range(area.position.y, area.end.y):
			var row := (y - _pixels.position.y) * _stride
			grid.copy_mask_row(left + first, left + end, y, _data, (row + first) * 2)
		var image := Image.create_from_data(_stride, _pixels.size.y, false, Image.FORMAT_RG8, _data)
		if texture:
			texture.update(image)
		else:
			texture = ImageTexture.create_from_image(image)
