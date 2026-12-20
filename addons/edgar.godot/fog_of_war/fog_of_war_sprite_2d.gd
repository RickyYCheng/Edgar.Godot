# MIT License
#
# Copyright (c) 2025 RickyYC
#
# Permission is hereby granted, free of charge, to any person obtaining a copy
# of this software and associated documentation files (the "Software"), to deal
# in the Software without restriction, including without limitation the rights
# to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
# copies of the Software, and to permit persons to whom the Software is
# furnished to do so, subject to the following conditions:
#
# The above copyright notice and this permission notice shall be included in all
# copies or substantial portions of the Software.
#
# THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
# IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
# FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
# AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
# LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
# OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
# SOFTWARE.

@tool @icon("res://addons/edgar.godot/icons/fog_of_war_sprite_2d.svg")
class_name FogOfWarSprite2D
extends Sprite2D
## Pixel-sized view of an EdgarFogGrid. Assign the same field to a second
## view for a minimap. Leave Sprite2D.texture empty, the mask draws itself.

const Patch := preload("edgar_fog_mask.gd")

var _extent := Vector2i(1152, 648)

@export_range(1, 16384) var tile_size := 24:
	set(value):
		tile_size = clampi(value, 1, 16384)
		_extent = _extent.mini(tile_size * 16384)
		_resize()
@export_range(1, 16384, 1, "or_greater") var width: int:
	get: return _extent.x
	set(value):
		_extent.x = clampi(value, 1, tile_size * 16384)
		_resize()
@export_range(1, 16384, 1, "or_greater") var height: int:
	get: return _extent.y
	set(value):
		_extent.y = clampi(value, 1, tile_size * 16384)
		_resize()

@export_group("Single observer")
## Optional. Leave empty when managing visibility passes for multiple observers.
@export var observer: Node2D:
	set(value):
		observer = value
		_last_cell = Vector2i.MAX
		set_process(not Engine.is_editor_hint() and is_instance_valid(observer))
@export_range(0, 256, 1, "or_greater") var vision_radius := 5:
	set(value):
		vision_radius = maxi(0, value)
		_last_cell = Vector2i.MAX
@export var dim_explored := true:
	set(value):
		dim_explored = value
		_last_cell = Vector2i.MAX
## Optional. Any painted cell on the wall layer blocks sight by default.
@export var blocker_layer: TileMapLayer:
	set(value):
		if is_instance_valid(blocker_layer) and blocker_layer.changed.is_connected(_walls_changed):
			blocker_layer.changed.disconnect(_walls_changed)
		blocker_layer = value
		if blocker_layer:
			blocker_layer.changed.connect(_walls_changed)
		_walls_changed()
## Set to a Boolean TileSet custom data layer to only block selected tiles.
@export var blocker_property: StringName:
	set(value):
		blocker_property = value
		_walls_changed()
## Poll only cells consulted by the last pass. Set to zero for static walls.
@export_range(0, 5, 0.05, "suffix:s") var blocker_refresh_interval := 0.15

@export_group("Ink")
@export var fog_color := Color("172035"):
	set(value):
		fog_color = value
		queue_redraw()
@export_range(0, 1) var explored_opacity := 0.48:
	set(value):
		explored_opacity = clampf(value, 0, 1)
		_invalidate()
@export var soft_edges := true:
	set(value):
		soft_edges = value
		_apply_filter()
		_invalidate()
@export var editor_preview := false:
	set(value):
		editor_preview = value
		queue_redraw()

var field: EdgarFogGrid:
	get:
		if not _field:
			_bind(EdgarFogGrid.new(Vector2i(grid_cols, grid_rows)))
		return _field
	set(value):
		if value == null or value == _field:
			return
		_bind(value)
		_last_cell = Vector2i.MAX
		_match_size()
		_invalidate()

var grid_cols: int:
	get: return ceili(float(width) / tile_size)
var grid_rows: int:
	get: return ceili(float(height) / tile_size)
## Legacy bit mask. For incremental edits use field.paint_circle or unfog.
var grid: PackedByteArray:
	get: return field.snapshot()
	set(value): field.restore(value)

var _last_cell := Vector2i.MAX
var _field: EdgarFogGrid
var _patches := {}
var _dirty := {}
var _base := EdgarFogGrid.State.HIDDEN
var _with_walls := false
var _samples: Dictionary[Vector2i, bool] = {}
var _elapsed := 0.0


func _ready() -> void:
	set_process(not Engine.is_editor_hint() and is_instance_valid(observer))
	_apply_filter()
	queue_redraw()


func _process(delta: float) -> void:
	if not is_instance_valid(observer):
		set_process(false)
		return
	if not observer.is_inside_tree():
		return
	if global_to_grid(observer.global_position) != _last_cell or _with_walls != _has_walls():
		refresh_observer()
	elif _with_walls and blocker_refresh_interval > 0:
		# TileMapLayer.changed does not cover individual runtime cell edits.
		_elapsed += delta
		if _elapsed >= blocker_refresh_interval:
			_elapsed = 0.0
			if _samples_changed():
				refresh_observer()


func _samples_changed() -> bool:
	for cell in _samples:
		if _samples[cell] != blocks_sight(cell):
			return true
	return false


func _has_walls() -> bool:
	return is_instance_valid(blocker_layer) and blocker_layer.tile_set != null and blocker_layer.is_inside_tree()


## Force a new pass even if the observer hasn't moved, e.g. after a restore.
func refresh_observer() -> void:
	if not is_instance_valid(observer):
		return
	_last_cell = global_to_grid(observer.global_position)
	_elapsed = 0.0
	_samples.clear()
	_with_walls = _has_walls()
	if dim_explored:
		field.begin_visibility_pass()
	if _with_walls:
		field.reveal_sight(_last_cell, vision_radius, _sample_wall)
	else:
		unfog(_last_cell, vision_radius)


