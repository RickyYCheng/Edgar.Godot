# SPDX-FileCopyrightText: 2025-2026 RickyYCheng
# SPDX-License-Identifier: MIT

@tool @icon("res://addons/edgar.godot/icons/fog_of_war_sprite_2d.svg")
class_name EdgarFogOfWar2D
extends Sprite2D
## Pixel-sized view of an EdgarFogGrid. Assign the same field to a second
## view for a minimap. Leave Sprite2D.texture empty, the mask draws itself.

enum ObserverMode { CELL_SIGHT, RADIUS }

const DEFAULT_COLORS := preload("../../internal/colors.tres")
const FogMask := preload("internal/fog_mask.gd")
const DEFAULT_SHADER := preload("edgar_fog.gdshader")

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
## When this observer leaves, its last pass dims if dim_explored is enabled.
## Leave empty when managing visibility passes for multiple observers.
@export var observer: Node2D:
	set(value):
		if observer == value:
			return
		observer = value
		var active := is_instance_valid(observer)
		set_process(not Engine.is_editor_hint() and active)
		if active:
			_forget_observer()
		else:
			_end_observer_pass()
## Cell sight uses the optional wall test. Radius paints at the observer's
## continuous position in this view's local pixels, independent of TileMap cells.
@export var observer_mode := ObserverMode.CELL_SIGHT:
	set(value):
		if observer_mode == value:
			return
		observer_mode = value
		_watch_walls(is_inside_tree())
		_forget_observer()
		notify_property_list_changed()
@export_range(0, 4096, 0.25, "or_greater", "suffix:px") var brush_radius := 120.0:
	set(value):
		value = maxf(value, 0.0) if is_finite(value) else 0.0
		if brush_radius != value:
			brush_radius = value
			_last_point = Vector2.INF
## Bridge motion up to this distance. Longer jumps start a new stroke.
@export_range(0, 4096, 1, "or_greater", "suffix:px") var sweep_limit := 256.0
@export_range(0, 256, 1, "or_greater") var vision_radius := 5:
	set(value):
		value = maxi(0, value)
		if vision_radius != value:
			vision_radius = value
			_last_cell = Vector2i.MAX
@export var dim_explored := true:
	set(value):
		if dim_explored != value:
			dim_explored = value
			_forget_observer()
## Optional. Any painted cell on the wall layer blocks sight by default.
@export var blocker_layer: TileMapLayer:
	set(value):
		if blocker_layer == value:
			return
		_watch_walls(false)
		blocker_layer = value
		_watch_walls(is_inside_tree())
		_walls_changed()
## Set to a Boolean TileSet custom data layer to only block selected tiles.
@export var blocker_property: StringName:
	set(value):
		if blocker_property != value:
			blocker_property = value
			_walls_changed()
## Poll only cells consulted by the last pass. Set to zero for static walls.
@export_range(0, 5, 0.05, "suffix:s") var blocker_refresh_interval := 0.15

## Optional (cell: Vector2i) -> bool query for Cell Sight, as in EdgarFogGrid.reveal_sight.
## Overrides the layer while valid. Assign Callable() to use the layer again.
var blocker_query: Callable:
	set(value):
		if blocker_query == value:
			return
		blocker_query = value
		_last_cell = Vector2i.MAX
		_watch_walls(is_inside_tree())
		notify_property_list_changed()

@export_group("Ink")
## Number of source cells represented by one displayed fog sample. Gameplay
## queries keep their original coordinates even on a lower-resolution map.
@export var partition_size := Vector2i.ONE:
	set(value):
		value = value.clampi(1, 16384)
		if value == partition_size:
			return
		partition_size = value
		if _field:
			_bind(_field)
		queue_redraw()
@export var fog_color := DEFAULT_COLORS.get_color(&"fog", &"EdgarFog"):
	set(value):
		fog_color = value
		queue_redraw()
@export_range(0, 1) var explored_opacity := 0.48:
	set(value):
		explored_opacity = clampf(value, 0, 1)
		_apply_filter()
		queue_redraw()
