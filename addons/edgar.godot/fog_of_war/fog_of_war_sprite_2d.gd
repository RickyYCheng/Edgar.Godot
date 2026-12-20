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

@export_range(1, 16384) var tile_size := 24:
	set(value):
		tile_size = clampi(value, 1, 16384)
		_resize()
@export_range(1, 16384) var width := 1152:
	set(value):
		width = clampi(value, 1, 16384)
		_resize()
@export_range(1, 16384) var height := 648:
	set(value):
		height = clampi(value, 1, 16384)
		_resize()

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

var _field: EdgarFogGrid
var _mask: Image
var _mask_texture: ImageTexture
var _dirty := Rect2i()


func _ready() -> void:
	_apply_filter()
	_invalidate()


func _apply_filter() -> void:
	texture_filter = TEXTURE_FILTER_LINEAR if soft_edges else TEXTURE_FILTER_NEAREST


func _bind(value: EdgarFogGrid) -> void:
	if _field:
		_field.changed.disconnect(_on_changed)
	_field = value
	_field.changed.connect(_on_changed)


func _resize() -> void:
	# A view that changes resolution must not erase another view's exploration.
	var dimensions := Vector2i(grid_cols, grid_rows)
	if _field and _field.size != dimensions:
		_bind(EdgarFogGrid.new(dimensions))
	_invalidate()


func _match_size() -> void:
	if _field.size != Vector2i(grid_cols, grid_rows):
		# Both property setters run _resize. Detach while adopting the new size.
		var previous := _field
		_field = null
		width = previous.size.x * tile_size
		height = previous.size.y * tile_size
		_field = previous


func _invalidate() -> void:
	_dirty = Rect2i(Vector2i.ZERO, Vector2i(grid_cols, grid_rows))
	queue_redraw()


func _on_changed(cells: Rect2i) -> void:
	_match_size()
	_dirty = _dirty.merge(cells) if _dirty.has_area() else cells
	queue_redraw()


func _draw() -> void:
	if Engine.is_editor_hint() and not editor_preview:
		return
	if _dirty.has_area() or not _mask_texture:
		update_shader_grid_data()
	var source := Rect2(Vector2.ZERO, Vector2(width, height) / tile_size)
	draw_texture_rect_region(_mask_texture, fog_rect(), source, fog_color)


## One luminance/alpha texel per cell. Changes are coalesced until the next draw.
func update_shader_grid_data() -> void:
	var dimensions := field.size
	var recreate := not _mask or _mask.get_size() != dimensions
	if recreate:
		_mask = Image.create_empty(dimensions.x, dimensions.y, false, Image.FORMAT_LA8)
		_dirty = Rect2i(Vector2i.ZERO, dimensions)
	var palette := [Color.WHITE, Color(1, 1, 1, explored_opacity), Color(1, 1, 1, 0)]
	for y in range(_dirty.position.y, _dirty.end.y):
		for x in range(_dirty.position.x, _dirty.end.x):
			_mask.set_pixel(x, y, palette[field.state_at(Vector2i(x, y))])
	_dirty = Rect2i()
	if recreate:
		_mask_texture = ImageTexture.create_from_image(_mask)
	else:
		_mask_texture.update(_mask)


func fog_rect() -> Rect2:
	var extent := Vector2(width, height)
	return Rect2(offset - extent * 0.5 if centered else offset, extent)


func get_global_rect() -> Rect2:
	return global_transform * fog_rect()


func local_to_grid(local_pos: Vector2) -> Vector2i:
	return Vector2i(((local_pos - fog_rect().position) / tile_size).floor())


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
