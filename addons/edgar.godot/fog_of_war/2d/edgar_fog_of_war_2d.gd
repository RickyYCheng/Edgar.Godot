# SPDX-FileCopyrightText: 2025-2026 RickyYCheng
# SPDX-License-Identifier: MIT

@tool @icon("res://addons/edgar.godot/icons/fog_of_war_sprite_2d.svg")
class_name EdgarFogOfWar2D
extends Sprite2D
## Pixel-sized view of an EdgarFogGrid. Assign the same field to a second
## view for a minimap. Leave Sprite2D.texture empty, the mask draws itself.

const _SignalBinding := preload("../../internal/signal_binding.gd")
const DEFAULT_COLORS := preload("../../internal/colors.tres")
const FogMask := preload("internal/fog_mask.gd")
const DEFAULT_SHADER := preload("edgar_fog.gdshader")

var _extent := Vector2i(1152, 648)

@export_range(1, 16384) var tile_size := 24:
	set(value):
		tile_size = clampi(value, 1, 16384)
		_extent = _field.size * tile_size if _external_field else _extent.mini(tile_size * 16384)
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
		_update_processing()
		if is_instance_valid(observer):
			_forget_observer()
		else:
			_end_observer_pass()
## Choose a shared reveal rule. Each view owns its own sampling history.
## Clear this or Observer to supply visibility passes from outside the view.
@export var reveal_config: EdgarFogRevealConfig2D = EdgarFogCellSightConfig2D.new():
	set(value):
		if reveal_config == value:
			return
		_watch_config(false)
		reveal_config = value
		_watch_config(_mounted)
		_reveal_changed()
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
		_watch_walls(_mounted)
		_walls_changed()
## Set to a Boolean TileSet custom data layer to only block selected tiles.
@export var blocker_property: StringName:
	set(value):
		if blocker_property != value:
			blocker_property = value
			_walls_changed()

## Optional (cell: Vector2i) -> bool query for rules that use blockers.
## Overrides the layer while valid. Assign Callable() to use the layer again.
var blocker_query: Callable:
	set(value):
		if blocker_query == value:
			return
		blocker_query = value
		if not _uses_blockers:
			return
		_forget_observer()
		_watch_walls(_mounted)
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

## Assign one grid to multiple views. Its cell count takes precedence over
## the pixel extent. Clear the reference to create a local grid on next use.
var field: EdgarFogGrid:
	get:
		if not _field:
			_bind(EdgarFogGrid.new(Vector2i(grid_cols, grid_rows)))
		return _field
	set(value):
		if value == _field:
			return
		_external_field = value != null
		_forget_observer()
		_bind(value)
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
		var source := field
		if partition_size == Vector2i.ONE:
			return source
		if not _partition:
			_partition = EdgarFogPartition.shared(source, partition_size)
		return _partition.field

var grid_cols: int:
	get: return ceili(float(width) / tile_size)
var grid_rows: int:
	get: return ceili(float(height) / tile_size)
## Legacy bit mask. For incremental edits use field.paint_circle or unfog.
var grid: PackedByteArray:
	get: return field.snapshot()
	set(value): field.restore(value)

# A new view supports off-tree editing. On removal keep only gameplay data.
var _detached := false
var _mounted: bool:
	get: return is_inside_tree() and not _detached
var _mask_binding := _SignalBinding.new()
var _config_binding := _SignalBinding.new()
var _wall_binding := _SignalBinding.new()
var _observer_revision := -1
var _rule_generation := 0
var _reveal: EdgarFogReveal2D
var _uses_blockers := reveal_config.uses_blockers()
var _brush: EdgarFogBrush
var _field: EdgarFogGrid
var _external_field := false
var _partition: EdgarFogPartition
var _mask: FogMask


func _watch_config(enabled: bool) -> void:
	if enabled and reveal_config:
		_config_binding.watch(reveal_config.changed, _config_updated)
	else:
		_config_binding.clear()


func _config_updated(binding: int) -> void:
	if binding == _config_binding.revision:
		_reveal_changed()


func _reveal_changed() -> void:
	var had_layer := _uses_layer()
	# Non-tool scripts are placeholders in the Inspector and run only in game.
	var binding := _config_binding.revision
	var blockers: bool = reveal_config != null and (not Engine.is_editor_hint() \
			or reveal_config.get_script().is_tool()) and reveal_config.uses_blockers()
	if binding != _config_binding.revision:
		return
	_uses_blockers = blockers
	_watch_walls(_mounted)
	_update_processing()
	if reveal_config:
		_forget_observer()
	else:
		_end_observer_pass()
	if _uses_layer() != had_layer:
		notify_property_list_changed()


func _validate_property(property: Dictionary) -> void:
	if property.name in [&"blocker_layer", &"blocker_property"] and not _uses_layer():
		property.usage &= ~PROPERTY_USAGE_EDITOR