@export var soft_edges := true:
	set(value):
		soft_edges = value
		_apply_filter()
@export var editor_preview := false:
	set(value):
		editor_preview = value
		_apply_filter()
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
		_forget_observer()
		_match_size()
		queue_redraw()

## Paint using local pixel coordinates, even when no tile grid exists.
var brush: EdgarFogBrush:
	get:
		var canvas := Rect2(fog_rect().position, Vector2(field.size) * tile_size)
		if not _brush or _brush.bounds != canvas:
			_brush = EdgarFogBrush.new(field, canvas)
		return _brush

## Read-only view data. Use field for edits, visibility and saves.
var display_field: EdgarFogGrid:
	get:
		# Accessing field for the first time also creates the partition.
		var source := field
		return _partition.field if _partition else source

var grid_cols: int:
	get: return ceili(float(width) / tile_size)
var grid_rows: int:
	get: return ceili(float(height) / tile_size)
## Legacy bit mask. For incremental edits use field.paint_circle or unfog.
var grid: PackedByteArray:
	get: return field.snapshot()
	set(value): field.restore(value)

var _observer_revision := -1
var _last_cell := Vector2i.MAX
var _last_point := Vector2.INF
var _brush: EdgarFogBrush
var _field: EdgarFogGrid
var _partition: EdgarFogPartition
var _mask: FogMask
var _with_walls := false
var _samples: Dictionary[Vector2i, bool] = {}
var _elapsed := 0.0


func _validate_property(property: Dictionary) -> void:
	match property.name:
		&"brush_radius", &"sweep_limit":
			if observer_mode != ObserverMode.RADIUS:
				property.usage &= ~PROPERTY_USAGE_EDITOR
		&"vision_radius", &"blocker_refresh_interval":
			if observer_mode == ObserverMode.RADIUS:
				property.usage &= ~PROPERTY_USAGE_EDITOR
		&"blocker_layer", &"blocker_property":
			if not _uses_layer():
				property.usage &= ~PROPERTY_USAGE_EDITOR


func _enter_tree() -> void:
	_watch_walls(true)
	_forget_observer()
	set_process(not Engine.is_editor_hint() and is_instance_valid(observer))
	_apply_filter()
	queue_redraw()


func _ready() -> void:
	# Godot enables processing automatically before the first ready notification.
	set_process(not Engine.is_editor_hint() and is_instance_valid(observer))


func _exit_tree() -> void:
	_watch_walls(false)
	set_process(false)
	_end_observer_pass()


func _process(delta: float) -> void:
	_update_observer(delta, false)


## Force a new pass even if the observer hasn't moved, e.g. after a restore.
func refresh_observer() -> void:
	_update_observer(0.0, true)


func _update_observer(delta: float, force: bool) -> void:
	if not is_instance_valid(observer):
		set_process(false)
		_end_observer_pass()
		return
	if observer.is_queued_for_deletion() or (is_inside_tree() and not observer.is_inside_tree()):
		_end_observer_pass()
		return
	var point := _local_point(global_transform, observer.global_position)
	if not point.is_finite():
		_end_observer_pass()
		return
	if observer_mode == ObserverMode.RADIUS:
		if force or point != _last_point:
			_reveal_radius(point, not force)
		return
	# A bound method becomes invalid when its owner is freed.
	if not blocker_query.is_null() and not blocker_query.is_valid():
		blocker_query = Callable()
	var cell := local_to_grid(point)
	var walls := not blocker_query.is_null() or _has_walls()
	if not force and cell == _last_cell and _with_walls == walls:
		# TileMapLayer.changed does not cover individual runtime cell edits.
		if not walls or blocker_refresh_interval <= 0:
			return
		_elapsed += delta
		if _elapsed < blocker_refresh_interval:
			return
		_elapsed = 0.0
		if not _samples_changed():
			return
	_last_cell = cell
	_elapsed = 0.0
	_samples.clear()
	_with_walls = walls
	field.batch_update(_paint_sight)


func _samples_changed() -> bool:
	for cell in _samples:
		if _samples[cell] != _query_blocker(cell):
			return true
	return false


