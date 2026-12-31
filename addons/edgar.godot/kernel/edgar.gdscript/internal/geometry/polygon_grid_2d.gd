extends RefCounted

const _GridPolygonPartitioning := preload("grid_polygon_partitioning.gd")
const _OrthogonalLineGrid2D := preload("orthogonal_line_grid_2d.gd")
const _PolygonGrid2D := preload("polygon_grid_2d.gd")
const _RectangleGrid2D := preload("rectangle_grid_2d.gd")
const _TransformationGrid2D := preload("transformation_grid_2d.gd")

const POSSIBLE_ROTATIONS := [0, 90, 180, 270]

var bounding_rectangle: _RectangleGrid2D
var error: String
var _points: Array[Vector2i] = []
var _rectangles: Array[_RectangleGrid2D] = []

func _init(points: Array[Vector2i]) -> void:
	_points = points.duplicate()
	_points.make_read_only()
	error = _validate()

func _validate() -> String:
	if _points.size() < 4:
		return "A polygon needs at least four corners."
	var low := _points[0]
	var high := low
	for i in _points.size():
		var a := _points[i - 1]
		var b := _points[i]
		var c := _points[(i + 1) % _points.size()]
		if (a.x == b.x) == (a.y == b.y):
			return "Edges must be nonempty and orthogonal."
		if a.x == c.x or a.y == c.y:
			return "Adjacent edges must be perpendicular."
		low = low.min(b)
		high = high.max(b)
	if not _clockwise(_points):
		return "Vertices must be clockwise in Cartesian coordinates."
	# Four nonempty, alternating perpendicular edges already form a rectangle.
	if _points.size() == 4:
		bounding_rectangle = _RectangleGrid2D.new(low, high)
		return ""
	# The closed bounds of an orthogonal edge are exactly the edge. Compute
	# them once per corner without allocating line objects for each transform.
	var starts: Array[Vector2i] = []
	var ends: Array[Vector2i] = []
	for i in _points.size():
		starts.append(_points[i - 1].min(_points[i]))
		ends.append(_points[i - 1].max(_points[i]))
	var join := -1
	for i in _points.size():
		for j in range(i + 2, _points.size()):
			if i == 0 and j == _points.size() - 1:
				continue
			var p := starts[i].max(starts[j])
			var q := ends[i].min(ends[j])
			if p.x > q.x or p.y > q.y:
				continue
			# Only a single shared corner can join an outer ring to a hole.
			if p != q or (p != starts[i] and p != ends[i]) or (p != starts[j] and p != ends[j]):
				return "The outline intersects itself."
			if join == -1:
				join = _points.find(p)
			elif _points[join] != p:
				return "The outline intersects itself."
	if join != -1 and not _has_nested_hole(join):
		return "The outline intersects itself."
	bounding_rectangle = _RectangleGrid2D.new(low, high)
	return ""

# Avoid overflowing a signed area sum at the edges of the coordinate range.
static func _clockwise(ring: Array[Vector2i]) -> bool:
	var first := ring.find(ring.min())
	return ring[(first + 1) % ring.size()].y > ring[first].y

func _has_nested_hole(join: int) -> bool:
	if _points.count(_points[join]) != 2:
		return false
	var end := _points.rfind(_points[join])
	var first: Array[Vector2i] = _points.slice(join, end)
	var second: Array[Vector2i] = _points.slice(end) + _points.slice(0, join)
	if first.size() < 4 or second.size() < 4:
		return false
	var first_is_outer := _clockwise(first)
	if first_is_outer == _clockwise(second):
		return false
	var outer := first if first_is_outer else second
	var witness := second[1] if first_is_outer else first[1]
	# All other contacts were excluded above, so a non-join vertex cannot
	# be on the boundary. Test containment with a half-open integer ray.
	var inside := false
	for i in outer.size():
		var a := outer[i - 1]
		var b := outer[i]
		if a.x == b.x and a.x > witness.x and (a.y > witness.y) != (b.y > witness.y):
			inside = not inside
	return inside

static func get_square(side: int) -> _PolygonGrid2D:
	return get_rectangle(side, side)

static func get_rectangle(width: int, height: int) -> _PolygonGrid2D:
	if width <= 0 or height <= 0:
		return null
	return _PolygonGrid2D.new([Vector2i.ZERO, Vector2i(0, height), Vector2i(width, height), Vector2i(width, 0)])

func get_points() -> Array[Vector2i]:
	return _points

func get_lines() -> Array[_OrthogonalLineGrid2D]:
	var result: Array[_OrthogonalLineGrid2D] = []
	for i in _points.size():
		result.append(_OrthogonalLineGrid2D.new(_points[i - 1], _points[i]))
	return result

func equals(other: _PolygonGrid2D) -> bool:
	return other != null and _points == other.get_points()

func translated(offset: Vector2i) -> _PolygonGrid2D:
	var result: Array[Vector2i] = []
	for p in _points:
		result.append(p + offset)
	return _PolygonGrid2D.new(result)

func scale(factor: Vector2i) -> _PolygonGrid2D:
	if factor.x <= 0 or factor.y <= 0:
		return null
	var result: Array[Vector2i] = []
	for p in _points:
		result.append(p * factor)
	return _PolygonGrid2D.new(result)

func rotate(degrees: int) -> _PolygonGrid2D:
	return transform(posmod(degrees, 360) / 90) if degrees % 90 == 0 else null

func transform(operation: int) -> _PolygonGrid2D:
	if operation < 0 or operation > _TransformationGrid2D.DIAGONAL_24:
		return null
	var result: Array[Vector2i] = []
	for i in _points.size():
		var index := -i if operation >= _TransformationGrid2D.MIRROR_X else i
		result.append(_TransformationGrid2D.transform(_points[index], operation))
	return _PolygonGrid2D.new(result)

func get_all_rotations() -> Array[_PolygonGrid2D]:
	var result: Array[_PolygonGrid2D] = []
	for degrees: int in POSSIBLE_ROTATIONS:
		result.append(rotate(degrees))
	return result

func get_all_transformations() -> Array[_PolygonGrid2D]:
	var result: Array[_PolygonGrid2D] = []
	for operation in _TransformationGrid2D.get_all():
		result.append(transform(operation))
	return result

func normalized() -> _PolygonGrid2D:
	var index := _points.find(_points.min())
	return _PolygonGrid2D.new(_points.slice(index) + _points.slice(0, index))

func get_rectangles() -> Array[_RectangleGrid2D]:
	if _rectangles.is_empty() and error.is_empty():
		if _points.size() == 4:
			_rectangles = [bounding_rectangle]
		else:
			_rectangles = _GridPolygonPartitioning.get_partitions(_points, get_lines())
		_rectangles.make_read_only()
	return _rectangles
