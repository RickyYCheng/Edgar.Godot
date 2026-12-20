@tool
class_name EdgarFogGrid
extends RefCounted
## Exploration data independent of scene, world scale and rendering.
## Call begin_visibility_pass once before revealing all observers for a turn.
## Skip it for a permanent reveal brush.

enum State { HIDDEN, EXPLORED, VISIBLE }

signal changed(cells: Rect2i)

var size: Vector2i:
	get: return _size

## Uniform grids can be rendered as one solid rectangle without a texture.
## -1 means that the field may contain a mixture of states.
var uniform_state := -1

var _size := Vector2i.ZERO
var _explored := PackedByteArray()
var _visible := PackedByteArray()
var _sight_bounds := Rect2i()


func _init(dimensions := Vector2i.ONE) -> void:
	resize(dimensions.clampi(1, 16384))


## Changing dimensions clears both masks. Reapplying the same size preserves them.
func resize(dimensions: Vector2i) -> void:
	if dimensions == _size or dimensions != dimensions.clampi(1, 16384):
		return
	_size = dimensions
	# Preserve the original 32-bit aligned, row-major save format.
	var bytes := ((_size.x * _size.y + 31) >> 5) * 4
	_explored.resize(bytes)
	_visible.resize(bytes)
	reset()


func contains(cell: Vector2i) -> bool:
	return cell.x >= 0 and cell.y >= 0 and cell.x < _size.x and cell.y < _size.y


func state_at(cell: Vector2i) -> State:
	if not contains(cell):
		return State.HIDDEN
	var index := cell.y * _size.x + cell.x
	var bit := 1 << (index & 7)
	if _visible[index >> 3] & bit:
		return State.VISIBLE
	return State.EXPLORED if _explored[index >> 3] & bit else State.HIDDEN


func reset(revealed := false) -> void:
	uniform_state = State.VISIBLE if revealed else State.HIDDEN
	var value := 255 if revealed else 0
	_explored.fill(value)
	_visible.fill(value)
	_sight_bounds = Rect2i(Vector2i.ZERO, _size) if revealed else Rect2i()
	changed.emit(Rect2i(Vector2i.ZERO, _size))


func snapshot() -> PackedByteArray:
	return _explored.duplicate()


## Restore a saved exploration mask. Pass false to start with no active observers.
func restore(data: PackedByteArray, visible := true) -> bool:
	if data.size() != _explored.size():
		return false
	uniform_state = -1
	_explored = data.duplicate()
	_visible = data.duplicate() if visible else PackedByteArray()
	_visible.resize(data.size())
	_sight_bounds = Rect2i(Vector2i.ZERO, _size) if visible else Rect2i()
	changed.emit(Rect2i(Vector2i.ZERO, _size))
	return true


func begin_visibility_pass() -> void:
	if not _sight_bounds.has_area():
		return
	if uniform_state == State.VISIBLE:
		uniform_state = State.EXPLORED
	var previous := _sight_bounds
	_sight_bounds = Rect2i()
	_visible.fill(0)
	changed.emit(previous)


func paint_circle(center: Vector2i, radius := 0, reveal := true) -> void:
	if radius < 0:
		return
	# Avoid overflowing a signed 64-bit sum for coordinates near Vector2i.MIN.
	var squared := float(radius) * radius
	var bounds := Rect2i(
		clampi(center.x - radius, 0, size.x), clampi(center.y - radius, 0, size.y), 0, 0)
	bounds.end = Vector2i(clampi(center.x + radius + 1, 0, size.x),
		clampi(center.y + radius + 1, 0, size.y))
	var dirty := false
	for y in range(bounds.position.y, bounds.end.y):
		var dy := y - center.y
		for x in range(bounds.position.x, bounds.end.x):
			var dx := x - center.x
			if dx * dx <= squared - dy * dy:
				dirty = _paint(y * size.x + x, reveal) or dirty
	if dirty:
		_notify(bounds, reveal)


## Coordinates are expressed in cells. Coverage uses the center of each cell.
func paint_polygon(points: PackedVector2Array, reveal := true) -> void:
	if points.size() < 3:
		return
	var rect := Rect2(points[0], Vector2.ZERO)
	for point in points:
		if not point.is_finite():
			return
		rect = rect.expand(point)
	if not rect.has_area():
		return
	rect = rect.intersection(Rect2(Vector2.ZERO, Vector2(size)))
	var bounds := Rect2i(Vector2i(rect.position.floor()), Vector2i.ZERO)
	bounds.end = Vector2i(rect.end.ceil())
	var dirty := false
	for y in range(bounds.position.y, bounds.end.y):
		for x in range(bounds.position.x, bounds.end.x):
			if Geometry2D.is_point_in_polygon(Vector2(x + 0.5, y + 0.5), points):
				dirty = _paint(y * size.x + x, reveal) or dirty
	if dirty:
		_notify(bounds, reveal)


func _notify(bounds: Rect2i, reveal: bool) -> void:
	uniform_state = -1
	if reveal:
		_sight_bounds = _sight_bounds.merge(bounds) if _sight_bounds.has_area() else bounds
	changed.emit(bounds)


func _paint(index: int, reveal: bool) -> bool:
	var byte := index >> 3
	var bit := 1 << (index & 7)
	if reveal:
		if _visible[byte] & bit:
			return false
		_visible[byte] |= bit
		_explored[byte] |= bit
	else:
		if not (_explored[byte] & bit):
			return false
		_visible[byte] &= ~bit
		_explored[byte] &= ~bit
	return true