func _has_walls() -> bool:
	if not is_instance_valid(blocker_layer) or not blocker_layer.tile_set or not blocker_layer.is_inside_tree():
		return false
	var frame := blocker_layer.global_transform
	return frame.is_finite() and frame.determinant() != 0.0


func _forget_observer() -> void:
	_last_cell = Vector2i.MAX
	_last_point = Vector2.INF
	_samples.clear()


# A team update or a restore can take over this same field, even from a
# listener during the last pass. Release only sight that still belongs to us.
func _take_observer_pass() -> EdgarFogGrid:
	var owned := dim_explored and _field != null and _observer_revision == _field._edit_revision
	_observer_revision = -1
	return _field if owned else null


func _end_observer_pass() -> void:
	_forget_observer()
	var previous := _take_observer_pass()
	if previous:
		previous.begin_visibility_pass()


func _reveal_radius(point: Vector2, moving: bool) -> void:
	var sweep := moving and _last_point.is_finite() and sweep_limit > 0.0 \
			and _last_point.distance_to(point) <= sweep_limit
	field.batch_update(_paint_radius.bind(point, sweep))


func _paint_radius(grid: EdgarFogGrid, point: Vector2, sweep: bool) -> void:
	if dim_explored:
		grid.begin_visibility_pass()
	if sweep:
		var state := EdgarFogGrid.State.EXPLORED if dim_explored else EdgarFogGrid.State.VISIBLE
		brush.paint_stroke(_last_point, point, brush_radius, state)
	if not sweep or dim_explored:
		brush.paint_circle(point, brush_radius)
	_last_point = point
	_observer_revision = grid._edit_revision if dim_explored else -1


func _paint_sight(grid: EdgarFogGrid) -> void:
	if dim_explored:
		grid.begin_visibility_pass()
	if _with_walls:
		grid.reveal_sight(_last_cell, vision_radius, _sample_wall)
	else:
		unfog(_last_cell, vision_radius)
	_observer_revision = grid._edit_revision if dim_explored else -1


func _sample_wall(cell: Vector2i) -> bool:
	if not _samples.has(cell):
		_samples[cell] = _query_blocker(cell)
	return _samples[cell]


func _query_blocker(cell: Vector2i) -> bool:
	return blocker_query.call(cell) if blocker_query.is_valid() else blocks_sight(cell)


func _uses_layer() -> bool:
	return observer_mode == ObserverMode.CELL_SIGHT and blocker_query.is_null()


func _watch_walls(enabled: bool) -> void:
	if not is_instance_valid(blocker_layer):
		return
	var watching := blocker_layer.changed.is_connected(_walls_changed)
	if enabled and _uses_layer():
		if not watching:
			blocker_layer.changed.connect(_walls_changed)
	elif watching:
		blocker_layer.changed.disconnect(_walls_changed)


func _walls_changed() -> void:
	if _uses_layer():
		_last_cell = Vector2i.MAX


## Override to customize the wall test on a valid blocker layer.
func blocks_sight(cell: Vector2i) -> bool:
	if not is_instance_valid(blocker_layer) or not blocker_layer.tile_set:
		return false
	var local := _local_point(blocker_layer.global_transform, grid_to_global(cell))
	if not local.is_finite():
		return false
	var tile := blocker_layer.local_to_map(local)
	if blocker_property.is_empty():
		return blocker_layer.get_cell_source_id(tile) >= 0
	var data := blocker_layer.get_cell_tile_data(tile)
	if not data or not data.has_custom_data(blocker_property):
		return false
	var flag: Variant = data.get_custom_data(blocker_property)
	# Some imported tile sets store numeric flags instead of Booleans.
	return (flag is bool or flag is int or (flag is float and is_finite(flag))) and bool(flag)


func _apply_filter() -> void:
	texture_filter = TEXTURE_FILTER_NEAREST
	if not is_inside_tree() or (Engine.is_editor_hint() and not editor_preview):
		return
	if not material:
		var ink := ShaderMaterial.new()
		ink.shader = DEFAULT_SHADER
		material = ink
	set_instance_shader_parameter(&"explored_opacity", explored_opacity)
	set_instance_shader_parameter(&"soft_edges", soft_edges)