func _update_processing() -> void:
	set_process(_mounted and not Engine.is_editor_hint() and reveal_config != null and is_instance_valid(observer))


func _notification(what: int) -> void:
	match what:
		NOTIFICATION_ENTER_TREE:
			_detached = false
			if _field:
				_match_size()
				_watch_mask()
			_watch_config(true)
			_reveal_changed()
			_apply_filter()
			queue_redraw()
		NOTIFICATION_READY:
			_update_processing()
		NOTIFICATION_EXIT_TREE, NOTIFICATION_PREDELETE:
			_detached = true
			_watch_config(false)
			_watch_walls(false)
			set_process(false)
			_release_display()
			_end_observer_pass()


func _process(delta: float) -> void:
	_update_observer(delta, false)


## Force a new pass even if the observer hasn't moved, e.g. after a restore.
func refresh_observer() -> void:
	_update_observer(0.0, true)


func _update_observer(delta: float, force: bool) -> void:
	if not is_instance_valid(observer) or not reveal_config:
		set_process(false)
		_end_observer_pass()
		return
	if observer.is_queued_for_deletion() or (is_inside_tree() and not observer.is_inside_tree()):
		_end_observer_pass()
		return
	var frame := global_transform
	if not frame.is_finite() or frame.determinant() == 0.0:
		_end_observer_pass()
		return
	var pose := frame.affine_inverse() * observer.global_transform
	if not pose.is_finite():
		_end_observer_pass()
		return
	# Fall back to the layer if a bound method's owner has been freed.
	if _uses_blockers and not blocker_query.is_null() and not blocker_query.is_valid():
		blocker_query = Callable()
	var fresh := force or not _reveal
	if fresh:
		# A custom factory can replace the observer or configuration itself.
		var generation := _rule_generation
		var created := reveal_config.create_reveal()
		if generation != _rule_generation:
			return
		_reveal = created
	var rule := _reveal
	if not rule:
		_end_observer_pass()
		return
	rule.transform = pose
	rule.cell = local_to_grid(pose.origin)
	rule.dim_explored = dim_explored
	if _uses_blockers:
		rule.blocker_query = blocks_sight if _uses_layer() and _has_walls() else blocker_query
	if (fresh or rule.needs_update(delta)) and rule == _reveal:
		field.batch_update(_paint_observer.bind(rule))


func _paint_observer(grid: EdgarFogGrid, rule: EdgarFogReveal2D) -> void:
	if rule.dim_explored:
		grid.begin_visibility_pass()
	rule.paint(brush)
	if grid == _field and rule == _reveal:
		_observer_revision = grid._edit_revision if rule.dim_explored else -1


func _has_walls() -> bool:
	if not is_instance_valid(blocker_layer) or not blocker_layer.tile_set or not blocker_layer.is_inside_tree():
		return false
	var frame := blocker_layer.global_transform
	return frame.is_finite() and frame.determinant() != 0.0


func _forget_observer() -> void:
	_rule_generation += 1
	_reveal = null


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


func _uses_layer() -> bool:
	return _uses_blockers and blocker_query.is_null()


func _watch_walls(enabled: bool) -> void:
	if enabled and _uses_layer() and is_instance_valid(blocker_layer):
		_wall_binding.watch(blocker_layer.changed, _layer_updated)
	else:
		_wall_binding.clear()


func _layer_updated(binding: int) -> void:
	if binding == _wall_binding.revision:
		_walls_changed()


func _walls_changed() -> void:
	if _uses_layer():
		_forget_observer()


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
	_release_display()
	if value != _field:
		previous = _take_observer_pass()
		_field = value
		_brush = null
	if _field:
		_match_size()
		if not _detached:
			_watch_mask()
	# Complete the switch before notifying listeners on the old field.
	if previous:
		previous.begin_visibility_pass()


func _watch_mask() -> void:
	if not _mask:
		_mask = FogMask.acquire(display_field)
		_mask_binding.watch(_mask.changed, _on_changed)


func _release_display() -> void:
	_mask_binding.clear()
	_mask = null
	_partition = null


func _resize() -> void:
	_forget_observer()
	if _external_field:
		_match_size()
	elif _field and _field.size != Vector2i(grid_cols, grid_rows):
		_bind(EdgarFogGrid.new(Vector2i(grid_cols, grid_rows)))
	queue_redraw()


func _match_size() -> void:
	# Preserve an intentionally clipped last cell on either axis.
	if _field.size == Vector2i(grid_cols, grid_rows):
		return
	if _field.size.x != grid_cols:
		_extent.x = _field.size.x * tile_size
	if _field.size.y != grid_rows:
		_extent.y = _field.size.y * tile_size
	_forget_observer()


func _on_changed(layout_changed: bool, binding: int) -> void:
	if binding != _mask_binding.revision:
		return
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
	if _field:
		_watch_mask()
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
