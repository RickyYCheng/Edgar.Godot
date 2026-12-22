# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

@tool
class_name EdgarFogBrush
extends RefCounted
## Paint continuous coordinates into a mask at any resolution. The canvas
## can be in world units, normalized coordinates, or the space of a minimap.
## No scene tree, TileMap or camera is required.

enum Coverage { TOUCH, CENTER }

## TOUCH covers even a thin stroke between sample centers. CENTER gives
## exact center tests when supersampling or comparing to a visibility grid.
var coverage := Coverage.TOUCH
var field: EdgarFogGrid:
	get: return _field
var bounds: Rect2:
	get: return _bounds if _bounds != Rect2() else Rect2(Vector2.ZERO, Vector2(field.size))

var _field: EdgarFogGrid
var _bounds: Rect2


func _init(target: EdgarFogGrid, canvas := Rect2()) -> void:
	_field = target
	_bounds = canvas.abs()


func cell_at(point: Vector2) -> Vector2i:
	var rect := bounds
	if not rect.is_finite() or not rect.has_area() or not point.is_finite() or not rect.has_point(point):
		return Vector2i(-1, -1)
	var cell := Vector2i(((point - rect.position) / rect.size * Vector2(field.size)).floor())
	return cell.min(field.size - Vector2i.ONE)


func state_at(point: Vector2) -> EdgarFogGrid.State:
	return field.state_at(cell_at(point))


## A hidden stroke erases both planes. Explored adds memory without changing
## another observer's current visibility.
func paint_circle(center: Vector2, radius: float, state := EdgarFogGrid.State.VISIBLE) -> void:
	paint_stroke(center, center, radius, state)


## Sweep a disk from start to finish. Work is bounded by the affected rows,
## independent of the distance between off-map endpoints.
func paint_stroke(start: Vector2, finish: Vector2, radius: float, state := EdgarFogGrid.State.VISIBLE) -> void:
	var rect := bounds
	if not start.is_finite() or not finish.is_finite() or not is_finite(radius) or radius < 0.0 \
			or not rect.is_finite() or not rect.has_area():
		return
	var a := start if start.y <= finish.y else finish
	var b := finish if start.y <= finish.y else start
	var pitch := rect.size / Vector2(field.size)
	var touch := coverage == Coverage.TOUCH
	var low := (a.y - radius - rect.position.y) / pitch.y
	var high := (b.y + radius - rect.position.y) / pitch.y
	var top := floori(clampf(low, 0, field.size.y)) if touch else ceili(clampf(low - 0.5, 0, field.size.y))
	var end := floori(clampf(high + (1.0 if touch else 0.5), 0, field.size.y))
	if end <= top:
		return
	var dx := b.x - a.x
	var dy := b.y - a.y
	var slope := dx / dy if dy > 0 else 0.0
	var tangent := radius * dx / sqrt(dx * dx + dy * dy) if dy > 0 else 0.0
	var squared := radius * radius
	var spans := PackedInt32Array()
	spans.resize((end - top) * 2)
	for y in range(top, end):
		var y0 := rect.position.y + (y + (0.0 if touch else 0.5)) * pitch.y
		var y1 := y0 + pitch.y if touch else y0
		var left_y := clampf(a.y if dx >= 0 else b.y, y0, y1)
		var right_y := clampf(b.y if dx >= 0 else a.y, y0, y1)
		# The extremum lies on a tangent to the swept segment or on an end cap.
		var left := minf(a.x, b.x)
		var right := maxf(a.x, b.x)
		var ly := a.y
		var ry := a.y
		if dy > 0:
			ly = clampf(left_y - tangent, a.y, b.y)
			ry = clampf(right_y + tangent, a.y, b.y)
			left = a.x + (ly - a.y) * slope
			right = a.x + (ry - a.y) * slope
		left -= sqrt(maxf(0.0, squared - (left_y - ly) * (left_y - ly)))
		right += sqrt(maxf(0.0, squared - (right_y - ry) * (right_y - ry)))
		var x0 := (left - rect.position.x) / pitch.x
		var x1 := (right - rect.position.x) / pitch.x
		var i := (y - top) * 2
		spans[i] = floori(clampf(x0, 0, field.size.x)) if touch else ceili(clampf(x0 - 0.5, 0, field.size.x))
		spans[i + 1] = floori(clampf(x1 + (1.0 if touch else 0.5), 0, field.size.x))
	field.paint_rows(top, spans, state)


func paint_polygon(points: PackedVector2Array, reveal := true) -> void:
	var rect := bounds
	if not rect.is_finite() or not rect.has_area():
		return
	var scale := Vector2(field.size) / rect.size
	var transform := Transform2D(Vector2.RIGHT * scale.x, Vector2.DOWN * scale.y, -rect.position * scale)
	field.paint_polygon(transform * points, reveal)
