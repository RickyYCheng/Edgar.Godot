# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

@tool
class_name EdgarMinimap2D
extends Control
## Fits room outlines into a Control, with no second viewport or camera.
## Coordinates include the renderer's cell offset. Override draw_room for
## icons or thematic geography. Keep the same projection for overlays.

signal cell_pressed(cell: Vector2)
signal projection_changed

const _SignalBinding := preload("../../internal/signal_binding.gd")
const DEFAULT_COLORS := preload("../../internal/colors.tres")

@export var renderer: EdgarRenderer2D:
	set(value):
		_layout_binding.clear()
		renderer = value
		if _mounted:
			_watch_renderer()
		refresh()
## Optional automatic marker. Supply both a target and a layer to track it.
@export var target: Node2D:
	set(value):
		target = value
		_update_tracking()
@export var source_layer: TileMapLayer:
	set(value):
		source_layer = value
		_update_tracking()
@export var excluded_layers: PackedInt32Array:
	set(value):
		excluded_layers = value
		refresh()
@export var padding := 8.0:
	set(value):
		if not is_finite(value) or padding == maxf(0.0, value):
			return
		padding = maxf(0.0, value)
		_fit()
@export_range(0.1, 10.0) var zoom := 1.0:
	set(value):
		if not is_finite(value) or zoom == clampf(value, 0.1, 10.0):
			return
		zoom = clampf(value, 0.1, 10.0)
		_fit()
@export var pan := Vector2.ZERO:
	set(value):
		if not value.is_finite() or pan == value:
			return
		pan = value
		_fit()
@export_group("Palette")
@export var room_color := DEFAULT_COLORS.get_color(&"room", &"EdgarMinimap"):
	set(value):
		room_color = value
		queue_redraw()
@export var ink_color := DEFAULT_COLORS.get_color(&"ink", &"EdgarMinimap"):
	set(value):
		ink_color = value
		queue_redraw()
@export var door_color := DEFAULT_COLORS.get_color(&"door", &"EdgarMinimap"):
	set(value):
		door_color = value
		queue_redraw()
@export var marker_color := DEFAULT_COLORS.get_color(&"marker", &"EdgarMinimap"):
	set(value):
		marker_color = value
		queue_redraw()

## Set to Vector2.INF to hide the marker.
var marker := Vector2.INF:
	set(value):
		if value != marker:
			marker = value
			_marker_changed()

var _mounted := false
var _layout_binding := _SignalBinding.new()
var _rooms: Array[Dictionary] = []
var _bounds := Rect2()
var _projection := Transform2D.IDENTITY
var _tracking := false


func _enter_tree() -> void:
	_mounted = true
	# A reused map may have been resized while detached, without a signal.
	if not resized.is_connected(_fit):
		resized.connect(_fit)
	_watch_renderer()
	_update_tracking()
	refresh()


func _ready() -> void:
	clip_contents = true
	_update_tracking()


func _watch_renderer() -> void:
	if is_instance_valid(renderer):
		_layout_binding.watch(renderer.layout_generated, _layout_generated)


func _layout_generated(layout: Dictionary, binding: int) -> void:
	if binding == _layout_binding.revision:
		_read_layout(layout)


func _exit_tree() -> void:
	_mounted = false
	_layout_binding.clear()
	if resized.is_connected(_fit):
		resized.disconnect(_fit)
	set_process(false)


## Override when the marker has its own overlay and the map can stay cached.
func _marker_changed() -> void:
	queue_redraw()


func _update_tracking() -> void:
	var tracking := not Engine.is_editor_hint() and is_instance_valid(target) and is_instance_valid(source_layer)
	var lost := _tracking and not tracking
	_tracking = tracking
	set_process(_mounted and tracking)
	if lost:
		marker = Vector2.INF


