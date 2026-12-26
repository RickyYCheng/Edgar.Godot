# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

@tool
class_name EdgarRoomTransform2D
extends RefCounted
## Affine map from template cell coordinates to a placed room.
## The axes follow the public layout operation IDs, in numeric grid coordinates.

const BASES := [
	Transform2D.IDENTITY,
	Transform2D(Vector2.UP, Vector2.RIGHT, Vector2.ZERO),
	Transform2D(Vector2.LEFT, Vector2.UP, Vector2.ZERO),
	Transform2D(Vector2.DOWN, Vector2.LEFT, Vector2.ZERO),
	Transform2D(Vector2.RIGHT, Vector2.UP, Vector2.ZERO),
	Transform2D(Vector2.LEFT, Vector2.DOWN, Vector2.ZERO),
	Transform2D(Vector2.DOWN, Vector2.RIGHT, Vector2.ZERO),
	Transform2D(Vector2.UP, Vector2.LEFT, Vector2.ZERO),
]

## Continuous template mapping. Assigning a custom transform also changes cell().
var transform: Transform2D:
	set(value):
		transform = value
		_exact_cells = false

var _exact_cells := false
var _source_cell: Vector2i
var _placed_cell: Vector2i
var _column: Vector2i
var _row: Vector2i


func _init(source: Rect2i, destination: Rect2i, operation: int, offset := Vector2.ZERO) -> void:
	transform = BASES[operation] if operation >= 0 and operation < BASES.size() else Transform2D.IDENTITY
	_column = Vector2i(transform.x)
	_row = Vector2i(transform.y)
	_source_cell = source.position
	var extent := _column * source.size.x + _row * source.size.y
	var corner := destination.position - extent.min(Vector2i.ZERO)
	transform.origin = Vector2(corner) - transform.basis_xform(Vector2(source.position)) + offset

	# Reflecting an axis puts its first cell one step inside the far edge.
	# Round the fractional offset once, before adding large world coordinates.
	var shift := Vector2i(floori(offset.x + 0.5), floori(offset.y + 0.5))
	_placed_cell = corner + (_column + _row).min(Vector2i.ZERO) + shift
	_exact_cells = true


static func is_grid_point(value: Variant) -> bool:
	if value is Vector2i:
		return true
	return value is Vector2 and value.is_finite() and value == value.round() \
			and value.x >= Vector2i.MIN.x and value.x <= Vector2i.MAX.x \
			and value.y >= Vector2i.MIN.y and value.y <= Vector2i.MAX.y


## Accept both arrays from generated layouts and packed template boundaries.
static func outline(value: Variant) -> PackedVector2Array:
	if not (value is Array or value is PackedVector2Array) or value.size() < 4:
		return PackedVector2Array()
	for vertex in value:
		if not is_grid_point(vertex):
			return PackedVector2Array()
	return PackedVector2Array(value)


## Pass a Vector2i origin to preserve large integer translations.
static func bounds(points: PackedVector2Array, origin: Variant = Vector2i.ZERO) -> Rect2i:
	if points.is_empty() or not (origin is Vector2 or origin is Vector2i):
		return Rect2i()
	var rect := Rect2(points[0], Vector2.ZERO)
	for point in points:
		rect = rect.expand(point)
	var start := Vector2i(int(rect.position.x + origin.x), int(rect.position.y + origin.y))
	return Rect2i(start, Vector2i(rect.size))


func cell(coords: Vector2i) -> Vector2i:
	if _exact_cells:
		var local := coords - _source_cell
		return _placed_cell + _column * local.x + _row * local.y
	return Vector2i((transform * (Vector2(coords) + Vector2(0.5, 0.5))).floor())


func point(coords: Vector2) -> Vector2:
	return transform * coords


func points(coords: PackedVector2Array) -> PackedVector2Array:
	return transform * coords
