extends RefCounted

const _OrthogonalLineGrid2D := preload("orthogonal_line_grid_2d.gd")

static func get_intersections(first: Array[_OrthogonalLineGrid2D], second: Array[_OrthogonalLineGrid2D],
		offset: Vector2i = Vector2i.ZERO) -> Array[_OrthogonalLineGrid2D]:
	var result: Array[_OrthogonalLineGrid2D] = []
	for line in first:
		# Only inline the base implementation. Translation can return another subtype.
		if line.get_script() != _OrthogonalLineGrid2D:
			var moved := line.translated(offset)
			for other in second:
				var common := moved.intersection(other)
				if common:
					result.append(common)
			continue
		var start := line.from + offset
		var end := line.to + offset
		var low := start.min(end)
		var high := start.max(end)
		for other in second:
			var a := low.max(other.from.min(other.to))
			var b := high.min(other.from.max(other.to))
			if a.x <= b.x and a.y <= b.y:
				result.append(_OrthogonalLineGrid2D.new(a, b))
	return result

static func do_intersect(first: Array[_OrthogonalLineGrid2D], second: Array[_OrthogonalLineGrid2D]) -> bool:
	for a in first:
		for b in second:
			if a.intersection(b):
				return true
	return false

static func partition_by_intersection(line: _OrthogonalLineGrid2D,
		cuts: Array[_OrthogonalLineGrid2D]) -> Array[_OrthogonalLineGrid2D]:
	var result: Array[_OrthogonalLineGrid2D] = [line]
	for cut in cuts:
		var valid := false
		for part in result:
			if part.contains(cut.from) >= 0 and part.contains(cut.to) >= 0:
				valid = true
				break
		if not valid:
			return []
		result = subtract(result, cut.from.min(cut.to), cut.from.max(cut.to))
	return result

## Remove a closed box from a set of inclusive integer segments.
static func subtract(lines: Array[_OrthogonalLineGrid2D], low: Vector2i, high: Vector2i) -> Array[_OrthogonalLineGrid2D]:
	var result: Array[_OrthogonalLineGrid2D] = []
	for line in lines:
		var start := line.from.min(line.to)
		var end := line.from.max(line.to)
		var a := start.max(low)
		var b := end.min(high)
		if a.x > b.x or a.y > b.y:
			result.append(line)
			continue
		# Normalized endpoints: step inward only when a residual interval exists.
		var step := Vector2i.RIGHT if start.x != end.x else Vector2i.DOWN
		if start != a:
			result.append(_OrthogonalLineGrid2D.new(start, a - step))
		if end != b:
			result.append(_OrthogonalLineGrid2D.new(b + step, end))
	return result

static func remove_intersections(lines: Array[_OrthogonalLineGrid2D]) -> Array[_OrthogonalLineGrid2D]:
	var result: Array[_OrthogonalLineGrid2D] = []
	for line in lines:
		var parts: Array[_OrthogonalLineGrid2D] = [line]
		var start := line.from.min(line.to)
		var end := line.from.max(line.to)
		for existing in result:
			# Every surviving part is contained in the original closed segment.
			var low := existing.from.min(existing.to)
			var high := existing.from.max(existing.to)
			if high.x < start.x or high.y < start.y or low.x > end.x or low.y > end.y:
				continue
			parts = subtract(parts, low, high)
			if parts.is_empty():
				break
		for part in parts:
			if part.length == 0 and part.get_direction() != line.get_direction():
				part = _OrthogonalLineGrid2D.new(part.from, part.to, line.get_direction())
			result.append(part)
	return result
