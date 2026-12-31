extends RefCounted

const _OrthogonalLineGrid2D := preload("orthogonal_line_grid_2d.gd")
const _TransformationGrid2D := preload("transformation_grid_2d.gd")

enum Direction { UNDEFINED, TOP, RIGHT, BOTTOM, LEFT }
const STEPS := [Vector2i.ZERO, Vector2i(0, 1), Vector2i.RIGHT, Vector2i(0, -1), Vector2i.LEFT]

var from: Vector2i
var to: Vector2i
var length: int
var is_valid: bool
var _direction: int

func _init(start: Vector2i, end: Vector2i, direction: int = Direction.UNDEFINED) -> void:
	from = start
	to = end
	length = _TransformationGrid2D.manhattan_distance(start, end)
	# A valid span may exceed the signed range of a Vector2i component.
	if start == end:
		_direction = direction
	elif start.y == end.y:
		_direction = Direction.RIGHT if start.x < end.x else Direction.LEFT
	elif start.x == end.x:
		_direction = Direction.TOP if start.y < end.y else Direction.BOTTOM
	else:
		_direction = -1
	is_valid = _direction >= 0 and _direction < STEPS.size() and (direction == 0 or direction == _direction)

func get_direction() -> int:
	return _direction

func get_direction_vector() -> Vector2i:
	return STEPS[_direction] if is_valid else Vector2i.ZERO

static func rotate_direction(direction: int, degrees: int) -> int:
	if not direction or degrees % 90:
		return Direction.UNDEFINED
	return 1 + posmod(direction - 1 + degrees / 90, 4)

static func get_opposite_direction(direction: int) -> int:
	return rotate_direction(direction, 180)

func rotate(degrees: int, check_direction: bool = true) -> _OrthogonalLineGrid2D:
	if degrees % 90 or (check_direction and not _direction):
		return null
	return _OrthogonalLineGrid2D.new(_TransformationGrid2D.rotate(from, degrees),
		_TransformationGrid2D.rotate(to, degrees), rotate_direction(_direction, degrees) if check_direction else 0)

func compute_rotation() -> int:
	return posmod(2 - _direction, 4) * 90 if _direction else -1

func translated(offset: Vector2i) -> _OrthogonalLineGrid2D:
	return _OrthogonalLineGrid2D.new(from + offset, to + offset, _direction)

func switch_orientation() -> _OrthogonalLineGrid2D:
	return _OrthogonalLineGrid2D.new(to, from, get_opposite_direction(_direction))

func shrink(start: int, end: Variant = null) -> _OrthogonalLineGrid2D:
	if end != null and not end is int:
		return null
	var trim_end: int = start if end == null else end
	if start + trim_end > length or not _direction:
		return null
	var step := get_direction_vector()
	var first := Vector2i(from.x + start * step.x, from.y + start * step.y)
	var last := Vector2i(to.x - trim_end * step.x, to.y - trim_end * step.y)
	return _OrthogonalLineGrid2D.new(first, last, _direction)

func get_normalized() -> _OrthogonalLineGrid2D:
	return switch_orientation() if from > to else self

func get_nth_point(index: int) -> Vector2i:
	assert(index >= 0 and index <= length, "Point index outside the segment.")
	var step := get_direction_vector()
	return Vector2i(from.x + step.x * index, from.y + step.y * index)

func get_points() -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	for i in length + 1:
		result.append(get_nth_point(i))
	return result

func contains(point: Vector2i) -> int:
	if point.clamp(from.min(to), from.max(to)) != point:
		return -1
	return _TransformationGrid2D.manhattan_distance(from, point)

func intersection(other: _OrthogonalLineGrid2D) -> _OrthogonalLineGrid2D:
	var low := from.min(to).max(other.from.min(other.to))
	var high := from.max(to).min(other.from.max(other.to))
	if low.x > high.x or low.y > high.y:
		return null
	return _OrthogonalLineGrid2D.new(low, high)

func equals(other: _OrthogonalLineGrid2D) -> bool:
	return other != null and from == other.from and to == other.to
