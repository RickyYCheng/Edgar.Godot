# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

extends RefCounted
## Collect static brush marks in paint order. One canvas command per sheet
## or room lets Godot cull offscreen rooms without replaying each stroke.

const STROKE := [0, 1, 2, 0, 2, 3, 0, 4, 5, 0, 5, 1, 1, 5, 6, 1, 6, 2,
	2, 6, 7, 2, 7, 3, 3, 7, 4, 3, 4, 0]

var _points := PackedVector2Array()
var _colors := PackedColorArray()
var _indices := PackedInt32Array()


func line(a: Vector2, b: Vector2, color: Color, width: float) -> void:
	# A transparent fringe on all four sides keeps the pen soft at close zoom.
	var u := a.direction_to(b)
	var v := u.orthogonal()
	var half_width := v * width * 0.5
	var fade := Color(color, 0.0)
	var start := _points.size()
	var outer := half_width + v
	_points.append_array(PackedVector2Array([a - half_width, b - half_width, b + half_width, a + half_width,
		a - u - outer, b + u - outer, b + u + outer, a - u + outer]))
	_colors.append_array(PackedColorArray([color, color, color, color, fade, fade, fade, fade]))
	for i in STROKE:
		_indices.append(start + i)


func fill(polygon: PackedVector2Array, color: Color) -> void:
	var start := _points.size()
	for i in Geometry2D.triangulate_polygon(polygon):
		_indices.append(start + i)
	_points.append_array(polygon)
	for i in polygon.size():
		_colors.append(color)


func draw(canvas: CanvasItem) -> void:
	if not _indices.is_empty():
		RenderingServer.canvas_item_add_triangle_array(canvas.get_canvas_item(), _indices, _points, _colors)