func _bind(value: EdgarFogGrid) -> void:
	var previous: EdgarFogGrid
	if _mask:
		_mask.changed.disconnect(_on_changed)
	if value != _field:
		previous = _take_observer_pass()
		_field = value
		_brush = null
	_partition = EdgarFogPartition.shared(value, partition_size) if partition_size != Vector2i.ONE else null
	_mask = FogMask.acquire(_partition.field if _partition else value)
	_mask.changed.connect(_on_changed)
	# Complete the switch before notifying listeners on the old field.
	if previous:
		previous.begin_visibility_pass()


func _resize() -> void:
	_forget_observer()
	# A view that changes resolution must not erase another view's exploration.
	var dimensions := Vector2i(grid_cols, grid_rows)
	if _field and _field.size != dimensions:
		_bind(EdgarFogGrid.new(dimensions))
	queue_redraw()


func _match_size() -> void:
	if _field.size != Vector2i(grid_cols, grid_rows):
		_extent = _field.size * tile_size
		_forget_observer()


func _on_changed(layout_changed: bool) -> void:
	if layout_changed:
		_match_size()
		queue_redraw()
	elif is_visible_in_tree() and (not Engine.is_editor_hint() or editor_preview):
		# ImageTexture.update keeps the same RID and all cached draw commands.
		_mask.schedule_upload()


func _draw() -> void:
	if Engine.is_editor_hint() and not editor_preview:
		return
	var area := fog_rect()
	var solid := fog_color
	if not _mask:
		draw_rect(area, solid)
		return
	update_shader_grid_data()
	if display_field.base_state == EdgarFogGrid.State.EXPLORED:
		solid.a *= explored_opacity
	elif display_field.base_state == EdgarFogGrid.State.VISIBLE:
		solid.a = 0.0
	if _mask.patches.is_empty():
		if solid.a > 0.0:
			draw_rect(area, solid)
		return
	if solid.a > 0.0:
		for gap in _mask.gaps:
			draw_rect(_region_rect(area, gap), solid)
	for patch in _mask.patches.values():
		var dest := _region_rect(area, patch.rect)
		var source := Rect2(FogMask.UV_START, dest.size / FogMask.CELL_SPAN / _sample_size())
		draw_texture_rect_region(patch.texture, dest, source, fog_color, false, false)


func _sample_size() -> Vector2:
	return Vector2(partition_size) * tile_size


func _region_rect(area: Rect2, cells: Rect2i) -> Rect2:
	var step := _sample_size()
	var start := area.position + Vector2(cells.position) * step
	return Rect2(start, (area.end - start).min(Vector2(cells.size) * step))


## Explicit flush for callers that need a texture before the next draw.
func update_shader_grid_data() -> void:
	if _mask:
		_mask.flush()


func fog_rect() -> Rect2:
	var extent := Vector2(width, height)
	return Rect2(offset - extent * 0.5 if centered else offset, extent)


func get_global_rect() -> Rect2:
	return global_transform * fog_rect()


func local_to_grid(local_pos: Vector2) -> Vector2i:
	if not local_pos.is_finite():
		return Vector2i(-1, -1)
	var pixel := local_pos - fog_rect().position
	# The final row or column can be shorter than a full cell.
	if pixel.x >= width:
		pixel.x += grid_cols * tile_size - width
	if pixel.y >= height:
		pixel.y += grid_rows * tile_size - height
	return Vector2i((pixel / tile_size).floor())


static func _local_point(frame: Transform2D, global_pos: Vector2) -> Vector2:
	if not frame.is_finite() or frame.determinant() == 0.0:
		return Vector2.INF
	return frame.affine_inverse() * global_pos


func global_to_grid(global_pos: Vector2) -> Vector2i:
	return local_to_grid(_local_point(global_transform, global_pos))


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
	_forget_observer()
