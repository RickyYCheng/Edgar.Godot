# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

@tool
@abstract
extends RefCounted
## Geometry for one streaming sample. All coordinates are global except the
## room bounds. A buffer-only hit can retain an existing payload.

enum Contact { NONE, BUFFER, INSIDE }


static func is_invertible(basis: Transform2D) -> bool:
	return basis.is_finite() and basis.determinant() != 0.0


static func contains_target(basis: Transform2D, area: Rect2, primary: Node2D, others: Array[Node2D]) -> bool:
	if not is_invertible(basis):
		return false
	var inverse := basis.affine_inverse()
	if primary and primary.is_inside_tree() and not primary.is_queued_for_deletion():
		var point := inverse * primary.global_position
		if point.is_finite() and area.has_point(point):
			return true
	for observer in others:
		if not is_instance_valid(observer) or not observer.is_inside_tree():
			continue
		var point := inverse * observer.global_position
		if area.has_point(point) and point.is_finite() and not observer.is_queued_for_deletion():
			return true
	return false


# Test both sets of separating axes for rotated or skewed rectangles.
static func intersects(local: Rect2, basis: Transform2D, other: Rect2) -> bool:
	return other.is_finite() and other.has_area() and is_invertible(basis) \
			and (basis * local).intersects(other) and (basis.affine_inverse() * other).intersects(local)


static func classify_regions(basis: Transform2D, inverse: Transform2D, regions: Array[Rect2], bounds: Rect2,
		margin: float) -> Contact:
	var result := Contact.NONE
	var retention := bounds.grow(margin)
	var world_outer := basis * retention
	var world_inner := basis * bounds
	for region in regions:
		var rect := region.abs()
		if not world_outer.intersects(rect) or not rect.has_area() or not rect.is_finite():
			continue
		var local := inverse * rect
		if not local.intersects(retention):
			continue
		if margin == 0.0 or (world_inner.intersects(rect) and local.intersects(bounds)):
			return Contact.INSIDE
		result = Contact.BUFFER
	return result
