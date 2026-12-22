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

const DEFAULT_COLORS := preload("../colors.tres")

@export var renderer: EdgarRenderer2D:
	set(value):
		if is_instance_valid(renderer) and renderer.layout_generated.is_connected(_read_layout):
			renderer.layout_generated.disconnect(_read_layout)
		renderer = value
		if renderer:
			renderer.layout_generated.connect(_read_layout)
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
		padding = maxf(0, value)
		_fit()
@export_range(0.1, 10.0) var zoom := 1.0:
	set(value):
		zoom = clampf(value, 0.1, 10.0)
		_fit()
@export var pan := Vector2.ZERO:
	set(value):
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

var _rooms: Array[Dictionary] = []
var _bounds := Rect2()
var _projection := Transform2D.IDENTITY


func _ready() -> void:
	clip_contents = true
	_update_tracking()
	resized.connect(_fit)
	refresh()


## Override when the marker has its own overlay and the map can stay cached.
func _marker_changed() -> void:
	queue_redraw()


func _update_tracking() -> void:
	var tracking := not Engine.is_editor_hint() and is_instance_valid(target) and is_instance_valid(source_layer)
	if is_processing() and not tracking:
		marker = Vector2.INF
	set_process(tracking)


func _process(_delta: float) -> void:
	if not is_instance_valid(target) or not is_instance_valid(source_layer):
		marker = Vector2.INF
		set_process(false)
		return
	if not source_layer.tile_set or not target.is_inside_tree() or not source_layer.is_inside_tree():
		marker = Vector2.INF
		return
	var local := source_layer.to_local(target.global_position)
	if source_layer.tile_set.tile_shape == TileSet.TILE_SHAPE_SQUARE:
		marker = local / Vector2(source_layer.tile_set.tile_size)
	else:
		marker = Vector2(source_layer.local_to_map(local)) + Vector2(0.5, 0.5)


func refresh() -> void:
	_read_layout(renderer.layout if is_instance_valid(renderer) else {})


func _read_layout(layout: Dictionary) -> void:
	_rooms.clear()
	_bounds = Rect2()
	for room in layout.get("rooms", []):
		if int(room.get("edgar_layer", 0)) in excluded_layers:
			continue
		var offset := Vector2(renderer.cell_offset())
		var polygon := Transform2D(0, Vector2(room.position) + offset) * PackedVector2Array(room.outline)
		if polygon.size() < 3:
			continue
		if _rooms.is_empty():
			_bounds.position = polygon[0]
		for point in polygon:
			_bounds = _bounds.expand(point)
		var doors: Array[Vector2] = []
		for door in room.get("doors", []):
			var line: Dictionary = door.door_line
			doors.append(Vector2(line.from).lerp(line.to, 0.5) + Vector2(room.position) + offset)
		_rooms.append({"room": room, "polygon": polygon, "doors": doors})
	_fit()


func _fit() -> void:
	_projection = Transform2D.IDENTITY
	if _bounds.has_area():
		var ratio := (size - Vector2.ONE * padding * 2).max(Vector2.ONE) / _bounds.size
		var factor := minf(ratio.x, ratio.y) * zoom
		_projection = _projection.scaled(Vector2.ONE * factor)
		_projection.origin = size * 0.5 - (_bounds.get_center() + pan) * factor
	queue_redraw()
	projection_changed.emit()


func project(cell: Vector2) -> Vector2:
	return _projection * cell


func unproject(pixel: Vector2) -> Vector2:
	return _projection.affine_inverse() * pixel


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
