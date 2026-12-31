# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

@tool
extends RefCounted
## Scan eight octants from near to far. Each opaque cell casts a closed
## interval of slopes into subsequent rows. Touching a corner blocks sight.

var _origin: Vector2i
var _size: Vector2i
var _radius: int
var _opaque: Callable
var _reveal: Callable
var _changed := Rect2i()


func _init(size: Vector2i, origin: Vector2i, radius: int, opaque: Callable, reveal: Callable) -> void:
	_size = size
	_origin = origin
	_radius = radius
	_opaque = opaque
	_reveal = reveal


func cast() -> Rect2i:
	_visit(_origin)
	for forward: Vector2i in [Vector2i.RIGHT, Vector2i.DOWN, Vector2i.LEFT, Vector2i.UP]:
		var across := Vector2i(-forward.y, forward.x)
		_octant(forward, across)
		_octant(forward, -across)
	return _changed


func _visit(cell: Vector2i) -> void:
	if _reveal.call(cell) and not _changed.has_point(cell):
		var tile := Rect2i(cell, Vector2i.ONE)
		_changed = _changed.merge(tile) if _changed.has_area() else tile


func _reach(direction: Vector2i) -> int:
	if direction.x != 0:
		return _origin.x if direction.x < 0 else _size.x - _origin.x - 1
	return _origin.y if direction.y < 0 else _size.y - _origin.y - 1


func _octant(forward: Vector2i, across: Vector2i) -> void:
	var shadows := PackedFloat64Array()
	var width := _reach(across)
	var squared := float(_radius) * _radius
	var diagonal_clear := true
	for depth in range(1, mini(_reach(forward), _radius) + 1):
		var row := _origin + forward * depth
		var last := mini(mini(width, depth), floori(sqrt(squared - depth * depth)))
		var next := PackedFloat64Array()
		var check := 0
		var copy := 0
		for column in range(last + 1):
			var cell := row + across * column
			var slope := float(column) / depth
			while check < shadows.size() and shadows[check + 1] < slope:
				check += 2
			if check == shadows.size() or shadows[check] > slope:
				# A diagonal ray also meets two side cells at its last corner.
				if column == depth and (_opaque.call(cell - forward) or _opaque.call(cell - across)):
					diagonal_clear = false
				if column != depth or diagonal_clear:
					_visit(cell)
			if not _opaque.call(cell):
				continue
			# Merge the previous row's shadows with this wall's angular span.
			var low := (column - 0.5) / (depth + 0.5)
			var high := (column + 0.5) / (depth - 0.5)
			while copy < shadows.size() and shadows[copy] <= low:
				_append(next, shadows[copy], shadows[copy + 1])
				copy += 2
			_append(next, low, high)
		if next.is_empty():
			continue
		while copy < shadows.size():
			_append(next, shadows[copy], shadows[copy + 1])
			copy += 2
		if next.size() == 2 and next[0] <= 0 and next[1] >= 1:
			return
		shadows = next


## Packed pairs stay sorted and disjoint, so both cursors only move forward.
func _append(spans: PackedFloat64Array, low: float, high: float) -> void:
	if not spans.is_empty() and low <= spans[-1]:
		spans[-1] = maxf(spans[-1], high)
	else:
		spans.append(low)
		spans.append(high)
