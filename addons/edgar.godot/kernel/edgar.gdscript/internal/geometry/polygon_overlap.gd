extends RefCounted

const _OrthogonalLineGrid2D := preload("orthogonal_line_grid_2d.gd")
const _PolygonGrid2D := preload("polygon_grid_2d.gd")

static func overlap_area(first: _PolygonGrid2D, position: Vector2i, second: _PolygonGrid2D, other: Vector2i) -> int:
	var delta := other - position
	var size := first.bounding_rectangle.b.min(second.bounding_rectangle.b + delta) - first.bounding_rectangle.a.max(second.bounding_rectangle.a + delta)
	if size.x <= 0 or size.y <= 0:
		return 0
	if first.get_points().size() == 4 and second.get_points().size() == 4:
		return size.x * size.y
	var area := 0
	for a in first.get_rectangles():
		for b in second.get_rectangles():
			size = a.b.min(b.b + delta) - a.a.max(b.a + delta)
			area += maxi(0, size.x) * maxi(0, size.y)
	return area

static func do_overlap(first: _PolygonGrid2D, position: Vector2i, second: _PolygonGrid2D, other: Vector2i) -> bool:
	return overlap_area(first, position, second, other) > 0

static func do_touch(first: _PolygonGrid2D, position: Vector2i, second: _PolygonGrid2D,
		other: Vector2i, minimum_length: int = 0) -> bool:
	if minimum_length < 0:
		return false
	var delta := other - position
	for a in first.get_rectangles():
		for b in second.get_rectangles():
			var size := a.b.min(b.b + delta) - a.a.max(b.a + delta)
			if (size.x == 0 and size.y >= minimum_length) or (size.y == 0 and size.x >= minimum_length):
				return true
	return false

static func overlap_along_line(moving: _PolygonGrid2D, fixed: _PolygonGrid2D, line: _OrthogonalLineGrid2D) -> Array[Array]:
	var intervals := _overlap_intervals(moving, fixed, line)
	var result: Array[Array] = []
	for span in intervals:
		result.append([line.get_nth_point(span[0]), true])
		if span[1] < line.length:
			result.append([line.get_nth_point(span[1] + 1), false])
	return result

static func do_have_minimum_distance(first: _PolygonGrid2D, position: Vector2i,
		second: _PolygonGrid2D, other: Vector2i, minimum_distance: int) -> bool:
	if minimum_distance < 0:
		return false
	var delta := other - position
	for a in first.get_rectangles():
		for b in second.get_rectangles():
			var gap := (b.a + delta - a.b).max(a.a - b.b - delta)
			if maxi(gap.x, gap.y) < minimum_distance:
				return false
	return true

## For each pair of rectangles the forbidden translations form an open box.
static func remove_overlapping(moving: _PolygonGrid2D, fixed: _PolygonGrid2D,
		positions: Array[_OrthogonalLineGrid2D]) -> Array[_OrthogonalLineGrid2D]:
	var result: Array[_OrthogonalLineGrid2D] = []
	for line in positions:
		var start := 0
		for span in _overlap_intervals(moving, fixed, line):
			if span[0] > start:
				result.append(line.shrink(start, line.length - span[0] + 1))
			start = span[1] + 1
		if start == 0:
			result.append(line)
		elif start <= line.length:
			result.append(line.shrink(start, 0))
	return result

# Inclusive [start, end] indices can reach 2^32 - 1 even when both endpoints fit Vector2i.
static func _overlap_intervals(moving: _PolygonGrid2D, fixed: _PolygonGrid2D, line: _OrthogonalLineGrid2D) -> Array[Array]:
	var intervals: Array[Array] = []
	var axis := 0 if line.from.y == line.to.y else 1
	var cross := 1 - axis
	var reverse := line.from[axis] > line.to[axis]
	for a in moving.get_rectangles():
		for b in fixed.get_rectangles():
			if line.from[cross] <= b.a[cross] - a.b[cross] or line.from[cross] >= b.b[cross] - a.a[cross]:
				continue
			# Use 64-bit scalars until clipping to avoid overflowing a Vector2i.
			var low := b.a[axis] - a.b[axis] + 1 - line.from[axis]
			var high := b.b[axis] - a.a[axis] - 1 - line.from[axis]
			var start := maxi(0, -high if reverse else low)
			var end := mini(line.length, -low if reverse else high)
			if start <= end:
				intervals.append([start, end])
	intervals.sort()
	var result: Array[Array] = []
	for span in intervals:
		if result.is_empty() or result[-1][1] + 1 < span[0]:
			result.append(span)
		else:
			result[-1][1] = maxi(result[-1][1], span[1])
	return result