func _process(_delta: float) -> void:
	if not is_instance_valid(target) or not is_instance_valid(source_layer):
		_update_tracking()
		return
	if not source_layer.tile_set or not target.is_inside_tree() or not source_layer.is_inside_tree():
		marker = Vector2.INF
		return
	var frame := source_layer.global_transform
	if not frame.is_finite() or frame.determinant() == 0 or not target.global_position.is_finite():
		marker = Vector2.INF
		return
	var local := frame.affine_inverse() * target.global_position
	if source_layer.tile_set.tile_shape == TileSet.TILE_SHAPE_SQUARE:
		marker = local / Vector2(source_layer.tile_set.tile_size)
	else:
		marker = Vector2(source_layer.local_to_map(local)) + Vector2(0.5, 0.5)


func refresh() -> void:
	_read_layout(renderer.layout if is_instance_valid(renderer) else {})


func _read_layout(layout: Dictionary) -> void:
	_rooms.clear()
	_bounds = Rect2()
	if layout.get("rooms") is Array and is_instance_valid(renderer):
		var offset := Vector2(renderer.cell_offset())
		for room in layout.rooms:
			if room is Dictionary:
				_read_room(room, offset)
	_fit()


static func _point(value: Variant) -> bool:
	return value is Vector2i or (value is Vector2 and value.is_finite())


# A layout can be edited in the Inspector between generation and rendering.
func _read_room(room: Dictionary, offset: Vector2) -> void:
	var layer: Variant = room.get("edgar_layer", 0)
	if typeof(layer) not in [TYPE_INT, TYPE_FLOAT] or int(layer) in excluded_layers:
		return
	var points: Variant = room.get("outline")
	if not (points is Array or points is PackedVector2Array) or points.size() < 3 or not _point(room.get("position")):
		return
	var origin := Vector2(room.position) + offset
	var polygon := PackedVector2Array()
	for point in points:
		if not _point(point):
			return
		polygon.append(Vector2(point) + origin)
	if _rooms.is_empty():
		_bounds.position = polygon[0]
	for point in polygon:
		_bounds = _bounds.expand(point)
	var doors: Array[Vector2] = []
	if room.get("doors") is Array:
		for door in room.doors:
			if not door is Dictionary or not door.get("door_line") is Dictionary:
				continue
			var line: Dictionary = door.door_line
			if _point(line.get("from")) and _point(line.get("to")):
				doors.append(Vector2(line.from).lerp(line.to, 0.5) + origin)
	_rooms.append({"room": room, "polygon": polygon, "doors": doors})


func _fit() -> void:
	_projection = _calculate_projection()
	queue_redraw()
	projection_changed.emit()


func _calculate_projection() -> Transform2D:
	if not _bounds.has_area():
		return Transform2D.IDENTITY
	var ratio := (size - Vector2.ONE * padding * 2).max(Vector2.ONE) / _bounds.size
	var factor := minf(ratio.x, ratio.y) * zoom
	var result := Transform2D.IDENTITY.scaled(Vector2.ONE * factor)
	result.origin = size * 0.5 - (_bounds.get_center() + pan) * factor
	return result


func _current_projection() -> Transform2D:
	# A detached Control does not emit resized when its size is assigned.
	return _projection if is_inside_tree() else _calculate_projection()


func project(cell: Vector2) -> Vector2:
	return _current_projection() * cell


func unproject(pixel: Vector2) -> Vector2:
	return _current_projection().affine_inverse() * pixel


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		cell_pressed.emit(unproject(event.position))
		accept_event()


func _draw() -> void:
	for entry in _rooms:
		draw_room(entry.room, _projection * entry.polygon)
	if door_color.a > 0:
		for entry in _rooms:
			for door in entry.doors:
				draw_circle(project(door), 2.2, door_color, true, -1, true)
	if marker.is_finite():
		draw_marker(project(marker))


func draw_room(_room: Dictionary, polygon: PackedVector2Array) -> void:
	# Limit rings can be self-touching. Only fill polygons Godot can triangulate.
	if not Geometry2D.triangulate_polygon(polygon).is_empty():
		draw_colored_polygon(polygon, room_color)
	var stroke := polygon.duplicate()
	stroke.append(polygon[0])
	draw_polyline(stroke, ink_color, 1.8, true)


func draw_marker(pixel: Vector2) -> void:
	draw_circle(pixel, 5.0, ink_color, true, -1, true)
	draw_circle(pixel, 3.6, marker_color, true, -1, true)