func _sample_wall(cell: Vector2i) -> bool:
	if not _samples.has(cell):
		_samples[cell] = blocks_sight(cell)
	return _samples[cell]


func _walls_changed() -> void:
	_last_cell = Vector2i.MAX


## Override to customize the automatic observer's wall test.
func blocks_sight(cell: Vector2i) -> bool:
	var local := blocker_layer.to_local(grid_to_global(cell))
	var tile := blocker_layer.local_to_map(local)
	if blocker_property.is_empty():
		return blocker_layer.get_cell_source_id(tile) >= 0
	var data := blocker_layer.get_cell_tile_data(tile)
	return data != null and data.has_custom_data(blocker_property) and bool(data.get_custom_data(blocker_property))


func _apply_filter() -> void:
	texture_filter = TEXTURE_FILTER_LINEAR if soft_edges else TEXTURE_FILTER_NEAREST


func _bind(value: EdgarFogGrid) -> void:
	if _field:
		_field.changed.disconnect(_on_changed)
	_field = value
	_field.changed.connect(_on_changed)


func _resize() -> void:
	_last_cell = Vector2i.MAX
	# A view that changes resolution must not erase another view's exploration.
	var dimensions := Vector2i(grid_cols, grid_rows)
	if _field and _field.size != dimensions:
		_bind(EdgarFogGrid.new(dimensions))
		_invalidate()
	queue_redraw()


func _match_size() -> void:
	if _field.size != Vector2i(grid_cols, grid_rows):
		_extent = _field.size * tile_size
		_last_cell = Vector2i.MAX


func _invalidate() -> void:
	_patches.clear()
	_dirty.clear()
	queue_redraw()
	if _field:
		_base = _field.base_state
		for region in _field.modified_regions():
			_mark(region)


func _on_changed(cells: Rect2i) -> void:
	_match_size()
	if cells.size == _field.size:
		_invalidate()
		return
	_mark(cells)
	queue_redraw()


func _mark(cells: Rect2i) -> void:
	# Keep off-grid samples for the outer gutters, too.
	var samples := cells.grow(3 if soft_edges else 1)
	var area := samples.intersection(Rect2i(Vector2i.ZERO, _field.size))
	if not area.has_area():
		return
	var first := area.position / Patch.SIDE
	var last := (area.end - Vector2i.ONE) / Patch.SIDE
	for y in range(first.y, last.y + 1):
		for x in range(first.x, last.x + 1):
			var key := Vector2i(x, y)
			_dirty[key] = samples.merge(_dirty[key]) if _dirty.has(key) else samples


func _draw() -> void:
	if Engine.is_editor_hint() and not editor_preview:
		return
	update_shader_grid_data()
	var area := fog_rect()
	var solid := fog_color
	if _base == EdgarFogGrid.State.EXPLORED:
		solid.a *= explored_opacity
	elif _base == EdgarFogGrid.State.VISIBLE:
		solid.a = 0
	if _patches.is_empty():
		draw_rect(area, solid)
		return
	for y in range(0, grid_rows, Patch.SIDE):
		for x in range(0, grid_cols, Patch.SIDE):
			var key := Vector2i(x, y) / Patch.SIDE
			var start := area.position + Vector2(x, y) * tile_size
			var extent := (area.end - start).min(Vector2.ONE * Patch.SIDE * tile_size)
			var target := Rect2(start, extent)
			var patch: Patch = _patches.get(key)
			if patch:
				draw_texture_rect_region(patch.texture, target, Rect2(Vector2.ONE, extent / tile_size), fog_color)
			elif solid.a > 0:
				draw_rect(target, solid)


## Legacy explicit flush. Normally changes are coalesced until the next draw.
func update_shader_grid_data() -> void:
	for key: Vector2i in _dirty:
		if not _patches.has(key):
			var region := Rect2i(key * Patch.SIDE, Vector2i.ONE * Patch.SIDE)
			_patches[key] = Patch.new(region.intersection(Rect2i(Vector2i.ZERO, field.size)))
		_patches[key].update(field, _dirty[key], explored_opacity, soft_edges)
	_dirty.clear()


func fog_rect() -> Rect2:
	var extent := Vector2(width, height)
	return Rect2(offset - extent * 0.5 if centered else offset, extent)


func get_global_rect() -> Rect2:
	return global_transform * fog_rect()


func local_to_grid(local_pos: Vector2) -> Vector2i:
	var pixel := local_pos - fog_rect().position
	# The final row or column can be shorter than a full cell.
	if pixel.x >= width:
		pixel.x += grid_cols * tile_size - width
	if pixel.y >= height:
		pixel.y += grid_rows * tile_size - height
	return Vector2i((pixel / tile_size).floor())


func global_to_grid(global_pos: Vector2) -> Vector2i:
	return local_to_grid(to_local(global_pos))


func grid_to_global(coord: Vector2i) -> Vector2:
	var rect := fog_rect()
	var start := rect.position + Vector2(coord) * tile_size
	return to_global((start + (start + Vector2.ONE * tile_size).min(rect.end)) * 0.5)


func unfog(coord: Vector2i, radius: int = 0) -> void:
	field.paint_circle(coord, radius)


func refog(coord: Vector2i, radius: int = 0) -> void:
	field.paint_circle(coord, radius, false)


func unfog_area(polygon: PackedVector2Array) -> void:
	field.paint_polygon(polygon)


func refog_area(polygon: PackedVector2Array) -> void:
	field.paint_polygon(polygon, false)


func unfog_all() -> void:
	field.reset(true)


func refog_all() -> void:
	field.reset()
	_last_cell = Vector2i.MAX
