# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

extends RefCounted
## Submit static strokes and fills together, then stamp small accents on top.
## Flush before interleaving a different texture or starting a new layer.

const Ink := preload("ink.gd")
const STROKE := [0, 1, 2, 0, 2, 3, 0, 4, 5, 0, 5, 1, 1, 5, 6, 1, 6, 2,
	2, 6, 7, 2, 7, 3, 3, 7, 4, 3, 4, 0]

var _points := PackedVector2Array()
var _colors := PackedColorArray()
var _indices := PackedInt32Array()
var _dots: Array[Array] = []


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


func stroke(path: PackedVector2Array, color: Color, width: float) -> void:
	for i in range(1, path.size()):
		var a := path[i - 1]
		var b := path[i]
		var join := a.direction_to(b) * width * 0.4
		line(a if i == 1 else a - join, b if i == path.size() - 1 else b + join, color, width)


func box(start: Vector2, size: Vector2, color: Color) -> void:
	var base := _points.size()
	_points.append_array(PackedVector2Array([start, start + Vector2(size.x, 0),
		start + size, start + Vector2(0, size.y)]))
	_colors.append_array(PackedColorArray([color, color, color, color]))
	for i in [0, 1, 2, 0, 2, 3]:
		_indices.append(base + i)


func dot(at: Vector2, radius: float, color: Color) -> void:
	_dots.append([at, radius, color])


func fill(polygon: PackedVector2Array, color: Color) -> void:
	var start := _points.size()
	for i in Geometry2D.triangulate_polygon(polygon):
		_indices.append(start + i)
	_points.append_array(polygon)
	for i in polygon.size():
		_colors.append(color)


func flush(canvas: CanvasItem) -> void:
	if not _indices.is_empty():
		RenderingServer.canvas_item_add_triangle_array(canvas.get_canvas_item(), _indices, _points, _colors)
		_points.clear()
		_indices.clear()
		_colors.clear()
	for mark in _dots:
		Ink.dot(canvas, mark[0], mark[1], mark[2])
	_dots.clear()
