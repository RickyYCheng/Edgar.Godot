# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

@tool
@abstract
extends RefCounted
## Rasterize a room at cell centers in row order. Keep translations in
## integer coordinates so adding a large world offset cannot collapse tiles.


static func cells(vertices: Variant, origin: Vector2i, offset: Vector2i) -> Array[Vector2i]:
	if not (vertices is Array or vertices is PackedVector2Array) or vertices.size() < 4:
		return []
	var points: Array[Vector2i] = []
	var low := Vector2i.MAX
	var high := Vector2i.MIN
	# Add as 64-bit scalars and check the range before storing a Vector2i.
	var x0 := origin.x + offset.x
	var y0 := origin.y + offset.y
	for vertex in vertices:
		if not EdgarRoomTransform2D.is_grid_point(vertex):
			return []
		var x := x0 + int(vertex.x)
		var y := y0 + int(vertex.y)
		if x < Vector2i.MIN.x or x > Vector2i.MAX.x or y < Vector2i.MIN.y or y > Vector2i.MAX.y:
			return []
		var point := Vector2i(x, y)
		points.append(point)
		low = low.min(point)
		high = high.max(point)
	if high.x - low.x > Vector2i.MAX.x or high.y - low.y > Vector2i.MAX.y:
		return []
	var span := high - low
	if span.x == 0 or span.y == 0:
		return []
	if points.size() == 4 and _is_rectangle(points[0], points[1], points[2], points[3]):
		if span.x * span.y > Vector2i.MAX.x:
			return []
		var result: Array[Vector2i] = []
		for y in range(low.y, high.y):
			for x in range(low.x, high.x):
				result.append(Vector2i(x, y))
		return result
	var events: Dictionary[int, Array] = {}
	var previous := points[-1]
	for point in points:
		if point.y != previous.y:
			if point.x != previous.x:
				return _sloped(points, low, span)
			# A vertical edge toggles this column at both endpoints.
			events.get_or_add(previous.y, []).append(point.x)
			events.get_or_add(point.y, []).append(point.x)
		previous = point
	return _scan(events)


static func _is_rectangle(a: Vector2i, b: Vector2i, c: Vector2i, d: Vector2i) -> bool:
	return (a.x == b.x and b.y == c.y and c.x == d.x and d.y == a.y) \
			or (a.y == b.y and b.x == c.x and c.y == d.y and d.x == a.x)


static func _scan(events: Dictionary[int, Array]) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	var levels := events.keys()
	levels.sort()
	var active := {}
	for i in range(1, levels.size()):
		var top: int = levels[i - 1]
		var bottom: int = levels[i]
		for x in events[top]:
			if not active.erase(x):
				active[x] = true
		if active.is_empty():
			continue
		var cuts := active.keys()
		cuts.sort()
		var width := 0
		for j in range(0, cuts.size(), 2):
			width += cuts[j + 1] - cuts[j]
		if result.size() + width * (bottom - top) > Vector2i.MAX.x:
			return []
		for y in range(top, bottom):
			for j in range(0, cuts.size(), 2):
				for x in range(cuts[j], cuts[j + 1]):
					result.append(Vector2i(x, y))
	return result


# Custom layouts can contain diagonals. Let Godot decide how to treat
# centers on a sloping edge, with all floating-point math local to the room.
static func _sloped(points: Array[Vector2i], low: Vector2i, span: Vector2i) -> Array[Vector2i]:
	var polygon := PackedVector2Array()
	for point in points:
		polygon.append(Vector2(point - low))
	var result: Array[Vector2i] = []
	for y in span.y:
		for x in span.x:
			if Geometry2D.is_point_in_polygon(Vector2(x + 0.5, y + 0.5), polygon):
				result.append(low + Vector2i(x, y))
	return result
