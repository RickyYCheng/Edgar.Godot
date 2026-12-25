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

var transform: Transform2D


func _init(source: Rect2i, destination: Rect2i, operation: int, offset := Vector2.ZERO) -> void:
	transform = BASES[operation] if operation >= 0 and operation < BASES.size() else Transform2D.IDENTITY
	var rotated := transform * Rect2(source)
	transform.origin = Vector2(destination.position) + offset - rotated.position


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


static func bounds(points: PackedVector2Array, origin := Vector2.ZERO) -> Rect2i:
	if points.is_empty():
		return Rect2i()
	var rect := Rect2(points[0] + origin, Vector2.ZERO)
	for point in points:
		rect = rect.expand(point + origin)
	return Rect2i(rect)


func cell(coords: Vector2i) -> Vector2i:
	# Transform the center so mirrored cells land on the inside of the boundary.
	return Vector2i((transform * (Vector2(coords) + Vector2(0.5, 0.5))).floor())


func point(coords: Vector2) -> Vector2:
	return transform * coords


func points(coords: PackedVector2Array) -> PackedVector2Array:
	return transform * coords
