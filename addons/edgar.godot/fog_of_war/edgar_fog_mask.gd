# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

@tool
extends RefCounted
## One sparse upload cache for all views of a grid. Red is hidden coverage,
## green is explored coverage. Opacity and smoothing belong to each view.

const SIDE := EdgarFogGrid.REGION_SIDE
const GUTTER := 3
const CACHE := &"_edgar_fog_mask"
const PALETTE := [Color(1, 0, 0), Color(0, 1, 0), Color(0, 0, 0)]

var patches: Dictionary[Vector2i, Patch] = {}
var dirty: Dictionary[Vector2i, Rect2i] = {}
var _grid: EdgarFogGrid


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
	grid.changed.connect(_on_changed)
	_reset()


func _reset() -> void:
	patches.clear()
	dirty.clear()
	for region in _grid.modified_regions():
		_mark(region)


func _on_changed(cells: Rect2i) -> void:
	if cells.size == _grid.size:
		_reset()
	else:
		_mark(cells)


func _mark(cells: Rect2i) -> void:
	# A border edit also changes neighboring gutters. Only the outer edges
	# of the grid duplicate samples beyond the bounds of the world.
	var area := cells.grow(GUTTER).intersection(Rect2i(Vector2i.ZERO, _grid.size))
	if not area.has_area():
		return
	var samples := cells.grow_individual(
		GUTTER if cells.position.x == 0 else 0, GUTTER if cells.position.y == 0 else 0,
		GUTTER if cells.end.x == _grid.size.x else 0, GUTTER if cells.end.y == _grid.size.y else 0)
	var first := area.position / SIDE
	var last := (area.end - Vector2i.ONE) / SIDE
	for y in range(first.y, last.y + 1):
		for x in range(first.x, last.x + 1):
			var key := Vector2i(x, y)
			dirty[key] = samples.merge(dirty[key]) if dirty.has(key) else samples


func flush() -> void:
	for key in dirty:
		if not patches.has(key):
			var origin := key * SIDE
			var rect := Rect2i(origin, (_grid.size - origin).mini(SIDE))
			patches[key] = Patch.new(rect, PALETTE[_grid.base_state])
		patches[key].update(_grid, dirty[key])
	dirty.clear()


class Patch:
	var image: Image
	var texture: ImageTexture
	var rect: Rect2i

	func _init(region: Rect2i, base: Color) -> void:
		rect = region
		var extent := rect.grow(GUTTER).size
		image = Image.create_empty(extent.x, extent.y, false, Image.FORMAT_RG8)
		image.fill(base)

	func update(grid: EdgarFogGrid, cells: Rect2i) -> void:
		var pixels := rect.grow(GUTTER)
		var area := pixels.intersection(cells)
		var edge := grid.size - Vector2i.ONE
		for y in range(area.position.y, area.end.y):
			var row := clampi(y, 0, edge.y)
			for x in range(area.position.x, area.end.x):
				var cell := Vector2i(clampi(x, 0, edge.x), row)
				image.set_pixel(x - pixels.position.x, y - pixels.position.y, PALETTE[grid.state_at(cell)])
		if texture:
			texture.update(image)
		else:
			texture = ImageTexture.create_from_image(image)
